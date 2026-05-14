import Foundation

/// Auth-domain analytics event catalogue (spec §5.6).
///
/// `AuthFailureStage` is attached to `authFail` so the backend can tell
/// where in the funnel the failure happened (provider step, Firebase
/// step, or backend exchange). `AuthLogoutTrigger` distinguishes user
/// taps from system-initiated logouts.
nonisolated enum AuthAnalyticsEvent: Trackable {
    case authViewExposed
    case authMethodTapped(method: AuthProvider)
    case authStart(method: AuthProvider)
    case authSendCodeRequested(method: AuthProvider)
    case authSendCodeSucceeded(method: AuthProvider)
    case authSendCodeFailed(method: AuthProvider, reasonCode: String)
    case authVerifyCodeFailed(method: AuthProvider, reasonCode: String)
    case authSuccess(method: AuthProvider, isNew: Bool, durationMs: Int)
    case authFail(method: AuthProvider, reasonCode: String, stage: AuthFailureStage)
    case authLogout(trigger: AuthLogoutTrigger)
    case authSessionRestored(ageDays: Int)

    var name: String {
        switch self {
        case .authViewExposed: return "auth_view_exposed"
        case .authMethodTapped: return "auth_method_tapped"
        case .authStart: return "auth_start"
        case .authSendCodeRequested: return "auth_send_code_requested"
        case .authSendCodeSucceeded: return "auth_send_code_succeeded"
        case .authSendCodeFailed: return "auth_send_code_failed"
        case .authVerifyCodeFailed: return "auth_verify_code_failed"
        case .authSuccess: return "auth_success"
        case .authFail: return "auth_fail"
        case .authLogout: return "auth_logout"
        case .authSessionRestored: return "auth_session_restored"
        }
    }

    var parameters: [String: AnalyticsValue] {
        switch self {
        case .authViewExposed:
            return [:]
        case let .authMethodTapped(method):
            return ["method": .string(method.rawValue)]
        case let .authStart(method):
            return ["method": .string(method.rawValue)]
        case let .authSendCodeRequested(method):
            return ["method": .string(method.rawValue)]
        case let .authSendCodeSucceeded(method):
            return ["method": .string(method.rawValue)]
        case let .authSendCodeFailed(method, reasonCode):
            return [
                "method": .string(method.rawValue),
                "reason_code": .string(reasonCode)
            ]
        case let .authVerifyCodeFailed(method, reasonCode):
            return [
                "method": .string(method.rawValue),
                "reason_code": .string(reasonCode)
            ]
        case let .authSuccess(method, isNew, durationMs):
            return [
                "method": .string(method.rawValue),
                "is_new_user": .bool(isNew),
                "duration_ms": .int(durationMs)
            ]
        case let .authFail(method, reasonCode, stage):
            return [
                "method": .string(method.rawValue),
                "reason_code": .string(reasonCode),
                "stage": .string(stage.rawValue)
            ]
        case let .authLogout(trigger):
            return ["trigger": .string(trigger.rawValue)]
        case let .authSessionRestored(ageDays):
            return ["age_days": .int(ageDays)]
        }
    }
}

/// Which step in the login funnel raised the error.
nonisolated enum AuthFailureStage: String, Sendable {
    /// Native provider step (e.g., Apple Sign-In sheet, Phone SMS gateway).
    case provider
    /// Firebase verification step (token issuance / verifyPhoneCode).
    case firebase
    /// Dreamova backend session exchange.
    case exchange
}

/// Why the session ended.
nonisolated enum AuthLogoutTrigger: String, Sendable {
    case user
    case expired
}
