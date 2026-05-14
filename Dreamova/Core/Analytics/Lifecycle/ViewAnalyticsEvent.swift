import Foundation

/// Screen-level analytics events emitted by `AnalyticsScreenTrackable`.
///
/// The envelope's `screen_name` / `referrer_screen` fields already encode
/// the current and previous screen, so `view_appear` has no parameters of
/// its own. `view_disappear` carries the time the user spent on the screen.
nonisolated enum ViewAnalyticsEvent: Trackable {
    case viewAppear
    case viewDisappear(viewedDurationMs: Int)

    var name: String {
        switch self {
        case .viewAppear: return "view_appear"
        case .viewDisappear: return "view_disappear"
        }
    }

    var parameters: [String: AnalyticsValue] {
        switch self {
        case .viewAppear:
            return [:]
        case let .viewDisappear(durationMs):
            return ["viewed_duration_ms": .int(durationMs)]
        }
    }
}
