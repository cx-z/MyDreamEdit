import Foundation
import CoreGraphics

enum FeedRuntimeFlags {
    static var enableWeakNetworkDegradation: Bool {
        boolValue(for: "DREAMOVA_WEAK_NETWORK_DEGRADE", default: true)
    }

    static var disableVideoAutoplayOnWeakNetwork: Bool {
        boolValue(for: "DREAMOVA_DISABLE_AUTOPLAY_ON_WEAK_NETWORK", default: true)
    }

    static var normalPrefetchWindowSize: Int {
        intValue(for: "DREAMOVA_PREFETCH_WINDOW_NORMAL", default: 8, min: 1, max: 20)
    }

    static var weakNetworkPrefetchWindowSize: Int {
        intValue(for: "DREAMOVA_PREFETCH_WINDOW_WEAK", default: 3, min: 0, max: 12)
    }

    static var autoplayVisibleRatioThreshold: CGFloat {
        CGFloat(doubleValue(for: "DREAMOVA_AUTOPLAY_VISIBLE_RATIO", default: 0.6, min: 0.2, max: 0.95))
    }

    static var bootstrapCacheTTLSeconds: TimeInterval {
        doubleValue(for: "DREAMOVA_BOOTSTRAP_CACHE_TTL", default: 600, min: 60, max: 86_400)
    }

    static var videoFirstFrameTimeoutSeconds: TimeInterval {
        doubleValue(for: "DREAMOVA_VIDEO_FIRST_FRAME_TIMEOUT", default: 2.5, min: 0.5, max: 10)
    }

    static var metricsSampleRate: Double {
        doubleValue(for: "DREAMOVA_FEED_METRIC_SAMPLE_RATE", default: 1, min: 0, max: 1)
    }

    private static func boolValue(for key: String, default defaultValue: Bool) -> Bool {
        guard let raw = ProcessInfo.processInfo.environment[key]?.lowercased() else {
            return defaultValue
        }
        switch raw {
        case "1", "true", "yes", "on":
            return true
        case "0", "false", "no", "off":
            return false
        default:
            return defaultValue
        }
    }

    private static func intValue(for key: String, default defaultValue: Int, min minValue: Int, max maxValue: Int) -> Int {
        guard let raw = ProcessInfo.processInfo.environment[key], let parsed = Int(raw) else {
            return defaultValue
        }
        return min(max(parsed, minValue), maxValue)
    }

    private static func doubleValue(
        for key: String,
        default defaultValue: Double,
        min minValue: Double,
        max maxValue: Double
    ) -> Double {
        guard let raw = ProcessInfo.processInfo.environment[key], let parsed = Double(raw) else {
            return defaultValue
        }
        return min(max(parsed, minValue), maxValue)
    }
}
