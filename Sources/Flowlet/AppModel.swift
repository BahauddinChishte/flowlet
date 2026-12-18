import SwiftUI
import AppKit
import Carbon.HIToolbox
import UserNotifications
import Combine
import FlowletCore

@MainActor
final class AppModel {
    static let shared = AppModel()

    let settings = SettingsStore()
    let stats = StatsStore()
    let engine: TimerEngine
    let blocker: FocusBlocker
    let menuBar: MenuBarModel
    let nav = SettingsNav()
    private var panel: BlockPanelController?
    private var notch: NotchController?
    private let completion = CompletionOverlay()
    private(set) lazy var strict = StrictMode(settings: settings, engine: engine)
    /// Set once quitting has been confirmed, or macOS is logging out / shutting down.
    var quitAllowed = false
    private var autoStarter: AutoStarter?
    private var settingsWindow: NSWindow?
    private let ambient = AmbientEngine()
    private var previewing = false

    private init() {
        let engine = TimerEngine(config: DurationConfig())
        self.engine = engine
        blocker = FocusBlocker(settings: settings, engine: engine)
        menuBar = MenuBarModel(engine: engine)
    }

    func start() {
        engine.config = SettingsStore.effectiveDurations(settings.durations, presets: settings.presets, activeID: settings.activePresetID)
        engine.onPhaseCompleted = { [weak self] finished, next in self?.phaseCompleted(finished, next) }
        strict.start() // picks up a session that was running when Flowlet last quit

        let actions = BlockActions(
            toggle: { [weak self] in self?.engine.toggle() },
            skip: { [weak self] in self?.requestSkip() },
            reset: { [weak self] in self?.requestReset() },
            hide: { [weak self] in self?.settings.blockVisible = false },
            openSettings: { [weak self] in self?.openSettings() })
        panel = BlockPanelController(engine: engine, settings: settings, actions: actions)

        notch = NotchController(engine: engine, settings: settings, blocker: blocker,
                                actions: NotchActions(toggle: { [weak self] in self?.engine.toggle() },
                                                      skip: { [weak self] in self?.requestSkip() },
                                                      reset: { [weak self] in self?.requestReset() },
                                                      openSettings: { [weak self] in self?.openSettings() }))

        autoStarter = AutoStarter(settings: settings, engine: engine) { [weak self] reason in
            self?.autoStarted(reason: reason)
        }

        // Notch on => floating block off (and back on when the notch is turned off).
        settings.$notchMode.dropFirst().removeDuplicates()
            .sink { [weak self] on in self?.settings.blockVisible = !on }
            .store(in: &bag)

        // Keep the engine in sync with the Timer settings.
        Publishers.CombineLatest3(settings.$durations, settings.$presets, settings.$activePresetID)
            .sink { [weak self] d, p, id in self?.engine.config = SettingsStore.effectiveDurations(d, presets: p, activeID: id) }
            .store(in: &bag)

        // Global shortcuts: ⌃⌥F show/hide block, ⌃⌥Space start/pause.
        let mods = controlKey | optionKey
        HotKeyCenter.shared.register(keyCode: kVK_ANSI_F, modifiers: mods) { [weak self] in
            self?.settings.blockVisible.toggle()
        }
        HotKeyCenter.shared.register(keyCode: kVK_Space, modifiers: mods) { [weak self] in
            self?.engine.toggle()
        }
        HotKeyCenter.shared.register(keyCode: kVK_ANSI_Comma, modifiers: mods) { [weak self] in
            self?.openSettings()
        }
        // ⌃⌥1 … ⌃⌥9 start the 1st … 9th session type.
        let digits = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                      kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        for (i, code) in digits.enumerated() {
            HotKeyCenter.shared.register(keyCode: code, modifiers: mods) { [weak self] in
                guard let self, self.settings.presets.indices.contains(i) else { return }
                self.startPreset(self.settings.presets[i])
            }
        }
        // Background sound plays only while a session is actually running.
        Publishers.CombineLatest4(settings.$ambient, settings.$ambientVolume, settings.$ambientInBreaks,
                                  Publishers.CombineLatest(engine.$state, engine.$phase))
            .sink { [weak self] sound, vol, inBreaks, sp in
                guard let self, !self.previewing else { return }
                let (state, phase) = sp
                let on = state == .running && (phase == .focus || inBreaks)
                self.ambient.play(on ? sound : .off, volume: vol)
            }
            .store(in: &bag)
        Notifier.requestAuthorization()
    }

