import SwiftUI
import AppKit
import Combine
import FlowletCore

@main
struct FlowletApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let model = AppModel.shared

    var body: some Scene {
        MenuBarExtra {
            MenuContent(engine: model.engine, status: model.menuBar, settings: model.settings, stats: model.stats, blocker: model.blocker, model: model)
        } label: {
            MenuBarLabel(model: model.menuBar, settings: model.settings, engine: model.engine)
        }
        .menuBarExtraStyle(.menu)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // One Flowlet at a time: a second copy would run its own timer and blocker.
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0 != .current && !$0.isTerminated }) {
            exit(0)
        }
        NSApp.setActivationPolicy(.accessory) // menu bar app, no Dock icon
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AppModel.shared.quitAllowed = true } // never hold up logout or shutdown
        }
        Task { @MainActor in
            AppModel.shared.settings.blockVisible = !AppModel.shared.settings.notchMode // a previous "Hide" never survives a relaunch
            AppModel.shared.start()
            AppModel.shared.greet()
            // Debug switches used for profiling; no effect unless the environment variables are set.
            let env = ProcessInfo.processInfo.environment
            if env["FLOWLET_AUTOSTART"] != nil { AppModel.shared.engine.start() }
            if env["FLOWLET_OPEN_SETTINGS"] != nil { AppModel.shared.openSettings() }
            // Profiling aids: simulate flipping through tabs / dragging the Size slider.
            if env["FLOWLET_CYCLE_TABS"] != nil {
                let tabs: [SettingsTab] = [.timer, .sessions, .progress, .blocker, .appearance, .about]
                var i = 0
                Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { _ in
                    Task { @MainActor in i += 1; AppModel.shared.nav.tab = tabs[i % tabs.count] }
                }
            }
            if env["FLOWLET_DRAG_SLIDER"] != nil {
                var t = 0.0
                Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { _ in
                    Task { @MainActor in t += 0.05; AppModel.shared.settings.appearance.scale = 1.0 + 0.2 * sin(t) }
                }
            }
        }
    }

    /// `flowlet://pass` from the blocked-site page.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "flowlet" {
            switch url.host {
            case "pass": Task { @MainActor in AppModel.shared.blocker.handlePassLink() }
            case "close": Task { @MainActor in AppModel.shared.blocker.closeBlockedTab() }
            default: break
            }
        }
    }

    /// Every Quit (menu, ⌘Q, notch, block) lands here. During focus in strict mode it has to be confirmed.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            let model = AppModel.shared
            if model.quitAllowed || !model.strict.isGuarding { return .terminateNow }
            DispatchQueue.main.async { model.requestQuit() }
            return .terminateCancel
        }
    }

    /// Double-clicking the app (or Spotlight) while it's already running brings the block back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        Task { @MainActor in AppModel.shared.settings.blockVisible = !AppModel.shared.settings.notchMode
            AppModel.shared.greet()
        }
        return true
    }
}

/// Re-publishes only run-state changes, so views that depend on it don't redraw every second.
@MainActor
final class MenuBarModel: ObservableObject {
    @Published private(set) var state: RunState
    @Published private(set) var phase: Phase
    private var bag = Set<AnyCancellable>()

    init(engine: TimerEngine) {
        state = engine.state
        phase = engine.phase
        engine.$state.removeDuplicates().sink { [weak self] in self?.state = $0 }.store(in: &bag)
        engine.$phase.removeDuplicates().sink { [weak self] in self?.phase = $0 }.store(in: &bag)
    }
}

struct MenuBarLabel: View {
    @ObservedObject var model: MenuBarModel
    @ObservedObject var settings: SettingsStore
    let engine: TimerEngine

    var body: some View {
        let symbol = model.state == .paused ? "pause.fill" : "brain.head.profile"
        if settings.showMenuBarTime && model.state != .idle {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                MenuBarTime(engine: engine)
            }
        } else {
            Image(systemName: symbol)
        }
    }
}

/// The only menu bar view that observes the ticking clock, and only exists when the user opts in.
struct MenuBarTime: View {
    @ObservedObject var engine: TimerEngine
    var body: some View { Text(formatClock(engine.remaining)).monospacedDigit() }
}

struct MenuContent: View {
    let engine: TimerEngine // deliberately not observed: it ticks every second
    @ObservedObject var status: MenuBarModel
    @ObservedObject var settings: SettingsStore
    @ObservedObject var stats: StatsStore
    @ObservedObject var blocker: FocusBlocker
    let model: AppModel

    var body: some View {
        Text("\(status.phase == .focus ? settings.activePreset.name : status.phase.title) · \(status.state == .running ? "Running" : status.state == .paused ? "Paused" : "Ready")")
        Divider()
        Button(status.state == .running ? "Pause" : status.state == .paused ? "Resume" : "Start \(status.phase.title)") {
            engine.toggle()
        }
        Menu("Start Session") {
            ForEach(Array(settings.presets.enumerated()), id: \.element.id) { i, p in
                Button(i < 9 ? "\(p.name)    ⌃⌥\(i + 1)" : p.name) { model.startPreset(p) }
            }
        }
        Button("Skip to next") { model.requestSkip() }
        Button("Reset") { model.requestReset() }
        if settings.blocker.enabled && status.phase == .focus && status.state != .idle {
            Divider()
            if blocker.isPassActive, let until = blocker.passUntil {
                Text("Pass active until \(until.formatted(date: .omitted, time: .shortened))")
            } else {
                Button("Use Allowed Pass (\(blocker.passesLeft) left)") { blocker.usePass() }
                    .disabled(blocker.passesLeft == 0)
            }
        }
        Divider()
        Button(settings.blockVisible ? "Hide Floating Block" : "Show Floating Block") {
            settings.blockVisible.toggle()
        }
        Button("Progress…") { model.openSettings(tab: .progress) }
        Button("Settings…") { model.openSettings() }.keyboardShortcut(",")
        Divider()
        let t = stats.today
        Text("Today: \(t.sessions) session\(t.sessions == 1 ? "" : "s") · \(t.seconds / 60) min")
        Divider()
        Button("Quit Flowlet") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
