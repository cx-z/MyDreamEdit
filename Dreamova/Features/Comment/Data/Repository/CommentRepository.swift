import Foundation

protocol CommentRepositoryType {
    func fetchComments(feedItemID: String) async throws -> [Comment]
    func postComment(feedItemID: String, content: String, authorName: String) async throws -> Comment
}

final class CommentRepository: CommentRepositoryType {
    private let api: CommentAPI

    init(api: CommentAPI) {
        self.api = api
    }

    func fetchComments(feedItemID: String) async throws -> [Comment] {
        let response = try await api.fetchComments(
            request: CommentRequest(feedItemID: feedItemID, page: 1, pageSize: 30)
        )
        return response.comments
    }

    func postComment(feedItemID: String, content: String, authorName: String = "You") async throws -> Comment {
        try await api.postComment(
            request: PostCommentRequest(feedItemID: feedItemID, content: content, authorName: authorName)
        )
    }
}
