import Foundation

struct FeedApplyOperationResponse {
    let session: FeedEditSession
    let preview: FeedEditPreviewState
}

protocol FeedEditPreviewAPI {
    func applyOperation(_ operation: FeedEditOperation) async throws -> FeedApplyOperationResponse
    func previewStream(sessionID: String) async throws -> AsyncThrowingStream<FeedEditPreviewState, Error>
}

final class MockFeedEditPreviewAPI: FeedEditPreviewAPI {
    private let engine: FeedEditMockEngine

    init(engine: FeedEditMockEngine) {
        self.engine = engine
    }

    func applyOperation(_ operation: FeedEditOperation) async throws -> FeedApplyOperationResponse {
        let (session, preview) = try await engine.applyOperation(operation)
        return FeedApplyOperationResponse(session: session, preview: preview)
    }

    func previewStream(sessionID: String) async throws -> AsyncThrowingStream<FeedEditPreviewState, Error> {
        try await engine.previewStream(sessionID: sessionID)
    }
}
