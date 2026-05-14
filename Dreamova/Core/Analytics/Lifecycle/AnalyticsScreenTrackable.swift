import Foundation
import UIKit
import ObjectiveC.runtime

/// Opt-in protocol for view controllers that contribute to the screen-tracking pipeline.
///
/// Adopters declare a stable `analyticsScreenName` and call
/// `trackScreenAppear()` / `trackScreenDisappear()` from `viewDidAppear` /
/// `viewDidDisappear`. The default implementations update
/// `AnalyticsScreenTracker.shared` so the envelope's `screen_name` / `referrer_screen`
/// fields stay accurate, and emit the `view_appear` / `view_disappear`
/// events with an accurate viewing duration.
///
/// > **Why not swizzling?** Method swizzling would obscure call ordering
/// > and complicate test setup. The explicit opt-in mirrors how
/// > `FeedMetricsRecorder` was integrated.
@MainActor
protocol AnalyticsScreenTrackable: UIViewController {
    var analyticsScreenName: String { get }
}

@MainActor
extension AnalyticsScreenTrackable {
    /// Call from `viewDidAppear`.
    func trackScreenAppear() {
        AnalyticsScreenTracker.shared.setScreen(analyticsScreenName)
        objc_setAssociatedObject(
            self,
            &AnalyticsScreenTrackableKeys.appearedAt,
            Date(),
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
        AnalyticsClient.shared.track(ViewAnalyticsEvent.viewAppear)
    }

    /// Call from `viewDidDisappear`.
    func trackScreenDisappear() {
        let appearedAt = objc_getAssociatedObject(self, &AnalyticsScreenTrackableKeys.appearedAt) as? Date
        objc_setAssociatedObject(
            self,
            &AnalyticsScreenTrackableKeys.appearedAt,
            nil,
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
        let durationMs: Int
        if let appearedAt = appearedAt {
            durationMs = Int(Date().timeIntervalSince(appearedAt) * 1000)
        } else {
            durationMs = 0
        }
        AnalyticsClient.shared.track(ViewAnalyticsEvent.viewDisappear(viewedDurationMs: durationMs))
    }
}

private enum AnalyticsScreenTrackableKeys {
    nonisolated(unsafe) static var appearedAt: UInt8 = 0
}
