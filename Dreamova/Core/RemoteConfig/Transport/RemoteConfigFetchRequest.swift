import Foundation

nonisolated struct RemoteConfigFetchRequest: Codable, Sendable {
    let did: String
    let userID: String?
    let appVersion: String
    let buildNumber: String
    let os: String
    let locale: String
    let knownKeys: [String]
    let didActiveVersion: String?
    let uidActiveVersion: String?
}
