import Foundation

struct FeedEditMockScenario {
    let sessionInitDelayMs: Int
    let operationAckDelayMs: Int
    let previewEmitDelayMs: Int
    let renderPollDelayMs: Int
    let renderSuccessPollCount: Int
    let shouldFailOperation: Bool
    let shouldFailRender: Bool
}

enum FeedEditMockScenarioProvider {
    static func scenario(for feedItemID: String) -> FeedEditMockScenario {
        let baseline = FeedEditMockScenario(
            sessionInitDelayMs: FeedEditRuntimeFlags.sessionInitDelayMs,
            operationAckDelayMs: FeedEditRuntimeFlags.operationAckDelayMs,
            previewEmitDelayMs: FeedEditRuntimeFlags.previewEmitDelayMs,
            renderPollDelayMs: FeedEditRuntimeFlags.renderPollDelayMs,
            renderSuccessPollCount: FeedEditRuntimeFlags.renderSuccessPollCount,
            shouldFailOperation: FeedEditRuntimeFlags.shouldSimulateIntermittentOperationFailure,
            shouldFailRender: FeedEditRuntimeFlags.shouldSimulateRenderFailure
        )

        let bucket = abs(feedItemID.hashValue) % 3
        switch bucket {
        case 0:
            return baseline
        case 1:
            return FeedEditMockScenario(
                sessionInitDelayMs: baseline.sessionInitDelayMs + 120,
                operationAckDelayMs: baseline.operationAckDelayMs + 60,
                previewEmitDelayMs: baseline.previewEmitDelayMs + 80,
                renderPollDelayMs: baseline.renderPollDelayMs + 120,
                renderSuccessPollCount: baseline.renderSuccessPollCount + 1,
                shouldFailOperation: baseline.shouldFailOperation,
                shouldFailRender: baseline.shouldFailRender
            )
        default:
            return FeedEditMockScenario(
                sessionInitDelayMs: baseline.sessionInitDelayMs,
                operationAckDelayMs: baseline.operationAckDelayMs + 30,
                previewEmitDelayMs: baseline.previewEmitDelayMs,
                renderPollDelayMs: baseline.renderPollDelayMs,
                renderSuccessPollCount: baseline.renderSuccessPollCount,
                shouldFailOperation: baseline.shouldFailOperation,
                shouldFailRender: baseline.shouldFailRender
            )
        }
    }
}
