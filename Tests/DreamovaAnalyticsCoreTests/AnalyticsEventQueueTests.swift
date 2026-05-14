import XCTest
@testable import DreamovaAnalyticsCore

final class AnalyticsEventQueueTests: XCTestCase {
    func testEnqueueIncrementsCountAndPreservesOrder() async {
        let queue = AnalyticsEventQueue()
        let envelopes = (0..<3).map { Self.makeEnvelope(name: "ev_\($0)") }
        for envelope in envelopes {
            await queue.enqueue(envelope)
        }
        let stored = await queue.snapshot()
        XCTAssertEqual(stored.map(\.eventName), ["ev_0", "ev_1", "ev_2"])
    }

    func testDrainRemovesFromHeadAndRespectsMaxSize() async {
        let queue = AnalyticsEventQueue()
        let envelopes = (0..<5).map { Self.makeEnvelope(name: "ev_\($0)") }
        await queue.enqueue(contentsOf: envelopes)

        let firstBatch = await queue.drain(maxSize: 2)
        XCTAssertEqual(firstBatch.map(\.eventName), ["ev_0", "ev_1"])

        let remaining = await queue.snapshot()
        XCTAssertEqual(remaining.map(\.eventName), ["ev_2", "ev_3", "ev_4"])
    }

    func testDrainOnEmptyQueueReturnsEmptyArray() async {
        let queue = AnalyticsEventQueue()
        let batch = await queue.drain(maxSize: 10)
        XCTAssertTrue(batch.isEmpty)
    }

    func testDrainClampsToBufferSizeWhenMaxIsLarger() async {
        let queue = AnalyticsEventQueue()
        await queue.enqueue(Self.makeEnvelope(name: "only"))
        let batch = await queue.drain(maxSize: 50)
        XCTAssertEqual(batch.count, 1)
        let stored = await queue.snapshot()
        XCTAssertTrue(stored.isEmpty)
    }

    func testRequeueAtFrontReinsertsBeforeExistingItems() async {
        let queue = AnalyticsEventQueue()
        await queue.enqueue(Self.makeEnvelope(name: "head"))
        await queue.enqueue(Self.makeEnvelope(name: "tail"))

        let pulled = await queue.drain(maxSize: 1)
        XCTAssertEqual(pulled.first?.eventName, "head")

        await queue.requeueAtFront(pulled)
        let order = await queue.snapshot().map(\.eventName)
        XCTAssertEqual(order, ["head", "tail"])
    }

    static func makeEnvelope(name: String) -> AnalyticsEnvelope {
        AnalyticsEnvelope(
            eventName: name,
            eventTsMs: 0,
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
