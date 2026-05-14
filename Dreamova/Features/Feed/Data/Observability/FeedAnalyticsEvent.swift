import Foundation

/// Feed-domain analytics event catalogue.
///
/// Carries the same logical events the legacy `FeedMetricEvent` did, plus
/// `Trackable` conformance so they can flow through `AnalyticsClient`. Event
/// names use the `feed_*` prefix to match the spec §5.3/§5.4 schema.
nonisolated enum FeedAnalyticsEvent: Trackable {
    case firstPageLoaded(duration: TimeInterval, itemCount: Int, requestID: String)
    case firstPageCacheHydrated(tab: String, itemCount: Int, cacheAge: TimeInterval)
    case loadMoreCompleted(duration: TimeInterval, itemCount: Int, requestID: String)
    case requestRetried(requestID: String, reason: String, attempt: Int, delay: TimeInterval)
    case requestDropped(requestID: String, reason: String)
    case mediaImageLoaded(itemID: String, duration: TimeInterval, succeeded: Bool)
    case mediaVideoStarted(itemID: String)
    case mediaVideoFirstFrame(itemID: String, duration: TimeInterval, succeeded: Bool, reason: String?)
    case itemExposure(itemID: String, tab: String, position: Int, dwellMs: Int)

    var name: String {
        switch self {
        case .firstPageLoaded: return "feed_first_page_loaded"
        case .firstPageCacheHydrated: return "feed_first_page_cache_hydrated"
        case .loadMoreCompleted: return "feed_load_more_completed"
        case .requestRetried: return "feed_request_retried"
        case .requestDropped: return "feed_request_dropped"
        case .mediaImageLoaded: return "feed_media_image_loaded"
        case .mediaVideoStarted: return "feed_media_video_started"
        case .mediaVideoFirstFrame: return "feed_media_video_first_frame"
        case .itemExposure: return "feed_item_exposure"
        }
    }

    var parameters: [String: AnalyticsValue] {
        switch self {
        case let .firstPageLoaded(duration, itemCount, requestID):
            return [
                "duration_ms": .int(Int(duration * 1000)),
                "item_count": .int(itemCount),
                "request_id": .string(requestID)
            ]
        case let .firstPageCacheHydrated(tab, itemCount, cacheAge):
            return [
                "tab": .string(tab),
                "item_count": .int(itemCount),
                "cache_age_ms": .int(Int(cacheAge * 1000))
            ]
        case let .loadMoreCompleted(duration, itemCount, requestID):
            return [
                "duration_ms": .int(Int(duration * 1000)),
                "item_count": .int(itemCount),
                "request_id": .string(requestID)
            ]
        case let .requestRetried(requestID, reason, attempt, delay):
            return [
                "request_id": .string(requestID),
                "reason": .string(reason),
                "attempt": .int(attempt),
                "delay_ms": .int(Int(delay * 1000))
            ]
        case let .requestDropped(requestID, reason):
            return [
                "request_id": .string(requestID),
                "reason": .string(reason)
            ]
        case let .mediaImageLoaded(itemID, duration, succeeded):
            return [
                "item_id": .string(itemID),
                "duration_ms": .int(Int(duration * 1000)),
                "succeeded": .bool(succeeded)
            ]
        case let .mediaVideoStarted(itemID):
            return [
                "item_id": .string(itemID)
            ]
        case let .mediaVideoFirstFrame(itemID, duration, succeeded, reason):
            var values: [String: AnalyticsValue] = [
                "item_id": .string(itemID),
                "duration_ms": .int(Int(duration * 1000)),
                "succeeded": .bool(succeeded)
            ]
            if let reason = reason {
                values["reason"] = .string(reason)
            }
            return values
        case let .itemExposure(itemID, tab, position, dwellMs):
            return [
                "item_id": .string(itemID),
                "tab": .string(tab),
                "position": .int(position),
                "dwell_ms": .int(dwellMs)
            ]
        }
    }
}
