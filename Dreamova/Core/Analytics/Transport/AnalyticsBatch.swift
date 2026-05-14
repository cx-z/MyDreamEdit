import Foundation

/// A bundle of envelopes uploaded together.
///
/// `batchID` is opaque to the SDK but useful for backend-side deduplication
/// and trace correlation.
nonisolated struct AnalyticsBatch: Codable, Sendable, Equatable {
    let batchID: String
    let createdAt: Date
    let events: [AnalyticsEnvelope]
}
