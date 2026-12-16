import SwiftUI
import AppKit
import Combine
import FlowletCore

/// Borderless, always-on-top panel that never steals focus from the app you're working in.
final class FloatingPanel: NSPanel {
    init(size: CGSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)
        isFloatingPanel = true
        level = .statusBar // above the menu bar, so the block can sit in that strip too
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false // the SwiftUI view draws its own shadow
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    /// macOS normally refuses to let a window overlap the menu bar. Allow it: the block is the user's to place.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class HoverModel: ObservableObject {
    @Published var hovering = false
}

@MainActor
final class BlockPanelController {
    private let hover = HoverModel()
    private let panel: FloatingPanel
    private let settings: SettingsStore
    private var cancellables = Set<AnyCancellable>()
    private var dragStart: (mouse: NSPoint, origin: NSPoint)?
    private let originKey = "blockOrigin"
    private var host: NSHostingView<AnyView>?
    private var makeContent: (() -> AnyView)?

    init(engine: TimerEngine, settings: SettingsStore, actions: BlockActions) {
        self.settings = settings
        let size = BlockMetrics.panelSize(settings.appearance.style, scale: settings.appearance.scale)
        panel = FloatingPanel(size: size)

        var wired = actions
        wired.dragMoved = { [weak self] in self?.dragMoved() }
        wired.dragEnded = { [weak self] in self?.dragEnded() }

        let hover = self.hover
        makeContent = { AnyView(BlockView(engine: engine, settings: settings, hover: hover, actions: wired)) }
        let host = NSHostingView(rootView: makeContent!())
        host.sizingOptions = [] // the panel is sized by us, not by its content
        self.host = host
        host.frame = NSRect(origin: .zero, size: size)
        let container = HoverTrackingView(frame: host.frame)
        host.autoresizingMask = [.width, .height]
        container.addSubview(host)
        container.onHover = { [weak self] inside in self?.hover.hovering = inside }
        panel.contentView = container

        panel.setFrameOrigin(restoredOrigin(for: size))

        // Resize in place when style or scale changes.
        settings.$appearance
            .map { BlockMetrics.panelSize($0.style, scale: $0.scale) }
            .removeDuplicates()
            .sink { [weak self] in self?.resize(to: $0) }
            .store(in: &cancellables)

        settings.$appearance
            .map(\.showOnAllSpaces)
            .removeDuplicates()
            .sink { [weak self] all in
                self?.panel.collectionBehavior = all
                    ? [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
                    : [.moveToActiveSpace, .fullScreenAuxiliary]
            }
            .store(in: &cancellables)

        // Visible = user wants it, and not (auto-hide while idle).
        Publishers.CombineLatest3(
            settings.$blockVisible,
            settings.$appearance.map(\.autoHideWhenIdle),
            engine.$state
        )
        .map { visible, autoHide, state in visible && !(autoHide && state == .idle) }
        .removeDuplicates()
        .sink { [weak self] show in self?.setShown(show) }
        .store(in: &cancellables)
    }

    // MARK: Visibility

    private func setShown(_ show: Bool) {
        if show {
            if let make = makeContent { host?.rootView = make() }
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { $0.duration = 0.18; panel.animator().alphaValue = 1 }
        } else {
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.15; panel.animator().alphaValue = 0 },
                                                 completionHandler: { [weak self] in
                // Only order out if it wasn't re-shown mid-fade.
                if let self, self.panel.alphaValue == 0 {
                    self.panel.orderOut(nil)
                    self.hover.hovering = false
                    self.host?.rootView = AnyView(EmptyView()) // a hidden block shouldn't keep re-rendering
                }
            })
        }
    }

    // MARK: Position

    func resetPosition() {
        let size = panel.frame.size
        panel.setFrameOrigin(defaultOrigin(for: size))
        persistOrigin()
    }

    private func resize(to size: CGSize) {
        guard panel.frame.size != size else { return }
        let c = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        let origin = NSPoint(x: c.x - size.width / 2, y: c.y - size.height / 2)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        persistOrigin()
    }

    private func dragMoved() {
        if dragStart == nil { dragStart = (NSEvent.mouseLocation, panel.frame.origin) }
        guard let start = dragStart else { return }
        let m = NSEvent.mouseLocation
        let proposed = NSPoint(x: start.origin.x + m.x - start.mouse.x, y: start.origin.y + m.y - start.mouse.y)
        panel.setFrameOrigin(clamped(proposed))
    }

    /// Lets the block be pushed mostly off any screen edge, but always leaves a small sliver of the
    /// pill visible so it can be grabbed again. Uses all displays together, so it moves between them freely.
    private func clamped(_ origin: NSPoint) -> NSPoint {
        let size = panel.frame.size
        let m = BlockMetrics.margin
        let peek: CGFloat = 28
        let all = NSScreen.screens.map(\.frame).reduce(NSRect.null) { $0.union($1) }
        guard !all.isNull else { return origin }
        return NSPoint(x: min(max(origin.x, all.minX + peek + m - size.width), all.maxX - peek - m),
                       y: min(max(origin.y, all.minY + peek + m - size.height), all.maxY - peek - m))
    }

    private func dragEnded() {
        dragStart = nil
        persistOrigin()
    }

    private func persistOrigin() {
        let o = panel.frame.origin
        UserDefaults.standard.set([o.x, o.y], forKey: originKey)
    }

    private func restoredOrigin(for size: CGSize) -> NSPoint {
        if let saved = UserDefaults.standard.array(forKey: originKey) as? [Double], saved.count == 2 {
            let frame = NSRect(origin: NSPoint(x: saved[0], y: saved[1]), size: size)
            // Ignore a saved spot that is now off-screen (e.g. external display unplugged).
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame) }) { return frame.origin }
        }
        return defaultOrigin(for: size)
    }

    private func defaultOrigin(for size: CGSize) -> NSPoint {
        let area = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        // Bottom centre, just above the Dock, with the pill (not its transparent margin) 12pt off the edge.
        return NSPoint(x: area.midX - size.width / 2, y: area.minY + 12 - BlockMetrics.margin)
    }
}
