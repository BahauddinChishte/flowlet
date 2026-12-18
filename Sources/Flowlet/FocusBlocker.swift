import AppKit
import Combine
import FlowletCore

struct BlockerConfig: Codable, Equatable {
    var enabled = true
    var domains = ["instagram.com", "facebook.com"]
    var appBundleIDs: [String] = []
    var passesPerDay = 3
    var passMinutes = 15
}

/// Keeps distracting sites and apps out of reach while a focus session runs.
///
/// Websites: every ~1.5 s, the active tab of each running supported browser is read via
/// AppleScript; a blocked one is redirected to a local "stay in flow" page. Needs no admin rights
/// and changes nothing system-wide. Apps: blocked apps are hidden. An "allowed pass" suspends
/// all blocking for a while; a limited number are available per day.
@MainActor
final class FocusBlocker: ObservableObject {
    @Published private(set) var passUntil: Date?
    @Published private(set) var needsAutomationPermission = false
    /// A focus session is running or paused and the blocker is on.
    @Published private(set) var sessionActive = false
    @Published private var used: Int
    private var usedDay: String

    private let settings: SettingsStore
    private let engine: TimerEngine
    private var timer: Timer?
    private var bag = Set<AnyCancellable>()
    private var lastBlock: (bundleID: String, url: String, at: Date)?
    private let defaults = UserDefaults.standard
    private let pagePath: String

    /// Chromium browsers and Arc share one scripting dictionary; Safari differs. Firefox has no
    /// tab scripting, so it can't be supported this way.
    static let browsers: [(id: String, safari: Bool)] = [
        ("com.apple.Safari", true), ("com.google.Chrome", false), ("com.brave.Browser", false),
        ("com.microsoft.edgemac", false), ("company.thebrowser.Browser", false), ("com.vivaldi.Vivaldi", false),
    ]

    init(settings: SettingsStore, engine: TimerEngine) {
        self.settings = settings
        self.engine = engine
        used = defaults.integer(forKey: "passesUsed")
        usedDay = defaults.string(forKey: "passesDay") ?? ""
        pagePath = Self.writeBlockPage()

        Publishers.CombineLatest3(engine.$state, engine.$phase, settings.$blocker.map(\.enabled))
            .map { $0 != .idle && $1 == .focus && $2 } // paused still blocks: pausing is not an escape hatch
            .removeDuplicates()
            .sink { [weak self] active in self?.sessionActive = active; active ? self?.startPolling() : self?.stopPolling() }
            .store(in: &bag)
    }

    // MARK: State

    var passesUsedToday: Int { usedDay == Self.todayKey() ? used : 0 }
    var passesLeft: Int { max(0, settings.blocker.passesPerDay - passesUsedToday) }
    var isPassActive: Bool { (passUntil ?? .distantPast) > Date() }
    var isEnforcing: Bool {
        settings.blocker.enabled && engine.state != .idle && engine.phase == .focus && !isPassActive
    }

    // MARK: Passes

    @discardableResult
    func usePass() -> Bool {
        guard settings.blocker.enabled, !isPassActive, passesLeft > 0 else { return false }
        let today = Self.todayKey()
        if usedDay != today { usedDay = today; used = 0 }
        used += 1
        defaults.set(used, forKey: "passesUsed")
        defaults.set(usedDay, forKey: "passesDay")
        passUntil = Date().addingTimeInterval(Double(settings.blocker.passMinutes) * 60)
        if let lb = lastBlock, Date().timeIntervalSince(lb.at) < 300, let b = Self.browser(lb.bundleID) {
            _ = Self.run(Self.setURLScript(b, lb.url)) // send the tab back where it was going
            lastBlock = nil
        }
        return true
    }

    /// `flowlet://pass`, from the button on the block page. Only honoured right after a block, so a
    /// random web page can't burn your passes.
    func handlePassLink() {
        guard let lb = lastBlock, Date().timeIntervalSince(lb.at) < 300 else { return }
        usePass()
    }

