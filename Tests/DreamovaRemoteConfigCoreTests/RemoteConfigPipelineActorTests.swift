import XCTest
@testable import DreamovaRemoteConfigCore

final class RemoteConfigPipelineActorTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "remote-config-pipeline-tests-\(UUID().uuidString)",
            isDirectory: true
        )
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    func testFetchPopulatesPendingForImmediateAndActiveAfterPromotion() async throws {
        let store = RemoteConfigSnapshotStore()
        let disk = RemoteConfigDiskStore(rootURL: tempDir)
        let recorder = RecordingMetrics()
        let actor = RemoteConfigPipelineActor(
            snapshotStore: store,
            diskStore: disk,
            deviceIDProvider: StaticDeviceIDProvider(),
            metrics: recorder,
            knownKeys: ["flag"]
        )
        await actor.install(transport: MockRemoteConfigTransport(
            didValues: ["flag": .bool(true)],
            uidValues: [:],
            failureMode: .none,
            simulatedDelayNanoseconds: 0
        ))

        await actor.bootSynchronously()
        await actor.refresh(trigger: .appLaunch)

        let immediate = RemoteConfigKey<Bool>(
            name: "flag",
            defaultValue: false,
            applyPolicy: .immediate
        )
        let coldStart = RemoteConfigKey<Bool>(name: "flag", defaultValue: false)

        XCTAssertTrue(store.value(for: immediate, currentUserID: nil))
        XCTAssertFalse(
            store.value(for: coldStart, currentUserID: nil),
            ".nextColdStart should still see the empty active snapshot"
        )

        let pending = try disk.readDIDPending()
        XCTAssertEqual(pending?.values["flag"], .bool(true))
    }

    func testSecondColdStartPromotesPendingIntoActive() async throws {
        let firstActor = await makeActor(
            transport: MockRemoteConfigTransport(
                didValues: ["flag": .bool(true)],
                uidValues: [:],
                failureMode: .none,
                simulatedDelayNanoseconds: 0
            )
        )
        await firstActor.actor.bootSynchronously()
        await firstActor.actor.refresh(trigger: .appLaunch)

        let secondActor = await makeActor(transport: MockRemoteConfigTransport(
            didValues: ["flag": .bool(false)],
            uidValues: [:],
            failureMode: .network,
            simulatedDelayNanoseconds: 0
        ))
        await secondActor.actor.bootSynchronously()

        let coldStart = RemoteConfigKey<Bool>(name: "flag", defaultValue: false)
        XCTAssertTrue(
            secondActor.store.value(for: coldStart, currentUserID: nil),
            "previous pending should have been promoted to active on boot"
        )
    }

    func testLogoutClearsUIDLayerEvenForNextColdStartKey() async {
        let bag = await makeActor(transport: MockRemoteConfigTransport(
            didValues: [:],
            uidValues: ["k": .int(7)],
            failureMode: .none,
            simulatedDelayNanoseconds: 0
        ))
        await bag.actor.bootSynchronously()
        await bag.actor.setUserID("alice")
        await bag.actor.refresh(trigger: .loginSuccess)

        await bag.actor.debugForceColdStartPromotion()
        let key = RemoteConfigKey<Int>(
            name: "k",
            defaultValue: 0,
            scope: .uid
        )
        XCTAssertEqual(bag.store.value(for: key, currentUserID: "alice"), 7)

        await bag.actor.setUserID(nil)
        XCTAssertEqual(bag.store.value(for: key, currentUserID: nil), 0)
    }

    func testRefreshDedupsConcurrentInFlightSameScope() async {
        let counter = CallCountingTransport(
            innerDIDValues: ["a": .int(1)],
            innerUIDValues: [:]
        )
        let bag = await makeActor(transport: counter)
        await bag.actor.bootSynchronously()

        async let one: Void = bag.actor.refresh(trigger: .appLaunch)
        async let two: Void = bag.actor.refresh(trigger: .manualRefresh)
        _ = await (one, two)

        let calls = await counter.callCount()
        XCTAssertEqual(calls, 1)
    }

    func testInFlightRefreshDuringAccountSwitchDiscardsUIDPayload() async throws {
        // Reviewer finding C-1 regression test. Alice's UID fetch is held
        // open via a gated transport; while it's in flight we switch to bob.
        // When alice's fetch finally completes, its UID block must NOT be
        // written into bob's layer either in memory or on disk.
        let gate = GatedTransport(
            aliceUIDValues: ["welcome_bonus": .int(999)],
            bobUIDValues: ["welcome_bonus": .int(1)]
        )
        let bag = await makeActor(transport: gate)
        await bag.actor.bootSynchronously()

        await bag.actor.setUserID("alice")
        let refreshTask = Task { await bag.actor.refresh(trigger: .loginSuccess) }
        await gate.waitForRequest(matching: "alice")

        // Switch to bob while alice's response is still pending.
        await bag.actor.setUserID("bob")
        await gate.releaseAll()
        await refreshTask.value

        await bag.actor.debugForceColdStartPromotion()

        let key = RemoteConfigKey<Int>(
            name: "welcome_bonus",
            defaultValue: 0,
            scope: .uid
        )
        XCTAssertEqual(
            bag.store.value(for: key, currentUserID: "bob"),
            0,
            "Alice's in-flight UID payload must NOT leak into bob's layer"
        )
        XCTAssertNil(
            try bag.disk.readUIDPending(userID: "bob"),
            "Alice's payload must NOT be persisted under bob's user ID"
        )
    }

    func testUnchangedResponsePreservesPendingDIDBundle() async throws {
        // Reviewer finding I-2 regression test. First fetch returns real
        // values; second fetch returns `unchanged: true` with empty values
        // — the pending bundle must keep the first fetch's values, not be
        // overwritten with empties.
        let firstTransport = MockRemoteConfigTransport(
            didValues: ["flag": .bool(true)],
            uidValues: [:],
            failureMode: .none,
            simulatedDelayNanoseconds: 0
        )
        let bag = await makeActor(transport: firstTransport)
        await bag.actor.bootSynchronously()
        await bag.actor.refresh(trigger: .appLaunch)

        let immediateKey = RemoteConfigKey<Bool>(
            name: "flag",
            defaultValue: false,
            applyPolicy: .immediate
        )
        XCTAssertTrue(bag.store.value(for: immediateKey, currentUserID: nil))

        // Swap to an unchanged-returning transport, refresh again.
        await bag.actor.install(transport: MockRemoteConfigTransport(
            didValues: [:],
            uidValues: [:],
            failureMode: .none,
            simulatedDelayNanoseconds: 0,
            respondsUnchanged: true
        ))
        await bag.actor.refresh(trigger: .manualRefresh)

        XCTAssertTrue(
            bag.store.value(for: immediateKey, currentUserID: nil),
            "An `unchanged: true` response must not clobber pending values"
        )
        let pending = try bag.disk.readDIDPending()
        XCTAssertEqual(pending?.values["flag"], .bool(true))
    }

    func testAccountSwitchPurgesPreviousUserFiles() async throws {
        let bag = await makeActor(transport: MockRemoteConfigTransport(
            didValues: [:],
            uidValues: ["k": .int(7)],
            failureMode: .none,
            simulatedDelayNanoseconds: 0
        ))
        await bag.actor.bootSynchronously()

        await bag.actor.setUserID("alice")
        await bag.actor.refresh(trigger: .loginSuccess)
        await bag.actor.debugForceColdStartPromotion()
        XCTAssertNotNil(try bag.disk.readUIDActive(userID: "alice"))

        await bag.actor.setUserID("bob")
        XCTAssertNil(
            try bag.disk.readUIDActive(userID: "alice"),
            "Alice's active file must be deleted on account switch"
        )
        XCTAssertNil(
            try bag.disk.readUIDPending(userID: "alice"),
            "Alice's pending file must be deleted on account switch"
        )
    }

    func testFailedFetchKeepsExistingSnapshot() async {
        let bag = await makeActor(transport: MockRemoteConfigTransport(
            didValues: [:],
            uidValues: [:],
            failureMode: .network,
            simulatedDelayNanoseconds: 0
        ))
        await bag.actor.bootSynchronously()
        await bag.actor.refresh(trigger: .appLaunch)

        let key = RemoteConfigKey<Bool>(name: "flag", defaultValue: false)
        XCTAssertFalse(bag.store.value(for: key, currentUserID: nil))
    }

    // MARK: helpers

    private struct ActorBag {
        let actor: RemoteConfigPipelineActor
        let store: RemoteConfigSnapshotStore
        let disk: RemoteConfigDiskStore
    }

    // The plan originally used a `DispatchSemaphore` + `Task` pattern here, but
    // under the package's `-default-isolation MainActor` flag every closure body
    // inherits MainActor — so the spawned Task can never resume to call
    // `semaphore.signal()` while MainActor is blocked in `semaphore.wait()`.
    // We make the helper `async` and just `await` the actor install directly.
    private func makeActor(transport: RemoteConfigTransportType) async -> ActorBag {
        let store = RemoteConfigSnapshotStore()
        let disk = RemoteConfigDiskStore(rootURL: tempDir)
        let actor = RemoteConfigPipelineActor(
            snapshotStore: store,
            diskStore: disk,
            deviceIDProvider: StaticDeviceIDProvider(),
            metrics: RecordingMetrics(),
            knownKeys: ["flag", "k", "a"],
            retryPolicy: RemoteConfigRetryPolicy(maxRetries: 0, baseDelay: 0, jitterFraction: 0)
        )
        await actor.install(transport: transport)
        return ActorBag(actor: actor, store: store, disk: disk)
    }
}

