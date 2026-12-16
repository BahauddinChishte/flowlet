import SwiftUI
import AppKit
import FlowletCore

struct BlockActions {
    var toggle: () -> Void
    var skip: () -> Void
    var reset: () -> Void
    var hide: () -> Void
    var openSettings: () -> Void
    var dragMoved: () -> Void = {}
    var dragEnded: () -> Void = {}
}

/// The floating timer. Click = start/pause, drag = move, right-click = menu.
struct BlockView: View {
    @ObservedObject var engine: TimerEngine
    @ObservedObject var settings: SettingsStore
    @ObservedObject var hover: HoverModel
    let actions: BlockActions

    private var a: Appearance { settings.effectiveAppearance }
    private var s: CGFloat { CGFloat(a.scale) }
    private var surfaceTint: Color { Color(hex: a.backgroundHex) }
    private var glass: Bool { a.useGlass && Platform.supportsGlass }
    private var tint: Color { Color(hex: engine.phase.isBreak ? a.breakColorHex : a.focusColorHex) }
    /// Where the ⋯ button sits: on the ring's rim, at the pill's right end, in the minimal card's corner.
    private var moreAlignment: Alignment {
        switch a.style {
        case .pill: return .trailing
        case .ring, .minimal, .capsule: return .topTrailing
        }
    }

