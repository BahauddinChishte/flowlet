import Foundation

/// One completed focus session, as saved to disk.
public struct FocusEntry: Codable, Equatable, Sendable {
    public var end: Date
    public var seconds: Int
    /// Name of the session type (e.g. "Coding") at the time it was completed.
    public var label: String

    public init(end: Date, seconds: Int, label: String) {
        self.end = end
        self.seconds = seconds
        self.label = label
    }
}

public struct DayTotal: Identifiable, Equatable, Sendable {
    public let day: Date
    public let seconds: Int
    public var id: Date { day }
    public init(day: Date, seconds: Int) {
        self.day = day
        self.seconds = seconds
    }
}

/// Pure aggregation over saved sessions, so it can be tested without any UI or disk.
public enum Stats {
    /// Oldest to newest, one entry per calendar day, including empty days.
    public static func dailyTotals(_ entries: [FocusEntry], days: Int, now: Date = Date(),
                                   calendar: Calendar = .current) -> [DayTotal] {
        let today = calendar.startOfDay(for: now)
        var totals: [Date: Int] = [:]
        for e in entries { totals[calendar.startOfDay(for: e.end), default: 0] += e.seconds }
        return (0..<max(0, days)).reversed().compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: today).map { DayTotal(day: $0, seconds: totals[$0] ?? 0) }
        }
    }

    /// Consecutive days with at least one session. Today not having one yet doesn't break the streak.
    public static func streak(_ entries: [FocusEntry], now: Date = Date(), calendar: Calendar = .current) -> Int {
        let active = Set(entries.map { calendar.startOfDay(for: $0.end) })
        var day = calendar.startOfDay(for: now)
        if !active.contains(day) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        var count = 0
        while active.contains(day) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    /// Seconds per session type since `since`, biggest first.
    public static func breakdown(_ entries: [FocusEntry], since: Date) -> [(label: String, seconds: Int)] {
        var totals: [String: Int] = [:]
        for e in entries where e.end >= since { totals[e.label, default: 0] += e.seconds }
        return totals.map { (label: $0.key, seconds: $0.value) }.sorted { $0.seconds > $1.seconds }
    }
}
