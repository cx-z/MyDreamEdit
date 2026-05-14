import Foundation

/// Errors a transport can surface to the SDK pipeline.
///
/// The case set is deliberately small; real transports should map their
/// underlying error types (URLError, gRPC, etc.) onto one of these four
/// shapes so the retry / rate-limit policies stay implementation-agnostic.
nonisolated enum AnalyticsTransportError: Error, Sendable, Equatable {
    /// Connection-level failure (no response received).
    case network
    /// Backend signalled rate limiting. `retryAfter` is in seconds when known.
    case rateLimited(retryAfter: TimeInterval?)
    /// Backend returned 5xx.
    case serverFailure(code: Int)
    /// Backend returned 4xx. Not retried.
    case clientFailure(code: Int)
}

extension AnalyticsTransportError {
    /// Whether the retry policy should attempt this batch again.
    var isRetryable: Bool {
        switch self {
        case .network, .serverFailure, .rateLimited:
            return true
        case .clientFailure:
            return false
        }
    }
}