    private var morePadding: EdgeInsets {
        switch a.style {
        case .ring: return EdgeInsets(top: 4 * s, leading: 0, bottom: 0, trailing: 4 * s)
        case .pill: return EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 9 * s)
        case .minimal, .capsule: return EdgeInsets(top: 5 * s, leading: 0, bottom: 0, trailing: 6 * s)
        }
    }

    private var fillMode: Bool { a.progressStyle == .fill }
    private var size: CGSize { BlockMetrics.contentSize(a.style, scale: a.scale) }

    private var statusText: String {
        switch engine.state {
        case .idle: return "Ready"
        case .running:
            return engine.phase == .focus ? settings.activePreset.name : engine.phase.title
        case .paused: return "Paused"
        }
    }

    var body: some View {
        Group {
            switch a.style {
            case .capsule: capsule
            case .ring: ring
            case .pill: pill
            case .minimal: minimal
            }
        }
        .overlay(alignment: moreAlignment) {
            // Ring, Pill and Minimal keep their original look: click to pause/play, and on hover just a
            // small ⋯ menu placed to suit each shape. (The capsule shows pause/play and ⋯ inline instead.)
            if hover.hovering && a.style != .capsule {
                moreMenu(size: 22)
                    .padding(morePadding)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: hover.hovering)
        .environment(\.colorScheme, .dark) // text and materials stay light-on-dark on any background
        .frame(width: size.width, height: size.height)
        .opacity(a.opacity)
        .contentShape(Rectangle())
        .onTapGesture(perform: actions.toggle)
        .gesture(
            DragGesture(minimumDistance: 3)
                .onChanged { _ in actions.dragMoved() }
                .onEnded { _ in actions.dragEnded() }
        )
        .contextMenu {
            Button(engine.state == .running ? "Pause" : "Start", action: actions.toggle)
            Button("Skip to \(engine.phase == .focus ? "Break" : "Focus")", action: actions.skip)
            Button("Reset", action: actions.reset)
            Divider()
            Button("Settings…", action: actions.openSettings)
            Button("Hide Block", action: actions.hide)
            Divider()
            Button("Quit Flowlet") { NSApp.terminate(nil) }
        }
        .padding(BlockMetrics.margin)
        .animation(.easeInOut(duration: 0.25), value: engine.phase)
    }

    // MARK: Styles

    private var ring: some View {
        ZStack {
            if fillMode {
                fillLayer(Circle(), vertical: true) // rises like a tide
            } else {
                Circle().stroke(Color.primary.opacity(0.10), lineWidth: 6 * s)
                Circle()
                    .trim(from: 0, to: engine.progress)
                    .stroke(tint, style: StrokeStyle(lineWidth: 6 * s, lineCap: .round))
                    .shadow(color: tint.opacity(0.55), radius: 3 * s)
                    .rotationEffect(.degrees(-90))
            }
            Circle().strokeBorder(Color.white.opacity(glass ? 0 : 0.14), lineWidth: 0.75)
            VStack(spacing: 2 * s) {
                if a.showIcon { IconView(appearance: a, tint: tint, size: 20 * s) }
                if a.showTime { timeText(24 * s) }
                if a.showLabel { labelText(9 * s) }
            }
        }
        .blockSurface(Circle(), glass: glass, tint: surfaceTint)
        .padding(3 * s)
        .shadow(color: .black.opacity(glass ? 0.12 : 0.25), radius: 8, y: 3)
    }

    private var pill: some View {
        ZStack {
            progressBackdrop(Capsule())
            HStack(spacing: 10 * s) {
                if a.showIcon {
                    ZStack {
                        Circle().fill(tint.opacity(0.16))
                        IconView(appearance: a, tint: tint, size: 17 * s)
                    }
                    .frame(width: 34 * s, height: 34 * s)
                }
                VStack(alignment: .leading, spacing: 0) {
                    if a.showTime { timeText(22 * s) }
                    if a.showLabel { labelText(9 * s) }
                }
            }
        }
        .blockSurface(Capsule(), glass: glass, tint: surfaceTint)
        .shadow(color: .black.opacity(glass ? 0.12 : 0.25), radius: 8, y: 3)
    }

    private var minimal: some View {
        VStack(spacing: 4 * s) {
            HStack(spacing: 8 * s) {
                if a.showIcon { IconView(appearance: a, tint: tint, size: 22 * s) }
                if a.showTime { timeText(28 * s) }
            }
            if a.showLabel { labelText(9 * s) }
            if !fillMode {
                Capsule()
                    .fill(Color.primary.opacity(0.12))
                    .frame(height: 3 * s)
                    .overlay(alignment: .leading) {
                        GeometryReader { geo in
                            Capsule().fill(tint).frame(width: geo.size.width * engine.progress)
                        }
                    }
            }
        }
        .padding(.horizontal, 12 * s)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { if fillMode { fillLayer(RoundedRectangle(cornerRadius: 16 * s, style: .continuous)) } }
        .blockSurface(RoundedRectangle(cornerRadius: 16 * s, style: .continuous), glass: glass, tint: surfaceTint)
        .shadow(color: .black.opacity(glass ? 0.12 : 0.25), radius: 8, y: 3)
    }

    /// Wide, clean card: icon, time and session name, progress filling in from the left.
    private var capsule: some View {
        ZStack {
            progressBackdrop(Capsule())
            HStack(spacing: 10 * s) {
                if a.showIcon {
                    IconView(appearance: a, tint: tint, size: 17 * s)
                        .frame(width: 32 * s, height: 32 * s)
                        .background(tint.opacity(0.16), in: Circle())
                }
                if a.showTime { timeText(22 * s) }
                if a.showLabel {
                    Text(engine.phase == .focus ? settings.activePreset.name : engine.phase.title)
                        .font(.system(size: 13 * s, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if hover.hovering { hoverControls.transition(.opacity) }
            }
            .padding(.horizontal, 12 * s)
        }
        .blockSurface(Capsule(), glass: glass, tint: surfaceTint)
        .shadow(color: .black.opacity(glass ? 0.12 : 0.25), radius: 8, y: 3)
    }

    /// Fill mode: the card slowly fills with the progress color. Border mode: an outline completes.
    @ViewBuilder
    private func progressBackdrop(_ shape: Capsule) -> some View {
        if fillMode {
            fillLayer(shape)
            shape.strokeBorder(Color.white.opacity(glass ? 0 : 0.14), lineWidth: 0.75)
        } else {
            shape.strokeBorder(Color.white.opacity(glass ? 0 : 0.14), lineWidth: 0.75)
            shape.inset(by: 3 * s).stroke(Color.primary.opacity(0.10), lineWidth: 3 * s)
            shape.inset(by: 3 * s)
                .trim(from: 0, to: engine.progress)
                .stroke(tint, style: StrokeStyle(lineWidth: 3 * s, lineCap: .round))
                .shadow(color: tint.opacity(0.55), radius: 2 * s)
        }
    }

    private func fillLayer<S: Shape>(_ shape: S, vertical: Bool = false) -> some View {
        GeometryReader { geo in
            Rectangle()
                .fill(tint.opacity(0.42))
                .frame(width: vertical ? geo.size.width : geo.size.width * engine.progress,
                       height: vertical ? geo.size.height * engine.progress : geo.size.height)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: vertical ? .bottom : .leading)
        }
        .clipShape(shape)
        .animation(.linear(duration: 1), value: engine.progress)
        .allowsHitTesting(false)
    }

    private var hoverControls: some View {
        HStack(spacing: 6) {
            Button(action: actions.toggle) {
                Image(systemName: engine.state == .running ? "pause.fill" : "play.fill")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 26, height: 26)
                    .background(Color.white.opacity(0.16), in: Circle())
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .help(engine.state == .running ? "Pause" : "Start")
            moreMenu()
        }
    }

    /// The ⋯ menu: skip, reset, settings, hide, quit.
    private func moreMenu(size: CGFloat = 26) -> some View {
        Menu {
            Button("Skip to \(engine.phase == .focus ? "Break" : "Focus")", action: actions.skip)
            Button("Reset", action: actions.reset)
            Divider()
            Button("Settings…", action: actions.openSettings)
            Button("Hide Block", action: actions.hide)
            Divider()
            Button("Quit Flowlet") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: size * 0.42, weight: .bold))
                .frame(width: size, height: size)
                .background(Color.white.opacity(0.16), in: Circle())
                .foregroundStyle(.white)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private func timeText(_ pt: CGFloat) -> some View {
        Text(formatClock(engine.remaining))
            .font(.system(size: pt, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .foregroundStyle(.primary)
            .opacity(engine.state == .paused ? 0.55 : 1)
    }

    private func labelText(_ pt: CGFloat) -> some View {
        Text(statusText.uppercased())
            .font(.system(size: pt, weight: .bold, design: .rounded))
            .tracking(0.8)
            .foregroundStyle(.secondary)
    }
}

struct IconView: View {
    let appearance: Appearance
    let tint: Color
    let size: CGFloat

    var body: some View {
        switch appearance.iconKind {
        case .symbol:
            Image(systemName: appearance.symbolName)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(tint)
        case .emoji:
            Text(String(appearance.emoji.prefix(1)))
                .font(.system(size: size))
        case .image:
            if let path = appearance.imagePath, let img = IconImageCache.image(at: path) {
                Image(nsImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size * 1.15, height: size * 1.15)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            } else {
                Image(systemName: "photo").font(.system(size: size)).foregroundStyle(tint)
            }
        }
    }
}

@MainActor
enum IconImageCache {
    private static var cache: [String: NSImage] = [:]

    static func image(at path: String) -> NSImage? {
        if let hit = cache[path] { return hit }
        guard let img = NSImage(contentsOfFile: path) else { return nil }
        cache[path] = img
        return img
    }

    /// Copies a user-picked image into Application Support so it survives the original being moved.
    static func importImage(from url: URL) -> String? {
        let fm = FileManager.default
        guard let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let dir = support.appendingPathComponent("Flowlet", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        if let old = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            old.filter { $0.lastPathComponent.hasPrefix("icon-") }.forEach { try? fm.removeItem(at: $0) }
        }
        let dest = dir.appendingPathComponent("icon-\(Int(Date().timeIntervalSince1970)).\(url.pathExtension)")
        do { try fm.copyItem(at: url, to: dest) } catch { return nil }
        return dest.path
    }
}
