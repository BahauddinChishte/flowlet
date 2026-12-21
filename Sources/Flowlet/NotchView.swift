import SwiftUI
import FlowletCore

struct NotchGeometry: Equatable {
    var notchW: CGFloat
    var notchH: CGFloat
    var hasNotch: Bool

    /// Real notch on MacBooks that have one; a virtual notch-sized pill at top-centre elsewhere.
    @MainActor
    static func current(for screen: NSScreen) -> NotchGeometry {
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            return NotchGeometry(notchW: screen.frame.width - left.width - right.width,
                                 notchH: screen.safeAreaInsets.top, hasNotch: true)
        }
        return NotchGeometry(notchW: 120, notchH: max(24, NSStatusBar.system.thickness), hasNotch: false)
    }
}

enum NotchLayout {
    static let expandedWidth: CGFloat = 340
    static let expandedExtra: CGFloat = 158

    /// Width of each side wing; wider when it has to fit a session name.
    static func wing(_ label: NotchLabel) -> CGFloat { label == .sessionName ? 124 : 88 }

    /// Minimal style: how far the outline reaches past the notch, and its progress line.
    static let ringPad: CGFloat = 5
    static let ringLine: CGFloat = 3
    static let compactRadius: CGFloat = 12
    /// Minimal style's time pill: gap below the notch, and its height.
    static let chinGap: CGFloat = 3
    static let chinH: CGFloat = 18
    static let chinW: CGFloat = 120 // window width; the pill itself hugs the text
    /// Room around the pill inside its window, so the progress glow isn't cut off.
    static let chinMargin: CGFloat = 4
    static let pillLine: CGFloat = 2

    static func compactSize(_ g: NotchGeometry, label: NotchLabel, style: NotchStyle) -> CGSize {
        switch style {
        case .full: return CGSize(width: g.notchW + wing(label) * 2, height: g.notchH)
        case .minimal: return ringSize(g)
        // Just the notch itself, as the hover target; the time pill has its own window.
        case .pill: return CGSize(width: g.notchW, height: g.notchH)
        }
    }

    /// Minimal style: the notch plus the outline around it.
    static func ringSize(_ g: NotchGeometry) -> CGSize {
        CGSize(width: g.notchW + ringPad * 2, height: g.notchH + ringPad)
    }
    static func expandedSize(_ g: NotchGeometry) -> CGSize { CGSize(width: expandedWidth, height: g.notchH + expandedExtra) }
}

@MainActor
final class NotchModel: ObservableObject {
    @Published var hovering = false
    @Published var pinned = false
    @Published var celebrating = false
    @Published var message: String?
    @Published var geometry = NotchGeometry(notchW: 120, notchH: 24, hasNotch: false)
    var expanded: Bool { hovering || pinned || celebrating }
}

/// Black shape with a flat top (it hangs off the screen edge) and rounded bottom corners.
struct NotchShape: Shape {
    var bottomRadius: CGFloat
    var animatableData: CGFloat {
        get { bottomRadius }
        set { bottomRadius = newValue }
    }

    func path(in r: CGRect) -> Path {
        let b = min(bottomRadius, r.height / 2, r.width / 2)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - b))
        p.addArc(center: CGPoint(x: r.maxX - b, y: r.maxY - b), radius: b,
                 startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: r.minX + b, y: r.maxY))
        p.addArc(center: CGPoint(x: r.minX + b, y: r.maxY - b), radius: b,
                 startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// Minimal style's time, in its own click-through window just below the notch. Fades out while
/// the notch is open (the open panel shows the time large).
struct NotchChinView: View {
    @ObservedObject var engine: TimerEngine
    @ObservedObject var settings: SettingsStore
    @ObservedObject var model: NotchModel

    private var a: Appearance { settings.effectiveAppearance }
    private var tint: Color { Color(hex: engine.phase.isBreak ? a.breakColorHex : a.focusColorHex) }
    /// Time-pill style: the pill carries the progress, as a border or as a fill.
    private var withProgress: Bool { a.notchStyle == .pill }
    private var filling: Bool { withProgress && a.pillProgress == .fill }
    private var p: Double { min(1, max(0, engine.progress)) }

    var body: some View {
        Text(formatClock(engine.remaining))
            .font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit()
            .foregroundStyle(.white.opacity(engine.state == .paused ? 0.5 : 0.92))
            .shadow(color: .black.opacity(filling ? 0.35 : 0), radius: 1)
            .padding(.horizontal, withProgress ? 10 : 8)
            .frame(height: NotchLayout.chinH)
            .background {
                if filling { fill } else { Capsule().fill(Color.black) }
            }
            .overlay {
                if withProgress && !filling {
                    let line = NotchLayout.pillLine
                    ProgressTrack(shape: PillRingShape(), lineWidth: line, progress: p, tint: tint,
                                  running: engine.state == .running, paused: engine.state == .paused,
                                  urgent: false, flows: false)
                        .padding(line / 2)
                } else {
                    // A faint edge, so the pill still reads over dark windows.
                    Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                }
            }
            .fixedSize()
            .opacity(model.expanded ? 0 : 1)
            .animation(.easeOut(duration: model.expanded ? 0.12 : 0.3), value: model.expanded)
            .frame(maxWidth: .infinity, maxHeight: .infinity) // centred, with room for the glow
            .environment(\.colorScheme, .dark)
    }

    /// The pill filling left to right with the session colour; what's left is a lighter dark grey.
    private var fill: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(white: 0.16))
                Rectangle().fill(tint)
                    .frame(width: geo.size.width * p)
                    .opacity(engine.state == .paused ? 0.45 : 1)
                    .animation(.linear(duration: 0.9), value: p)
            }
            .clipShape(Capsule())
        }
    }
}

