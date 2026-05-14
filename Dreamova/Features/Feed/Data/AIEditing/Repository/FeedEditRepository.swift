import Foundation

protocol FeedEditRepositoryType {
    func createSession(feedItemID: String) async throws -> FeedEditSession
    func fetchSession(sessionID: String) async throws -> FeedEditSession
    func closeSession(sessionID: String) async
    func applyOperation(_ operation: FeedEditOperation) async throws -> FeedApplyOperationResponse
    func previewStream(sessionID: String) async throws -> AsyncThrowingStream<FeedEditPreviewState, Error>
    func startRender(sessionID: String, targetVersion: Int) async throws -> FeedRenderJob
    func fetchRenderJob(jobID: String) async throws -> FeedRenderJob
}

final class FeedEditRepository: FeedEditRepositoryType {
    private let sessionAPI: FeedEditSessionAPI
    private let previewAPI: FeedEditPreviewAPI
    private let renderAPI: FeedEditRenderAPI

    init(
        sessionAPI: FeedEditSessionAPI,
        previewAPI: FeedEditPreviewAPI,
        renderAPI: FeedEditRenderAPI
    ) {
        self.sessionAPI = sessionAPI
        self.previewAPI = previewAPI
        self.renderAPI = renderAPI
    }

    func createSession(feedItemID: String) async throws -> FeedEditSession {
        let response = try await sessionAPI.createSession(
            request: FeedCreateSessionRequest(feedItemID: feedItemID)
        )
        return response.session
    }

    func fetchSession(sessionID: String) async throws -> FeedEditSession {
        try await sessionAPI.fetchSession(sessionID: sessionID)
    }

    func closeSession(sessionID: String) async {
        await sessionAPI.closeSession(sessionID: sessionID)
    }

    func applyOperation(_ operation: FeedEditOperation) async throws -> FeedApplyOperationResponse {
        try await previewAPI.applyOperation(operation)
    }

    func previewStream(sessionID: String) async throws -> AsyncThrowingStream<FeedEditPreviewState, Error> {
        try await previewAPI.previewStream(sessionID: sessionID)
    }

    func startRender(sessionID: String, targetVersion: Int) async throws -> FeedRenderJob {
        try await renderAPI.startRender(
            request: FeedStartRenderRequest(sessionID: sessionID, targetVersion: targetVersion)
        )
    }

    func fetchRenderJob(jobID: String) async throws -> FeedRenderJob {
        try await renderAPI.fetchRenderJob(jobID: jobID)
    }
}
