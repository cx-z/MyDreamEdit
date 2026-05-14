import XCTest
@testable import DreamovaRemoteConfigCore

final class RemoteConfigSnapshotStoreTests: XCTestCase {
    private func makeStore(
        active: RemoteConfigSnapshot = .empty,
        pending: RemoteConfigSnapshot = .empty
    ) -> RemoteConfigSnapshotStore {
        let store = RemoteConfigSnapshotStore()
        store.replaceActive(with: active)
        store.replacePending(with: pending)
        return store
    }

    func testNextColdStartReadsActiveOnly() {
        let active = RemoteConfigSnapshot(
            did: RemoteConfigBundle(
                version: "v1",
                values: ["flag": .bool(true)],
                experimentAssignments: [:],
                fetchedAt: Date()
            ),
            uid: nil,
            uidOwner: nil
        )
        let pending = RemoteConfigSnapshot(
            did: RemoteConfigBundle(
                version: "v2",
                values: ["flag": .bool(false)],
                experimentAssignments: [:],
                fetchedAt: Date()
            ),
            uid: nil,
            uidOwner: nil
        )
        let store = makeStore(active: active, pending: pending)
        let key = RemoteConfigKey<Bool>(name: "flag", defaultValue: false)
        XCTAssertTrue(store.value(for: key, currentUserID: nil))
    }

    func testImmediatePrefersPending() {
        let active = RemoteConfigSnapshot(
            did: RemoteConfigBundle(
                version: "v1",
                values: ["flag": .bool(true)],
                experimentAssignments: [:],
                fetchedAt: Date()
            ),
            uid: nil,
            uidOwner: nil
        )
        let pending = RemoteConfigSnapshot(
            did: RemoteConfigBundle(
                version: "v2",
                values: ["flag": .bool(false)],
                experimentAssignments: [:],
                fetchedAt: Date()
            ),
            uid: nil,
            uidOwner: nil
        )
        let store = makeStore(active: active, pending: pending)
        let key = RemoteConfigKey<Bool>(
            name: "flag",
            defaultValue: true,
            applyPolicy: .immediate
        )
        XCTAssertFalse(store.value(for: key, currentUserID: nil))
    }

    func testImmediateFallsBackToActiveWhenPendingMissing() {
        let active = RemoteConfigSnapshot(
            did: RemoteConfigBundle(
                version: "v1",
                values: ["flag": .bool(true)],
                experimentAssignments: [:],
                fetchedAt: Date()
            ),
            uid: nil,
            uidOwner: nil
        )
        let store = makeStore(active: active, pending: .empty)
        let key = RemoteConfigKey<Bool>(
            name: "flag",
            defaultValue: false,
            applyPolicy: .immediate
        )
        XCTAssertTrue(store.value(for: key, currentUserID: nil))
    }

    func testReturnsDefaultWhenKeyAbsent() {
        let store = makeStore()
        let key = RemoteConfigKey<Int>(name: "missing", defaultValue: 42)
        XCTAssertEqual(store.value(for: key, currentUserID: nil), 42)
    }

    func testReturnsDefaultOnDecodeFailure() {
        let active = RemoteConfigSnapshot(
            did: RemoteConfigBundle(
                version: "v1",
                values: ["n": .string("oops")],
                experimentAssignments: [:],
                fetchedAt: Date()
            ),
            uid: nil,
            uidOwner: nil
        )
        let store = makeStore(active: active)
        let key = RemoteConfigKey<Int>(name: "n", defaultValue: 99)
        XCTAssertEqual(store.value(for: key, currentUserID: nil), 99)
    }

    func testUIDKeyReturnsDefaultWhenNoSession() {
        let snap = RemoteConfigSnapshot(
            did: .empty,
            uid: RemoteConfigBundle(
                version: "v1",
                values: ["k": .int(7)],
                experimentAssignments: [:],
                fetchedAt: Date()
            ),
            uidOwner: "leftover"
        )
        let store = makeStore(active: snap)
        let key = RemoteConfigKey<Int>(
            name: "k",
            defaultValue: 0,
            scope: .uid
        )
        XCTAssertEqual(store.value(for: key, currentUserID: nil), 0)
    }

    func testUIDKeyReturnsDefaultWhenOwnerMismatches() {
        let snap = RemoteConfigSnapshot(
            did: .empty,
            uid: RemoteConfigBundle(
                version: "v1",
                values: ["k": .int(7)],
                experimentAssignments: [:],
                fetchedAt: Date()
            ),
            uidOwner: "alice"
        )
        let store = makeStore(active: snap)
        let key = RemoteConfigKey<Int>(
            name: "k",
            defaultValue: 0,
            scope: .uid
        )
        XCTAssertEqual(store.value(for: key, currentUserID: "bob"), 0)
    }

    func testUIDKeyReturnsValueWhenOwnerMatches() {
        let snap = RemoteConfigSnapshot(
            did: .empty,
            uid: RemoteConfigBundle(
                version: "v1",
                values: ["k": .int(7)],
                experimentAssignments: [:],
                fetchedAt: Date()
            ),
            uidOwner: "alice"
        )
        let store = makeStore(active: snap)
        let key = RemoteConfigKey<Int>(
            name: "k",
            defaultValue: 0,
            scope: .uid
        )
        XCTAssertEqual(store.value(for: key, currentUserID: "alice"), 7)
    }

    func testOnMissingUIDSessionCallbackFires() {
        let store = makeStore()
        let key = RemoteConfigKey<Int>(
            name: "k",
            defaultValue: 0,
            scope: .uid
        )
        var observedKey: String?
        let result = store.value(
            for: key,
            currentUserID: nil,
            onMissingUIDSession: { observedKey = $0 }
        )
        XCTAssertEqual(result, 0)
        XCTAssertEqual(observedKey, "k")
    }

    func testOnDecodeFailureCallbackFires() {
        let active = RemoteConfigSnapshot(
            did: RemoteConfigBundle(
                version: "v1",
                values: ["n": .string("oops")],
                experimentAssignments: [:],
                fetchedAt: Date()
            ),
            uid: nil,
            uidOwner: nil
        )
        let store = makeStore(active: active)
        let key = RemoteConfigKey<Int>(name: "n", defaultValue: 99)
        var observed: (key: String, target: String)?
        let result = store.value(
            for: key,
            currentUserID: nil,
            onDecodeFailure: { observed = (key: $0, target: $1) }
        )
        XCTAssertEqual(result, 99)
        XCTAssertEqual(observed?.key, "n")
        XCTAssertEqual(observed?.target, "Int")
    }

    func testMutateActiveAppliesTransform() {
        let store = makeStore()
        let next = RemoteConfigBundle(
            version: "v9",
            values: ["x": .int(1)],
            experimentAssignments: [:],
            fetchedAt: Date()
        )
        store.mutateActive { $0.replacingDID(with: next) }
        XCTAssertEqual(store.currentActive().did.version, "v9")
    }

    func testMutatePendingAppliesTransform() {
        let store = makeStore()
        let next = RemoteConfigBundle(
            version: "v9",
            values: ["x": .int(1)],
            experimentAssignments: [:],
            fetchedAt: Date()
        )
        store.mutatePending { $0.replacingDID(with: next) }
        XCTAssertEqual(store.currentPending().did.version, "v9")
    }
}
