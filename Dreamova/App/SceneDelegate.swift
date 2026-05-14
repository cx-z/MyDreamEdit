import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var analyticsAuthBridge: AnalyticsAuthBridge?
    private var remoteConfigAuthBridge: RemoteConfigAuthBridge?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        let dependencyContainer = AppDependencyContainer()
        analyticsAuthBridge = dependencyContainer.installAnalyticsPipeline()
        let rcBridge = dependencyContainer.installRemoteConfigPipeline()
        remoteConfigAuthBridge = rcBridge
        AnalyticsLifecycleObserver.shared.start()
        let authRepository = dependencyContainer.makeAuthRepository()
        // Restore the persisted session first; if it does NOT promote us
        // into `.sessionReady` (signed-out launch), explicitly kick off the
        // DID-only `.appLaunch` fetch — exactly one of these two paths runs.
        //
        // `AuthRepository.transition(to:)` posts `.authStateDidChange` via
        // `DispatchQueue.main.async`. We use the same primitive here so the
        // kick-off is FIFO-ordered behind any pending state notification: if
        // a session restored, the `.sessionReady` handler runs first and
        // flips `hasIssuedColdStartFetch`, making this call a no-op.
        // Otherwise (signed-out launch) this is the only fetch trigger.
        Task {
            await authRepository.restoreSessionIfAvailable()
            DispatchQueue.main.async { rcBridge.kickOffColdStartIfStillSignedOut() }
        }
        window.rootViewController = MainTabBarController(dependencyContainer: dependencyContainer)
        window.makeKeyAndVisible()
        self.window = window
    }
}
