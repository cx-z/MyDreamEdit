import Foundation

/// Captures the App-process-level fields included in every envelope.
///
/// `env` is sourced from the `DREAMOVA_ENV` environment variable so it can be
/// changed across build configurations without code changes. Demo builds
/// default to `"demo"`.
nonisolated struct AnalyticsAppContext: Sendable {
    let appVersion: String
    let appBuild: String
    let bundleID: String
    let env: String

    static func snapshot(environment: AppEnvironment) -> AnalyticsAppContext {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "0.0.0"
        let build = info?["CFBundleVersion"] as? String ?? "0"
        let bundleID = Bundle.main.bundleIdentifier ?? "unknown"
        let env = environment.value(for: "DREAMOVA_ENV") ?? "demo"
        return AnalyticsAppContext(
            appVersion: version,
            appBuild: build,
            bundleID: bundleID,
            env: env
        )
    }
}
