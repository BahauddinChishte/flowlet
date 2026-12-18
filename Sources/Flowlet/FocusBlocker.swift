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
            .sink { [weak self] active in active ? self?.startPolling() : self?.stopPolling() }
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
    <!doctype html><html><head><meta charset="utf-8"><title>Back to work</title>
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <style>
    :root{color-scheme:dark}
    *{box-sizing:border-box}
    body{margin:0;min-height:100vh;display:grid;place-items:center;font:16px -apple-system,BlinkMacSystemFont,"SF Pro Text",sans-serif;
      background:radial-gradient(1100px 560px at 50% -15%,#26215a,#0d0c1f 70%);color:#eceaff}
    main{width:min(560px,92vw);padding:24px;text-align:center}
    .chip{display:inline-block;padding:5px 12px;border-radius:999px;background:#ffffff12;color:#b9b4e6;font-size:13px;letter-spacing:.02em}
    blockquote{margin:36px 0 10px;font:600 28px/1.3 ui-serif,"New York",Georgia,serif;letter-spacing:-.01em}
    cite{display:block;font-style:normal;color:#8d88bf;font-size:14px;margin-bottom:40px}
    .time{font:600 44px ui-rounded,-apple-system,sans-serif;font-variant-numeric:tabular-nums;letter-spacing:-.02em}
    .sub{color:#8d88bf;font-size:13px;margin-top:2px}
    .bar{height:4px;border-radius:2px;background:#ffffff14;margin:22px auto 0;max-width:320px;overflow:hidden}
    .bar i{display:block;height:100%;width:0;background:#7c6cf6;transition:width 1s linear}
    .btn{display:inline-block;margin-top:34px;padding:13px 26px;border-radius:12px;background:#7c6cf6;color:#fff;
      text-decoration:none;font-weight:600;border:0;font-size:16px;cursor:pointer}
    .btn:hover{background:#8b7dff}
    .pass{margin-top:22px;font-size:13px;color:#8d88bf}
    .pass a{color:#b9b4e6}.pass a.off{pointer-events:none;color:#6c679a;text-decoration:none}
    </style></head><body><main>
    <span class="chip" id="host"></span>
    <blockquote id="q">Stay with the work.</blockquote><cite id="by"></cite>
    <div class="time" id="time">--:--</div><div class="sub" id="sub"></div>
    <div class="bar"><i id="fill"></i></div>
    <a class="btn" href="flowlet://close">Back to work</a>
    <div class="pass" id="pass"></div>
    </main><script>
    const p={};location.hash.slice(1).split('&').forEach(kv=>{const i=kv.indexOf('=');if(i>0)p[kv.slice(0,i)]=decodeURIComponent(kv.slice(i+1))});
    const $=id=>document.getElementById(id);
    $('host').textContent=(p.host||'This site')+' is blocked';
    if(p.q){$('q').textContent='\u201C'+p.q+'\u201D';$('by').textContent=p.by?'\u2014 '+p.by:''}else{$('q').style.display='none'}
    const total=parseInt(p.total||'0',10),name=p.name||'Focus';
    const fmt=s=>{s=Math.max(0,Math.round(s));const m=Math.floor(s/60);return m+':'+String(s%60).padStart(2,'0')};
    function tick(){
      let rem,paused=p.rem!==undefined;
      rem=paused?parseInt(p.rem,10):(parseInt(p.end,10)-Date.now()/1000);
      if(!paused&&rem<=0){$('time').textContent='Done';$('sub').textContent='Session complete \u2014 you can go back.';$('fill').style.width='100%';return}
      $('time').textContent=fmt(rem);
      $('sub').textContent=name+(paused?' \u00B7 paused':' \u00B7 remaining');
      if(total>0)$('fill').style.width=Math.min(100,Math.max(0,100*(1-rem/total)))+'%';
    }
    tick();if(p.rem===undefined)setInterval(tick,1000);
    const left=parseInt(p.left||'0',10),min=p.min||'15',el=$('pass');
    if(left>0){
      el.innerHTML='Need it for real? <a id="pl" class="off" href="flowlet://pass"></a>';
      let n=6;const a=$('pl');const upd=()=>{if(n>0){a.textContent='Use a pass in '+n+'s';n--;setTimeout(upd,1000)}else{a.classList.remove('off');a.textContent='Use a pass ('+left+' left today) \u00B7 '+min+' min'}};upd();
    }else{el.textContent='No passes left today.'}
    </script></body></html>
    """#
}
