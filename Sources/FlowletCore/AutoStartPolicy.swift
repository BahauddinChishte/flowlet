import Foundation

/// When may Flowlet start a focus session on its own? Kept pure so the guardrails are testable.
public enum AutoStartPolicy {
    /// Only from a clean idle focus state, and never during the cool-down that follows a session
    /// ending or being stopped: otherwise resetting a session while still in Claude would restart it instantly.
    public static func shouldStart(enabled: Bool, state: RunState, phase: Phase,
                                   now: Date, suppressedUntil: Date?) -> Bool {
        guard enabled, state == .idle, phase == .focus else { return false }
        if let until = suppressedUntil, now < until { return false }
        return true
    }
}
