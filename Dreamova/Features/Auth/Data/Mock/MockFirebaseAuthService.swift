import Foundation

/// Mock boundary 1: simulates Firebase Authentication.
/// Replace this single class with a real `FirebaseAuthServiceType` implementation
/// (wrapping the Firebase iOS SDK) to switch from demo to production.
final class MockFirebaseAuthService: FirebaseAuthServiceType {
    static let demoVerificationCode = "123456"

    private let behavior: MockIOBehavior
    private var currentUID: String?
    private var currentIDTokenValue: String?
    private var pendingPhoneVerifications: [String: String] = [:]

    init(behavior: MockIOBehavior = .default) {
        self.behavior = behavior
    }

    func signInWithApple() async throws -> FirebaseAuthResult {
        try await simulateIO()
        return makeResult(uidPrefix: "apple")
    }

    func sendPhoneVerificationCode(phone: String) async throws -> String {
        try await simulateIO()
        let verificationID = "vid_" + UUID().uuidString
        pendingPhoneVerifications[verificationID] = phone
        return verificationID
    }

    func verifyPhoneCode(verificationID: String, code: String) async throws -> FirebaseAuthResult {
        try await simulateIO()
        guard pendingPhoneVerifications[verificationID] != nil else {
            throw AuthError.verificationCodeInvalid
        }
        guard code == Self.demoVerificationCode else {
            throw AuthError.verificationCodeInvalid
        }
        pendingPhoneVerifications.removeValue(forKey: verificationID)
        return makeResult(uidPrefix: "phone")
    }

    func signInWithCustomToken(_ token: String) async throws -> FirebaseAuthResult {
        try await simulateIO()
        guard token.hasPrefix("ctok_") else { throw AuthError.credentialInvalid }
        return makeResult(uidPrefix: "email")
    }

    func signInWithPassword(email: String, password: String) async throws -> FirebaseAuthResult {
        try await simulateIO()
        if password == "wrong" { throw AuthError.credentialInvalid }
        return makeResult(uidPrefix: "pwd")
    }

    func currentIDToken(forceRefresh: Bool) async throws -> String {
        try await simulateIO()
        guard let token = currentIDTokenValue else { throw AuthError.credentialInvalid }
        return token
    }

    func signOut() throws {
        currentUID = nil
        currentIDTokenValue = nil
    }

    private func makeResult(uidPrefix: String) -> FirebaseAuthResult {
        let shortID = String(UUID().uuidString.prefix(8))
        let uid = "\(uidPrefix)_\(shortID)"
        currentUID = uid
        currentIDTokenValue = "fb_idtoken_\(uid)_\(String(UUID().uuidString.prefix(6)))"
        return FirebaseAuthResult(uid: uid)
    }

    private func simulateIO() async throws {
        try await Task.sleep(nanoseconds: behavior.delayNanoseconds)
        if behavior.shouldFail { throw AuthError.networkUnavailable }
    }
}
