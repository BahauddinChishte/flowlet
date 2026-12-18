import AppKit
import Combine
import FlowletCore

/// Makes quitting a focus session deliberate instead of a reflex.
///
/// - The running session is saved, so a relaunch carries on where it left off.
/// - While a focus session runs, a lock file exists. A small launchd agent keeps Flowlet open for
///   as long as that file is there, so Force Quit doesn't unblock anything.
/// - Quit, Skip and Reset during focus ask you to wait before they go through (see `AppModel`).
@MainActor
final class StrictMode {
    static let agentLabel = "dev.flowlet.guard"
    static let confirmSeconds = 15

    private let settings: SettingsStore
    private let engine: TimerEngine
    private var bag = Set<AnyCancellable>()
    private let defaults = UserDefaults.standard

    private let lockURL: URL = {
        let dir = (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                   ?? URL(fileURLWithPath: NSTemporaryDirectory())).appendingPathComponent("Flowlet", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("focus.lock")
    }()

    private var agentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(Self.agentLabel).plist")
    }

    init(settings: SettingsStore, engine: TimerEngine) {
        self.settings = settings
        self.engine = engine
    }

    /// True while leaving the session should cost something.
    var isGuarding: Bool {
        settings.strictMode && settings.blocker.enabled && engine.state != .idle && engine.phase == .focus
    }

    /// Call once at launch, before anything else starts the engine.
    func start() {
        restoreSession()

        // @Published fires before the value changes, so read the engine on the next turn.
        Publishers.CombineLatest4(engine.$state, engine.$phase, settings.$strictMode, settings.$blocker.map(\.enabled))
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.sync() }
            .store(in: &bag)

        settings.$strictMode.removeDuplicates()
            .sink { [weak self] on in self?.setAgentInstalled(on) }
            .store(in: &bag)
    }

    private func sync() {
        if let snap = engine.snapshot, let data = try? JSONEncoder().encode(snap) {
            defaults.set(data, forKey: "session")
        } else {
            defaults.removeObject(forKey: "session")
        }
        let fm = FileManager.default
        if isGuarding {
            if !fm.fileExists(atPath: lockURL.path) { fm.createFile(atPath: lockURL.path, contents: Data()) }
        } else {
            try? fm.removeItem(at: lockURL)
        }
    }

    private func restoreSession() {
        guard let data = defaults.data(forKey: "session"),
              let snap = try? JSONDecoder().decode(EngineSnapshot.self, from: data) else { return }
        if !engine.restore(snap) { defaults.removeObject(forKey: "session") }
    }

    // MARK: launchd agent

    private func setAgentInstalled(_ on: Bool) {
        let uid = getuid()
        let url = agentURL
        let plist = on ? agentPlist() : nil
        DispatchQueue.global(qos: .utility).async {
            let fm = FileManager.default
            if let plist {
                let existing = try? Data(contentsOf: url)
                if existing == plist { return } // already installed for this copy of the app
                try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                Self.launchctl(["bootout", "gui/\(uid)/\(Self.agentLabel)"])
                try? plist.write(to: url)
                Self.launchctl(["bootstrap", "gui/\(uid)", url.path])
            } else if fm.fileExists(atPath: url.path) {
                Self.launchctl(["bootout", "gui/\(uid)/\(Self.agentLabel)"])
                try? fm.removeItem(at: url)
            }
        }
        if !on { try? FileManager.default.removeItem(at: lockURL) }
    }

    /// Runs only while the lock file exists: waits for Flowlet to go away, then opens it again.
    private func agentPlist() -> Data? {
        let script = """
        APP="$1"; LOCK="$2"
        [ -d "$APP" ] || { rm -f "$LOCK"; exit 0; }
        while /usr/bin/pgrep -x Flowlet >/dev/null; do sleep 2; [ -e "$LOCK" ] || exit 0; done
        sleep 1
        [ -e "$LOCK" ] && /usr/bin/open -g "$APP"
        sleep 4
        """
        let dict: [String: Any] = [
            "Label": Self.agentLabel,
            "ProgramArguments": ["/bin/sh", "-c", script, "flowlet-guard", Bundle.main.bundlePath, lockURL.path],
            "KeepAlive": ["PathState": [lockURL.path: true]],
            "ThrottleInterval": 5,
            "ProcessType": "Background",
            "AssociatedBundleIdentifiers": [Bundle.main.bundleIdentifier ?? "dev.flowlet.app"],
        ]
        return try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
    }

    private nonisolated static func launchctl(_ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        p.waitUntilExit()
    }

    // MARK: Confirmation

    /// "Wait, then confirm" dialog. Calls `action` only if the person waits it out and confirms.
    func confirmLeavingFocus(verb: String, action: @escaping () -> Void) {
        guard isGuarding else { action(); return }
        let elapsed = Int((engine.total - engine.remaining) / 60)
        let left = Int((engine.remaining / 60).rounded(.up))
        let alert = NSAlert()
        alert.messageText = "Stay in flow?"
        alert.informativeText = "You're \(elapsed) min into \(settings.activePreset.name), \(left) min to go. "
            + "\(verb) ends the session early, it won't count, and blocked sites open again.\n\n"
            + "Need one site for a minute? Use an allowed pass instead."
        alert.addButton(withTitle: "Keep Focusing")
        let leave = alert.addButton(withTitle: "\(verb) (\(Self.confirmSeconds))")
        leave.isEnabled = false
        var n = Self.confirmSeconds
        let timer = Timer(timeInterval: 1, repeats: true) { t in
            MainActor.assumeIsolated {
                n -= 1
                if n > 0 { leave.title = "\(verb) (\(n))" } else { leave.title = verb; leave.isEnabled = true; t.invalidate() }
            }
        }
        RunLoop.main.add(timer, forMode: .common) // keeps counting while the alert is modal
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        timer.invalidate()
        if response == .alertSecondButtonReturn { action() }
    }
}
