import Foundation

enum AuthError: LocalizedError, Equatable {
    case userCancelled
    case invalidInput(reason: String)
    case verificationCodeInvalid
    case credentialInvalid
    case providerUnavailable
    case networkUnavailable
    case rateLimited
    case sessionExchangeFailed(reason: String)
    case unknown(message: String)

    var code: String {
        switch self {
        case .userCancelled: return "user_cancelled"
        case .invalidInput: return "invalid_input"
        case .verificationCodeInvalid: return "code_invalid"
        case .credentialInvalid: return "credential_invalid"
        case .providerUnavailable: return "provider_unavailable"
        case .networkUnavailable: return "network_unavailable"
        case .rateLimited: return "rate_limited"
        case .sessionExchangeFailed: return "exchange_failed"
        case .unknown: return "unknown"
        }
    }

    var isRecoverable: Bool {
        switch self {
        case .providerUnavailable, .sessionExchangeFailed, .unknown:
            return true
        case .userCancelled, .invalidInput, .verificationCodeInvalid,
             .credentialInvalid, .networkUnavailable, .rateLimited:
            return true
        }
    }

    var errorDescription: String? {
        switch self {
        case .userCancelled:
            return "Cancelled."
        case let .invalidInput(reason):
            return reason
        case .verificationCodeInvalid:
            return "Verification code is invalid or expired."
        case .credentialInvalid:
            return "Invalid credentials. Please try again."
        case .providerUnavailable:
            return "Login provider is temporarily unavailable."
        case .networkUnavailable:
            return "Network unavailable. Please try again."
        case .rateLimited:
            return "Too many attempts. Please wait a moment."
        case let .sessionExchangeFailed(reason):
            return "Sign-in failed: \(reason)"
        case let .unknown(message):
            return message
        }
    }
}

extension AuthError {
    static func map(_ error: Error) -> AuthError {
        if let already = error as? AuthError { return already }
        return .unknown(message: error.localizedDescription)
    }
}
