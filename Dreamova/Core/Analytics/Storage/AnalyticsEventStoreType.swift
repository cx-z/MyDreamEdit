import Foundation

/// Persistence contract for the analytics queue.
///
/// Implementations must be safe to call concurrently from the SDK pipeline
/// queue. The JSONL on-disk format is an implementation detail; a future
/// SQLCipher or Keychain-backed variant can replace `DiskAnalyticsEventStore`
/// without touching anything above this protocol.
nonisolated protocol AnalyticsEventStoreType: Sendable {
    /// Append a single envelope. If the store is at capacity, the oldest
    /// entries are evicted FIFO and the optional overflow handler is invoked.
    func append(_ envelope: AnalyticsEnvelope) async

    /// Return every envelope currently in the store, oldest first.
    func loadAll() async -> [AnalyticsEnvelope]

    /// Remove every envelope whose `event_id` is in `eventIDs`. No-op for
    /// entries that aren't present.
    func remove(eventIDs: Set<String>) async

    /// Return the current count without loading payloads.
    func count() async -> Int

    /// Set the closure invoked when FIFO eviction occurs. The closure runs
    /// outside any lock; implementations must tolerate re-entrancy.
    func setOverflowHandler(_ handler: (@Sendable (Int) -> Void)?) async
}
