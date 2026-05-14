import XCTest
@testable import DreamovaRemoteConfigCore

final class RemoteConfigSnapshotTests: XCTestCase {
    func testEmptyDIDBundleHasNoValues() {
        let bundle = RemoteConfigBundle.empty
        XCTAssertEqual(bundle.version, "")
        XCTAssertTrue(bundle.values.isEmpty)
        XCTAssertNil(bundle.fetchedAt)
    }

    func testEmptySnapshotHasNoUID() {
        let snap = RemoteConfigSnapshot.empty
        XCTAssertTrue(snap.did.values.isEmpty)
        XCTAssertNil(snap.uid)
        XCTAssertNil(snap.uidOwner)
    }

    func testReplacingDIDKeepsUIDIntact() {
        let uid = RemoteConfigBundle(
            version: "v1",
            values: ["k": .bool(true)],
            experimentAssignments: [:],
            fetchedAt: Date()
        )
        let snap = RemoteConfigSnapshot(
            did: .empty,
            uid: uid,
            uidOwner: "u1"
        )
        let didNext = RemoteConfigBundle(
            version: "v2",
            values: ["x": .int(1)],
            experimentAssignments: [:],
            fetchedAt: Date()
        )
        let next = snap.replacingDID(with: didNext)
        XCTAssertEqual(next.did.version, "v2")
        XCTAssertEqual(next.uid?.version, "v1")
        XCTAssertEqual(next.uidOwner, "u1")
    }

    func testClearingUIDRemovesOwner() {
        let snap = RemoteConfigSnapshot(
            did: .empty,
            uid: RemoteConfigBundle(
                version: "v1",
                values: ["k": .bool(true)],
                experimentAssignments: [:],
                fetchedAt: Date()
            ),
            uidOwner: "u1"
        )
        let cleared = snap.clearingUID()
        XCTAssertNil(cleared.uid)
        XCTAssertNil(cleared.uidOwner)
        XCTAssertTrue(cleared.did.values.isEmpty)
    }
}
