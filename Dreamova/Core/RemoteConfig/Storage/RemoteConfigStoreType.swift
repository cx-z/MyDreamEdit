import Foundation

/// Disk-layer protocol used by the pipeline actor.
///
/// The protocol is `Sendable` because the pipeline calls these from an
/// `actor`; implementations must be internally thread-safe.
nonisolated protocol RemoteConfigStoreType: Sendable {
    func readDIDActive() throws -> PersistedSnapshot?
    func readDIDPending() throws -> PersistedSnapshot?
    func writeDIDActive(bundle: PersistedSnapshot) throws
    func writeDIDPending(bundle: PersistedSnapshot) throws
    func promoteDIDPendingIfPresent() throws -> PersistedSnapshot?

    func readUIDActive(userID: String) throws -> PersistedSnapshot?
    func readUIDPending(userID: String) throws -> PersistedSnapshot?
    func writeUIDActive(userID: String, bundle: PersistedSnapshot) throws
    func writeUIDPending(userID: String, bundle: PersistedSnapshot) throws
    func promoteUIDPendingIfPresent(userID: String) throws -> PersistedSnapshot?

    func deleteUID(userID: String)
}
