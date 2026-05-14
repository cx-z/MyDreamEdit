import Foundation

/// Process-level configuration knobs for the analytics SDK.
///
/// Mirrors the style of `FeedRuntimeFlags`: every value has a default and
/// a clamped valid range, sourced from environment variables so the demo
/// can be reconfigured without recompiling.
nonisolated enum AnalyticsRuntimeFlags {
    // MARK: Mock transport behaviour

    /// Probability (`0...1`) that a mock upload throws `.network`.
    static var mockNetworkErrorRate: Double {
        doubleValue(for: "DREAMOVA_ANALYTICS_MOCK_NETWORK_ERROR_RATE", default: 0, min: 0, max: 1)
    }

    /// Probability (`0...1`) that a mock upload throws `.serverFailure(500)`.
    static var mockServerErrorRate: Double {
        doubleValue(for: "DREAMOVA_ANALYTICS_MOCK_SERVER_ERROR_RATE", default: 0, min: 0, max: 1)
    }

    /// Every Nth mock batch is rate-limited. `0` disables the injection.
    static var mockRateLimitedEveryN: Int {
        intValue(for: "DREAMOVA_ANALYTICS_MOCK_RATE_LIMIT_EVERY", default: 0, min: 0, max: 1_000)
    }

    /// Base delay added to every mock upload, in nanoseconds.
    static var mockBaseDelayNanoseconds: UInt64 {
        let ms = intValue(for: "DREAMOVA_ANALYTICS_MOCK_BASE_DELAY_MS", default: 80, min: 0, max: 5_000)
        return UInt64(ms) * 1_000_000
    }

    /// Maximum random jitter added on top of the base delay, in nanoseconds.
    static var mockJitterDelayNanoseconds: UInt64 {
        let ms = intValue(for: "DREAMOVA_ANALYTICS_MOCK_JITTER_DELAY_MS", default: 120, min: 0, max: 5_000)
        return UInt64(ms) * 1_000_000
    }

    // MARK: Debug mirror

    /// Whether to mirror every accepted envelope to a JSONL debug file.
    static var debugMirrorFileEnabled: Bool {
        boolValue(for: "DREAMOVA_ANALYTICS_DEBUG_MIRROR_FILE", default: false)
    }

    // MARK: Helpers (mirror `FeedRuntimeFlags`)

    private static func boolValue(for key: String, default defaultValue: Bool) -> Bool {
        guard let raw = ProcessInfo.processInfo.environment[key]?.lowercased() else {
            return defaultValue
        }
        switch raw {
        case "1", "true", "yes", "on": return true
        case "0", "false", "no", "off": return false
        default: return defaultValue
        }
    }

    private static func intValue(for key: String, default defaultValue: Int, min minValue: Int, max maxValue: Int) -> Int {
        guard let raw = ProcessInfo.processInfo.environment[key], let parsed = Int(raw) else {
            return defaultValue
        }
        return min(max(parsed, minValue), maxValue)
    }

    private static func doubleValue(for key: String, default defaultValue: Double, min minValue: Double, max maxValue: Double) -> Double {
        guard let raw = ProcessInfo.processInfo.environment[key], let parsed = Double(raw) else {
            return defaultValue
        }
        return min(max(parsed, minValue), maxValue)
    }
}
