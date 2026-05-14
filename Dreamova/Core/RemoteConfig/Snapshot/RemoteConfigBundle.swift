import Foundation

nonisolated struct RemoteConfigBundle: Sendable, Equatable {
    let version: String
    let values: [String: JSONValue]
    let experimentAssignments: [String: String]
    let fetchedAt: Date?

    static let empty = RemoteConfigBundle(
        version: "",
        values: [:],
        experimentAssignments: [:],
        fetchedAt: nil
    )
}
