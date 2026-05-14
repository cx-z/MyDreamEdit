import Foundation

/// Mock boundary 2: simulates the Dreamova backend `/auth/exchange` endpoint
/// that turns a Firebase ID token into a Dreamova business session.
/// Replace with a real HTTP client when the backend is available.
final class MockAuthTokenExchangeAPI: AuthTokenExchangeAPIType {
    private let behavior: MockIOBehavior
    private let sessionLifetime: TimeInterval

    init(behavior: MockIOBehavior = .default,
         sessionLifetime: TimeInterval = 60 * 60 * 24 * 30) {
        self.behavior = behavior
        self.sessionLifetime = sessionLifetime
    }

    func exchange(
        firebaseUID: String,
        firebaseIDToken: String,
        method: AuthProvider
    ) async throws -> AppSession {
        try await Task.sleep(nanoseconds: behavior.delayNanoseconds)
        if behavior.shouldFail {
            throw AuthError.sessionExchangeFailed(reason: "mock timeout")
        }
        guard !firebaseIDToken.isEmpty else {
            throw AuthError.sessionExchangeFailed(reason: "missing firebase id token")
        }
        let now = Date()
        return AppSession(
            userID: "u_\(firebaseUID)",
            firebaseUID: firebaseUID,
            accessToken: "ak_" + UUID().uuidString,
            refreshToken: "rk_" + UUID().uuidString,
            expiresAt: now.addingTimeInterval(sessionLifetime),
            isNewUser: Bool.random(),
            primaryMethod: method,
            issuedAt: now
        )
    }
}
