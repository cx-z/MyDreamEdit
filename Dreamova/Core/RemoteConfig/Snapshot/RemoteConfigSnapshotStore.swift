import Foundation
import os

/// Holds the two snapshots — `active` and `pending` — that back every read.
///
/// Writes happen on the pipeline actor; reads happen synchronously from any
/// thread. The lock window only covers a single pointer load of the snapshot
/// struct, so JSON decoding never runs under the lock.
nonisolated final class RemoteConfigSnapshotStore: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock<State>(initialState: State())
    private let logger = Logger(subsystem: "app.baifenmao.com.Dreamova", category: "remoteconfig.snapshot")

    private struct State: Sendable {
        var active: RemoteConfigSnapshot = .empty
        var pending: RemoteConfigSnapshot = .empty
    }

    func replaceActive(with snapshot: RemoteConfigSnapshot) {
        lock.withLock { $0.active = snapshot }
    }

    func replacePending(with snapshot: RemoteConfigSnapshot) {
        lock.withLock { $0.pending = snapshot }
    }

    func mutateActive(_ transform: (RemoteConfigSnapshot) -> RemoteConfigSnapshot) {
        lock.withLock { $0.active = transform($0.active) }
    }

    func mutatePending(_ transform: (RemoteConfigSnapshot) -> RemoteConfigSnapshot) {
        lock.withLock { $0.pending = transform($0.pending) }
    }

    func currentActive() -> RemoteConfigSnapshot {
        lock.withLock { $0.active }
    }

    func currentPending() -> RemoteConfigSnapshot {
        lock.withLock { $0.pending }
    }

    /// Resolve a typed value per §6.2 of the spec. The optional onMissingUID
    /// callback lets the pipeline emit `remote_config_uid_read_without_session`
    /// without re-checking conditions in the call site.
    func value<T>(
        for key: RemoteConfigKey<T>,
        currentUserID: String?,
        onMissingUIDSession: ((_ keyName: String) -> Void)? = nil,
        onDecodeFailure: ((_ keyName: String, _ target: String) -> Void)? = nil
    ) -> T {
        let snapshots = lock.withLock { ($0.active, $0.pending) }
        let (active, pending) = snapshots

        if key.scope == .uid {
            guard let user = currentUserID, !user.isEmpty else {
                onMissingUIDSession?(key.name)
                return key.defaultValue
            }
            if active.uidOwner != user {
                return key.defaultValue
            }
        }

        let jsonValue: JSONValue?
        switch key.applyPolicy {
        case .immediate:
            jsonValue = jsonValueFor(key: key, in: pending)
                ?? jsonValueFor(key: key, in: active)
        case .nextColdStart:
            jsonValue = jsonValueFor(key: key, in: active)
        }

        guard let resolved = jsonValue else {
            return key.defaultValue
        }
        do {
            return try RemoteConfigDecoder.decode(T.self, from: resolved)
        } catch {
            onDecodeFailure?(key.name, String(describing: T.self))
            logger.debug("decode failed for key \(key.name, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return key.defaultValue
        }
    }

    private func jsonValueFor<T>(
        key: RemoteConfigKey<T>,
        in snapshot: RemoteConfigSnapshot
    ) -> JSONValue? {
        switch key.scope {
        case .did:
            return snapshot.did.values[key.name]
        case .uid:
            return snapshot.uid?.values[key.name]
        }
    }
}
