import Foundation

struct FeedStartRenderRequest {
    let sessionID: String
    let targetVersion: Int
}

protocol FeedEditRenderAPI {
    func startRender(request: FeedStartRenderRequest) async throws -> FeedRenderJob
    func fetchRenderJob(jobID: String) async throws -> FeedRenderJob
}

final class MockFeedEditRenderAPI: FeedEditRenderAPI {
    private let engine: FeedEditMockEngine

    init(engine: FeedEditMockEngine) {
        self.engine = engine
    }

    func startRender(request: FeedStartRenderRequest) async throws -> FeedRenderJob {
        try await engine.startRender(
            sessionID: request.sessionID,
            targetVersion: request.targetVersion
        )
    }

    func fetchRenderJob(jobID: String) async throws -> FeedRenderJob {
        try await engine.fetchRenderJob(jobID: jobID)
    }
}
