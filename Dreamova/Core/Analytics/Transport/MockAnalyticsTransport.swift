import Foundation

/// The one and only file replaced when swapping to a real backend.
///
/// Simulates a real `POST /v1/events:batch` round-trip without performing
/// any network IO. Failure injection is driven by `AnalyticsRuntimeFlags`
/// so demo runs can deterministically exercise retry, persistence, and
/// rate-limit code paths.
///
/// Replacement contract: producing a `HTTPAnalyticsTransport` that conforms
/// to `AnalyticsTransportType` and surfaces the same four
/// `AnalyticsTransportError` cases is sufficient. No other Core or feature
/// code should change.
nonisolated final class MockAnalyticsTransport: AnalyticsTransportType, @unchecked Sendable {
    private let baseDelayNanoseconds: UInt64
    private let jitterDelayNanoseconds: UInt64
    private let networkErrorRate: Double
    private let serverErrorRate: Double
    private let rateLimitedEveryN: Int

    private let counterLock = NSLock()
    private var batchCounter: Int = 0

    init(
        baseDelayNanoseconds: UInt64 = AnalyticsRuntimeFlags.mockBaseDelayNanoseconds,
        jitterDelayNanoseconds: UInt64 = AnalyticsRuntimeFlags.mockJitterDelayNanoseconds,
        networkErrorRate: Double = AnalyticsRuntimeFlags.mockNetworkErrorRate,
        serverErrorRate: Double = AnalyticsRuntimeFlags.mockServerErrorRate,
        rateLimitedEveryN: Int = AnalyticsRuntimeFlags.mockRateLimitedEveryN
    ) {
        self.baseDelayNanoseconds = baseDelayNanoseconds
        self.jitterDelayNanoseconds = jitterDelayNanoseconds
        self.networkErrorRate = networkErrorRate
        self.serverErrorRate = serverErrorRate
        self.rateLimitedEveryN = rateLimitedEveryN
    }

    func upload(_ batch: AnalyticsBatch) async throws {
        let delay = baseDelayNanoseconds + UInt64.random(in: 0...max(jitterDelayNanoseconds, 1))
        try? await Task.sleep(nanoseconds: delay)

        let index = nextIndex()

        if rateLimitedEveryN > 0, index % rateLimitedEveryN == 0 {
            throw AnalyticsTransportError.rateLimited(retryAfter: 1.0)
        }
        if networkErrorRate > 0, Double.random(in: 0...1) < networkErrorRate {
            throw AnalyticsTransportError.network
        }
        if serverErrorRate > 0, Double.random(in: 0...1) < serverErrorRate {
            throw AnalyticsTransportError.serverFailure(code: 500)
        }

        // Simulated success: silently accept the batch.
        _ = batch
    }

    private func nextIndex() -> Int {
        counterLock.lock(); defer { counterLock.unlock() }
        batchCounter &+= 1
        return batchCounter
    }
}
