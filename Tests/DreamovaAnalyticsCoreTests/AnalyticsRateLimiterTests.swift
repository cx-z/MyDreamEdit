import XCTest
@testable import DreamovaAnalyticsCore

final class AnalyticsRateLimiterTests: XCTestCase {
    func testBelowThresholdDoesNotPausePipeline() async {
        let clock = SyntheticClock()
        let limiter = AnalyticsRateLimiter(
            windowSeconds: 60,
            failureThreshold: 5,
            pauseSeconds: 30,
            clock: clock.now
        )
        for _ in 0..<4 {
            await limiter.recordFailure()
        }
        let pause = await limiter.pauseRemaining()
        XCTAssertEqual(pause, 0, "fewer than threshold failures should not pause uploads")
    }

    func testCrossingThresholdTriggersPauseForConfiguredDuration() async {
        let clock = SyntheticClock()
        let limiter = AnalyticsRateLimiter(
            windowSeconds: 60,
            failureThreshold: 5,
            pauseSeconds: 30,
            clock: clock.now
        )
        for _ in 0..<5 {
            await limiter.recordFailure()
        }
        let pause = await limiter.pauseRemaining()
        XCTAssertEqual(pause, 30, accuracy: 1e-6)
    }

    func testPauseExpiresAfterDurationElapses() async {
        let clock = SyntheticClock()
        let limiter = AnalyticsRateLimiter(
            windowSeconds: 60,
            failureThreshold: 5,
            pauseSeconds: 30,
            clock: clock.now
        )
        for _ in 0..<5 {
            await limiter.recordFailure()
        }
        clock.advance(seconds: 30)
        let pause = await limiter.pauseRemaining()
        XCTAssertEqual(pause, 0, "pause should self-clear once the window passes")
    }

    func testOldFailuresOutsideWindowAreDiscarded() async {
        let clock = SyntheticClock()
        let limiter = AnalyticsRateLimiter(
            windowSeconds: 60,
            failureThreshold: 5,
            pauseSeconds: 30,
            clock: clock.now
        )
        for _ in 0..<4 {
            await limiter.recordFailure()
        }
        clock.advance(seconds: 90) // 90 > window (60)
        await limiter.recordFailure()
        let pause = await limiter.pauseRemaining()
        XCTAssertEqual(pause, 0, "the 4 stale failures should be pruned; the lone fresh one should not trigger pause")
    }

    func testRecordSuccessClearsFailureHistory() async {
        let clock = SyntheticClock()
        let limiter = AnalyticsRateLimiter(
            windowSeconds: 60,
            failureThreshold: 5,
            pauseSeconds: 30,
            clock: clock.now
        )
        for _ in 0..<4 {
            await limiter.recordFailure()
        }
        await limiter.recordSuccess()
        await limiter.recordFailure()
        let pause = await limiter.pauseRemaining()
        XCTAssertEqual(pause, 0)
    }
}

/// Manual clock used to drive `AnalyticsRateLimiter` deterministically without
/// resorting to `Thread.sleep`.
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