/// Open outline of the notch, for the minimal style's progress line: from the top-left corner
/// down the left edge, along the bottom, and up the right edge.
struct NotchRingShape: Shape {
    var bottomRadius: CGFloat

    func path(in r: CGRect) -> Path {
        let b = min(bottomRadius, r.height, r.width / 2)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - b))
        p.addArc(center: CGPoint(x: r.minX + b, y: r.maxY - b), radius: b,
                 startAngle: .degrees(180), endAngle: .degrees(90), clockwise: true)
        p.addLine(to: CGPoint(x: r.maxX - b, y: r.maxY))
        p.addArc(center: CGPoint(x: r.maxX - b, y: r.maxY - b), radius: b,
                 startAngle: .degrees(90), endAngle: .degrees(0), clockwise: true)
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        return p
    }
}

/// Minimal notch: a grey groove around the notch that fills with the session colour as time
/// passes. While running, a faint glimmer flows from the filled part toward the end every few
/// seconds (faster in the last minute), so it reads as alive even at 0%. Animates only while running.
struct NotchRing: View {
    let progress: Double
    let tint: Color
    let running: Bool
    let paused: Bool
    /// Last minute: the glimmer flows faster.
    let urgent: Bool

    var body: some View {
        let inset = NotchLayout.ringPad / 2
        ProgressTrack(shape: NotchRingShape(bottomRadius: NotchLayout.compactRadius - inset),
                      lineWidth: NotchLayout.ringLine, progress: progress, tint: tint,
                      running: running, paused: paused, urgent: urgent)
            .padding(.horizontal, inset)
            .padding(.bottom, inset)
    }
}

/// The shared look of the minimal and time-pill styles: a grey groove that fills with the session
/// colour, plus a faint glimmer flowing ahead while running. Animates only while running.
struct ProgressTrack<S: Shape>: View {
    let shape: S
    let lineWidth: CGFloat
    let progress: Double
    let tint: Color
    let running: Bool
    let paused: Bool
    let urgent: Bool
    /// The glimmer flowing ahead while running. Off: a still line, and no animation work at all.
    var flows = true

    var body: some View {
        let style = StrokeStyle(lineWidth: lineWidth, lineCap: .round)
        let p = min(1, max(0, progress))
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !(running && flows))) { tl in
            let lap = urgent ? 1.8 : 3.6
            let phase = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: lap) / lap
            let glimmerEnd = p + (1 - p) * phase // 0 → 1 along what's left
            ZStack {
                // What's left: a neutral groove, clearly not the session colour.
                shape.stroke(Color.white.opacity(0.17), style: style)
                if flows, running, p < 0.995 {
                    shape.trim(from: max(p, glimmerEnd - 0.14), to: glimmerEnd)
                        .stroke(tint.opacity(0.55 * (1 - phase)), style: style)
                }
                // Elapsed: the session colour, glowing.
                shape.trim(from: 0, to: p)
                    .stroke(tint, style: style)
                    .shadow(color: tint.opacity(0.85), radius: 3)
                    .opacity(paused ? 0.45 : 1)
            }
        }
    }
}

