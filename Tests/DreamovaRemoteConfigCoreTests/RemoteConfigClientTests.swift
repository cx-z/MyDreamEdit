import XCTest
@testable import DreamovaRemoteConfigCore

final class RemoteConfigClientTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "remote-config-client-tests-\(UUID().uuidString)",
            isDirectory: true
        )
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    func testValueReturnsDefaultBeforeBoot() {
        let client = makeClient()
        let key = RemoteConfigKey<Int>(name: "n", defaultValue: 42)
        XCTAssertEqual(client.value(for: key), 42)
    }

    func testBootSynchronouslyLoadsPersistedActive() throws {
        let disk = RemoteConfigDiskStore(rootURL: tempDir)
        try disk.writeDIDActive(bundle: PersistedSnapshot(
            version: "v1",
            values: ["flag": .bool(true)],
            experimentAssignments: [:],
            fetchedAt: Date(),
            schemaVersion: PersistedSnapshot.currentSchemaVersion
        ))

        let client = makeClient()
        client.bootSynchronously()

        let key = RemoteConfigKey<Bool>(name: "flag", defaultValue: false)
        XCTAssertTrue(client.value(for: key))
    }

    func testValueForImmediateKeyReflectsPendingAfterRefresh() async {
        let client = makeClient(transport: MockRemoteConfigTransport(
            didValues: ["x": .int(99)],
            uidValues: [:],
            failureMode: .none,
            simulatedDelayNanoseconds: 0
        ))
        client.bootSynchronously()
        await client.refresh(trigger: .appLaunch)
        let key = RemoteConfigKey<Int>(
            name: "x",
            defaultValue: 0,
            applyPolicy: .immediate
        )
        XCTAssertEqual(client.value(for: key), 99)
    }

    func testSetUserIDClearsUIDLayer() async {
        let client = makeClient(transport: MockRemoteConfigTransport(
            didValues: [:],
            uidValues: ["k": .int(7)],
            failureMode: .none,
            simulatedDelayNanoseconds: 0
        ))
        client.bootSynchronously()
        client.setUserID("alice")
        await client.refresh(trigger: .loginSuccess)

        await client.debugForceColdStartPromotionForTesting()

        let key = RemoteConfigKey<Int>(name: "k", defaultValue: 0, scope: .uid)
        XCTAssertEqual(client.value(for: key), 7)

        client.setUserID(nil)
        XCTAssertEqual(client.value(for: key), 0)
    }

    func testUIDReadWithoutSessionEmitsRateLimitedEvent() {
        // Reviewer finding I-1 regression test (part 1). A UID-scoped read
        // with no signed-in user emits exactly one
        // `remote_config_uid_read_without_session` event per key.
        let recorder = RecordingMetricsRecorder()
        let client = makeClient()
        client.install(metrics: recorder)

        let key = RemoteConfigKey<Int>(name: "uid_only", defaultValue: 0, scope: .uid)
        _ = client.value(for: key)
        _ = client.value(for: key)
        _ = client.value(for: key)

        let matching = recorder.events.filter {
            $0.name == "remote_config_uid_read_without_session"
        }
        XCTAssertEqual(matching.count, 1, "Rate limiter should collapse repeated reads to a single event")
        XCTAssertEqual(matching.first?.parameters["key"], .string("uid_only"))
    }

    func testDecodeFailureEmitsEvent() async {
        // Reviewer finding I-1 regression test (part 2). A type mismatch
        // between the declared key type and the fetched JSON value triggers
        // a `remote_config_decode_failed` event AND returns the default.
        let recorder = RecordingMetricsRecorder()
        let client = makeClient(transport: MockRemoteConfigTransport(
            didValues: ["count": .string("not a number")],
            uidValues: [:],
            failureMode: .none,
            simulatedDelayNanoseconds: 0
        ))
        client.install(metrics: recorder)
        client.bootSynchronously()
        await client.refresh(trigger: .appLaunch)

        let key = RemoteConfigKey<Int>(name: "count", defaultValue: 42, applyPolicy: .immediate)
        XCTAssertEqual(client.value(for: key), 42, "Decode failure must fall back to default")

        let decodeEvents = recorder.events.filter { $0.name == "remote_config_decode_failed" }
        XCTAssertEqual(decodeEvents.count, 1)
        XCTAssertEqual(decodeEvents.first?.parameters["key"], .string("count"))
    }

    private func makeClient(
        transport: RemoteConfigTransportType = MockRemoteConfigTransport(
            didValues: [:], uidValues: [:],
            failureMode: .none,
            simulatedDelayNanoseconds: 0
        )
    ) -> RemoteConfigClient {
        let client = RemoteConfigClient(
            snapshotStore: RemoteConfigSnapshotStore(),
            diskStore: RemoteConfigDiskStore(rootURL: tempDir),
            deviceIDProvider: StaticDeviceIDProvider()
        )
        client.install(transport: transport)
        return client
    }
}

private final class RecordingMetricsRecorder: RemoteConfigMetricsRecorderType, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [RemoteConfigObservedEvent] = []

    var events: [RemoteConfigObservedEvent] {
        lock.lock(); defer { lock.unlock() }
        return stored
    }

    func record(_ event: RemoteConfigObservedEvent) {
        lock.lock(); defer { lock.unlock() }
        stored.append(event)
    }
}
