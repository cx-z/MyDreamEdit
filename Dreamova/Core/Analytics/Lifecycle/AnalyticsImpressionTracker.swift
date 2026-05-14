import Foundation

/// Generic dwell-based impression detector.
///
/// Call `update(visibleItems:)` whenever the set of currently-visible items
/// (with their visibility ratios) changes — typically from a collection
/// view's scroll callbacks or a periodic tick. The tracker fires `onExpose`
/// exactly once per item ID for the lifetime of the tracker when the item:
///
/// 1. crosses the visibility ratio threshold (default 60%), AND
/// 2. stays above that threshold continuously for the dwell threshold
///    (default 800 ms).
///
/// The tracker is intentionally domain-agnostic. The Feed-specific wrapper
/// (`FeedImpressionTracker`) supplies the threshold, payload assembly, and
/// translation to `feed_item_exposure`.
nonisolated final class AnalyticsImpressionTracker<Payload: Sendable>: @unchecked Sendable {
    struct Item: Sendable {
        let id: String
        let ratio: Double
        let payload: Payload
    }

    private struct Pending {
        let startedAt: Date
        let payload: Payload
    }

    private let lock = NSLock()
    private var pending: [String: Pending] = [:]
    private var emitted: Set<String> = []
    private let ratioThreshold: Double
    private let dwellThreshold: TimeInterval
    private let clock: @Sendable () -> Date
    private let onExpose: @Sendable (_ id: String, _ dwellMs: Int, _ payload: Payload) -> Void

    init(
        ratioThreshold: Double = 0.6,
        dwellThreshold: TimeInterval = 0.8,
        clock: @escaping @Sendable () -> Date = { Date() },
        onExpose: @escaping @Sendable (_ id: String, _ dwellMs: Int, _ payload: Payload) -> Void
    ) {
        self.ratioThreshold = ratioThreshold
        self.dwellThreshold = dwellThreshold
        self.clock = clock
        self.onExpose = onExpose
    }

    /// Replaces the current visibility snapshot. Items not in the new set
    /// (or below the ratio threshold) are treated as no longer visible.
    ///
    /// For each newly-pending item the tracker self-schedules a re-check
    /// `dwellThreshold` seconds later, so callers do not need to drive a
    /// periodic tick — calling `update` on scroll-end (or whenever
    /// visibility actually changes) is sufficient.
    func update(visibleItems: [Item]) {
        let now = clock()
        var dueExposures: [(id: String, dwellMs: Int, payload: Payload)] = []
        var newlyPendingIDs: [String] = []

        lock.lock()
        let stillVisible = Set(visibleItems.filter { $0.ratio >= ratioThreshold }.map(\.id))
        for id in pending.keys where !stillVisible.contains(id) {
            pending.removeValue(forKey: id)
        }
        for entry in visibleItems where entry.ratio >= ratioThreshold {
            if emitted.contains(entry.id) { continue }
            if let existing = pending[entry.id] {
                let elapsed = now.timeIntervalSince(existing.startedAt)
                if elapsed >= dwellThreshold {
                    dueExposures.append((entry.id, Int(elapsed * 1000), existing.payload))
                    emitted.insert(entry.id)
                    pending.removeValue(forKey: entry.id)
                }
            } else {
                pending[entry.id] = Pending(startedAt: now, payload: entry.payload)
                newlyPendingIDs.append(entry.id)
            }
        }
        lock.unlock()

        for exposure in dueExposures {
            onExpose(exposure.id, exposure.dwellMs, exposure.payload)
        }
        for id in newlyPendingIDs {
            scheduleDwellCheck(id: id)
        }
    }

    private func scheduleDwellCheck(id: String) {
        let nanos = UInt64(dwellThreshold * 1_000_000_000)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: nanos)
            self?.fireIfDue(id: id)
        }
    }

    private func fireIfDue(id: String) {
        let now = clock()
        var due: (dwellMs: Int, payload: Payload)?
        lock.lock()
        if !emitted.contains(id), let entry = pending[id] {
            let elapsed = now.timeIntervalSince(entry.startedAt)
            if elapsed >= dwellThreshold {
                due = (Int(elapsed * 1000), entry.payload)
                emitted.insert(id)
                pending.removeValue(forKey: id)
            }
        }
        lock.unlock()
        if let due = due {
            onExpose(id, due.dwellMs, due.payload)
        }
    }

    /// Resets `emitted` (e.g., when the user pulls to refresh and items
    /// should be eligible for a second exposure event in a new session).
    func resetEmittedRecords() {
        lock.lock()
        emitted.removeAll()
        pending.removeAll()
        lock.unlock()
    }
}