    private var lastQuote: Quote?

    private static func encode(_ v: String) -> String {
        let ok = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return v.utf8.map { byte in
            let ch = Character(UnicodeScalar(byte))
            return byte < 128 && ok.contains(ch) ? String(ch) : String(format: "%%%02X", byte)
        }.joined()
    }

    /// Everything the page needs travels in the URL hash; nothing is sent anywhere.
    private func pageURL(host: String, preview: Bool = false) -> String {
        var q: [(String, String)] = [("host", host), ("left", String(passesLeft)), ("min", String(settings.blocker.passMinutes))]
        if preview {
            q.append(("end", String(Int(Date().timeIntervalSince1970) + 25 * 60)))
            q.append(("total", String(25 * 60)))
            q.append(("name", "Focus"))
        } else {
            q.append(("total", String(Int(engine.config.duration(for: .focus)))))
            q.append(("name", settings.activePreset.name))
            if engine.state == .paused { q.append(("rem", String(Int(engine.remaining)))) }
            else { q.append(("end", String(Int(Date().timeIntervalSince1970 + engine.remaining)))) }
        }
        let qc = settings.quotes
        if qc.enabled, let quote = QuoteLibrary.pick(from: qc.pool, avoiding: lastQuote, randomIndex: { Int.random(in: 0..<$0) }) {
            lastQuote = quote
            q.append(("q", quote.text)); q.append(("by", quote.author))
        }
        let hash = q.map { "\($0.0)=\(Self.encode($0.1))" }.joined(separator: "&")
        return URL(fileURLWithPath: pagePath).absoluteString + "#" + hash
    }

    /// Opens the block page in the default browser with sample data.
    func preview() {
        NSWorkspace.shared.open(URL(string: pageURL(host: "instagram.com", preview: true))!)
    }

    /// `flowlet://close` from the block page: closes the tab only if it is still our page.
    func closeBlockedTab() {
        guard let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
              let b = Self.browsers.first(where: { $0.id == front }) else { return }
        let (url, _) = Self.run(Self.frontURLScript(b))
        guard let url, url.contains("/Flowlet/blocked.html") else { return }
        let name = b.safari ? "current tab" : "active tab"
        _ = Self.run("""
        with timeout of 2 seconds
        tell application id "\(b.id)" to close \(name) of front window
        end timeout
        """)
    }

    // MARK: Polling

    private func startPolling() {
        stopPolling()
        let t = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
    }

    private func stopPolling() { timer?.invalidate(); timer = nil }

    private func tick() {
        guard isEnforcing else { return }
        let cfg = settings.blocker

        for id in cfg.appBundleIDs {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) where !app.isHidden { app.hide() }
        }
        guard !cfg.domains.isEmpty else { return }

