import Foundation

/// Public facade contract for the Remote Config SDK.
///
/// Reads (`value(for:)`) are synchronous and non-blocking. Writes (`refresh`,
/// `setUserID`, `install*`, `bootSynchronously`) are funnelled through the
/// internal pipeline actor.
nonisolated protocol RemoteConfigClientType: AnyObject, Sendable {
    func bootSynchronously()
    func install(transport: RemoteConfigTransportType)
    func install(metrics: RemoteConfigMetricsRecorderType)
    func installDeviceIDProvider(_ provider: RemoteConfigDeviceIDProviderType)
    func value<T>(for key: RemoteConfigKey<T>) -> T
    func refresh(trigger: RemoteConfigFetchTrigger) async
    func setUserID(_ userID: String?)
}
