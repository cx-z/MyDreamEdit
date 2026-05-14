import Foundation
import os

/// Serialises all mutations to the snapshot store. Reads stay synchronous
/// and lock-free; only writes go through this actor.
///
/// Per spec §7: boot loads disk + promotes any DID pending file, `setUserID`
/// wipes-or-loads the UID layer, `refresh` triggers a fetch + writes the
/// pending bundle (apply-policy gating happens at read time, not here).
actor RemoteConfigPipelineActor {
    private let snapshotStore: RemoteConfigSnapshotStore
    private let diskStore: RemoteConfigStoreType
    private let deviceIDProvider: RemoteConfigDeviceIDProviderType
    private var metrics: RemoteConfigMetricsRecorderType
    private let debugMirror: RemoteConfigDebugMirror
    private let logSink: RemoteConfigLogSink
    private let retryPolicy: RemoteConfigRetryPolicy
    private let dedup = RemoteConfigDedup()
    private let logger = Logger(subsystem: "app.baifenmao.com.Dreamova", category: "remoteconfig.pipeline")
    private let knownKeys: [String]
    private let appVersionProvider: @Sendable () -> (version: String, build: String, os: String, locale: String)

    private var transport: RemoteConfigTransportType = NullTransport()
    private var currentUserID: String?
    private var deviceIDProviderOverride: RemoteConfigDeviceIDProviderType?

    init(
        snapshotStore: RemoteConfigSnapshotStore,
        diskStore: RemoteConfigStoreType,
        deviceIDProvider: RemoteConfigDeviceIDProviderType,
        metrics: RemoteConfigMetricsRecorderType = NoopRemoteConfigMetricsRecorder(),
        debugMirror: RemoteConfigDebugMirror = RemoteConfigDebugMirror(),
        logSink: RemoteConfigLogSink = RemoteConfigLogSink(),
        knownKeys: [String] = [],
        retryPolicy: RemoteConfigRetryPolicy = .default,
        appVersionProvider: @Sendable @escaping () -> (version: String, build: String, os: String, locale: String) = { ("1.0", "1", "iOS", Locale.current.identifier) }
    ) {
        self.snapshotStore = snapshotStore
        self.diskStore = diskStore
        self.deviceIDProvider = deviceIDProvider
        self.metrics = metrics
        self.debugMirror = debugMirror
        self.logSink = logSink
        self.knownKeys = knownKeys
        self.retryPolicy = retryPolicy
        self.appVersionProvider = appVersionProvider
    }

    // MARK: Configuration

    func install(transport: RemoteConfigTransportType) {
        self.transport = transport
    }

    func install(metrics: RemoteConfigMetricsRecorderType) {
        self.metrics = metrics
    }

    /// Overrides the in-init device-ID provider. Used by the composition
    /// root to swap the fallback UUID provider for `IDFVDeviceIDProvider`
    /// once the iOS runtime is available.
    func installDeviceIDProvider(_ provider: RemoteConfigDeviceIDProviderType) {
        self.deviceIDProviderOverride = provider
    }

    private var effectiveDeviceIDProvider: RemoteConfigDeviceIDProviderType {
        deviceIDProviderOverride ?? deviceIDProvider
    }

    // MARK: Boot

    /// Loads the DID active file; promotes any pending file to active first
    /// (spec §6.3). The UID layer is intentionally NOT loaded here — that
    /// happens lazily via `setUserID(_:)` once the auth layer reports a
    /// session.
    func bootSynchronously() async {
        do {
            if let promoted = try diskStore.promoteDIDPendingIfPresent() {
                snapshotStore.mutateActive { snapshot in
                    snapshot.replacingDID(with: promoted.asBundle())
                }
                emit("remote_config_snapshot_promoted", [
                    "scope": .string("did"),
                    "key_count": .int(Int64(promoted.values.count))
                ])
            } else if let active = try diskStore.readDIDActive() {
                snapshotStore.mutateActive { snapshot in
                    snapshot.replacingDID(with: active.asBundle())
                }
            }
        } catch {
            emit("remote_config_snapshot_load_failed", [
                "scope": .string("did"),
                "reason_code": .string("io_error")
            ])
            logger.error("boot disk load failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Test-only helper that simulates the next cold-start: promote any
    /// pending bundle (DID + current UID) into active.
    func debugForceColdStartPromotion() async {
        do {
            if let promoted = try diskStore.promoteDIDPendingIfPresent() {
                snapshotStore.mutateActive { $0.replacingDID(with: promoted.asBundle()) }
            }
            if let user = currentUserID,
               let promoted = try diskStore.promoteUIDPendingIfPresent(userID: user) {
                snapshotStore.mutateActive { $0.replacingUID(with: promoted.asBundle(), owner: user) }
            }
            snapshotStore.replacePending(with: .empty)
        } catch {
            logger.error("force promote failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: UID management

    func setUserID(_ userID: String?) async {
        let previous = currentUserID
        if previous == userID { return }
        currentUserID = userID

        if previous != nil && previous != userID {
            snapshotStore.mutateActive { $0.clearingUID() }
            snapshotStore.mutatePending { $0.clearingUID() }
            if let oldUser = previous {
                diskStore.deleteUID(userID: oldUser)
            }
            let reason: String = (userID == nil) ? "logout" : "switch"
            emit("remote_config_uid_reset", ["reason": .string(reason)])
        }

        if let user = userID {
            do {
                if let promoted = try diskStore.promoteUIDPendingIfPresent(userID: user) {
                    snapshotStore.mutateActive { $0.replacingUID(with: promoted.asBundle(), owner: user) }
                    emit("remote_config_snapshot_promoted", [
                        "scope": .string("uid"),
                        "key_count": .int(Int64(promoted.values.count))
                    ])
                } else if let active = try diskStore.readUIDActive(userID: user) {
                    snapshotStore.mutateActive { $0.replacingUID(with: active.asBundle(), owner: user) }
                } else {
                    snapshotStore.mutateActive { $0.replacingUID(with: nil, owner: user) }
                }
            } catch {
                emit("remote_config_snapshot_load_failed", [
                    "scope": .string("uid"),
                    "reason_code": .string("io_error")
                ])
            }
        }
    }

    // MARK: Refresh

    func refresh(trigger: RemoteConfigFetchTrigger) async {
        let user = currentUserID
        let scopeKey = (user == nil) ? "did" : "did+uid:\(user!)"
        let scopeLabel = (user == nil) ? "did" : "both"

        await dedup.run(key: scopeKey) { [weak self] in
            await self?.performFetch(trigger: trigger, scopeLabel: scopeLabel)
        }
    }

    private func performFetch(trigger: RemoteConfigFetchTrigger, scopeLabel: String) async {
        let started = Date()
        emit("remote_config_fetch_start", [
            "scope": .string(scopeLabel),
            "trigger": .string(trigger.rawValue)
        ])

        let request = buildRequest()
        // Capture the user identity at request-build time. If `setUserID(_:)`
        // runs while this fetch is in flight (fast account switch), we must
        // NOT write the returning UID bundle into the new user's layer —
        // that would leak alice's values into bob's account (spec §6.4).
        let requestedUserID = request.userID
        let outcome = await uploadWithRetries(request: request)

        switch outcome {
        case let .success(response):
            await applyResponse(
                response,
                requestedUserID: requestedUserID,
                trigger: trigger,
                scopeLabel: scopeLabel,
                startedAt: started
            )
        case let .failed(reason, attempt):
            emit("remote_config_fetch_failed", [
                "scope": .string(scopeLabel),
                "reason_code": .string(reason),
                "attempt": .int(Int64(attempt))
            ])
            debugMirror.record(RemoteConfigDebugMirror.Entry(
                trigger: trigger.rawValue,
                scope: scopeLabel,
                outcome: "failed",
                durationMs: Int(Date().timeIntervalSince(started) * 1000),
                serverVersion: nil
            ))
        }
    }

    private enum FetchOutcome {
        case success(RemoteConfigFetchResponse)
        case failed(reason: String, attempt: Int)
    }

    private func uploadWithRetries(request: RemoteConfigFetchRequest) async -> FetchOutcome {
        var attempt = 0
        while true {
            do {
                let response = try await transport.fetch(request)
                return .success(response)
            } catch let error as RemoteConfigTransportError {
                let reason = reasonCode(for: error)
                if !error.isRetryable || !retryPolicy.canRetry(currentAttempt: attempt) {
                    return .failed(reason: reason, attempt: attempt)
                }
                let delay = retryPolicy.nextDelay(attempt: attempt)
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                attempt += 1
            } catch {
                return .failed(reason: "unknown", attempt: attempt)
            }
        }
    }

    private func applyResponse(
        _ response: RemoteConfigFetchResponse,
        requestedUserID: String?,
        trigger: RemoteConfigFetchTrigger,
        scopeLabel: String,
        startedAt: Date
    ) async {
        // DID block: honour `unchanged` per spec §7.1 by leaving the
        // pending bundle and disk file alone. Only the success metric and
        // debug-mirror entry below acknowledge the round-trip.
        if !response.did.unchanged {
            let didBundle = RemoteConfigBundle(
                version: response.did.version,
                values: response.did.values,
                experimentAssignments: response.did.experimentAssignments,
                fetchedAt: response.serverTime
            )
            snapshotStore.mutatePending { $0.replacingDID(with: didBundle) }
            do {
                try diskStore.writeDIDPending(bundle: didBundle.asPersisted())
            } catch {
                logger.error("write did.pending failed: \(error.localizedDescription, privacy: .public)")
            }
        }

        // UID block: only apply if the user identity is STILL the one we
        // built the request for. A `setUserID(_:)` between request-build
        // and apply (fast account switch) must drop the in-flight UID
        // payload to avoid leaking the previous user's values (spec §6.4).
        var uidDiscarded = false
        if let dto = response.uid, let requested = requestedUserID {
            if requested == currentUserID {
                if !dto.unchanged {
                    let uidBundle = RemoteConfigBundle(
                        version: dto.version,
                        values: dto.values,
                        experimentAssignments: dto.experimentAssignments,
                        fetchedAt: response.serverTime
                    )
                    snapshotStore.mutatePending { $0.replacingUID(with: uidBundle, owner: requested) }
                    do {
                        try diskStore.writeUIDPending(userID: requested, bundle: uidBundle.asPersisted())
                    } catch {
                        logger.error("write uid.pending failed: \(error.localizedDescription, privacy: .public)")
                    }
                }
            } else {
                uidDiscarded = true
                emit("remote_config_fetch_discarded", [
                    "scope": .string("uid"),
                    "reason_code": .string("uid_changed")
                ])
            }
        }

        let appliedUIDKeys = (uidDiscarded ? 0 : response.uid?.values.count ?? 0)
        let totalKeys = response.did.values.count + appliedUIDKeys
        let durationMs = Int(Date().timeIntervalSince(startedAt) * 1000)
        emit("remote_config_fetch_success", [
            "scope": .string(scopeLabel),
            "duration_ms": .int(Int64(durationMs)),
            "key_count": .int(Int64(totalKeys)),
            "server_version": .string(response.did.version),
            "unchanged": .bool(response.did.unchanged)
        ])
        debugMirror.record(RemoteConfigDebugMirror.Entry(
            trigger: trigger.rawValue,
            scope: scopeLabel,
            outcome: "success",
            durationMs: durationMs,
            serverVersion: response.did.version
        ))
    }

    private func buildRequest() -> RemoteConfigFetchRequest {
        let active = snapshotStore.currentActive()
        let version = appVersionProvider()
        return RemoteConfigFetchRequest(
            did: effectiveDeviceIDProvider.currentDeviceID(),
            userID: currentUserID,
            appVersion: version.version,
            buildNumber: version.build,
            os: version.os,
            locale: version.locale,
            knownKeys: knownKeys,
            didActiveVersion: active.did.version.isEmpty ? nil : active.did.version,
            uidActiveVersion: active.uid?.version
        )
    }

    private func reasonCode(for error: RemoteConfigTransportError) -> String {
        switch error {
        case .network: return "network"
        case .rateLimited: return "rate_limited"
        case let .serverFailure(code): return "server_\(code)"
        case let .clientFailure(code): return "client_\(code)"
        case .decoding: return "decode"
        case .protocolMismatch: return "protocol"
        }
    }

    private func emit(_ name: String, _ parameters: [String: RemoteConfigEventValue]) {
        let event = RemoteConfigObservedEvent(name: name, parameters: parameters)
        metrics.record(event)
        logSink.record(event)
    }
}

private struct NullTransport: RemoteConfigTransportType {
    func fetch(_ request: RemoteConfigFetchRequest) async throws -> RemoteConfigFetchResponse {
        throw RemoteConfigTransportError.network
    }
}
