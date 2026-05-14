import XCTest
@testable import DreamovaRemoteConfigCore

final class RemoteConfigObservabilityTests: XCTestCase {
    func testNoopRecorderDoesNotCrashOnRecord() {
        let recorder = NoopRemoteConfigMetricsRecorder()
        recorder.record(RemoteConfigObservedEvent(
            name: "remote_config_fetch_start",
            parameters: ["scope": .string("did")]
        ))
    }

    func testEventValueEqualityAcrossCases() {
        XCTAssertEqual(RemoteConfigEventValue.string("x"), .string("x"))
        XCTAssertEqual(RemoteConfigEventValue.int(1), .int(1))
        XCTAssertEqual(RemoteConfigEventValue.double(1.5), .double(1.5))
        XCTAssertEqual(RemoteConfigEventValue.bool(true), .bool(true))
        XCTAssertNotEqual(RemoteConfigEventValue.int(1), .double(1))
    }
}
