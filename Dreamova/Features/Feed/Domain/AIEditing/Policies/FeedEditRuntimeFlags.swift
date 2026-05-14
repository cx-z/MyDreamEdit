import Foundation

enum FeedEditRuntimeFlags {
    static var sessionInitDelayMs: Int {
        intValue(for: "DREAMOVA_AI_EDIT_SESSION_INIT_DELAY_MS", default: 320, min: 80, max: 2_000)
    }

    static var operationAckDelayMs: Int {
        intValue(for: "DREAMOVA_AI_EDIT_OPERATION_ACK_DELAY_MS", default: 180, min: 40, max: 1_500)
    }

    static var previewEmitDelayMs: Int {
        intValue(for: "DREAMOVA_AI_EDIT_PREVIEW_EMIT_DELAY_MS", default: 240, min: 50, max: 2_000)
    }

    static var renderPollDelayMs: Int {
        intValue(for: "DREAMOVA_AI_EDIT_RENDER_POLL_DELAY_MS", default: 600, min: 80, max: 3_000)
    }

    static var renderSuccessPollCount: Int {
        intValue(for: "DREAMOVA_AI_EDIT_RENDER_SUCCESS_POLLS", default: 3, min: 1, max: 10)
    }

    static var shouldSimulateIntermittentOperationFailure: Bool {
        boolValue(for: "DREAMOVA_AI_EDIT_FAIL_OPERATION", default: false)
    }

    static var shouldSimulateRenderFailure: Bool {
        boolValue(for: "DREAMOVA_AI_EDIT_FAIL_RENDER", default: false)
    }

    private static func boolValue(for key: String, default defaultValue: Bool) -> Bool {
        guard let raw = ProcessInfo.processInfo.environment[key]?.lowercased() else {
            return defaultValue
        }
        switch raw {
        case "1", "true", "yes", "on":
            return true
        case "0", "false", "no", "off":
            return false
        default:
            return defaultValue
        }
    }

    private static func intValue(for key: String, default defaultValue: Int, min minValue: Int, max maxValue: Int) -> Int {
        guard let raw = ProcessInfo.processInfo.environment[key], let parsed = Int(raw) else {
            return defaultValue
        }
        return min(max(parsed, minValue), maxValue)
    }
}
