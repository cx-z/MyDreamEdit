import Foundation

/// Mock boundary 3: simulates the Dreamova email OTP broker that sends the
/// code and exchanges it for a Firebase Custom Token. Replace with a real
/// HTTP client when the backend is available.
final class MockAuthOTPBrokerAPI: AuthOTPBrokerAPIType {
    static let demoVerificationCode = "123456"

    private let behavior: MockIOBehavior
    private var sentCodes: [String: String] = [:]

    init(behavior: MockIOBehavior = .default) {
        self.behavior = behavior
    }

    func sendEmailOTP(email: String) async throws {
        try await Task.sleep(nanoseconds: behavior.delayNanoseconds)
        if behavior.shouldFail { throw AuthError.networkUnavailable }
        sentCodes[email] = Self.demoVerificationCode
    }

    func verifyEmailOTPAndIssueCustomToken(email: String, code: String) async throws -> String {
        try await Task.sleep(nanoseconds: behavior.delayNanoseconds)
        guard let expected = sentCodes[email], expected == code else {
            throw AuthError.verificationCodeInvalid
        }
        sentCodes.removeValue(forKey: email)
        return "ctok_" + UUID().uuidString
    }
}
