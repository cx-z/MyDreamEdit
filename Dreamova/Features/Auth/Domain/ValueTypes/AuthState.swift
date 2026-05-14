import Foundation

enum AuthState: Equatable {
    case signedOut
    case authenticating(provider: AuthProvider)
    case firebaseAuthed(uid: String)
    case sessionExchanging(uid: String)
    case sessionReady(session: AppSession)
    case failed(AuthError, recoverable: Bool)
}

extension AuthState {
    var isLoading: Bool {
        switch self {
        case .authenticating, .firebaseAuthed, .sessionExchanging:
            return true
        default:
            return false
        }
    }
}
