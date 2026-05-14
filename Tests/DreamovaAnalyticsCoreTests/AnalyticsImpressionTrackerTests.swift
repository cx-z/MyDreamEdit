import XCTest
@testable import DreamovaAnalyticsCore

final class AnalyticsImpressionTrackerTests: XCTestCase {
    func testImmediateSecondUpdateAboveDwellEmitsExposureOnce() {
        let clock = SyntheticClock()
        let recorder = ExposureRecorder()
        let tracker = AnalyticsImpressionTracker<String>(
            ratioThreshold: 0.6,
            dwellThreshold: 0.8,
            clock: clock.now,
            onExpose: recorder.append
        )

        tracker.update(visibleItems: [.init(id: "a", ratio: 0.8, payload: "feed_a")])
        XCTAssertEqual(recorder.snapshot().count, 0, "no exposure should fire on the first observation")

        clock.advance(seconds: 0.9)
        tracker.update(visibleItems: [.init(id: "a", ratio: 0.8, payload: "feed_a")])

        let recorded = recorder.snapshot()
        XCTAssertEqual(recorded.count, 1)
        XCTAssertEqual(recorded.first?.id, "a")
        XCTAssertGreaterThanOrEqual(recorded.first?.dwellMs ?? 0, 800)
    }

    func testItemBelowRatioThresholdNeverEmits() {
        let clock = SyntheticClock()
        let recorder = ExposureRecorder()
        let tracker = AnalyticsImpressionTracker<String>(
            ratioThreshold: 0.6,
            dwellThreshold: 0.1,
            clock: clock.now,
            onExpose: recorder.append
        )

        tracker.update(visibleItems: [.init(id: "low", ratio: 0.3, payload: "x")])
        clock.advance(seconds: 5)
        tracker.update(visibleItems: [.init(id: "low", ratio: 0.3, payload: "x")])
        XCTAssertTrue(recorder.snapshot().isEmpty)
    }

    func testItemThatScrollsOffBeforeDwellNeverEmits() {
        let clock = SyntheticClock()
        let recorder = ExposureRecorder()
        let tracker = AnalyticsImpressionTracker<String>(
            ratioThreshold: 0.6,
            dwellThreshold: 0.8,
            clock: clock.now,
            onExpose: recorder.append
        )

        tracker.update(visibleItems: [.init(id: "scroll", ratio: 0.9, payload: "x")])
        clock.advance(seconds: 0.3)
        tracker.update(visibleItems: []) // user scrolled past
        clock.advance(seconds: 5)
        tracker.update(visibleItems: [.init(id: "scroll", ratio: 0.9, payload: "x")])

        // The 2nd `update` cleared `pending`. The 3rd starts a new pending window,
        // so no exposure is recorded yet.
        XCTAssertTrue(recorder.snapshot().isEmpty)
    }

    func testEachItemEmitsAtMostOncePerLifetime() {
        let clock = SyntheticClock()
        let recorder = ExposureRecorder()
        let tracker = AnalyticsImpressionTracker<String>(
            ratioThreshold: 0.5,
            dwellThreshold: 0.1,
            clock: clock.now,
            onExpose: recorder.append
        )
        tracker.update(visibleItems: [.init(id: "a", ratio: 1, payload: "p")])
        clock.advance(seconds: 0.2)
        tracker.update(visibleItems: [.init(id: "a", ratio: 1, payload: "p")])
        clock.advance(seconds: 1)
        tracker.update(visibleItems: [.init(id: "a", ratio: 1, payload: "p")])
        XCTAssertEqual(recorder.snapshot().count, 1)
    }

    func testResetEmittedAllowsItemToFireAgain() {
        let clock = SyntheticClock()
        let recorder = ExposureRecorder()
        let tracker = AnalyticsImpressionTracker<String>(
            ratioThreshold: 0.5,
            dwellThreshold: 0.1,
            clock: clock.now,
            onExpose: recorder.append
        )
        tracker.update(visibleItems: [.init(id: "a", ratio: 1, payload: "p")])
        clock.advance(seconds: 0.2)
        tracker.update(visibleItems: [.init(id: "a", ratio: 1, payload: "p")])

        tracker.resetEmittedRecords()

        tracker.update(visibleItems: [.init(id: "a", ratio: 1, payload: "p")])
        clock.advance(seconds: 0.2)
        tracker.update(visibleItems: [.init(id: "a", ratio: 1, payload: "p")])

        XCTAssertEqual(recorder.snapshot().count, 2)
    }
}

private nonisolated final class SyntheticClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(start: Date = Date(timeIntervalSince1970: 1_700_000_000)) {
        self.current = start
    }

    @Sendable
    func now() -> Date {
        lock.lock(); defer { lock.unlock() }
        return current
    }

    func advance(seconds: TimeInterval) {
        lock.lock()
        current = current.addingTimeInterval(seconds)
        lock.unlock()
    }
}

private nonisolated final class ExposureRecorder: @unchecked Sendable {
    struct Entry { let id: String; let dwellMs: Int; let payload: String }
    private let lock = NSLock()
    private var entries: [Entry] = []

    @Sendable
    func append(_ id: String, _ dwellMs: Int, _ payload: String) {
        lock.lock(); defer { lock.unlock() }
        entries.append(Entry(id: id, dwellMs: dwellMs, payload: payload))
    }

    func snapshot() -> [Entry] {
        lock.lock(); defer { lock.unlock() }
        return entries
    }
}
