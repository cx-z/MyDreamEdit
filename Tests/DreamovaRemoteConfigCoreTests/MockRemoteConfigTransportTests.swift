import XCTest
@testable import DreamovaRemoteConfigCore

final class MockRemoteConfigTransportTests: XCTestCase {
    func testReturnsConfiguredDIDBundle() async throws {
        let response = try await MockRemoteConfigTransport(
            didValues: ["flag": .bool(true)],
            uidValues: ["welcome_bonus": .int(10)],
            failureMode: .none,
            simulatedDelayNanoseconds: 0
        ).fetch(.demoRequest(userID: "alice"))
        XCTAssertEqual(response.did.values["flag"], .bool(true))
        XCTAssertEqual(response.uid?.values["welcome_bonus"], .int(10))
    }

    func testReturnsNilUIDWhenRequestHasNoUserID() async throws {
        let response = try await MockRemoteConfigTransport(
            didValues: ["a": .int(1)],
            uidValues: ["b": .int(2)],
            failureMode: .none,
            simulatedDelayNanoseconds: 0
        ).fetch(.demoRequest(userID: nil))
        XCTAssertNotNil(response.did)
        XCTAssertNil(response.uid)
    }

    func testFailureModeNetworkThrows() async {
        let transport = MockRemoteConfigTransport(
            didValues: [:],
            uidValues: [:],
            failureMode: .network,
            simulatedDelayNanoseconds: 0
        )
        do {
            _ = try await transport.fetch(.demoRequest(userID: nil))
            XCTFail("expected network error")
        } catch let error as RemoteConfigTransportError {
            XCTAssertEqual(error, .network)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }
}

private extension RemoteConfigFetchRequest {
    static func demoRequest(userID: String?) -> RemoteConfigFetchRequest {
        RemoteConfigFetchRequest(
            did: "device-123",
            userID: userID,
            appVersion: "1.0",
            buildNumber: "1",
            os: "iOS 18.0",
            locale: "en_US",
            knownKeys: ["flag"],
            didActiveVersion: nil,
            uidActiveVersion: nil
        )
    }
}
