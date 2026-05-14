import Foundation
import UIKit

/// Production `did` provider. Reads `UIDevice.current.identifierForVendor`
/// once and caches the result. An empty or `nil` IDFV (rare; can happen on a
/// freshly restored device before its first unlock) falls back to a stable
/// UUID stored in `UserDefaults` so outbound fetches still carry a `did`.
///
/// This file is excluded from `DreamovaRemoteConfigCore` in `Package.swift`
/// because `swift test` runs on macOS and `UIKit` is only available on iOS;
/// it builds as part of the iOS app target.
nonisolated final class IDFVDeviceIDProvider: RemoteConfigDeviceIDProviderType, @unchecked Sendable {
    private let fallbackKey = "com.dreamova.remoteconfig.idfv_fallback_did"
    private let cacheLock = OSAllocatedUnfairLock<String?>(initialState: nil)

    func currentDeviceID() -> String {
        if let cached = cacheLock.withLock({ $0 }) {
            return cached
        }
        let resolved: String
        if let idfv = UIDevice.current.identifierForVendor?.uuidString, !idfv.isEmpty {
            resolved = idfv
        } else {
            let defaults = UserDefaults.standard
            if let fallback = defaults.string(forKey: fallbackKey) {
                resolved = fallback
            } else {
                let fresh = UUID().uuidString
                defaults.set(fresh, forKey: fallbackKey)
                resolved = fresh
            }
        }
        cacheLock.withLock { $0 = resolved }
        return resolved
    }
}