/// A capsule outline that starts at the top centre and runs clockwise, like a progress ring.
struct PillRingShape: Shape {
    func path(in r: CGRect) -> Path {
        let rad = r.height / 2
        var p = Path()
        p.move(to: CGPoint(x: r.midX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - rad, y: r.minY))
        p.addArc(center: CGPoint(x: r.maxX - rad, y: r.midY), radius: rad,
                 startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: r.minX + rad, y: r.maxY))
        p.addArc(center: CGPoint(x: r.minX + rad, y: r.midY), radius: rad,
                 startAngle: .degrees(90), endAngle: .degrees(270), clockwise: false)
        p.addLine(to: CGPoint(x: r.midX, y: r.minY))
        return p
    }
}

/// Two layered sine waves whose surface sinks as time runs out.
struct WaveView: View {
    let level: Double // 1 = full session left, 0 = done
    let tint: Color
    let amplitude: CGFloat
    let speed: Double

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { tl in
            Canvas { ctx, size in
                let t = tl.date.timeIntervalSinceReferenceDate * speed
                let base = size.height * (1 - CGFloat(0.1 + 0.85 * min(1, max(0, level))))
                let layers: [(alpha: Double, amp: CGFloat, phase: Double, freq: Double)] = [
                    (0.30, 1.0, 0.0, 1.4), (0.20, 0.7, 2.1, 2.2),
                ]
                for l in layers {
                    var path = Path()
                    path.move(to: CGPoint(x: 0, y: size.height))
                    for x in stride(from: 0, through: size.width, by: 4) {
                        let y = base + CGFloat(sin(Double(x / size.width) * 2 * .pi * l.freq + t + l.phase)) * amplitude * l.amp
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                    path.addLine(to: CGPoint(x: size.width, y: size.height))
                    path.closeSubpath()
                    ctx.fill(path, with: .color(tint.opacity(l.alpha)))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct NotchActions {
    var toggle: () -> Void
    var skip: () -> Void
    var reset: () -> Void
    var openSettings: () -> Void
    /// AppKit menus, opened by the controller. SwiftUI menus in the notch closed by themselves
    /// whenever the notch redrew (every second, and every frame of the wave).
    var soundMenu: () -> Void = {}
    var moreMenu: () -> Void = {}
}

struct NotchView: View {
    @ObservedObject var engine: TimerEngine
    @ObservedObject var settings: SettingsStore
    @ObservedObject var blocker: FocusBlocker
    @ObservedObject var model: NotchModel
    let actions: NotchActions

    private var g: NotchGeometry { model.geometry }
    private var expanded: Bool { model.expanded }
    private var a: Appearance { settings.effectiveAppearance }
    private var tint: Color { Color(hex: engine.phase.isBreak ? a.breakColorHex : a.focusColorHex) }
    private var size: CGSize {
        expanded ? NotchLayout.expandedSize(g) : NotchLayout.compactSize(g, label: a.notchLabel, style: a.notchStyle)
    }
    /// Collapsed in the minimal style: only the progress line around the notch.
    private var minimal: Bool { !expanded && a.notchStyle == .minimal }
    /// Collapsed in the time-pill style: nothing drawn at the notch.
    private var pillOnly: Bool { !expanded && a.notchStyle == .pill }
    private var radius: CGFloat { expanded ? 28 : NotchLayout.compactRadius }
    private var wing: CGFloat { NotchLayout.wing(a.notchLabel) }
    private var level: Double { 1 - engine.progress }

    private var waveAmplitude: CGFloat {
        guard engine.state == .running else { return 2 }
        return engine.remaining < 60 ? 7 : 4
    }
    private var waveSpeed: Double {
        guard engine.state == .running else { return 0.6 }
        return engine.remaining < 60 ? 3 : 1.6
    }

    private var statusText: String {
        if model.celebrating { return model.message ?? "Session complete" }
        switch engine.state {
        case .idle: return "Ready"
        case .paused: return "Paused"
        case .running:
            return engine.phase == .focus ? settings.activePreset.name : engine.phase.title
        }
    }

    var body: some View {
        ZStack(alignment: .top) {
            if expanded {
                WaveView(level: level, tint: tint, amplitude: waveAmplitude, speed: waveSpeed)
                    .transition(.opacity)
            }
            if minimal {
                ring
            } else if pillOnly {
                Color.clear
            } else {
                VStack(spacing: 0) {
                    topRow.frame(height: g.notchH)
                    if expanded { details.transition(.opacity) }
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(surface)
        .clipShape(NotchShape(bottomRadius: radius))
        .overlay(
            NotchShape(bottomRadius: radius)
                .stroke(tint, lineWidth: model.celebrating ? 2.5 : 1)
                .opacity(model.celebrating ? 0.9 : (expanded || minimal || pillOnly ? 0 : 0.35))
        )
        // Opens with a little bounce, closes quicker and without one.
        .animation(expanded ? .spring(response: 0.45, dampingFraction: 0.74)
                            : .spring(response: 0.36, dampingFraction: 0.9), value: expanded)
        .animation(.easeInOut(duration: 0.4), value: model.celebrating)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    /// The block's background colour, with an indigo lift while compact so the wings read clearly
    /// against the black menu bar and the hardware notch.
    private var surface: some View {
        ZStack {
            // Minimal: pure black, so it reads as part of the hardware notch.
            NotchShape(bottomRadius: radius).fill(collapsedFill)
            NotchShape(bottomRadius: radius).fill(tint.opacity(expanded || minimal || pillOnly ? 0 : 0.34))
        }
    }

    /// Minimal: pure black, so it reads as part of the hardware notch. Time pill: black over a real
    /// notch (invisible there), nothing at all on Macs without one.
    private var collapsedFill: Color {
        if pillOnly { return g.hasNotch ? .black : .clear }
        return minimal ? .black : Color(hex: a.backgroundHex)
    }

    /// Minimal style: elapsed time traced around the notch's edge.
    private var ring: some View {
        NotchRing(progress: engine.progress, tint: tint,
                  running: engine.state == .running, paused: engine.state == .paused,
                  urgent: engine.state == .running && engine.remaining < 60)
            .frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .onTapGesture { model.pinned.toggle() }
    }

    // MARK: Pieces

    private var topRow: some View {
        HStack(spacing: 0) {
            Group {
                if a.notchLabel == .sessionName {
                    Text(settings.activePreset.name)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(tint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 4)
                } else {
                    IconView(appearance: a, tint: tint, size: 16)
                }
            }
            .frame(width: wing - 8)
            Spacer(minLength: g.notchW)
            Group {
                if expanded {
                    Button(action: actions.moreMenu) {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white.opacity(0.7))
                            .frame(width: 28, height: 28)
                            .background(Color.white.opacity(0.12), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("More")
                } else {
                    Text(formatClock(engine.remaining))
                        .font(.system(size: 14, weight: .semibold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(.white.opacity(engine.state == .paused ? 0.55 : 1))
                }
            }
            .frame(width: wing - 8)
        }
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .onTapGesture { model.pinned.toggle() }
    }

    private var details: some View {
        VStack(spacing: 6) {
            Text(formatClock(engine.remaining))
                .font(.system(size: 44, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(.white.opacity(engine.state == .paused ? 0.6 : 1))
            Text(statusText.uppercased())
                .font(.system(size: 10, weight: .bold, design: .rounded)).tracking(1)
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
            controls.padding(.top, 8)
        }
        .padding(.horizontal, 16)
    }

    private var controls: some View {
        HStack(spacing: 12) {
            circle("arrow.counterclockwise", action: actions.reset)
            Button(action: actions.toggle) {
                Image(systemName: engine.state == .running ? "pause.fill" : "play.fill")
                    .font(.system(size: 16, weight: .bold))
                    .frame(width: 44, height: 44)
                    .background(tint, in: Circle())
                    .foregroundStyle(.white)
            }.buttonStyle(.plain)
            circle("forward.end.fill", action: actions.skip)
            circle(settings.ambient == .off ? "speaker.slash.fill" : "speaker.wave.2.fill", action: actions.soundMenu)
                .help("Focus sound")
            if settings.blocker.enabled, engine.phase == .focus, engine.state != .idle,
               !blocker.isPassActive, blocker.passesLeft > 0 {
                Button { blocker.usePass() } label: {
                    Text("Pass · \(blocker.passesLeft)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 10).frame(height: 34)
                        .background(Color.white.opacity(0.12), in: Capsule())
                        .foregroundStyle(.white)
                }.buttonStyle(.plain)
            }
        }
    }

    private func circle(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 34, height: 34)
                .background(Color.white.opacity(0.12), in: Circle())
                .foregroundStyle(.white)
        }.buttonStyle(.plain)
    }
}
