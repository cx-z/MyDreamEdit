import Foundation

struct FeedCreateSessionRequest {
    let feedItemID: String
}

struct FeedCreateSessionResponse {
    let session: FeedEditSession
}

protocol FeedEditSessionAPI {
    func createSession(request: FeedCreateSessionRequest) async throws -> FeedCreateSessionResponse
    func fetchSession(sessionID: String) async throws -> FeedEditSession
    func closeSession(sessionID: String) async
}

final class MockFeedEditSessionAPI: FeedEditSessionAPI {
    private let engine: FeedEditMockEngine

    init(engine: FeedEditMockEngine) {
        self.engine = engine
    }

    func createSession(request: FeedCreateSessionRequest) async throws -> FeedCreateSessionResponse {
        let session = try await engine.createSession(feedItemID: request.feedItemID)
        return FeedCreateSessionResponse(session: session)
    }

    func fetchSession(sessionID: String) async throws -> FeedEditSession {
        try await engine.fetchSession(sessionID: sessionID)
    }

    func closeSession(sessionID: String) async {
        await engine.closeSession(sessionID: sessionID)
    }
}
