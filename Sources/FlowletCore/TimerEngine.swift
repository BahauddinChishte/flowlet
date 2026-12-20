import Foundation
import Combine

public enum Phase: String, Codable, CaseIterable, Sendable {
    case focus, shortBreak, longBreak

    public var isBreak: Bool { self != .focus }

    public var title: String {
        switch self {
        case .focus: return "Focus"
        case .shortBreak: return "Break"
        case .longBreak: return "Long Break"
        }
    }
}

public enum RunState: Sendable { case idle, running, paused }

public struct DurationConfig: Codable, Equatable, Sendable {
    public var focusMinutes = 25
    public var shortBreakMinutes = 5
    public var longBreakMinutes = 15
    /// A long break replaces the short one after this many focus sessions.
    public var sessionsBeforeLongBreak = 4
    public var autoStartBreaks = true
    public var autoStartFocus = false

    public init() {}

    public func duration(for phase: Phase) -> TimeInterval {
        let minutes: Int
        switch phase {
        case .focus: minutes = focusMinutes
        case .shortBreak: minutes = shortBreakMinutes
        case .longBreak: minutes = longBreakMinutes
        }
        return TimeInterval(max(1, minutes) * 60)
    }
}

/// "25:00", "4:07", "1:05:00". Rounds up so the display hits 0:00 exactly when the phase ends.
public func formatClock(_ interval: TimeInterval) -> String {
    let total = max(0, Int(interval.rounded(.up)))
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}

/// What's needed to carry a running or paused phase across an app relaunch.
public struct EngineSnapshot: Codable, Equatable, Sendable {
    public var phase: Phase
    public var running: Bool
    public var endDate: Date?
    public var remaining: TimeInterval
    public var completedFocusSessions: Int
    public var savedAt: Date

    public init(phase: Phase, running: Bool, endDate: Date?, remaining: TimeInterval, completedFocusSessions: Int, savedAt: Date) {
        self.phase = phase; self.running = running; self.endDate = endDate
        self.remaining = remaining; self.completedFocusSessions = completedFocusSessions; self.savedAt = savedAt
    }
}

/// Focus/break state machine.
///
/// The countdown is derived from an absolute `endDate`, never from counting ticks, so it stays
/// accurate across system sleep, App Nap and a busy main thread.
@MainActor
public final class TimerEngine: ObservableObject {
    @Published public private(set) var phase: Phase = .focus
    @Published public private(set) var state: RunState = .idle
    @Published public private(set) var remaining: TimeInterval
    @Published public private(set) var completedFocusSessions = 0

    public var config: DurationConfig {
        didSet { if state == .idle { remaining = total } }
    }

    /// Called when a phase runs to its end (not when it is skipped).
    public var onPhaseCompleted: ((_ finished: Phase, _ next: Phase) -> Void)?

    private var endDate: Date?
    private var ticker: Timer?
    private let now: () -> Date

    public init(config: DurationConfig = DurationConfig(), now: @escaping () -> Date = Date.init) {
        self.config = config
        self.now = now
        self.remaining = config.duration(for: .focus)
    }

    public var total: TimeInterval { config.duration(for: phase) }
    public var progress: Double { total > 0 ? min(1, max(0, 1 - remaining / total)) : 0 }

    // MARK: Controls

    public func start() {
        guard state != .running else { return }
        endDate = now().addingTimeInterval(remaining)
        state = .running
        startTicker()
    }

    public func pause() {
        guard state == .running else { return }
        remaining = max(0, (endDate ?? now()).timeIntervalSince(now()))
        endDate = nil
        state = .paused
        stopTicker()
    }

    public func toggle() { state == .running ? pause() : start() }

    /// Restart the current phase from its full length.
    public func reset() {
        stopTicker()
        endDate = nil
        state = .idle
        remaining = total
    }

    /// Back to a fresh Focus session and zero the session counter.
    public func resetAll() {
        phase = .focus
        completedFocusSessions = 0
        reset()
    }

    /// Jump to the next phase without counting it as completed. The timer keeps its state:
    /// skipping while running starts the next phase, skipping while paused leaves it paused at
    /// full length. Dropping to idle here used to hide the notch mid-click, which looked like a quit.
    public func skip() {
        let was = state
        let next = nextPhase(afterFinishing: phase, countingFocus: false)
        enter(next, autoStart: was == .running)
        if was == .paused { state = .paused }
    }

    // MARK: Relaunch

    /// nil while idle: there is nothing to carry over.
    public var snapshot: EngineSnapshot? {
        guard state != .idle else { return nil }
        return EngineSnapshot(phase: phase, running: state == .running, endDate: endDate,
                              remaining: remaining, completedFocusSessions: completedFocusSessions, savedAt: now())
    }

    /// Resumes a phase saved before the app quit. A running phase that ended while the app was
    /// gone, or a paused one older than `maxPausedAge`, is dropped. Returns whether it was restored.
    @discardableResult
    public func restore(_ s: EngineSnapshot, maxPausedAge: TimeInterval = 12 * 3600) -> Bool {
        guard state == .idle else { return false }
        if s.running {
            guard let end = s.endDate, end.timeIntervalSince(now()) > 1 else { return false }
            phase = s.phase
            completedFocusSessions = s.completedFocusSessions
            endDate = end
            remaining = end.timeIntervalSince(now())
            state = .running
            startTicker()
        } else {
            guard now().timeIntervalSince(s.savedAt) < maxPausedAge, s.remaining > 0 else { return false }
            phase = s.phase
            completedFocusSessions = s.completedFocusSessions
            remaining = s.remaining
            state = .paused
        }
        return true
    }

    // MARK: Ticking

    /// Public so tests can drive time with an injected clock.
    public func tick() {
        guard state == .running, let endDate else { return }
        let left = endDate.timeIntervalSince(now())
        if left <= 0 {
            completePhase()
        } else {
            // Publish only when the displayed second changes: every publish re-renders the block,
            // the notch and the menu bar item, which is the app's main power cost.
            if Int(left.rounded(.up)) != Int(remaining.rounded(.up)) { remaining = left }
            scheduleNextTick(left: left)
        }
    }

    private func completePhase() {
        let finished = phase
        if finished == .focus { completedFocusSessions += 1 }
        let next = nextPhase(afterFinishing: finished, countingFocus: true)
        let auto = next.isBreak ? config.autoStartBreaks : config.autoStartFocus
        enter(next, autoStart: auto)
        onPhaseCompleted?(finished, next)
    }

    private func nextPhase(afterFinishing finished: Phase, countingFocus: Bool) -> Phase {
        guard finished == .focus else { return .focus }
        let every = max(1, config.sessionsBeforeLongBreak)
        // `completedFocusSessions` already includes the one just finished when countingFocus is true.
        let done = countingFocus ? completedFocusSessions : completedFocusSessions + 1
        return done % every == 0 ? .longBreak : .shortBreak
    }

    private func enter(_ next: Phase, autoStart: Bool) {
        phase = next
        remaining = config.duration(for: next)
        if autoStart {
            endDate = now().addingTimeInterval(remaining)
            state = .running
            startTicker()
        } else {
            endDate = nil
            state = .idle
            stopTicker()
        }
    }

    private func startTicker() {
        scheduleNextTick(left: remaining)
    }

    /// One wake-up per displayed second, landing just after the display would change.
    private func scheduleNextTick(left: TimeInterval) {
        ticker?.invalidate()
        let frac = left - left.rounded(.down)
        let delay = frac > 0.01 ? frac + 0.005 : 1.0
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common) // keep ticking while menus are open
        ticker = timer
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }
}
