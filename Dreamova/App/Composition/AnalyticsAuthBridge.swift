import Foundation

/// Forwards auth-state changes into `AnalyticsClient.setUserID`.
///
/// Subscribing to `authStateDidChange` rather than registering a context
/// provider lets the SDK reflect the new user ID exactly once per
/// transition (instead of re-reading per envelope). The bridge holds
/// itself with a strong reference for the lifetime of the app via the
/// scene that owns it; on `deinit` the notification observer is removed.
@MainActor
final class AnalyticsAuthBridge {
    private let repository: AuthRepositoryType
    private let client: AnalyticsClientType
    private var observer: NSObjectProtocol?

    init(repository: AuthRepositoryType, client: AnalyticsClientType = AnalyticsClient.shared) {
        self.repository = repository
        self.client = client
        client.setUserID(repository.currentSession?.userID)
        // NotificationCenter ships the closure as `@Sendable`, but we
        // pass `queue: .main` so the body is guaranteed to run on the
        // main thread. `assumeIsolated` makes that contract explicit so
        // the compiler can let us touch MainActor-isolated state safely.
        observer = NotificationCenter.default.addObserver(
            forName: .authStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self = self else { return }
                self.client.setUserID(self.repository.currentSession?.userID)
            }
        }
    }

    deinit {
        if let observer = observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}
