import Foundation

nonisolated enum RemoteConfigError: Error, Sendable, Equatable {
    case missingSession
    case decodingFailed(key: String, targetType: String)
}
