import Foundation

enum FeedEditSessionStatus: String {
    case opening
    case active
    case closed
    case failed
}

struct FeedEditSession: Equatable {
    let sessionID: String
    let feedItemID: String
    let createdAt: Date
    var currentVersion: Int
    var status: FeedEditSessionStatus
}
