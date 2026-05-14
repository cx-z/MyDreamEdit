import Foundation

/// In-memory FIFO queue of envelopes awaiting upload.
///
/// Implemented as an `actor` so producers (`AnalyticsClient.track`) and the
/// consumer (the upload loop) can safely run on different executors.
actor AnalyticsEventQueue {
    private var buffer: [AnalyticsEnvelope] = []

    var count: Int { buffer.count }

    var isEmpty: Bool { buffer.isEmpty }

    func enqueue(_ envelope: AnalyticsEnvelope) {
        buffer.append(envelope)
    }

    func enqueue(contentsOf envelopes: [AnalyticsEnvelope]) {
        buffer.append(contentsOf: envelopes)
    }

    /// Removes and returns up to `maxSize` envelopes from the head of the queue.
    func drain(maxSize: Int) -> [AnalyticsEnvelope] {
        guard !buffer.isEmpty else { return [] }
        let take = Swift.min(maxSize, buffer.count)
        let slice = Array(buffer.prefix(take))
        buffer.removeFirst(take)
        return slice
    }

    /// Returns the entire queue without mutating it. Used by the upload loop
    /// when it needs to inspect remaining count without consuming events.
    func snapshot() -> [AnalyticsEnvelope] {
        buffer
    }

    /// Prepends events back to the queue. Used to requeue a batch whose
    /// upload was rejected as retryable.
    func requeueAtFront(_ envelopes: [AnalyticsEnvelope]) {
        buffer.insert(contentsOf: envelopes, at: 0)
    }
}
