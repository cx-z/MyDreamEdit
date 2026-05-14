import XCTest
@testable import DreamovaAnalyticsCore

final class AnalyticsRetryPolicyTests: XCTestCase {
    func testRetryAfterOverridesComputedDelay() {
        let policy = AnalyticsRetryPolicy(maxRetries: 6, baseDelay: 0.5, maxDelay: 30, jitterFraction: 0)
        XCTAssertEqual(policy.nextDelay(attempt: 0, retryAfter: 7), 7, accuracy: 1e-6)
        XCTAssertEqual(policy.nextDelay(attempt: 4, retryAfter: 2), 2, accuracy: 1e-6)
    }

    func testRetryAfterIgnoredWhenZeroOrNegative() {
        let policy = AnalyticsRetryPolicy(maxRetries: 6, baseDelay: 0.5, maxDelay: 30, jitterFraction: 0)
        XCTAssertEqual(policy.nextDelay(attempt: 0, retryAfter: 0), 0.5, accuracy: 1e-6)
        XCTAssertEqual(policy.nextDelay(attempt: 0, retryAfter: -1), 0.5, accuracy: 1e-6)
    }

    func testExponentialDelayFormula() {
        let policy = AnalyticsRetryPolicy(maxRetries: 6, baseDelay: 1, maxDelay: 100, jitterFraction: 0)
        XCTAssertEqual(policy.nextDelay(attempt: 0), 1, accuracy: 1e-6)
        XCTAssertEqual(policy.nextDelay(attempt: 1), 2, accuracy: 1e-6)
        XCTAssertEqual(policy.nextDelay(attempt: 2), 4, accuracy: 1e-6)
        XCTAssertEqual(policy.nextDelay(attempt: 4), 16, accuracy: 1e-6)
    }

    func testMaxDelayCapsExponential() {
        let policy = AnalyticsRetryPolicy(maxRetries: 6, baseDelay: 1, maxDelay: 10, jitterFraction: 0)
        XCTAssertEqual(policy.nextDelay(attempt: 10), 10, accuracy: 1e-6)
    }

    func testJitterStaysWithinFractionalBand() {
        let policy = AnalyticsRetryPolicy(maxRetries: 6, baseDelay: 1, maxDelay: 100, jitterFraction: 0.2)
        let base = 4.0 // attempt 2
        for _ in 0..<200 {
            let delay = policy.nextDelay(attempt: 2)
            XCTAssertGreaterThanOrEqual(delay, base * 0.8 - 1e-9)
            XCTAssertLessThanOrEqual(delay, base * 1.2 + 1e-9)
        }
    }

    func testCanRetryHonoursMaxRetries() {
        let policy = AnalyticsRetryPolicy(maxRetries: 3, baseDelay: 1, maxDelay: 1, jitterFraction: 0)
        XCTAssertTrue(policy.canRetry(currentAttempt: 0))
        XCTAssertTrue(policy.canRetry(currentAttempt: 2))
        XCTAssertFalse(policy.canRetry(currentAttempt: 3))
        XCTAssertFalse(policy.canRetry(currentAttempt: 4))
    }
}
