import Foundation

/// Per-spec §7.4: up to 3 retries, 2s/4s/8s schedule, additive 0..1s jitter.
nonisolated struct RemoteConfigRetryPolicy: Sendable {
    let maxRetries: Int
    let baseDelay: TimeInterval
    let jitterFraction: Double

    static let `default` = RemoteConfigRetryPolicy(
        maxRetries: 3,
        baseDelay: 2,
        jitterFraction: 0.5
    )

    /// `attempt = 0` is the first retry after the initial failure.
    /// The result is `base * 2^attempt + uniform(0, jitterFraction*base*2^attempt)`.
    func nextDelay(attempt: Int) -> TimeInterval {
        let exponential = baseDelay * pow(2.0, Double(attempt))
        guard jitterFraction > 0 else { return exponential }
        let jitter = Double.random(in: 0...(exponential * jitterFraction))
        return exponential + jitter
    }

    func canRetry(currentAttempt: Int) -> Bool {
        currentAttempt < maxRetries
    }
}
