import XCTest
@testable import DreamovaRemoteConfigCore

final class RemoteConfigDebugMirrorTests: XCTestCase {
    func testRingBufferKeepsLatestEntriesOnly() {
        let mirror = RemoteConfigDebugMirror(capacity: 3)
        for i in 0..<5 {
            mirror.record(RemoteConfigDebugMirror.Entry(
                trigger: "app_launch",
                scope: "did",
                outcome: "success",
                durationMs: i,
                serverVersion: "v\(i)"
            ))
        }
        let snapshot = mirror.snapshot()
        XCTAssertEqual(snapshot.count, 3)
        XCTAssertEqual(snapshot.map(\.durationMs), [2, 3, 4])
    }
}
