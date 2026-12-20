import XCTest
@testable import FlowletCore

@MainActor
final class TimerEngineTests: XCTestCase {
    var clock = Date(timeIntervalSince1970: 1_000)

    func makeEngine(_ tweak: (inout DurationConfig) -> Void = { _ in }) -> TimerEngine {
        var cfg = DurationConfig()
        tweak(&cfg)
        return TimerEngine(config: cfg, now: { [unowned self] in self.clock })
    }

    func advance(_ seconds: TimeInterval, _ engine: TimerEngine) {
        clock = clock.addingTimeInterval(seconds)
        engine.tick()
    }

    func testStartsIdleWithFullFocusDuration() {
        let e = makeEngine()
        XCTAssertEqual(e.state, .idle)
        XCTAssertEqual(e.phase, .focus)
        XCTAssertEqual(e.remaining, 25 * 60)
    }

    func testCountsDownFromWallClock() {
        let e = makeEngine()
        e.start()
        advance(60, e)
        XCTAssertEqual(e.remaining, 24 * 60, accuracy: 0.001)
    }

    func testPauseFreezesRemainingAndResumeContinues() {
        let e = makeEngine()
        e.start()
        advance(100, e)
        e.pause()
        advance(500, e) // time passing while paused must not count
        XCTAssertEqual(e.remaining, 25 * 60 - 100, accuracy: 0.001)
        e.start()
        advance(10, e)
        XCTAssertEqual(e.remaining, 25 * 60 - 110, accuracy: 0.001)
    }

    func testLongGapSuchAsSleepCompletesPhase() {
        let e = makeEngine { $0.autoStartBreaks = false }
        e.start()
        advance(3 * 3600, e) // laptop slept for hours
        XCTAssertEqual(e.phase, .shortBreak)
        XCTAssertEqual(e.state, .idle)
    }

    func testFocusThenShortBreakThenFocus() {
        let e = makeEngine { $0.autoStartBreaks = true; $0.autoStartFocus = false }
        var events: [(Phase, Phase)] = []
        e.onPhaseCompleted = { events.append(($0, $1)) }
        e.start()
        advance(25 * 60, e)
        XCTAssertEqual(e.phase, .shortBreak)
        XCTAssertEqual(e.state, .running) // auto-started
        XCTAssertEqual(e.completedFocusSessions, 1)
        advance(5 * 60, e)
        XCTAssertEqual(e.phase, .focus)
        XCTAssertEqual(e.state, .idle) // auto-start focus is off
        XCTAssertEqual(events.count, 2)
    }

    func testLongBreakAfterConfiguredSessions() {
        let e = makeEngine { $0.sessionsBeforeLongBreak = 2; $0.autoStartBreaks = true; $0.autoStartFocus = true }
        e.start()
        advance(25 * 60, e); XCTAssertEqual(e.phase, .shortBreak)
        advance(5 * 60, e);  XCTAssertEqual(e.phase, .focus)
        advance(25 * 60, e); XCTAssertEqual(e.phase, .longBreak)
        advance(15 * 60, e); XCTAssertEqual(e.phase, .focus)
        advance(25 * 60, e); XCTAssertEqual(e.phase, .shortBreak) // cycle restarts
    }

    func testSkipDoesNotCountSessionOrFireCompletion() {
        let e = makeEngine()
        var fired = false
        e.onPhaseCompleted = { _, _ in fired = true }
        e.start()
        e.skip()
        XCTAssertEqual(e.phase, .shortBreak)
        XCTAssertEqual(e.completedFocusSessions, 0)
        XCTAssertFalse(fired)
    }

    func testSkipWhileRunningStartsNextPhase() {
        let e = makeEngine()
        e.start()
        advance(60, e)
        e.skip()
        XCTAssertEqual(e.phase, .shortBreak)
        XCTAssertEqual(e.state, .running)
        XCTAssertEqual(e.remaining, 5 * 60)
        advance(5 * 60, e)
        XCTAssertEqual(e.phase, .focus) // the skipped-to break really runs and finishes
    }

