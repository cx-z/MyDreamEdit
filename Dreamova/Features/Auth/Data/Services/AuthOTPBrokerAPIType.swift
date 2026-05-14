import Foundation

protocol AuthOTPBrokerAPIType {
    func sendEmailOTP(email: String) async throws
    func verifyEmailOTPAndIssueCustomToken(email: String, code: String) async throws -> String
}