    private var bag = Set<AnyCancellable>()

    /// Plays the chosen background sound for a few seconds so it can be auditioned in Settings.
    private func showCompletion(minutes: Int? = nil) {
        let m = minutes ?? Int(engine.config.duration(for: .focus) / 60)
        completion.show(title: "\(settings.activePreset.name) complete \u{00B7} \(m) min",
                        tint: Color(hex: settings.effectiveAppearance.focusColorHex))
    }

    func previewCompletion() { showCompletion(minutes: Int(engine.config.duration(for: .focus) / 60)) }

    func previewAmbient() {
        previewing = true
        ambient.play(settings.ambient, volume: settings.ambientVolume)
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self else { return }
            self.previewing = false
            let on = self.engine.state == .running && (self.engine.phase == .focus || self.settings.ambientInBreaks)
            self.ambient.play(on ? self.settings.ambient : .off, volume: self.settings.ambientVolume)
        }
    }

    /// A focus session started because a trigger app or site came to the front.
    private func autoStarted(reason: String) {
        engine.start()
        if ProcessInfo.processInfo.environment["FLOWLET_DEBUG"] != nil { FileHandle.standardError.write(Data("[Flowlet] auto-started: \(reason)\n".utf8)) }
        notch?.celebrate(message: "Focus started · \(reason)", duration: 3.5)
        if settings.notificationsEnabled {
            Notifier.post(title: "Focus started", body: "You opened \(reason). Distracting sites are blocked until the session ends.")
        }
    }

    func greet() { notch?.greet() }

    // Leaving a focus session early goes through strict mode's wait-and-confirm.
    func requestSkip() { strict.confirmLeavingFocus(verb: "Skip to Break") { [weak self] in self?.engine.skip() } }
    func requestReset() { strict.confirmLeavingFocus(verb: "End Session") { [weak self] in self?.engine.reset() } }
    func requestQuit() {
        strict.confirmLeavingFocus(verb: "End Session & Quit") { [weak self] in
            self?.engine.reset()
            self?.quitAllowed = true
            // Let strict mode drop the lock file before the process goes away.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { NSApp.terminate(nil) }
        }
    }

    func resetBlockPosition() { panel?.resetPosition() }

    /// Switches to a session type and starts it from the top.
    func startPreset(_ preset: SessionPreset) {
        settings.activePresetID = preset.id // engine config follows synchronously
        engine.resetAll()
        engine.start()
    }

    func openSettings(tab: SettingsTab? = nil) {
        if let tab { nav.tab = tab }
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 656),
                             styleMask: [.titled, .closable, .miniaturizable],
                             backing: .buffered, defer: false)
            w.title = "Flowlet Settings"
            w.isReleasedWhenClosed = false
            let host = NSHostingView(rootView: SettingsView(settings: settings, blocker: blocker, stats: stats, nav: nav, model: self))
            host.sizingOptions = [] // fixed-size window: don't let SwiftUI re-negotiate the window size every frame
            w.contentView = host
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func phaseCompleted(_ finished: Phase, _ next: Phase) {
        if finished == .focus {
            stats.addFocusSession(seconds: engine.config.duration(for: .focus), label: settings.activePreset.name)
        }
        notch?.celebrate()
        if finished == .focus && settings.completionPulse { showCompletion() }
        if settings.soundEnabled { Chime.play(finished == .focus ? settings.completionSound : .hero) }
        if settings.notificationsEnabled {
            Notifier.post(title: finished == .focus ? "\(settings.activePreset.name) session complete" : "Break is over",
                          body: "Up next: \(next.title) · \(Int(engine.config.duration(for: next) / 60)) min")
        }
    }
}

enum Notifier {
    private static var available: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    static func requestAuthorization() {
        guard available else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func post(title: String, body: String) {
        guard available else { return }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }
}
