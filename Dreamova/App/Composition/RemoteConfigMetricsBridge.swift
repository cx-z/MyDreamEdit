import Foundation

/// The single production implementation of `RemoteConfigMetricsRecorderType`.
///
/// Maps the SDK-local `RemoteConfigObservedEvent` shape into a `Trackable`
/// and forwards it to `AnalyticsClient.shared.track(_:)`. This file is the
/// **only** place in the codebase that imports both Core SDKs at once — the
/// bridge exists specifically so `DreamovaRemoteConfigCore` does not gain a
/// compile-time dependency on `DreamovaAnalyticsCore`.
nonisolated final class RemoteConfigMetricsBridge: RemoteConfigMetricsRecorderType, @unchecked Sendable {
    func record(_ event: RemoteConfigObservedEvent) {
        let mapped = RemoteConfigBridgeEvent(
            name: event.name,
            parameters: event.parameters.mapValues(Self.map(_:))
        )
        AnalyticsClient.shared.track(mapped)
    }

    private static func map(_ value: RemoteConfigEventValue) -> AnalyticsValue {
        switch value {
        case let .string(v): return .string(v)
        case let .int(v):    return .int(v)
        case let .double(v): return .double(v)
        case let .bool(v):   return .bool(v)
        }
    }
}

private struct RemoteConfigBridgeEvent: Trackable, Sendable {
    let name: String
    let parameters: [String: AnalyticsValue]
}
