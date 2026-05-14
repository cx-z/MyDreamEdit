import Foundation
import UIKit

/// Captures device-level fields included in every envelope.
///
/// `IDFV` is captured once at process start; it is stable for the lifetime of
/// the install. IDFA is intentionally never read.
nonisolated struct AnalyticsDeviceContext: Sendable {
    let deviceID: String?
    let os: String
    let osVersion: String
    let deviceModel: String
    let locale: String
    let timezone: String

    /// Snapshots the device fields once. The implementation reads
    /// `UIDevice.current` which is typed `@MainActor` but documented as
    /// thread-safe; `MainActor.assumeIsolated` lets us call it from the
    /// nonisolated SDK without a runtime hop. The caller is expected to
    /// trigger the first snapshot from the main thread (the App launches
    /// the analytics client from `AppDelegate`, which is `@MainActor`).
    static func snapshot() -> AnalyticsDeviceContext {
        MainActor.assumeIsolated {
            AnalyticsDeviceContext(
                deviceID: UIDevice.current.identifierForVendor?.uuidString,
                os: UIDevice.current.systemName,
                osVersion: UIDevice.current.systemVersion,
                deviceModel: machineModel(),
                locale: Locale.current.identifier,
                timezone: TimeZone.current.identifier
            )
        }
    }

    /// Returns the marketing-style machine model (e.g. `iPhone15,3`).
    /// `UIDevice.current.model` only returns the generic class ("iPhone"),
    /// which is too coarse for analytics segmentation.
    @MainActor
    private static func machineModel() -> String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let mirror = Mirror(reflecting: systemInfo.machine)
        let identifier = mirror.children.reduce(into: "") { result, element in
            guard let value = element.value as? Int8, value != 0 else { return }
            result.append(String(UnicodeScalar(UInt8(value))))
        }
        return identifier.isEmpty ? UIDevice.current.model : identifier
    }
}
