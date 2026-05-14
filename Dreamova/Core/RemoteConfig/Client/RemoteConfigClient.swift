import Foundation
import os

/// Public facade and shared singleton for the Remote Config SDK.
///
/// Reads are synchronous and lock-free (apart from a single unfair-lock load
/// inside the snapshot store). Mutations — refresh, set-user, install, boot —
/// flow through the internal `RemoteConfigPipelineActor` so they are
/// serialised end-to-end.
///
/// All `Task`-spawning helpers below use `Task.detached` rather than
/// `Task { ... }`. Under the package's `-default-isolation MainActor` flag
/// every closure body would otherwise inherit MainActor; combined with the
/// `DispatchSemaphore.wait()` calls below that would deadlock the very
/// thread the spawned task needs to resume on. Detached tasks run in
/// non-isolated cooperative threads, so MainActor stays free during the wait.
nonisolated final class RemoteConfigClient: RemoteConfigClientType, @unchecked Sendable {
    static let shared = RemoteConfigClient()

    private let snapshotStore: RemoteConfigSnapshotStore
    private let diskStore: RemoteConfigStoreType
    private let deviceIDProvider: RemoteConfigDeviceIDProviderType
    private let pipeline: RemoteConfigPipelineActor
    private let currentUserIDLock = OSAllocatedUnfairLock<String?>(initialState: nil)
    // Reads are synchronous and cannot reach into the pipeline actor, so the
    // metrics recorder used for read-time events (`remote_config_decode_failed`,
    // `remote_config_uid_read_without_session`) is held on the client. Stays
    // in sync with the pipeline's copy via `install(metrics:)`.
    private let metricsLock = OSAllocatedUnfairLock<RemoteConfigMetricsRecorderType>(
        initialState: NoopRemoteConfigMetricsRecorder()
    )
    // Rate-limits `remote_config_uid_read_without_session` to one event per
    // key per `uidReadRateLimitSeconds` to keep the read path quiet during
    // signed-out launches where many UID-scoped reads happen back-to-back.
    private let uidReadRateLock = OSAllocatedUnfairLock<[String: Date]>(initialState: [:])
    private let uidReadRateLimitSeconds: TimeInterval = 60

    init(
        snapshotStore: RemoteConfigSnapshotStore = RemoteConfigSnapshotStore(),
        diskStore: RemoteConfigStoreType = RemoteConfigDiskStore(),
        deviceIDProvider: RemoteConfigDeviceIDProviderType = DefaultDeviceIDProvider(),
        knownKeys: [String] = []
    ) {
        self.snapshotStore = snapshotStore
        self.diskStore = diskStore
        self.deviceIDProvider = deviceIDProvider
        self.pipeline = RemoteConfigPipelineActor(
            snapshotStore: snapshotStore,
            diskStore: diskStore,
            deviceIDProvider: deviceIDProvider,
            knownKeys: knownKeys
        )
    }

    // MARK: Setup

    /// Drives the pipeline boot to completion synchronously so the caller can
    /// rely on `value(for:)` returning persisted active values immediately
    /// after this returns. The underlying work is pure disk IO and finishes
    /// in <5 ms in production.
    func bootSynchronously() {
        let pipeline = pipeline
        runSyncOnDetachedTask {
            await pipeline.bootSynchronously()
        }
    }

    /// Installs the transport synchronously. The call blocks the caller on a
    /// non-MainActor cooperative thread until the pipeline actor has accepted
    /// the transport, eliminating the race where a subsequent `refresh`
    /// would otherwise observe the `NullTransport` default.
    func install(transport: RemoteConfigTransportType) {
        let pipeline = pipeline
        runSyncOnDetachedTask {
            await pipeline.install(transport: transport)
        }
    }

    /// Same guarantees as `install(transport:)` but for the metrics recorder.
    /// Updates both the client's read-path copy and the pipeline's
    /// fetch-path copy so every observability event is routed consistently.
    func install(metrics: RemoteConfigMetricsRecorderType) {
        metricsLock.withLock { $0 = metrics }
        let pipeline = pipeline
        runSyncOnDetachedTask {
            await pipeline.install(metrics: metrics)
        }
    }

    /// Replaces the device-ID provider used by outbound fetches. The
    /// composition root calls this once to swap the in-init
    /// `DefaultDeviceIDProvider` for an `IDFVDeviceIDProvider`. Blocks
    /// synchronously so a subsequent `refresh(...)` is guaranteed to see
    /// the new provider.
    func installDeviceIDProvider(_ provider: RemoteConfigDeviceIDProviderType) {
        let pipeline = pipeline
        runSyncOnDetachedTask {
            await pipeline.installDeviceIDProvider(provider)
        }
    }

    // MARK: Reads

    func value<T>(for key: RemoteConfigKey<T>) -> T {
        let user = currentUserIDLock.withLock { $0 }
        let recorder = metricsLock.withLock { $0 }
        let rateLock = uidReadRateLock
        let rateLimit = uidReadRateLimitSeconds
        return snapshotStore.value(
            for: key,
            currentUserID: user,
            onMissingUIDSession: { keyName in
                let now = Date()
                let shouldEmit = rateLock.withLock { (last: inout [String: Date]) -> Bool in
                    if let lastTime = last[keyName], now.timeIntervalSince(lastTime) < rateLimit {
                        return false
                    }
                    last[keyName] = now
                    return true
                }
                if shouldEmit {
                    recorder.record(RemoteConfigObservedEvent(
                        name: "remote_config_uid_read_without_session",
                        parameters: ["key": .string(keyName)]
                    ))
                }
            },
            onDecodeFailure: { keyName, target in
                recorder.record(RemoteConfigObservedEvent(
                    name: "remote_config_decode_failed",
                    parameters: [
                        "key": .string(keyName),
                        "target_type": .string(target)
                    ]
                ))
            }
        )
    }

    // MARK: Writes

    func refresh(trigger: RemoteConfigFetchTrigger) async {
        await pipeline.refresh(trigger: trigger)
    }

    /// Updates the active user identity. The local cache used by
    /// `value(for:)` is updated synchronously (so UID-scoped reads
    /// immediately fall back to defaults / new owner). The pipeline-side
    /// state change — clearing the active+pending UID layers and loading
    /// the next user's persisted bundle — is driven to completion on a
    /// detached task so that a subsequent `refresh(...)` is guaranteed to
    /// see the new UID.
    func setUserID(_ userID: String?) {
        currentUserIDLock.withLock { $0 = userID }
        let pipeline = pipeline
        runSyncOnDetachedTask {
            await pipeline.setUserID(userID)
        }
    }

    // MARK: Test hooks

    func debugForceColdStartPromotionForTesting() async {
        await pipeline.debugForceColdStartPromotion()
    }

    // MARK: Helpers

    private func runSyncOnDetachedTask(_ work: @escaping @Sendable () async -> Void) {
        let semaphore = DispatchSemaphore(value: 0)
        Task.detached(priority: .userInitiated) {
            await work()
            semaphore.signal()
        }
        semaphore.wait()
    }
}

/// Fallback device-ID provider used when the App composition root has not
/// supplied an IDFV-backed one yet (e.g. in unit tests or headless launches).
/// Persists a UUID in `UserDefaults` so the value is stable across launches.
nonisolated final class DefaultDeviceIDProvider: RemoteConfigDeviceIDProviderType, @unchecked Sendable {
    private let key = "com.dreamova.remoteconfig.fallback_device_id"

    func currentDeviceID() -> String {
        let defaults = UserDefaults.standard
        if let existing = defaults.string(forKey: key) {
            return existing
        }
        let fresh = UUID().uuidString
        defaults.set(fresh, forKey: key)
        return fresh
    }
}
