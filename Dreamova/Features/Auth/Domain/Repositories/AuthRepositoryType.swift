import Foundation

extension Notification.Name {
    static let authStateDidChange = Notification.Name("com.dreamova.auth.stateDidChange")
}

enum AuthNotificationKey {
    static let state = "state"
}

protocol AuthRepositoryType: AnyObject {
    var currentState: AuthState { get }
    var currentSession: AppSession? { get }

    func restoreSessionIfAvailable() async

    func loginWithApple() async

    func sendPhoneVerificationCode(phone: String) async throws -> String
    func loginWithPhoneOTP(verificationID: String, code: String) async

    func sendEmailVerificationCode(email: String) async throws
    func loginWithEmailOTP(email: String, code: String) async

    func loginWithPassword(email: String, password: String) async

    func logout() async
}
