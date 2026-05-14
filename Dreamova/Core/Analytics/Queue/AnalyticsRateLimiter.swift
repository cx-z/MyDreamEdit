import Foundation

/// Sliding-window failure detector that pauses the pipeline when failures spike.
///
/// Five failures within a 60 second window trigger a 30 second pause. This
/// mirrors the limit/recovery semantics already used by `FeedAPI`-level retry
/// in the project, so the analytics pipeline degrades the same way the rest
/// of the app does.
actor AnalyticsRateLimiter {
    private let windowSeconds: TimeInterval
    private let failureThreshold: Int
    private let pauseSeconds: TimeInterval
    private let clock: @Sendable () -> Date

    private var failureTimestamps: [Date] = []
    private var pauseUntil: Date?

    init(
        windowSeconds: TimeInterval = 60,
        failureThreshold: Int = 5,
        pauseSeconds: TimeInterval = 30,
        clock: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.windowSeconds = windowSeconds
        self.failureThreshold = failureThreshold
        self.pauseSeconds = pauseSeconds
        self.clock = clock
    }

    /// Record a failed upload. If the threshold is crossed, the pipeline is
    /// paused for `pauseSeconds`.
    func recordFailure() {
        let now = clock()
        failureTimestamps.append(now)
        pruneOldFailures(now: now)
        if failureTimestamps.count >= failureThreshold {
            pauseUntil = now.addingTimeInterval(pauseSeconds)
            failureTimestamps.removeAll()
        }
    }

    /// Clear failure history. Called after a successful upload.
    func recordSuccess() {
        failureTimestamps.removeAll()
        pauseUntil = nil
    }

    /// Returns how long the caller must wait before the next upload attempt.
    /// `0` means uploads are currently allowed.
    func pauseRemaining() -> TimeInterval {
        guard let until = pauseUntil else { return 0 }
        let remaining = until.timeIntervalSince(clock())
        if remaining <= 0 {
            pauseUntil = nil
            return 0
        }
        return remaining
    }

    private func pruneOldFailures(now: Date) {
        let cutoff = now.addingTimeInterval(-windowSeconds)
        failureTimestamps.removeAll { $0 < cutoff }
    }
}
