import Foundation

/// Decides whether a given event should be admitted to the pipeline.
///
/// Sampling runs at the very front of the pipeline; dropped events are not
/// enqueued, persisted, mirrored, or logged. Implementations must be thread-safe.
nonisolated protocol AnalyticsSamplerType: AnyObject, Sendable {
    func shouldSample(eventName: String) -> Bool
}
