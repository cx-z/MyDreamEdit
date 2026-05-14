import Foundation

/// Default recorder used until the App composition root installs the real
/// bridge. Drops every event silently.
nonisolated final class NoopRemoteConfigMetricsRecorder: RemoteConfigMetricsRecorderType, @unchecked Sendable {
    func record(_ event: RemoteConfigObservedEvent) { }
}
