import Foundation

/// Thin facade that forwards Feed-domain events into the unified analytics
/// pipeline. Kept as a separate type (instead of letting call sites depend
/// on `AnalyticsClient` directly) so that:
///
/// 1. Existing call sites compile unchanged after the migration.
/// 2. The Feed feature owns the event vocabulary; Core/Analytics never sees
///    `FeedAnalyticsEvent`.
/// 3. Tests can swap `FeedMetricsRecorder` for a stub without touching the
///    SDK singleton.
nonisolated final class FeedMetricsRecorder: @unchecked Sendable {
    static let shared = FeedMetricsRecorder()

    private let client: AnalyticsClientType

    init(client: AnalyticsClientType = AnalyticsClient.shared) {
        self.client = client
    }

    func record(_ event: FeedAnalyticsEvent) {
        client.track(event)
    }
}