    func testSkipWhilePausedStaysPaused() {
        let e = makeEngine()
        e.start()
        advance(60, e)
        e.pause()
        e.skip()
        XCTAssertEqual(e.phase, .shortBreak)
        XCTAssertEqual(e.state, .paused)
        XCTAssertEqual(e.remaining, 5 * 60)
        e.start()
        XCTAssertEqual(e.state, .running)
    }

    func testSkipWhileIdleStaysIdle() {
        let e = makeEngine()
        e.skip()
        XCTAssertEqual(e.phase, .shortBreak)
        XCTAssertEqual(e.state, .idle)
    }

    func testResetRestoresFullDuration() {
        let e = makeEngine()
        e.start()
        advance(300, e)
        e.reset()
        XCTAssertEqual(e.state, .idle)
        XCTAssertEqual(e.remaining, 25 * 60)
    }

    func testChangingConfigWhileIdleUpdatesRemaining() {
        let e = makeEngine()
        e.config.focusMinutes = 50
        XCTAssertEqual(e.remaining, 50 * 60)
    }

    func testFormatClock() {
        XCTAssertEqual(formatClock(25 * 60), "25:00")
        XCTAssertEqual(formatClock(0.2), "0:01") // rounds up
        XCTAssertEqual(formatClock(3725), "1:02:05")
        XCTAssertEqual(formatClock(-3), "0:00")
    }
}

final class DomainMatcherTests: XCTestCase {
    func testNormalize() {
        XCTAssertEqual(DomainMatcher.normalize("https://www.Reddit.com/r/swift?x=1"), "reddit.com")
        XCTAssertEqual(DomainMatcher.normalize("  instagram.com "), "instagram.com")
        XCTAssertEqual(DomainMatcher.normalize("m.facebook.com:443/path"), "m.facebook.com")
        XCTAssertNil(DomainMatcher.normalize("notadomain"))
        XCTAssertNil(DomainMatcher.normalize("bad domain.com"))
    }

    func testMatchesDomainAndSubdomainsOnly() {
        let list = ["instagram.com", "facebook.com"]
        XCTAssertEqual(DomainMatcher.blockedDomain(forURL: "https://www.instagram.com/reels", in: list), "instagram.com")
        XCTAssertEqual(DomainMatcher.blockedDomain(forURL: "https://m.facebook.com/", in: list), "facebook.com")
        XCTAssertNil(DomainMatcher.blockedDomain(forURL: "https://notinstagram.com/", in: list))
        XCTAssertNil(DomainMatcher.blockedDomain(forURL: "https://example.com/?u=instagram.com", in: list))
    }
}

final class StatsTests: XCTestCase {
    var cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    func testDailyTotalsFillsEmptyDaysOldestFirst() {
        let now = date(2026, 12, 16)
        let entries = [FocusEntry(end: date(2026, 12, 16, 9), seconds: 1500, label: "A"),
                       FocusEntry(end: date(2026, 12, 16, 15), seconds: 1500, label: "B"),
                       FocusEntry(end: date(2026, 12, 14), seconds: 600, label: "A")]
        let t = Stats.dailyTotals(entries, days: 3, now: now, calendar: cal)
        XCTAssertEqual(t.map(\.seconds), [600, 0, 3000])
        XCTAssertEqual(t.count, 3)
        XCTAssertEqual(t.last?.day, cal.startOfDay(for: now))
    }

    func testStreakCountsConsecutiveDaysAndToleratesEmptyToday() {
        let now = date(2026, 12, 16)
        let e = [date(2026, 12, 15), date(2026, 12, 14), date(2026, 12, 12)]
            .map { FocusEntry(end: $0, seconds: 60, label: "x") }
        XCTAssertEqual(Stats.streak(e, now: now, calendar: cal), 2) // today empty, 15th and 14th count
        let withToday = e + [FocusEntry(end: date(2026, 12, 16, 8), seconds: 60, label: "x")]
        XCTAssertEqual(Stats.streak(withToday, now: now, calendar: cal), 3)
        XCTAssertEqual(Stats.streak([], now: now, calendar: cal), 0)
    }

