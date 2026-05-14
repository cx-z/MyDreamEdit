import Foundation

/// Pure-function exponential-backoff policy with optional `Retry-After` override.
nonisolated struct AnalyticsRetryPolicy: Sendable {
    /// Maximum number of retries before a batch is moved to the dead-letter log.
    let maxRetries: Int
    /// Base delay (in seconds) used in the exponential formula.
    let baseDelay: TimeInterval
    /// Hard ceiling on a single retry delay (in seconds).
    let maxDelay: TimeInterval
    /// Jitter fraction applied symmetrically; e.g. `0.2` -> `[-20%, +20%]`.
    let jitterFraction: Double

    static let `default` = AnalyticsRetryPolicy(
        maxRetries: 6,
        baseDelay: 0.5,
        maxDelay: 30,
        jitterFraction: 0.2
    )

    /// Compute the delay before retrying.
    ///
    /// - Parameters:
    ///   - attempt: zero-based retry index. `0` is the first retry after the
    ///     initial attempt.
    ///   - retryAfter: server-provided hint (e.g. `Retry-After` header). When
    ///     non-nil it overrides the computed delay verbatim.
    func nextDelay(attempt: Int, retryAfter: TimeInterval? = nil) -> TimeInterval {
        if let retryAfter = retryAfter, retryAfter > 0 {
            return retryAfter
        }
        let exponential = baseDelay * pow(2.0, Double(attempt))
        let capped = Swift.min(exponential, maxDelay)
        guard jitterFraction > 0 else { return capped }
        let jitter = Double.random(in: -jitterFraction...jitterFraction)
        return Swift.max(0, capped * (1 + jitter))
    }

    /// Whether one more retry is allowed after this attempt count.
    func canRetry(currentAttempt: Int) -> Bool {
        currentAttempt < maxRetries
    }
}
