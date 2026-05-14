import Foundation

nonisolated protocol RemoteConfigMetricsRecorderType: Sendable {
    func record(_ event: RemoteConfigObservedEvent)
}
