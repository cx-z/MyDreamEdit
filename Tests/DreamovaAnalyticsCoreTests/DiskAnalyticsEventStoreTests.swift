import XCTest
@testable import DreamovaAnalyticsCore

final class DiskAnalyticsEventStoreTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("analytics-store-tests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    private func makeStore(maxStored: Int = 100) -> (DiskAnalyticsEventStore, URL) {
        let url = tempDir.appendingPathComponent("queue.jsonl")
        let store = DiskAnalyticsEventStore(fileURL: url, maxStoredEvents: maxStored)
        return (store, url)
    }

    func testAppendThenLoadAllReturnsAllEnvelopesInOrder() async {
        let (store, _) = makeStore()
        let originals = (0..<3).map { Self.makeEnvelope(name: "ev_\($0)") }
        for envelope in originals {
            await store.append(envelope)
        }
        let loaded = await store.loadAll()
        XCTAssertEqual(loaded.map(\.eventName), originals.map(\.eventName))
    }

    func testOnDiskFormatUsesSnakeCaseSchemaKeys() async throws {
        let (store, url) = makeStore()
        await store.append(Self.makeEnvelope(name: "ev"))
        let data = try Data(contentsOf: url)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains("\"event_id\""), "spec §5.1 mandates snake_case envelope keys")
        XCTAssertTrue(text.contains("\"session_id\""))
        XCTAssertTrue(text.contains("\"device_id\""))
        XCTAssertTrue(text.contains("\"bundle_id\""))
    }

    func testRemoveByEventIDsKeepsOnlySurvivors() async {
        let (store, _) = makeStore()
        let envelopes = (0..<4).map { Self.makeEnvelope(name: "ev_\($0)") }
        for envelope in envelopes {
            await store.append(envelope)
        }
        let toRemove: Set<String> = [envelopes[0].eventID, envelopes[2].eventID]
        await store.remove(eventIDs: toRemove)
        let remaining = await store.loadAll().map(\.eventID)
        XCTAssertEqual(Set(remaining), Set([envelopes[1].eventID, envelopes[3].eventID]))
    }

    func testOverflowTrimsOldestAndFiresHandler() async {
        let (store, _) = makeStore(maxStored: 5)
        let recorder = OverflowRecorder()
        await store.setOverflowHandler(recorder.record)

        for index in 0..<8 {
            await store.append(Self.makeEnvelope(name: "ev_\(index)"))
        }
        let loaded = await store.loadAll()
        XCTAssertEqual(loaded.count, 5)
        XCTAssertEqual(loaded.first?.eventName, "ev_3", "the oldest three should have been trimmed")
        XCTAssertEqual(recorder.totalDropped(), 3)
    }

    func testRoundTripsAcrossNewlyConstructedStoreOnSameFile() async {
        let (firstStore, url) = makeStore()
        await firstStore.append(Self.makeEnvelope(name: "persisted"))

        let secondStore = DiskAnalyticsEventStore(fileURL: url, maxStoredEvents: 100)
        let loaded = await secondStore.loadAll()
        XCTAssertEqual(loaded.map(\.eventName), ["persisted"])
    }

    func testCountMatchesLoadAllCount() async {
        let (store, _) = makeStore()
        for index in 0..<6 {
            await store.append(Self.makeEnvelope(name: "ev_\(index)"))
        }
        let count = await store.count()
        XCTAssertEqual(count, 6)
    }

    static func makeEnvelope(name: String) -> AnalyticsEnvelope {
        AnalyticsEnvelope(
            eventName: name,
            eventTsMs: 1,
            eventID: UUID().uuidString,
            schemaVersion: AnalyticsEnvelope.currentSchemaVersion,
            sdkVersion: AnalyticsEnvelope.currentSDKVersion,
            sessionID: "session",
            deviceID: "device",
            userID: nil,
            appVersion: "1.0",
            appBuild: "1",
            bundleID: "test.bundle",
            env: "test",
            os: "macOS",
            osVersion: "14.0",
            deviceModel: "Mac",
            locale: "en_US",
            timezone: "UTC",
            networkType: "wifi",
            networkQuality: nil,
            screenName: nil,
            referrerScreen: nil,
            abVariants: [],
            runtimeFlags: [:],
            parameters: [:]
        )
    }
}

private nonisolated final class OverflowRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var dropped: [Int] = []

    @Sendable
    func record(_ count: Int) {
        lock.lock(); defer { lock.unlock() }
        dropped.append(count)
    }

    func totalDropped() -> Int {
        lock.lock(); defer { lock.unlock() }
        return dropped.reduce(0, +)
    }
}
