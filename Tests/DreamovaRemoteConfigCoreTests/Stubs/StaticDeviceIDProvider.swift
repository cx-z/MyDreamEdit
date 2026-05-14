import Foundation
@testable import DreamovaRemoteConfigCore

final class StaticDeviceIDProvider: RemoteConfigDeviceIDProviderType, @unchecked Sendable {
    let deviceID: String
    init(deviceID: String = "test-device-id") {
        self.deviceID = deviceID
    }
    func currentDeviceID() -> String { deviceID }
}
