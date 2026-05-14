import Foundation

enum FeedEditAPIError: LocalizedError {
    case sessionNotFound
    case sessionClosed
    case operationRejected(String)
    case renderJobNotFound
    case renderFailed(String)

    var errorDescription: String? {
        switch self {
        case .sessionNotFound:
            return "Edit session not found."
        case .sessionClosed:
            return "Edit session already closed."
        case let .operationRejected(reason):
            return "Operation rejected: \(reason)"
        case .renderJobNotFound:
            return "Render job not found."
        case let .renderFailed(message):
            return "Render failed: \(message)"
        }
    }
}

actor FeedEditMockEngine {
    private struct SessionRecord {
        var session: FeedEditSession
        let scenario: FeedEditMockScenario
        let channel: MockPreviewStreamChannel
    }

    private struct RenderJobRecord {
        var job: FeedRenderJob
        var pollCount: Int
        let scenario: FeedEditMockScenario
        let feedItemID: String
    }

    private var sessions: [String: SessionRecord] = [:]
    private var jobs: [String: RenderJobRecord] = [:]

    func createSession(feedItemID: String) async throws -> FeedEditSession {
        let scenario = await MainActor.run {
            FeedEditMockScenarioProvider.scenario(for: feedItemID)
        }
        try await sleep(milliseconds: scenario.sessionInitDelayMs)

        let sessionID = "edit-\(UUID().uuidString)"
        let session = FeedEditSession(
            sessionID: sessionID,
            feedItemID: feedItemID,
            createdAt: Date(),
            currentVersion: 0,
            status: .active
        )
        let channel = MockPreviewStreamChannel()
        sessions[sessionID] = SessionRecord(session: session, scenario: scenario, channel: channel)

        await channel.publish(
            FeedEditPreviewState(
                sessionID: sessionID,
                version: 0,
                status: .ready,
                latencyMs: scenario.sessionInitDelayMs,
                message: "Session ready"
            )
        )
        return session
    }

    func closeSession(sessionID: String) async {
        guard var record = sessions[sessionID] else { return }
        record.session.status = .closed
        sessions[sessionID] = record
        await record.channel.finish()
    }

    func fetchSession(sessionID: String) async throws -> FeedEditSession {
        guard let record = sessions[sessionID] else {
            throw FeedEditAPIError.sessionNotFound
        }
        return record.session
    }

    func previewStream(sessionID: String) async throws -> AsyncThrowingStream<FeedEditPreviewState, Error> {
        guard let record = sessions[sessionID] else {
            throw FeedEditAPIError.sessionNotFound
        }
        return await record.channel.stream()
    }

    func applyOperation(_ operation: FeedEditOperation) async throws -> (FeedEditSession, FeedEditPreviewState) {
        guard var record = sessions[operation.sessionID] else {
            throw FeedEditAPIError.sessionNotFound
        }
        guard record.session.status == .active else {
            throw FeedEditAPIError.sessionClosed
        }

        try await sleep(milliseconds: record.scenario.operationAckDelayMs)
        if record.scenario.shouldFailOperation && operation.expectedVersion % 4 == 0 {
            throw FeedEditAPIError.operationRejected("mock intermittent failure")
        }

        let newVersion = max(record.session.currentVersion + 1, operation.expectedVersion)
        record.session.currentVersion = newVersion
        sessions[operation.sessionID] = record

        let updatingState = FeedEditPreviewState(
            sessionID: operation.sessionID,
            version: newVersion,
            status: .updating,
            latencyMs: record.scenario.operationAckDelayMs,
            message: "Applying \(operation.type.rawValue)"
        )
        await record.channel.publish(updatingState)

        let activeState = FeedEditPreviewState(
            sessionID: operation.sessionID,
            version: newVersion,
            status: .active,
            latencyMs: record.scenario.previewEmitDelayMs,
            message: "Preview updated"
        )
        let channel = record.channel
        let emitDelay = record.scenario.previewEmitDelayMs
        Task {
            try? await Task.sleep(nanoseconds: UInt64(max(0, emitDelay)) * 1_000_000)
            await channel.publish(activeState)
        }
        return (record.session, activeState)
    }

    func startRender(sessionID: String, targetVersion: Int) async throws -> FeedRenderJob {
        guard let record = sessions[sessionID] else {
            throw FeedEditAPIError.sessionNotFound
        }
        let jobID = "render-\(UUID().uuidString)"
        let job = FeedRenderJob(
            jobID: jobID,
            sessionID: sessionID,
            targetVersion: targetVersion,
            status: .queued,
            progress: 0.0,
            artifact: nil,
            errorMessage: nil
        )
        jobs[jobID] = RenderJobRecord(
            job: job,
            pollCount: 0,
            scenario: record.scenario,
            feedItemID: record.session.feedItemID
        )
        return job
    }

    func fetchRenderJob(jobID: String) async throws -> FeedRenderJob {
        guard var record = jobs[jobID] else {
            throw FeedEditAPIError.renderJobNotFound
        }
        try await sleep(milliseconds: record.scenario.renderPollDelayMs)
        record.pollCount += 1

        if record.scenario.shouldFailRender && record.pollCount >= 2 {
            record.job = FeedRenderJob(
                jobID: record.job.jobID,
                sessionID: record.job.sessionID,
                targetVersion: record.job.targetVersion,
                status: .failed,
                progress: 1,
                artifact: nil,
                errorMessage: "Mock render failure"
            )
            jobs[jobID] = record
            return record.job
        }

        if record.pollCount >= record.scenario.renderSuccessPollCount {
            let feedItemID = record.feedItemID
            let targetVersion = record.job.targetVersion
            let artifact = await MainActor.run {
                FeedEditMockMediaProvider.renderedArtifact(
                    for: feedItemID,
                    version: targetVersion
                )
            }
            record.job = FeedRenderJob(
                jobID: record.job.jobID,
                sessionID: record.job.sessionID,
                targetVersion: record.job.targetVersion,
                status: .succeeded,
                progress: 1,
                artifact: artifact,
                errorMessage: nil
            )
            jobs[jobID] = record
            return record.job
        }

        let nextStatus: FeedRenderJobStatus = record.pollCount == 1 ? .queued : .running
        let progress = min(0.92, Double(record.pollCount) / Double(max(2, record.scenario.renderSuccessPollCount)))
        record.job = FeedRenderJob(
            jobID: record.job.jobID,
            sessionID: record.job.sessionID,
            targetVersion: record.job.targetVersion,
            status: nextStatus,
            progress: progress,
            artifact: nil,
            errorMessage: nil
        )
        jobs[jobID] = record
        return record.job
    }

    private func sleep(milliseconds: Int) async throws {
        let bounded = max(0, milliseconds)
        try await Task.sleep(nanoseconds: UInt64(bounded) * 1_000_000)
    }
}
