import Foundation

nonisolated enum RemoteConfigTransportError: Error, Sendable, Equatable {
    case network
    case rateLimited(retryAfter: TimeInterval?)
    case serverFailure(code: Int)
    case clientFailure(code: Int)
    case decoding
    case protocolMismatch
}

extension RemoteConfigTransportError {
    var isRetryable: Bool {
        switch self {
        case .network, .serverFailure, .rateLimited:
            return true
        case .clientFailure, .decoding, .protocolMismatch:
            return false
        }
    }
}
