import Foundation

/// Feed-specific wrapper over `AnalyticsImpressionTracker` that emits
/// `feed_item_exposure` events when an item stays visible at ≥60% for
/// ≥800 ms.
///
/// One tracker per `FeedListViewController` (per tab). Call
/// `update(visibleItems:)` from scroll / layout / playback-update hooks;
/// the underlying tracker dedupes per item ID so over-calling is cheap.
@MainActor
final class FeedImpressionTracker {
    struct VisibleItem {
        let itemID: String
        let tab: String
        let position: Int
        let ratio: Double
    }

    private let recorder: FeedMetricsRecorder
    private let core: AnalyticsImpressionTracker<Payload>

    init(recorder: FeedMetricsRecorder = .shared) {
        self.recorder = recorder
        let forward = recorder
        self.core = AnalyticsImpressionTracker<Payload> { id, dwellMs, payload in
            forward.record(
                .itemExposure(
                    itemID: id,
                    tab: payload.tab,
                    position: payload.position,
                    dwellMs: dwellMs
                )
            )
        }
    }

    func update(visibleItems: [VisibleItem]) {
        let mapped = visibleItems.map { entry in
            AnalyticsImpressionTracker<Payload>.Item(
                id: entry.itemID,
                ratio: entry.ratio,
                payload: Payload(tab: entry.tab, position: entry.position)
            )
        }
        core.update(visibleItems: mapped)
    }

    /// Reset on pull-to-refresh / tab switch so items can re-emit
    /// exposure in the new session.
    func reset() {
        core.resetEmittedRecords()
    }

    struct Payload: Sendable {
        let tab: String
        let position: Int
    }
}
