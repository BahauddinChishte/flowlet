import SwiftUI
import AppKit
import Combine
import FlowletCore

/// Container that reports the mouse entering/leaving even though the panel never becomes key.
final class HoverTrackingView: NSView {
    var onHover: ((Bool) -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
}

/// Timer that lives in the MacBook notch: compact while working, expands on hover.
@MainActor
final class NotchController {
    private let panel = FloatingPanel(size: CGSize(width: 200, height: 32))
    /// Minimal style's time pill below the notch. Ignores the mouse entirely, so clicks reach the
    /// window underneath and hovering it never opens the notch.
    private let chinPanel = FloatingPanel(size: CGSize(width: NotchLayout.chinW, height: NotchLayout.chinH))
    private var chinHost: NSHostingView<AnyView>?
    private var makeChin: (() -> AnyView)?
    private let model = NotchModel()
    private let settings: SettingsStore
    private let engine: TimerEngine
    private var actions: NotchActions
    private var rightClickMonitor: Any?
    private var screen: NSScreen = NSScreen.main ?? NSScreen.screens[0]
    private var bag = Set<AnyCancellable>()
    private var collapseWork: DispatchWorkItem?
    private var hoverPoll: Timer?
    /// A menu from the notch (sound, ⋯, right-click) is open. Its list hangs below the notch, so
    /// the cursor is "outside" while using it: never close the notch then.
    private var menuOpen = false
    private var shrinkWork: DispatchWorkItem?
    private var celebrateWork: DispatchWorkItem?
    private var shown = false
    private var host: NSHostingView<AnyView>?
    private var makeContent: (() -> AnyView)?

    init(engine: TimerEngine, settings: SettingsStore, blocker: FocusBlocker, actions: NotchActions) {
        self.settings = settings
        self.engine = engine
        self.actions = actions
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        var actions = actions
        actions.soundMenu = { [weak self] in self?.showSoundMenu() }
        actions.moreMenu = { [weak self] in self?.showMoreMenu() }
        let model = self.model
        makeContent = { AnyView(NotchView(engine: engine, settings: settings, blocker: blocker, model: model, actions: actions)) }
        makeChin = { AnyView(NotchChinView(engine: engine, settings: settings, model: model)) }
        chinPanel.ignoresMouseEvents = true
        chinPanel.collectionBehavior = panel.collectionBehavior
        let chinHost = NSHostingView(rootView: AnyView(EmptyView()))
        chinHost.sizingOptions = []
        chinPanel.contentView = chinHost
        self.chinHost = chinHost
        let host = NSHostingView(rootView: AnyView(EmptyView())) // content is attached only while shown
        host.sizingOptions = []
        self.host = host
        let container = HoverTrackingView()
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        container.onHover = { [weak self] inside in self?.hover(inside) }
        panel.contentView = container

        // Frame follows expand/collapse; runs after the model's new values have landed.
        model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.syncFrame() }
            .store(in: &bag)

        // Same rule as the floating block: shown while notch mode is on, except when idle with
        // "Hide when no session is running" set. (It used to hide whenever idle, so switching to
        // the notch from Settings, or skipping, seemed to make it vanish.)
        Publishers.CombineLatest4(settings.$notchMode, settings.$appearance.map(\.autoHideWhenIdle),
                                  engine.$state, model.$celebrating)
            .map { enabled, autoHide, state, celebrating in
                enabled && (state != .idle || !autoHide || celebrating)
            }
            .removeDuplicates()
            .sink { [weak self] show in self?.setShown(show) }
            .store(in: &bag)

        // Switching to the notch: open it for a moment so it's obvious where the timer went.
        // (@Published sends before the value is stored, so wait a turn for celebrate's check.)
        settings.$notchMode.dropFirst().removeDuplicates().filter { $0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.celebrate(message: "Your timer is in the notch", duration: 2.5) }
            .store(in: &bag)

        // A click can open (pin) the notch without a hover event: keep watching the cursor then too.
        model.$pinned.filter { $0 }
            .sink { [weak self] _ in self?.startHoverPoll() }
            .store(in: &bag)

        // Right-click on the notch opens the same ⋯ menu.
        let panelID = ObjectIdentifier(panel)
        rightClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .rightMouseDown) { [weak self] event in
            guard event.window.map(ObjectIdentifier.init) == panelID else { return event }
            MainActor.assumeIsolated { self?.showMoreMenu() }
            return nil
        }

