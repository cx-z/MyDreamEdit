import Foundation

/// On-disk representation of a single config bundle (DID or per-UID).
nonisolated struct PersistedSnapshot: Codable, Sendable, Equatable {
    static let currentSchemaVersion: Int = 1

    let version: String
    let values: [String: JSONValue]
    let experimentAssignments: [String: String]
    let fetchedAt: Date
    let schemaVersion: Int

    func asBundle() -> RemoteConfigBundle {
        RemoteConfigBundle(
            version: version,
            values: values,
            experimentAssignments: experimentAssignments,
            fetchedAt: fetchedAt
        )
    }
}

extension RemoteConfigBundle {
    func asPersisted() -> PersistedSnapshot {
        PersistedSnapshot(
            version: version,
            values: values,
            experimentAssignments: experimentAssignments,
            fetchedAt: fetchedAt ?? Date(),
            schemaVersion: PersistedSnapshot.currentSchemaVersion
        )
    }
}
