import Foundation
import UIKit

/// Observes `UIApplication` notifications and translates them into the four
/// lifecycle analytics events (`app_launch`, `app_foreground`,
/// `app_background`, `perf_memory_warning`).
///
/// All notifications observed here are posted on the main thread, so the
/// observer captures `Date()` directly without locking. The first call to
/// `start()` emits the `app_launch` event; subsequent calls are no-ops.
final class AnalyticsLifecycleObserver: @unchecked Sendable {
    static let shared = AnalyticsLifecycleObserver()

    /// Same threshold as `AnalyticsSessionTracker`: gap > 30 min implies a
    /// new logical session and the next foreground counts as a `cold`
    /// launch from the user's perspective.
    static let warmLaunchTimeout: TimeInterval = 30 * 60

    private let client: AnalyticsClientType
    private var hasStarted: Bool = false
    private var foregroundEnteredAt: Date?
    private var backgroundEnteredAt: Date?
    private var hasEmittedLaunch: Bool = false

    init(client: AnalyticsClientType = AnalyticsClient.shared) {
        self.client = client
    }

    /// Begin observing. Idempotent. Expected to be called once during
    /// scene setup, after `AnalyticsClient.install(transport:)` so the
    /// `app_launch` event has a real transport to land in.
    @MainActor
    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        foregroundEnteredAt = Date()

        let center = NotificationCenter.default
        center.addObserver(
            self,
            selector: #selector(handleWillEnterForeground),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
        center.addObserver(
            self,
            selector: #selector(handleDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
        center.addObserver(
            self,
            selector: #selector(handleDidReceiveMemoryWarning),
            name: UIApplication.didReceiveMemoryWarningNotification,
            object: nil
        )

        emitLaunchIfNeeded()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - Selectors

    @objc
    private func handleWillEnterForeground() {
        MainActor.assumeIsolated {
            let now = Date()
            let warm: Bool
            if let backgrounded = backgroundEnteredAt {
                warm = now.timeIntervalSince(backgrounded) < Self.warmLaunchTimeout
            } else {
                warm = true
            }
            foregroundEnteredAt = now
            backgroundEnteredAt = nil
            client.track(LifecycleAnalyticsEvent.appForeground(warmResume: warm))
        }
    }

    @objc
    private func handleDidEnterBackground() {
        MainActor.assumeIsolated {
            let now = Date()
            let durationMs: Int
            if let foregrounded = foregroundEnteredAt {
                durationMs = Int(now.timeIntervalSince(foregrounded) * 1000)
            } else {
                durationMs = 0
            }
            backgroundEnteredAt = now
            foregroundEnteredAt = nil
            client.track(LifecycleAnalyticsEvent.appBackground(foregroundDurationMs: durationMs))
        }
    }

    @objc
    private func handleDidReceiveMemoryWarning() {
        // iOS does not expose memory pressure severity for this notification;
        // record level=1 as a best-effort signal.
        client.track(LifecycleAnalyticsEvent.perfMemoryWarning(level: 1))
    }

    // MARK: - Private

    @MainActor
    private func emitLaunchIfNeeded() {
        guard !hasEmittedLaunch else { return }
        hasEmittedLaunch = true
        client.track(LifecycleAnalyticsEvent.appLaunch(kind: .cold))
    }
}