private final class RecordingMetrics: RemoteConfigMetricsRecorderType, @unchecked Sendable {
    private let lock = NSLock()
    private var events: [RemoteConfigObservedEvent] = []
    func record(_ event: RemoteConfigObservedEvent) {
        lock.lock(); defer { lock.unlock() }
        events.append(event)
    }
}

/// Holds every `fetch(_:)` call open until `releaseAll()` is invoked. Used by
/// `testInFlightRefreshDuringAccountSwitchDiscardsUIDPayload` to deterministically
/// simulate a fast account switch while a UID fetch is in flight.
private actor GatedTransport: RemoteConfigTransportType {
    private let aliceUIDValues: [String: JSONValue]
    private let bobUIDValues: [String: JSONValue]
    private var pendingContinuations: [CheckedContinuation<RemoteConfigFetchResponse, Never>] = []
    private var observedRequests: [String?] = []
    private var requestWaiters: [(userID: String, continuation: CheckedContinuation<Void, Never>)] = []

    init(aliceUIDValues: [String: JSONValue], bobUIDValues: [String: JSONValue]) {
        self.aliceUIDValues = aliceUIDValues
        self.bobUIDValues = bobUIDValues
    }

    func waitForRequest(matching userID: String) async {
        if observedRequests.contains(userID) { return }
        await withCheckedContinuation { continuation in
            requestWaiters.append((userID: userID, continuation: continuation))
        }
    }

    func releaseAll() {
        let continuations = pendingContinuations
        pendingContinuations.removeAll()
        for continuation in continuations {
            continuation.resume(returning: makeResponseForResume())
        }
    }

    private func makeResponseForResume() -> RemoteConfigFetchResponse {
        // All gated continuations resume with alice's payload — the test
        // releases them after switching the user, so the assertion is that
        // the pipeline DROPS alice's UID values rather than write them onto
        // bob's layer.
        RemoteConfigFetchResponse(
            did: ConfigBundleDTO(version: "did-v1", values: [:], experimentAssignments: [:], unchanged: false),
            uid: ConfigBundleDTO(version: "uid-alice", values: aliceUIDValues, experimentAssignments: [:], unchanged: false),
            serverTime: Date()
        )
    }

    func fetch(_ request: RemoteConfigFetchRequest) async throws -> RemoteConfigFetchResponse {
        observedRequests.append(request.userID)
        if let userID = request.userID {
            let matching = requestWaiters.filter { $0.userID == userID }
            requestWaiters.removeAll { $0.userID == userID }
            for waiter in matching {
                waiter.continuation.resume()
            }
        }
        return await withCheckedContinuation { continuation in
            pendingContinuations.append(continuation)
        }
    }
}

private actor CallCountingTransport: RemoteConfigTransportType {
    private let innerDIDValues: [String: JSONValue]
    private let innerUIDValues: [String: JSONValue]
    private var calls: Int = 0

    init(innerDIDValues: [String: JSONValue], innerUIDValues: [String: JSONValue]) {
        self.innerDIDValues = innerDIDValues
        self.innerUIDValues = innerUIDValues
    }

    func callCount() -> Int { calls }

    func fetch(_ request: RemoteConfigFetchRequest) async throws -> RemoteConfigFetchResponse {
        calls += 1
        try? await Task.sleep(nanoseconds: 50_000_000)
        return RemoteConfigFetchResponse(
            did: ConfigBundleDTO(
                version: "v1",
                values: innerDIDValues,
                experimentAssignments: [:],
                unchanged: false
            ),
            uid: request.userID == nil ? nil : ConfigBundleDTO(
                version: "uv1",
                values: innerUIDValues,
                experimentAssignments: [:],
                unchanged: false
            ),
            serverTime: Date()
        )
    }
}
