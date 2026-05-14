import Foundation

struct FeedEditOperation: Equatable {
    let operationID: String
    let sessionID: String
    let type: FeedEditOperationType
    let target: FeedEditTarget
    let payload: [String: String]
    let expectedVersion: Int
    let createdAt: Date
}
