import XCTest
@testable import DreamovaRemoteConfigCore

final class RemoteConfigDiskStoreTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "remote-config-tests-\(UUID().uuidString)",
            isDirectory: true
        )
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    func testWriteAndReadDIDActive() throws {
        let store = RemoteConfigDiskStore(rootURL: tempDir)
        let bundle = makeBundle(version: "v1", value: .bool(true))
        try store.writeDIDActive(bundle: bundle)
        let loaded = try store.readDIDActive()
        XCTAssertEqual(loaded?.version, "v1")
        XCTAssertEqual(loaded?.values["k"], .bool(true))
    }

    func testReadingMissingDIDActiveReturnsNil() throws {
        let store = RemoteConfigDiskStore(rootURL: tempDir)
        XCTAssertNil(try store.readDIDActive())
    }

    func testCorruptFileGetsQuarantinedAndReturnsNil() throws {
        let store = RemoteConfigDiskStore(rootURL: tempDir)
        let didURL = tempDir.appendingPathComponent("did.json")
        try Data("garbage".utf8).write(to: didURL)
        XCTAssertNil(try store.readDIDActive())
        let quarantined = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)
            .filter { $0.hasPrefix("did.json.corrupt.") }
        XCTAssertEqual(quarantined.count, 1)
    }

    func testPromoteDIDPendingRenamesAndReturnsBundle() throws {
        let store = RemoteConfigDiskStore(rootURL: tempDir)
        let pending = makeBundle(version: "v2", value: .int(7))
        try store.writeDIDPending(bundle: pending)
        let promoted = try store.promoteDIDPendingIfPresent()
        XCTAssertEqual(promoted?.version, "v2")
        XCTAssertNil(try store.readDIDPending(), "pending file should be gone after promotion")
        XCTAssertEqual(try store.readDIDActive()?.version, "v2")
    }

    func testWriteAndReadUIDActiveIsolatedPerUser() throws {
        let store = RemoteConfigDiskStore(rootURL: tempDir)
        try store.writeUIDActive(userID: "alice", bundle: makeBundle(version: "vA", value: .int(1)))
        try store.writeUIDActive(userID: "bob", bundle: makeBundle(version: "vB", value: .int(2)))
        XCTAssertEqual(try store.readUIDActive(userID: "alice")?.version, "vA")
        XCTAssertEqual(try store.readUIDActive(userID: "bob")?.version, "vB")
    }

    func testDeleteUIDRemovesBothFiles() throws {
        let store = RemoteConfigDiskStore(rootURL: tempDir)
        try store.writeUIDActive(userID: "alice", bundle: makeBundle(version: "vA", value: .int(1)))
        try store.writeUIDPending(userID: "alice", bundle: makeBundle(version: "vA2", value: .int(2)))
        store.deleteUID(userID: "alice")
        XCTAssertNil(try store.readUIDActive(userID: "alice"))
        XCTAssertNil(try store.readUIDPending(userID: "alice"))
    }

    private func makeBundle(version: String, value: JSONValue) -> PersistedSnapshot {
        PersistedSnapshot(
            version: version,
            values: ["k": value],
            experimentAssignments: [:],
            fetchedAt: Date(timeIntervalSince1970: 1_700_000_000),
            schemaVersion: PersistedSnapshot.currentSchemaVersion
        )
    }
}
