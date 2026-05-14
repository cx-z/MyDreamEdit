import Foundation
import IGListKit

final class Comment: NSObject, ListDiffable {
    let id: String
    let authorName: String
    let content: String
    let replies: [CommentReply]

    init(id: String, authorName: String, content: String, replies: [CommentReply]) {
        self.id = id
        self.authorName = authorName
        self.content = content
        self.replies = replies
    }

    func diffIdentifier() -> NSObjectProtocol {
        id as NSString
    }

    func isEqual(toDiffableObject object: ListDiffable?) -> Bool {
        guard let other = object as? Comment else { return false }
        return id == other.id
            && authorName == other.authorName
            && content == other.content
            && repliesEqual(lhs: replies, rhs: other.replies)
    }

    private func repliesEqual(lhs: [CommentReply], rhs: [CommentReply]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for (left, right) in zip(lhs, rhs) {
            if left.id != right.id || left.authorName != right.authorName || left.content != right.content {
                return false
            }
        }
        return true
    }
}
