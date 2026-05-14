import Foundation

/// App-lifecycle analytics events emitted by `AnalyticsLifecycleObserver`.
///
/// `launchKind` distinguishes cold launches (process start) from warm launches
/// (foreground after a long background gap). The SDK does not model
/// `app_terminate` because iOS does not provide a reliable hook for it; the
/// backend infers terminations from session boundaries.
nonisolated enum LifecycleAnalyticsEvent: Trackable {
    case appLaunch(kind: LaunchKind)
    case appForeground(warmResume: Bool)
    case appBackground(foregroundDurationMs: Int)
    case perfMemoryWarning(level: Int)

    enum LaunchKind: String, Sendable {
        case cold
        case warm
    }

    var name: String {
        switch self {
        case .appLaunch: return "app_launch"
        case .appForeground: return "app_foreground"
        case .appBackground: return "app_background"
        case .perfMemoryWarning: return "perf_memory_warning"
        }
    }

    var parameters: [String: AnalyticsValue] {
        switch self {
        case let .appLaunch(kind):
            return ["launch_kind": .string(kind.rawValue)]
        case let .appForeground(warmResume):
            return ["warm_resume": .bool(warmResume)]
        case let .appBackground(durationMs):
            return ["foreground_duration_ms": .int(durationMs)]
        case let .perfMemoryWarning(level):
            return ["level": .int(level)]
        }
    }
}
