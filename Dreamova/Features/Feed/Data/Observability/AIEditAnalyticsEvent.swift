import Foundation

/// AI-editing analytics event catalogue (spec §5.7).
///
/// Covers the full set of events the spec defines; V1 wires the
/// high-signal ones from `FeedEditViewModel` (`session_created`,
/// `operation_submitted/acked/failed`, `preview_frame_received`,
/// `render_started/succeeded/failed`) and `FeedEditCoordinator`
/// (`entered`, `exited`). Less-instrumented cases such as
/// `preview_stalled` stay in the enum so future call sites can adopt
/// them without expanding the schema.
nonisolated enum AIEditAnalyticsEvent: Trackable {
    case entered(itemID: String)
    case sessionCreated(itemID: String, durationMs: Int, succeeded: Bool, reason: String?)
    case operationSubmitted(sessionID: String, opType: String, expectedVersion: Int)
    case operationAcked(sessionID: String, opType: String, version: Int, durationMs: Int)
    case operationFailed(sessionID: String, opType: String, reasonCode: String)
    case previewFrameReceived(sessionID: String, version: Int, latencyMs: Int)
    case previewStalled(sessionID: String, version: Int)
    case renderStarted(sessionID: String, targetVersion: Int)
    case renderSucceeded(sessionID: String, jobID: String, durationMs: Int, pollCount: Int)
    case renderFailed(sessionID: String, jobID: String, reasonCode: String, pollCount: Int)
    case exited(sessionID: String, dwellMs: Int, opCount: Int, didRender: Bool)

    var name: String {
        switch self {
        case .entered: return "ai_edit_entered"
        case .sessionCreated: return "ai_edit_session_created"
        case .operationSubmitted: return "ai_edit_operation_submitted"
        case .operationAcked: return "ai_edit_operation_acked"
        case .operationFailed: return "ai_edit_operation_failed"
        case .previewFrameReceived: return "ai_edit_preview_frame_received"
        case .previewStalled: return "ai_edit_preview_stalled"
        case .renderStarted: return "ai_edit_render_started"
        case .renderSucceeded: return "ai_edit_render_succeeded"
        case .renderFailed: return "ai_edit_render_failed"
        case .exited: return "ai_edit_exited"
        }
    }

    var parameters: [String: AnalyticsValue] {
        switch self {
        case let .entered(itemID):
            return ["item_id": .string(itemID)]
        case let .sessionCreated(itemID, durationMs, succeeded, reason):
            var values: [String: AnalyticsValue] = [
                "item_id": .string(itemID),
                "duration_ms": .int(durationMs),
                "succeeded": .bool(succeeded)
            ]
            if let reason = reason {
                values["reason"] = .string(reason)
            }
            return values
        case let .operationSubmitted(sessionID, opType, expectedVersion):
            return [
                "session_id": .string(sessionID),
                "op_type": .string(opType),
                "expected_version": .int(expectedVersion)
            ]
        case let .operationAcked(sessionID, opType, version, durationMs):
            return [
                "session_id": .string(sessionID),
                "op_type": .string(opType),
                "version": .int(version),
                "duration_ms": .int(durationMs)
            ]
        case let .operationFailed(sessionID, opType, reasonCode):
            return [
                "session_id": .string(sessionID),
                "op_type": .string(opType),
                "reason_code": .string(reasonCode)
            ]
        case let .previewFrameReceived(sessionID, version, latencyMs):
            return [
                "session_id": .string(sessionID),
                "version": .int(version),
                "latency_ms": .int(latencyMs)
            ]
        case let .previewStalled(sessionID, version):
            return [
                "session_id": .string(sessionID),
                "version": .int(version)
            ]
        case let .renderStarted(sessionID, targetVersion):
            return [
                "session_id": .string(sessionID),
                "target_version": .int(targetVersion)
            ]
        case let .renderSucceeded(sessionID, jobID, durationMs, pollCount):
            return [
                "session_id": .string(sessionID),
                "job_id": .string(jobID),
                "duration_ms": .int(durationMs),
                "poll_count": .int(pollCount)
            ]
        case let .renderFailed(sessionID, jobID, reasonCode, pollCount):
            return [
                "session_id": .string(sessionID),
                "job_id": .string(jobID),
                "reason_code": .string(reasonCode),
                "poll_count": .int(pollCount)
            ]
        case let .exited(sessionID, dwellMs, opCount, didRender):
            return [
                "session_id": .string(sessionID),
                "dwell_ms": .int(dwellMs),
                "op_count": .int(opCount),
                "did_render": .bool(didRender)
            ]
        }
    }
}
