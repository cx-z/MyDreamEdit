import Foundation

nonisolated struct RemoteConfigFetchResponse: Codable, Sendable {
    let did: ConfigBundleDTO
    let uid: ConfigBundleDTO?
    let serverTime: Date
}

nonisolated struct ConfigBundleDTO: Codable, Sendable {
    let version: String
    let values: [String: JSONValue]
    let experimentAssignments: [String: String]
    let unchanged: Bool
}
