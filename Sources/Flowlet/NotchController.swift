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
    private let model = NotchModel()
    private let settings: SettingsStore
    private var screen: NSScreen = NSScreen.main ?? NSScreen.screens[0]
    private var bag = Set<AnyCancellable>()
    private var collapseWork: DispatchWorkItem?
    private var hoverPoll: Timer?
    private var shrinkWork: DispatchWorkItem?
    private var celebrateWork: DispatchWorkItem?
    private var shown = false
    private var host: NSHostingView<AnyView>?
    private var makeContent: (() -> AnyView)?

    init(engine: TimerEngine, settings: SettingsStore, blocker: FocusBlocker, actions: NotchActions) {
        self.settings = settings
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let model = self.model
        makeContent = { AnyView(NotchView(engine: engine, settings: settings, blocker: blocker, model: model, actions: actions)) }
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

        Publishers.CombineLatest3(settings.$notchMode, engine.$state, model.$celebrating)
            .map { enabled, state, celebrating in enabled && (state != .idle || celebrating) }
            .removeDuplicates()
            .sink { [weak self] show in self?.setShown(show) }
            .store(in: &bag)

        // A click can open (pin) the notch without a hover event: keep watching the cursor then too.
        model.$pinned.filter { $0 }
            .sink { [weak self] _ in self?.startHoverPoll() }
            .store(in: &bag)

        settings.$appearance.map(\.notchLabel).removeDuplicates().dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.syncFrame(immediate: true) }
            .store(in: &bag)

        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in self?.refreshScreen(); self?.syncFrame(immediate: true) }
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

    // MARK: Hover

    private func hover(_ inside: Bool) {
        collapseWork?.cancel()
        if inside {
            model.hovering = true
            startHoverPoll()
        } else {
            // A short grace so brushing the edge doesn't flicker it shut.
            let work = DispatchWorkItem { [weak self] in
                guard let self, !self.mouseInside else { return }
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
        // A menu opened from the notch (sound picker, right-click) is still in use.
        if RunLoop.current.currentMode == .eventTracking { return }
        if !mouseInside { collapse() }
    }

    // MARK: Placement

    /// The notched display if there is one, otherwise the main display.
    private func refreshScreen() {
        screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
        model.geometry = NotchGeometry.current(for: screen)
    }

    private func frame(expanded: Bool) -> NSRect {
        let size = expanded ? NotchLayout.expandedSize(model.geometry) : NotchLayout.compactSize(model.geometry, label: settings.appearance.notchLabel)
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
    }
}
