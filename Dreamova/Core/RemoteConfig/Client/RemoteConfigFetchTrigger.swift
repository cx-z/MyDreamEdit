import Foundation

nonisolated enum RemoteConfigFetchTrigger: String, Sendable {
    case appLaunch = "app_launch"
    case loginSuccess = "login_success"
    case manualRefresh = "manual_refresh"
}
