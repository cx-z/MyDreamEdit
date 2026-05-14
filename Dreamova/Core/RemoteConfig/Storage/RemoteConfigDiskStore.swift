import Foundation
import os

/// JSON-on-disk implementation rooted at
/// `Library/Application Support/RemoteConfig/` (configurable for tests).
nonisolated final class RemoteConfigDiskStore: RemoteConfigStoreType, @unchecked Sendable {
    static let defaultDirectoryName = "RemoteConfig"

    private let rootURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let logger = Logger(subsystem: "app.baifenmao.com.Dreamova", category: "remoteconfig.disk")

    init(rootURL: URL = RemoteConfigDiskStore.defaultRootURL()) {
        self.rootURL = rootURL
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
        try? FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(
            at: rootURL.appendingPathComponent("uid", isDirectory: true),
            withIntermediateDirectories: true
        )
    }

    static func defaultRootURL() -> URL {
        let fm = FileManager.default
        let base = (try? fm.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? fm.temporaryDirectory
        return base.appendingPathComponent(defaultDirectoryName, isDirectory: true)
    }

    // MARK: DID

    func readDIDActive() throws -> PersistedSnapshot? {
        try readSnapshot(at: didActiveURL)
    }

    func readDIDPending() throws -> PersistedSnapshot? {
        try readSnapshot(at: didPendingURL)
    }

    func writeDIDActive(bundle: PersistedSnapshot) throws {
        try writeSnapshot(bundle, at: didActiveURL)
    }

    func writeDIDPending(bundle: PersistedSnapshot) throws {
        try writeSnapshot(bundle, at: didPendingURL)
    }

    func promoteDIDPendingIfPresent() throws -> PersistedSnapshot? {
        guard let pending = try readSnapshot(at: didPendingURL) else { return nil }
        try replace(file: didPendingURL, ontoActive: didActiveURL)
        return pending
    }

    // MARK: UID

    func readUIDActive(userID: String) throws -> PersistedSnapshot? {
        try readSnapshot(at: uidActiveURL(for: userID))
    }

    func readUIDPending(userID: String) throws -> PersistedSnapshot? {
        try readSnapshot(at: uidPendingURL(for: userID))
    }

    func writeUIDActive(userID: String, bundle: PersistedSnapshot) throws {
        try writeSnapshot(bundle, at: uidActiveURL(for: userID))
    }

    func writeUIDPending(userID: String, bundle: PersistedSnapshot) throws {
        try writeSnapshot(bundle, at: uidPendingURL(for: userID))
    }

    func promoteUIDPendingIfPresent(userID: String) throws -> PersistedSnapshot? {
        let pendingURL = uidPendingURL(for: userID)
        guard let pending = try readSnapshot(at: pendingURL) else { return nil }
        try replace(file: pendingURL, ontoActive: uidActiveURL(for: userID))
        return pending
    }

    func deleteUID(userID: String) {
        let safe = sanitize(userID)
        try? FileManager.default.removeItem(at: uidActiveURL(forSanitized: safe))
        try? FileManager.default.removeItem(at: uidPendingURL(forSanitized: safe))
    }

    // MARK: Private

    private var didActiveURL: URL { rootURL.appendingPathComponent("did.json") }
    private var didPendingURL: URL { rootURL.appendingPathComponent("did.pending.json") }

    private func uidActiveURL(for userID: String) -> URL {
        uidActiveURL(forSanitized: sanitize(userID))
    }
    private func uidPendingURL(for userID: String) -> URL {
        uidPendingURL(forSanitized: sanitize(userID))
    }
    private func uidActiveURL(forSanitized userID: String) -> URL {
        rootURL.appendingPathComponent("uid", isDirectory: true)
            .appendingPathComponent("\(userID).json")
    }
    private func uidPendingURL(forSanitized userID: String) -> URL {
        rootURL.appendingPathComponent("uid", isDirectory: true)
            .appendingPathComponent("\(userID).pending.json")
    }

    /// User IDs come from the auth layer; we still strip path separators and
    /// quote chars before using them as filenames so a malformed value cannot
    /// escape the directory.
    private func sanitize(_ userID: String) -> String {
        userID.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .replacingOccurrences(of: "..", with: "_")
            .replacingOccurrences(of: "\"", with: "_")
    }

    private func readSnapshot(at url: URL) throws -> PersistedSnapshot? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        do {
            let decoded = try decoder.decode(PersistedSnapshot.self, from: data)
            guard decoded.schemaVersion == PersistedSnapshot.currentSchemaVersion else {
                logger.error("snapshot schema mismatch at \(url.path, privacy: .public); quarantining")
                quarantine(url: url)
                return nil
            }
            return decoded
        } catch {
            logger.error("decode failed at \(url.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            quarantine(url: url)
            return nil
        }
    }

    private func writeSnapshot(_ snapshot: PersistedSnapshot, at url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try encoder.encode(snapshot)
        try data.write(to: url, options: .atomic)
    }

    private func replace(file source: URL, ontoActive target: URL) throws {
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: source, to: target)
    }

    private func quarantine(url: URL) {
        let stamp = Int(Date().timeIntervalSince1970)
        let quarantined = url.deletingLastPathComponent()
            .appendingPathComponent("\(url.lastPathComponent).corrupt.\(stamp)")
        try? FileManager.default.moveItem(at: url, to: quarantined)
    }
}
