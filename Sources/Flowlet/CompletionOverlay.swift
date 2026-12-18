import SwiftUI
import AppKit

/// A single, quiet "session complete" moment: a soft glow along the screen edges and a small
/// label near the top. Click-through, never takes focus, gone in about three seconds.
@MainActor
final class CompletionOverlay {
    private var panels: [FloatingPanel] = []
    private var cleanup: DispatchWorkItem?

    func show(title: String, tint: Color) {
        dismiss()
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        for screen in NSScreen.screens {
            let p = FloatingPanel(size: screen.frame.size)
            p.setFrame(screen.frame, display: false)
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            let host = NSHostingView(rootView: CompletionView(title: title, tint: tint, showLabel: screen == NSScreen.main, reduceMotion: reduce))
            host.sizingOptions = []
            p.contentView = host
            p.orderFrontRegardless()
            panels.append(p)
        }
        let work = DispatchWorkItem { [weak self] in self?.dismiss() }
        cleanup = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.4, execute: work)
    }

    func dismiss() {
        cleanup?.cancel(); cleanup = nil
        for p in panels { p.contentView = NSView(); p.orderOut(nil) }
        panels.removeAll()
    }
}

private struct CompletionView: View {
    let title: String
    let tint: Color
    let showLabel: Bool
    let reduceMotion: Bool
    @State private var glow = 0.0
    @State private var label = 0.0

    var body: some View {
        ZStack(alignment: .top) {
            Rectangle().fill(.clear)
                .overlay(
                    Rectangle().strokeBorder(tint, lineWidth: 36)
                        .blur(radius: 38)
                        .opacity(glow * 0.55)
                )
                .clipped()
            if showLabel {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(tint)
                    Text(title).font(.system(size: 13, weight: .medium))
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(Capsule().fill(Color(red: 0.08, green: 0.075, blue: 0.12)))
                .overlay(Capsule().strokeBorder(.white.opacity(0.1)))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.3), radius: 12, y: 4)
                .padding(.top, 54)
                .opacity(label)
                .offset(y: reduceMotion ? 0 : (1 - label) * -8)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            withAnimation(.easeOut(duration: reduceMotion ? 0.2 : 0.7)) { glow = 1; label = 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                withAnimation(.easeInOut(duration: 1.8)) { glow = 0 }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
                withAnimation(.easeIn(duration: 0.6)) { label = 0 }
            }
        }
    }
}
