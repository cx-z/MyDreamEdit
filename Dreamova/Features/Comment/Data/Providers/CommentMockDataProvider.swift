import Foundation

enum CommentMockDataProvider {
    private static var commentStore: [String: [Comment]] = [:]

    static func comments(for feedItemID: String) -> [Comment] {
        if let cachedComments = commentStore[feedItemID] {
            return cachedComments
        }

        let base = abs(feedItemID.hashValue)
        let topLevelCount = 3 + (base % 3) // 3...5

        let generatedComments = (0..<topLevelCount).map { idx in
            let replyCount = (base + idx) % 4 // 0...3
            let replies = (0..<replyCount).map { replyIndex in
                CommentReply(
                    id: "\(feedItemID)-c\(idx)-r\(replyIndex)",
                    authorName: "ReplyUser \(replyIndex + 1)",
                    content: "Reply \(replyIndex + 1) to comment \(idx + 1)"
                )
            }
            return Comment(
                id: "\(feedItemID)-c\(idx)",
                authorName: "Commenter \(idx + 1)",
                content: "This is comment \(idx + 1) for feed \(feedItemID).",
                replies: replies
            )
        }
        commentStore[feedItemID] = generatedComments
        return generatedComments
    }

    @discardableResult
    static func addComment(content: String, for feedItemID: String, authorName: String = "You") -> Comment {
        let newComment = Comment(
            id: "\(feedItemID)-c\(UUID().uuidString)",
            authorName: authorName,
            content: content,
            replies: []
        )
        var existingComments = comments(for: feedItemID)
        existingComments.append(newComment)
        commentStore[feedItemID] = existingComments
        return newComment
    }
}