    func testBreakdownGroupsByLabelBiggestFirst() {
        let e = [FocusEntry(end: date(2026, 12, 16), seconds: 100, label: "Math"),
                 FocusEntry(end: date(2026, 12, 16), seconds: 300, label: "Coding"),
                 FocusEntry(end: date(2026, 12, 16), seconds: 100, label: "Math"),
                 FocusEntry(end: date(2026, 1, 1), seconds: 999, label: "Old")]
        let b = Stats.breakdown(e, since: date(2026, 12, 1))
        XCTAssertEqual(b.map(\.label), ["Coding", "Math"])
        XCTAssertEqual(b.first?.seconds, 300)
        XCTAssertEqual(b.last?.seconds, 200)
    }
}

final class AutoStartPolicyTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 10_000)

    func testStartsOnlyWhenEnabledIdleAndFocus() {
        XCTAssertTrue(AutoStartPolicy.shouldStart(enabled: true, state: .idle, phase: .focus, now: now, suppressedUntil: nil))
        XCTAssertFalse(AutoStartPolicy.shouldStart(enabled: false, state: .idle, phase: .focus, now: now, suppressedUntil: nil))
        XCTAssertFalse(AutoStartPolicy.shouldStart(enabled: true, state: .running, phase: .focus, now: now, suppressedUntil: nil))
        XCTAssertFalse(AutoStartPolicy.shouldStart(enabled: true, state: .paused, phase: .focus, now: now, suppressedUntil: nil))
        XCTAssertFalse(AutoStartPolicy.shouldStart(enabled: true, state: .idle, phase: .shortBreak, now: now, suppressedUntil: nil))
    }

    func testCooldownBlocksUntilItExpires() {
        let until = now.addingTimeInterval(600)
        XCTAssertFalse(AutoStartPolicy.shouldStart(enabled: true, state: .idle, phase: .focus, now: now, suppressedUntil: until))
        XCTAssertTrue(AutoStartPolicy.shouldStart(enabled: true, state: .idle, phase: .focus,
                                                  now: until.addingTimeInterval(1), suppressedUntil: until))
    }

    func testQuotePickAvoidsExcluded() {
        let pool = [Quote(text: "a"), Quote(text: "b"), Quote(text: "c")]
        for i in 0..<10 {
            let q = QuoteLibrary.pick(from: pool, avoiding: pool[1], randomIndex: { $0 - 1 - (i % $0) })
            XCTAssertNotEqual(q?.text, "b")
        }
    }

    func testQuotePickEmptyAndSingle() {
        XCTAssertNil(QuoteLibrary.pick(from: [], avoiding: nil, randomIndex: { _ in 0 }))
        let one = Quote(text: "only")
        XCTAssertEqual(QuoteLibrary.pick(from: [one], avoiding: one, randomIndex: { _ in 0 }), one)
    }

    func testBuiltInQuotesAreAttributed() {
        XCTAssertTrue(QuoteLibrary.builtIn.allSatisfy { !$0.text.isEmpty && !$0.author.isEmpty })
    }

    @MainActor func testSnapshotRestoresRunningSession() {
        var t = Date(timeIntervalSince1970: 1_000_000)
        let a = TimerEngine(now: { t })
        a.start()
        t += 300
        a.tick()
        let snap = a.snapshot!
        t += 60 // app was gone for a minute
        let b = TimerEngine(now: { t })
        XCTAssertTrue(b.restore(snap))
        XCTAssertEqual(b.state, .running)
        XCTAssertEqual(b.phase, .focus)
        XCTAssertEqual(b.remaining, 25 * 60 - 360, accuracy: 0.5)
    }

    @MainActor func testExpiredOrStaleSnapshotIsDropped() {
        var t = Date(timeIntervalSince1970: 1_000_000)
        let a = TimerEngine(now: { t })
        a.start()
        let running = a.snapshot!
        a.pause()
        let paused = a.snapshot!
        XCTAssertNil(TimerEngine(now: { t }).snapshot)
        t += 26 * 60
        XCTAssertFalse(TimerEngine(now: { t }).restore(running))
        XCTAssertTrue(TimerEngine(now: { t }).restore(paused))
        t += 13 * 3600
        XCTAssertFalse(TimerEngine(now: { t }).restore(paused))
    }
}
