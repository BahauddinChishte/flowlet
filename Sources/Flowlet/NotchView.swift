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

    static func compactSize(_ g: NotchGeometry, label: NotchLabel) -> CGSize {
        CGSize(width: g.notchW + wing(label) * 2, height: g.notchH)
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
    private var size: CGSize { expanded ? NotchLayout.expandedSize(g) : NotchLayout.compactSize(g, label: a.notchLabel) }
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
            VStack(spacing: 0) {
                topRow.frame(height: g.notchH)
                if expanded { details.transition(.opacity) }
            }
            if !expanded {
                progressLine
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .background(surface)
        .clipShape(NotchShape(bottomRadius: expanded ? 28 : 12))
        .overlay(
            NotchShape(bottomRadius: expanded ? 28 : 12)
                .stroke(tint, lineWidth: model.celebrating ? 2.5 : 1)
                .opacity(model.celebrating ? 0.9 : (expanded ? 0 : 0.35))
        )
        // Opens with a little bounce, closes quicker and without one.
        .animation(expanded ? .spring(response: 0.45, dampingFraction: 0.74)
                            : .spring(response: 0.36, dampingFraction: 0.9), value: expanded)
        .animation(.easeInOut(duration: 0.4), value: model.celebrating)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .contextMenu {
            Button(engine.state == .running ? "Pause" : "Start", action: actions.toggle)
            Button("Skip to next", action: actions.skip)
            Button("Reset", action: actions.reset)
            Divider()
            Button("Settings…", action: actions.openSettings)
            Button("Turn Off Notch Timer") { settings.notchMode = false }
            Divider()
            Button("Quit Flowlet") { NSApp.terminate(nil) }
        }
    }

    /// The block's background colour, with an indigo lift while compact so the wings read clearly
    /// against the black menu bar and the hardware notch.
    private var surface: some View {
        ZStack {
            NotchShape(bottomRadius: expanded ? 28 : 12).fill(Color(hex: a.backgroundHex))
            NotchShape(bottomRadius: expanded ? 28 : 12).fill(tint.opacity(expanded ? 0 : 0.34))
        }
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
                    Button(action: actions.openSettings) {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.65))
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Settings")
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

    private var progressLine: some View {
        VStack {
            Spacer()
            GeometryReader { geo in
                Capsule().fill(tint)
                    .frame(width: max(0, (geo.size.width - 24) * engine.progress), height: 3)
                    .shadow(color: tint.opacity(0.7), radius: 3)
                    .offset(x: 12)
            }
            .frame(height: 2.5)
            .padding(.bottom, 2)
        }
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
            Menu {
                Picker("Focus sound", selection: $settings.ambient) {
                    ForEach(AmbientSound.allCases) { Text($0.rawValue).tag($0) }
                }
            } label: {
                Image(systemName: settings.ambient == .off ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .background(Color.white.opacity(0.12), in: Circle())
                    .foregroundStyle(.white)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden)
            .fixedSize()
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
