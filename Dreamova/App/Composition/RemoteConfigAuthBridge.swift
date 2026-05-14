import Foundation

/// Wires the Remote Config SDK to the `AuthRepository` lifecycle.
///
/// Responsibilities (spec §4.3 / §7.3):
///
/// 1. Owns the "cold-start fetch decision". The very first `.sessionReady`
///    transition **or** the explicit `kickOffColdStartIfStillSignedOut()`
///    call issues exactly one `.appLaunch` refresh — never both.
/// 2. After cold start, subsequent `.sessionReady` transitions issue
///    `.loginSuccess` refreshes; `.signedOut` transitions only call
///    `setUserID(nil)` without scheduling a new fetch (the next DID-only
///    refresh happens on the following cold start).
///
/// The bridge holds itself for the lifetime of the scene that owns it; on
/// `deinit` the notification observer is detached.
@MainActor
final class RemoteConfigAuthBridge {
    private let repository: AuthRepositoryType
    private let client: RemoteConfigClientType
    private var observer: NSObjectProtocol?
    private var hasIssuedColdStartFetch: Bool = false

    init(
        repository: AuthRepositoryType,
        client: RemoteConfigClientType = RemoteConfigClient.shared
    ) {
        self.repository = repository
        self.client = client
        observer = NotificationCenter.default.addObserver(
            forName: .authStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                self?.handleStateChange(notification: notification)
            }
        }
    }

    deinit {
        if let observer = observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    /// Called by the scene after `restoreSessionIfAvailable()` finishes. If
    /// the bridge has not yet fired the cold-start fetch (because the auth
    /// state machine never reached `.sessionReady`), kick off a DID-only
    /// `.appLaunch` fetch now.
    func kickOffColdStartIfStillSignedOut() {
        guard !hasIssuedColdStartFetch else { return }
        hasIssuedColdStartFetch = true
        let client = client
        Task { await client.refresh(trigger: .appLaunch) }
    }

    private func handleStateChange(notification: Notification) {
        guard let state = notification.userInfo?[AuthNotificationKey.state] as? AuthState else {
            return
        }
        switch state {
        case let .sessionReady(session):
            client.setUserID(session.userID)
            let client = client
            if hasIssuedColdStartFetch {
                Task { await client.refresh(trigger: .loginSuccess) }
            } else {
                hasIssuedColdStartFetch = true
                Task { await client.refresh(trigger: .appLaunch) }
            }
        case .signedOut:
            client.setUserID(nil)
        case .authenticating, .firebaseAuthed, .sessionExchanging, .failed:
            break
        }
    }
}
