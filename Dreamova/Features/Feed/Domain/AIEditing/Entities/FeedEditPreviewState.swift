import Foundation

enum FeedEditPreviewStatus: String {
    case connecting
    case ready
    case updating
    case active
    case stalled
}

struct FeedEditPreviewState: Equatable {
    let sessionID: String
    let version: Int
    let status: FeedEditPreviewStatus
    let latencyMs: Int
    let message: String
}
