import Foundation

final class CommentReply {
    let id: String
    let authorName: String
    let content: String

    init(id: String, authorName: String, content: String) {
        self.id = id
        self.authorName = authorName
        self.content = content
    }
}
