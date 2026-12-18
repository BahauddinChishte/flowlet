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

        let until = engine.state == .paused
            ? "after you resume and finish"
            : "at " + Date().addingTimeInterval(engine.remaining).formatted(date: .omitted, time: .shortened)
        var denied = false
        // Only the browser you're actually looking at can show a blocked page, so skip the (costly)
        // scripting calls entirely while another app is in front.
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        for b in Self.browsers where b.id == front {
            let (url, errno) = Self.run(Self.frontURLScript(b))
            if errno == -1743 { denied = true; continue }
            guard let url, !url.isEmpty,
                  let host = DomainMatcher.blockedDomain(forURL: url, in: cfg.domains) else { continue }
            var c = URLComponents()
            c.queryItems = [.init(name: "host", value: host), .init(name: "left", value: String(passesLeft)),
                            .init(name: "until", value: until), .init(name: "min", value: String(cfg.passMinutes))]
            let page = URL(fileURLWithPath: pagePath).absoluteString + "#" + (c.percentEncodedQuery ?? "")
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

    private static let blockPageHTML = """
    <!doctype html><html><head><meta charset="utf-8"><title>Stay in flow</title>
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <style>
    :root{color-scheme:dark}
    body{margin:0;min-height:100vh;display:grid;place-items:center;font:16px -apple-system,BlinkMacSystemFont,sans-serif;
      background:radial-gradient(1200px 600px at 50% -10%,#2a2460,#0d0c1f);color:#eceaff}
    .card{max-width:440px;padding:40px;text-align:center}
    .dot{width:64px;height:64px;border-radius:50%;margin:0 auto 24px;border:6px solid #7c6cf6;box-shadow:0 0 24px #7c6cf6aa}
    h1{font-size:28px;margin:0 0 8px}p{color:#b9b4e6;line-height:1.5;margin:8px 0}
    a.btn{display:inline-block;margin-top:20px;padding:12px 20px;border-radius:12px;background:#7c6cf6;color:#fff;text-decoration:none;font-weight:600}
    small{display:block;margin-top:16px;color:#8d88bf}
    </style></head><body><div class="card"><div class="dot"></div>
    <h1>Stay in flow</h1>
    <p><b id="host">This site</b> is blocked while your focus session runs.</p>
    <p>Your session ends <b id="until">soon</b>.</p>
    <div id="pass"></div>
    <small>Close this tab to get back to work.</small></div>
    <script>
    const p=new URLSearchParams(location.hash.slice(1));
    document.getElementById('host').textContent=p.get('host')||'This site';
    document.getElementById('until').textContent=p.get('until')||'soon';
    const left=parseInt(p.get('left')||'0',10),min=p.get('min')||'15';
    document.getElementById('pass').innerHTML=left>0
      ?'<a class="btn" href="flowlet://pass">Use an allowed pass ('+left+' left today) &middot; '+min+' min</a>'
      :'<p>No allowed passes left today.</p>';
    </script></body></html>
    """
}
