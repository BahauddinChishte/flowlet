import AppKit
import Combine
import FlowletCore

/// Starts a focus session on its own when you open a "productive" app or website (Claude, ChatGPT,
/// Gemini…), so the distraction blocker is already on by the time you'd drift to Facebook.
///
/// Cheap by design: apps are detected from activation notifications (no polling). Websites need the
/// front browser tab, so a 3 s check runs only while a browser is frontmost and a start is possible.
@MainActor
final class AutoStarter {
    private let settings: SettingsStore
    private let engine: TimerEngine
    private let onTrigger: (String) -> Void
    private var bag = Set<AnyCancellable>()
    private var pollTimer: Timer?
    private var wakeTimer: Timer?
    private var suppressedUntil: Date?
    private var lastState: RunState

    init(settings: SettingsStore, engine: TimerEngine, onTrigger: @escaping (String) -> Void) {
        self.settings = settings
        self.engine = engine
        self.onTrigger = onTrigger
        lastState = engine.state

        NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.didActivateApplicationNotification)
            .sink { [weak self] _ in self?.evaluate() }
            .store(in: &bag)

        // When a session ends or is stopped, hold off for the cool-down before auto-starting again.
        engine.$state.removeDuplicates()
            .sink { [weak self] state in
                guard let self else { return }
                if state == .idle && self.lastState != .idle {
                    let minutes = Double(self.settings.autoStart.cooldownMinutes)
                    self.suppressedUntil = Date().addingTimeInterval(minutes * 60)
                }
                self.lastState = state
                DispatchQueue.main.async { self.evaluate() }
            }
            .store(in: &bag)

        settings.$autoStart.dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.evaluate() } }
            .store(in: &bag)

        evaluate()
    }

    private func canStart() -> Bool {
        AutoStartPolicy.shouldStart(enabled: settings.autoStart.enabled, state: engine.state,
                                    phase: engine.phase, now: Date(), suppressedUntil: suppressedUntil)
    }

    private func evaluate() {
        stopPolling()
        wakeTimer?.invalidate()
        wakeTimer = nil
        let cfg = settings.autoStart
        guard cfg.enabled, engine.state == .idle, engine.phase == .focus else { return }

        // In the cool-down: come back and look again once it's over.
        if let until = suppressedUntil, until > Date() {
            let t = Timer(timeInterval: until.timeIntervalSinceNow + 0.5, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.evaluate() }
            }
            RunLoop.main.add(t, forMode: .common)
            wakeTimer = t
            return
        }

        guard let front = NSWorkspace.shared.frontmostApplication, let id = front.bundleIdentifier else { return }
        if ProcessInfo.processInfo.environment["FLOWLET_DEBUG"] != nil {
            FileHandle.standardError.write(Data("[Flowlet] evaluate: front=\(id) triggers=\(cfg.appBundleIDs)\n".utf8))
        }
        if cfg.appBundleIDs.contains(id) {
            fire(front.localizedName ?? "a focus app")
        } else if FocusBlocker.browsers.contains(where: { $0.id == id }), !cfg.domains.isEmpty {
            startPolling(browserID: id)
        }
    }

    private func startPolling(browserID: String) {
        pollOnce(browserID: browserID)
        guard canStart() else { return }
        let t = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollOnce(browserID: browserID) }
        }
        t.tolerance = 1
        RunLoop.main.add(t, forMode: .common)
        pollTimer = t
    }

    private func stopPolling() { pollTimer?.invalidate(); pollTimer = nil }

    private func pollOnce(browserID: String) {
        guard canStart(), NSWorkspace.shared.frontmostApplication?.bundleIdentifier == browserID,
              let b = FocusBlocker.browsers.first(where: { $0.id == browserID }) else { return }
        let (url, _) = FocusBlocker.run(FocusBlocker.frontURLScript(b))
        guard let url, !url.isEmpty,
              let host = DomainMatcher.blockedDomain(forURL: url, in: settings.autoStart.domains) else { return }
        fire(host)
    }

    private func fire(_ reason: String) {
        guard canStart() else { return }
        stopPolling()
        suppressedUntil = nil
        onTrigger(reason)
    }
}
