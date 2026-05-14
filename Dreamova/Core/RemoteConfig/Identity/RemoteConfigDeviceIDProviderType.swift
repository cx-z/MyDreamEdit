import Foundation

nonisolated protocol RemoteConfigDeviceIDProviderType: Sendable {
    /// Stable per-device identifier. Implementations should return the same
    /// string across app launches on the same device. Empty string is a
    /// permitted "unknown" value; the pipeline will fall back to a synthetic
    /// UUID stored in `UserDefaults` so requests still have a `did`.
    func currentDeviceID() -> String
}
