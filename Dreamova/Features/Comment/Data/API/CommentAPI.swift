import Foundation

struct CommentRequest {
    let feedItemID: String
    let page: Int
    let pageSize: Int
}

struct PostCommentRequest {
    let feedItemID: String
    let content: String
    let authorName: String
}

struct CommentResponse {
    let comments: [Comment]
    let nextPage: Int?
}

protocol CommentAPI {
    func fetchComments(request: CommentRequest) async throws -> CommentResponse
    func postComment(request: PostCommentRequest) async throws -> Comment
}

final class MockCommentAPI: CommentAPI {
    private let behavior: MockIOBehavior

    init(behavior: MockIOBehavior = .default) {
        self.behavior = behavior
    }

    func fetchComments(request: CommentRequest) async throws -> CommentResponse {
        try await Task.sleep(nanoseconds: behavior.delayNanoseconds)

        if behavior.shouldFail {
            throw MockAPIError.simulatedTimeout
        }

        if behavior.shouldReturnEmpty {
            return CommentResponse(comments: [], nextPage: nil)
        }

        let comments = CommentMockDataProvider.comments(for: request.feedItemID)
        return CommentResponse(comments: comments, nextPage: nil)
    }

    func postComment(request: PostCommentRequest) async throws -> Comment {
        try await Task.sleep(nanoseconds: behavior.delayNanoseconds)

        if behavior.shouldFail {
            throw MockAPIError.simulatedServer(code: 503, message: "Comment post mock failure")
        }

        return CommentMockDataProvider.addComment(
            content: request.content,
            for: request.feedItemID,
            authorName: request.authorName
        )
    }
}
