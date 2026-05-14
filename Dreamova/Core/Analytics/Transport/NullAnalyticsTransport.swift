import Foundation

/// Discards any uploaded batch. Used as the default transport before the
/// composition root has called `install(transport:)`, so calls to
/// `AnalyticsClient.track(_:)` before bootstrap are safe no-ops at the
/// transport layer (the event is still queued and persisted, and gets
/// uploaded as soon as a real transport is installed).
nonisolated struct NullAnalyticsTransport: AnalyticsTransportType {
    func upload(_ batch: AnalyticsBatch) async throws {
        _ = batch
    }
}
