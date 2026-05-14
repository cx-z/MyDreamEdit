import Foundation

struct AppDependencyContainer {
    let environment: AppEnvironment
    private let feedEditMockEngine = FeedEditMockEngine()
    private let authRepositoryInstance: AuthRepositoryType

    init(environment: AppEnvironment = .live) {
        self.environment = environment
        self.authRepositoryInstance = AuthRepository(
            firebase: MockFirebaseAuthService(),
            exchange: MockAuthTokenExchangeAPI(),
            emailBroker: MockAuthOTPBrokerAPI(),
            secureStore: UserDefaultsAuthSecureStore(),
            metrics: AuthMetricsRecorder.shared
        )
    }

    func makeFeedRepository() -> FeedRepositoryType {
        FeedRepository(api: FeedAPIProvider.makeDefault(environment: environment))
    }

    func makeCommentRepository() -> CommentRepositoryType {
        CommentRepository(api: MockCommentAPI())
    }

    func makeFeedEditRepository() -> FeedEditRepositoryType {
        FeedEditRepository(
            sessionAPI: MockFeedEditSessionAPI(engine: feedEditMockEngine),
            previewAPI: MockFeedEditPreviewAPI(engine: feedEditMockEngine),
            renderAPI: MockFeedEditRenderAPI(engine: feedEditMockEngine)
        )
    }

    func makeAuthRepository() -> AuthRepositoryType {
        authRepositoryInstance
    }

    /// Wires the analytics pipeline (mock transport, context providers, and
    /// the auth-state bridge). Returns the bridge so the caller can retain
    /// it for the lifetime of the scene; without retention the
    /// NotificationCenter observer would be deinitialised immediately.
    ///
    /// To switch to a real backend later: replace the `MockAnalyticsTransport`
    /// initialiser with an `HTTPAnalyticsTransport` (or Firebase wrapper)
    /// that satisfies `AnalyticsTransportType`. Nothing else in this file or
    /// the rest of the App changes.
    @MainActor
    func installAnalyticsPipeline() -> AnalyticsAuthBridge {
        AnalyticsClient.shared.install(transport: MockAnalyticsTransport())
        AnalyticsClient.shared.register(
            contextProvider: AppRuntimeContextProvider(environment: environment)
        )
        AnalyticsClient.shared.register(
            contextProvider: FeedAnalyticsContextProvider(
                evaluator: FeedNetworkExperienceEvaluator.shared
            )
        )
        return AnalyticsAuthBridge(repository: authRepositoryInstance)
    }

    /// Wires the Remote Config SDK (device-ID provider, mock transport,
    /// metrics bridge, auth bridge). Returns the auth bridge so the caller
    /// can retain it for the lifetime of the scene; without retention the
    /// NotificationCenter observer would be deinitialised immediately.
    ///
    /// To switch to a real backend later: replace `MockRemoteConfigTransport()`
    /// with an `HTTPRemoteConfigTransport` (or equivalent) that satisfies
    /// `RemoteConfigTransportType`. Nothing else in this file or the rest of
    /// the App changes.
    @MainActor
    func installRemoteConfigPipeline() -> RemoteConfigAuthBridge {
        RemoteConfigClient.shared.installDeviceIDProvider(IDFVDeviceIDProvider())
        RemoteConfigClient.shared.install(transport: MockRemoteConfigTransport())
        RemoteConfigClient.shared.install(metrics: RemoteConfigMetricsBridge())
        return RemoteConfigAuthBridge(repository: authRepositoryInstance)
    }
}
