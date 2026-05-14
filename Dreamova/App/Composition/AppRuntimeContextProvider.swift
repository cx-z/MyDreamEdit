import Foundation

/// Contributes process-level runtime flags into every envelope's
/// `runtime_flags` dictionary, so backend dashboards can split metrics by
/// the feature flags that were active at the time of the event.
nonisolated final class AppRuntimeContextProvider: AnalyticsContextProviderType, @unchecked Sendable {
    private let environment: AppEnvironment

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    func currentContext() -> [String: AnalyticsValue] {
        [
            "runtime_flag_weak_network_degrade": .bool(FeedRuntimeFlags.enableWeakNetworkDegradation),
            "runtime_flag_autoplay_disable_weak_network": .bool(FeedRuntimeFlags.disableVideoAutoplayOnWeakNetwork)
        ]
    }
}
