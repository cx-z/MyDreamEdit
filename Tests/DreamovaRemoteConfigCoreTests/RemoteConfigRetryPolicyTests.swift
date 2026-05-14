import XCTest
@testable import DreamovaRemoteConfigCore

final class RemoteConfigRetryPolicyTests: XCTestCase {
    func testScheduleHonoursBaseAndExponentialGrowth() {
        let policy = RemoteConfigRetryPolicy(maxRetries: 3, baseDelay: 2, jitterFraction: 0)
        XCTAssertEqual(policy.nextDelay(attempt: 0), 2, accuracy: 1e-6)
        XCTAssertEqual(policy.nextDelay(attempt: 1), 4, accuracy: 1e-6)
        XCTAssertEqual(policy.nextDelay(attempt: 2), 8, accuracy: 1e-6)
    }

    func testCanRetryHonoursMax() {
        let policy = RemoteConfigRetryPolicy(maxRetries: 3, baseDelay: 1, jitterFraction: 0)
        XCTAssertTrue(policy.canRetry(currentAttempt: 0))
        XCTAssertTrue(policy.canRetry(currentAttempt: 2))
        XCTAssertFalse(policy.canRetry(currentAttempt: 3))
    }

    func testJitterStaysInBand() {
        let policy = RemoteConfigRetryPolicy(maxRetries: 3, baseDelay: 1, jitterFraction: 0.5)
        for _ in 0..<200 {
            let delay = policy.nextDelay(attempt: 0)
            XCTAssertGreaterThanOrEqual(delay, 1.0 - 1e-9)
            XCTAssertLessThanOrEqual(delay, 2.0 + 1e-9)
        }
    }
}
