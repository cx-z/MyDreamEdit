import Foundation

/// The single replacement point that switches between mock and real backends.
///
/// Implementations must throw only `AnalyticsTransportError`; mapping any
/// transport-specific error type onto one of those four cases is the
/// implementation's responsibility.
nonisolated protocol AnalyticsTransportType: Sendable {
    func upload(_ batch: AnalyticsBatch) async throws
}