        var denied = false
        // Only the browser you're actually looking at can show a blocked page, so skip the (costly)
        // scripting calls entirely while another app is in front.
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        for b in Self.browsers where b.id == front {
            let (url, errno) = Self.run(Self.frontURLScript(b))
            if errno == -1743 { denied = true; continue }
            guard let url, !url.isEmpty,
                  let host = DomainMatcher.blockedDomain(forURL: url, in: cfg.domains) else { continue }
            let page = pageURL(host: host)
            _ = Self.run(Self.setURLScript(b, page))
            lastBlock = (b.id, url, Date())
        }
        if denied != needsAutomationPermission { needsAutomationPermission = denied }
    }

    // MARK: AppleScript

    private static func browser(_ id: String) -> (id: String, safari: Bool)? { browsers.first { $0.id == id } }

    static func frontURLScript(_ b: (id: String, safari: Bool)) -> String {
        let tab = b.safari ? "current tab" : "active tab"
        return """
        with timeout of 2 seconds
          tell application id "\(b.id)"
            if (count of windows) > 0 then return URL of \(tab) of front window
          end tell
        end timeout
        return ""
        """
    }

    private static func setURLScript(_ b: (id: String, safari: Bool), _ url: String) -> String {
        let tab = b.safari ? "current tab" : "active tab"
        let safe = url.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return """
        with timeout of 2 seconds
          tell application id "\(b.id)"
            if (count of windows) > 0 then set URL of \(tab) of front window to "\(safe)"
          end tell
        end timeout
        """
    }

    static func run(_ source: String) -> (String?, Int?) {
        var err: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&err)
        if let err { return (nil, err[NSAppleScript.errorNumber] as? Int) }
        return (result?.stringValue, nil)
    }

    private static func todayKey() -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    // MARK: Block page

    private static func writeBlockPage() -> String {
        let fm = FileManager.default
        let dir = (fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory()))
            .appendingPathComponent("Flowlet", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let path = dir.appendingPathComponent("blocked.html")
        try? blockPageHTML.write(to: path, atomically: true, encoding: .utf8)
        return path.path
    }

    private static let blockPageHTML = #"""
    <!doctype html><html lang="en"><head><meta charset="utf-8"><title>Blocked · Flowlet</title>
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <style>
    :root{--bg:#f4f4f8;--card:#fff;--line:#e4e4ec;--text:#1f1f24;--sub:#5f6368;--faint:#9aa0a6;--accent:#6b5ce7;--accent-h:#5a4bd6;--track:#ececf3;--chip:#f1f0fb}
    @media (prefers-color-scheme:dark){:root{--bg:#0e0d16;--card:#17161f;--line:#2a2936;--text:#ecebf5;--sub:#a5a3b8;--faint:#6f6d82;--accent:#7c6cf6;--accent-h:#8d7ff8;--track:#262533;--chip:#221f38}}
    *{box-sizing:border-box}
    html,body{height:100%}
    body{margin:0;display:flex;align-items:center;justify-content:center;padding:24px;background:var(--bg);color:var(--text);
      font:15px/1.5 -apple-system,BlinkMacSystemFont,"SF Pro Text","Segoe UI",Roboto,sans-serif;-webkit-font-smoothing:antialiased}
    .card{width:100%;max-width:560px;background:var(--card);border:1px solid var(--line);border-radius:16px;
      box-shadow:0 1px 2px rgba(0,0,0,.04),0 12px 32px rgba(0,0,0,.06)}
    .top{padding:36px 40px 28px}
    .icon{width:44px;height:44px;border-radius:12px;background:var(--chip);display:grid;place-items:center;margin-bottom:20px}
    .icon svg{width:22px;height:22px;stroke:var(--accent)}
    h1{font-size:22px;font-weight:600;letter-spacing:-.01em;margin:0 0 6px}
    .lead{color:var(--sub);margin:0}
    .timer{display:flex;align-items:baseline;gap:10px;margin-top:26px}
    .time{font-size:40px;font-weight:600;letter-spacing:-.02em;font-variant-numeric:tabular-nums;line-height:1}
    .tlabel{color:var(--sub);font-size:13px}
    .track{height:6px;border-radius:3px;background:var(--track);margin-top:14px;overflow:hidden}
    .track i{display:block;height:100%;width:0;background:var(--accent);border-radius:3px;transition:width 1s linear}
    .quote{border-top:1px solid var(--line);padding:24px 40px}
    .quote p{margin:0;font:italic 17px/1.55 ui-serif,"New York",Georgia,serif}
    .quote span{display:block;margin-top:8px;color:var(--sub);font-size:13px}
    .actions{border-top:1px solid var(--line);padding:18px 40px;display:flex;align-items:center;justify-content:space-between;gap:16px}
    .pass{font-size:13px;color:var(--sub)}
    .pass a{color:var(--accent);text-decoration:none;font-weight:500}
    .pass a:hover{text-decoration:underline}
    .pass a.wait{color:var(--faint);pointer-events:none}
    .btn{flex:none;display:inline-block;padding:10px 20px;border-radius:999px;background:var(--accent);color:#fff;
      text-decoration:none;font-weight:600;font-size:14px}
    .btn:hover{background:var(--accent-h)}
    .foot{text-align:center;color:var(--faint);font-size:12px;margin-top:16px}
    [hidden]{display:none!important}
    </style></head><body><div>
    <div class="card">
      <div class="top">
        <div class="icon"><svg viewBox="0 0 24 24" fill="none" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M5.6 5.6l12.8 12.8"/></svg></div>
        <h1 id="title">This site is blocked</h1>
        <p class="lead" id="lead">You're in a focus session.</p>
        <div id="timerbox" hidden>
          <div class="timer"><div class="time" id="time"></div><div class="tlabel" id="tlabel"></div></div>
          <div class="track"><i id="fill"></i></div>
        </div>
      </div>
      <div class="quote" id="quote" hidden><p id="q"></p><span id="by"></span></div>
      <div class="actions">
        <div class="pass" id="pass"></div>
        <a class="btn" href="flowlet://close">Back to work</a>
      </div>
    </div>
    <div class="foot">Flowlet · everything stays on your Mac</div>
    </div><script>
    const p={};location.hash.slice(1).split('&').forEach(kv=>{const i=kv.indexOf('=');if(i>0){try{p[kv.slice(0,i)]=decodeURIComponent(kv.slice(i+1).replace(/\+/g,' '))}catch(e){}}});
    const $=id=>document.getElementById(id);
    const num=v=>{const n=parseInt(v,10);return Number.isFinite(n)?n:null};
    const host=p.host||'This site',name=p.name||'focus';
    $('title').textContent=host+' is blocked';
    if(p.q){$('q').textContent='\u201C'+p.q+'\u201D';$('by').textContent=p.by?'\u2014 '+p.by:'';$('quote').hidden=false}
    const total=num(p.total),end=num(p.end),rem=num(p.rem);
    const fmt=s=>{s=Math.max(0,Math.ceil(s));const h=Math.floor(s/3600),m=Math.floor(s%3600/60),x=s%60;
      return (h?h+':'+String(m).padStart(2,'0'):m)+':'+String(x).padStart(2,'0')};
    const clock=d=>d.toLocaleTimeString([],{hour:'numeric',minute:'2-digit'});
    let timer=null;
    function tick(){
      const paused=rem!==null, left=paused?rem:end-Date.now()/1000;
      if(!paused&&left<=0){
        $('lead').textContent='Your '+name+' session is complete. You can go back.';
        $('time').textContent='Done';$('tlabel').textContent='';$('fill').style.width='100%';
        if(timer)clearInterval(timer);return}
      $('time').textContent=fmt(left);
      $('tlabel').textContent=paused?'left \u00B7 paused':'left';
      $('lead').textContent=paused
        ?'Your '+name+' session is paused. Sites stay blocked until you finish it.'
        :'You\u2019re in a '+name+' session. It ends at '+clock(new Date(end*1000))+'.';
      if(total)$('fill').style.width=Math.min(100,Math.max(0,100*(1-left/total)))+'%';
    }
    if(end!==null||rem!==null){$('timerbox').hidden=false;tick();if(rem===null)timer=setInterval(tick,1000)}
    else if(p.until){$('lead').textContent='You\u2019re in a focus session. It ends '+p.until+'.'}
    const left=num(p.left)||0,min=p.min||'15',el=$('pass');
    if(left>0){
      el.innerHTML='<a id="pl" class="wait" href="flowlet://pass"></a>';
      const a=$('pl');let n=6;
      const step=()=>{if(n>0){a.textContent='Use a pass in '+n+'s';n--;setTimeout(step,1000)}
        else{a.classList.remove('wait');a.textContent='Use a pass \u00B7 '+min+' min ('+left+' left today)'}};
      step();
    }else{el.textContent='No passes left today'}
    </script></body></html>
    """#
}
