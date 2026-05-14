import Foundation

enum FeedNetworkPathSignal: String {
    case offline
    case constrained
    case expensive
    case normal

    var isWeak: Bool {
        switch self {
        case .normal:
            return false
        case .offline, .constrained, .expensive:
            return true
        }
    }
}

enum FeedNetworkExperienceState: String {
    case healthy
    case weakConnection
    case serviceRateLimited
    case serviceUnavailable
    case mediaDegraded
    case offlineWithCache
    case offlineNoCache
}

struct FeedNetworkExperienceSnapshot {
    let state: FeedNetworkExperienceState
    let pathSignal: FeedNetworkPathSignal
    let hasUsableCache: Bool
    let requestFailureRate: Double
    let videoFirstFrameFailureRate: Double
}
