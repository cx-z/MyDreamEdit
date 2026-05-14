import Foundation

struct FirebaseAuthResult: Equatable {
    let uid: String
}

protocol FirebaseAuthServiceType: AnyObject {
    func signInWithApple() async throws -> FirebaseAuthResult

    func sendPhoneVerificationCode(phone: String) async throws -> String
    func verifyPhoneCode(verificationID: String, code: String) async throws -> FirebaseAuthResult

    func signInWithCustomToken(_ token: String) async throws -> FirebaseAuthResult
    func signInWithPassword(email: String, password: String) async throws -> FirebaseAuthResult

    func currentIDToken(forceRefresh: Bool) async throws -> String

    func signOut() throws
}