        settings.$appearance.map { [$0.notchLabel.rawValue, $0.notchStyle.rawValue, "\($0.notchShowsTime)"] }
            .removeDuplicates().dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncFrame(immediate: true); self?.updateChin() }
            .store(in: &bag)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.refreshScreen(); self?.syncFrame(immediate: true); self?.updateChin() }
            .store(in: &bag)
    }

    /// Brief expanded "Session complete" moment.
    func celebrate(message: String? = nil, duration: Double = 4.5) {
        guard settings.notchMode else { return }
        celebrateWork?.cancel()
        model.message = message
        model.celebrating = true
        let work = DispatchWorkItem { [weak self] in self?.model.celebrating = false }
        celebrateWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    /// Visible confirmation that the app is running (it has no Dock icon or window).
    func greet() { celebrate(message: "Flowlet is ready", duration: 3) }

    // MARK: Menus

    private func showSoundMenu() {
        let menu = NSMenu()
        menu.addItem(ClosureMenuItem("Focus sound", enabled: false) {})
        for sound in AmbientSound.allCases {
            menu.addItem(ClosureMenuItem(sound.rawValue, checked: settings.ambient == sound) { [weak self] in
                self?.settings.ambient = sound
            })
        }
        popUp(menu)
    }

    private func showMoreMenu() {
        let menu = NSMenu()
        let a = actions
        menu.addItem(ClosureMenuItem(engine.state == .running ? "Pause" : "Start", action: a.toggle))
        menu.addItem(ClosureMenuItem("Skip to \(engine.phase == .focus ? "Break" : "Focus")", action: a.skip))
        menu.addItem(ClosureMenuItem("Reset", action: a.reset))
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("Settings…", action: a.openSettings))
        menu.addItem(ClosureMenuItem("Switch to Floating Block") { [weak self] in self?.settings.notchMode = false })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("Quit Flowlet") { NSApp.terminate(nil) })
        popUp(menu)
    }

    /// Opens a menu under the cursor and keeps the notch open until it closes. popUp returns only
    /// once the menu is gone, so there is no guessing about whether it is still in use.
    private func popUp(_ menu: NSMenu) {
        guard let host, !menuOpen else { return }
        // Leave the SwiftUI button action first; then run the menu.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.menuOpen = true
            self.collapseWork?.cancel()
            let point = host.convert(self.panel.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
            menu.popUp(positioning: nil, at: point, in: host)
            self.menuOpen = false
            // Picked something or dismissed it: close if the cursor ended up away from the notch.
            if self.shown, self.model.hovering || self.model.pinned { self.hover(self.mouseInside) }
        }
    }

    // MARK: Hover

    private func hover(_ inside: Bool) {
        collapseWork?.cancel()
        if inside {
            model.hovering = true
            startHoverPoll()
        } else {
            // A short grace so brushing the edge doesn't flicker it shut.
            let work = DispatchWorkItem { [weak self] in
                guard let self, !self.menuOpen, !self.mouseInside else { return }
                self.collapse()
            }
            collapseWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
        }
    }

    /// Leaving the notch always closes it, a click-pin included.
    private func collapse() {
        collapseWork?.cancel()
        stopHoverPoll()
        model.pinned = false
        model.hovering = false
    }

    private var mouseInside: Bool { panel.frame.insetBy(dx: -1, dy: -1).contains(NSEvent.mouseLocation) }

    /// macOS drops the mouse-exited event when the panel resizes under the cursor or the cursor
    /// leaves fast right after a click, which left the notch stuck open. While it is open, check
    /// where the cursor really is a few times a second.
    private func startHoverPoll() {
        guard hoverPoll == nil else { return }
        let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkHover() }
        }
        RunLoop.main.add(timer, forMode: .common)
        hoverPoll = timer
    }

    private func stopHoverPoll() {
        hoverPoll?.invalidate()
        hoverPoll = nil
    }

    private func checkHover() {
        guard model.hovering || model.pinned else { stopHoverPoll(); return }
        if menuOpen || RunLoop.current.currentMode == .eventTracking { return }
        if !mouseInside { collapse() }
    }

    // MARK: Placement

    /// The notched display if there is one, otherwise the main display.
    private func refreshScreen() {
        screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
        model.geometry = NotchGeometry.current(for: screen)
    }

    private func frame(expanded: Bool) -> NSRect {
        let size = expanded ? NotchLayout.expandedSize(model.geometry) : NotchLayout.compactSize(model.geometry, label: settings.appearance.notchLabel,
                                                                                  style: settings.appearance.notchStyle)
        return NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                      width: size.width, height: size.height)
    }

    private func syncFrame(immediate: Bool = false) {
        guard shown else { return }
        shrinkWork?.cancel()
        if model.expanded {
            panel.setFrame(frame(expanded: true), display: true) // grow first, SwiftUI animates inside
        } else if immediate {
            panel.setFrame(frame(expanded: false), display: true)
        } else {
            // Let the collapse animation finish before the window shrinks around it.
            let work = DispatchWorkItem { [weak self] in
                guard let self, !self.model.expanded else { return }
                self.panel.setFrame(self.frame(expanded: false), display: true)
            }
            shrinkWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: work)
        }
    }

    private func setShown(_ show: Bool) {
        shown = show
        if show {
            refreshScreen()
            if let make = makeContent { host?.rootView = make() }
            panel.setFrame(frame(expanded: model.expanded), display: true)
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        } else {
            collapse()
            panel.orderOut(nil)
            host?.rootView = AnyView(EmptyView()) // hidden notch shouldn't keep re-rendering
        }
        updateChin()
    }

    /// Shows the time pill: always in the time-pill style, and in the minimal style with "Show time" on.
    private func updateChin() {
        let a = settings.appearance
        let want = shown && (a.notchStyle == .pill || (a.notchStyle == .minimal && a.notchShowsTime))
        if want {
            // Below the notch, or below the minimal outline around it.
            let above = a.notchStyle == .minimal ? NotchLayout.ringSize(model.geometry).height : model.geometry.notchH
            let m = NotchLayout.chinMargin
            let h = NotchLayout.chinH + m * 2
            chinPanel.setFrame(NSRect(x: screen.frame.midX - NotchLayout.chinW / 2,
                                      y: screen.frame.maxY - above - NotchLayout.chinGap - NotchLayout.chinH - m,
                                      width: NotchLayout.chinW, height: h), display: true)
            if !chinPanel.isVisible {
                if let make = makeChin { chinHost?.rootView = make() }
                chinPanel.orderFrontRegardless()
            }
        } else if chinPanel.isVisible {
            chinPanel.orderOut(nil)
            chinHost?.rootView = AnyView(EmptyView())
        }
    }
}

/// A menu item that runs a closure.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, checked: Bool = false, enabled: Bool = true, action handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: enabled ? #selector(fire) : nil, keyEquivalent: "")
        target = self
        state = checked ? .on : .off
        isEnabled = enabled
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() { handler() }
}
