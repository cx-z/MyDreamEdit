import Foundation

struct AppSession: Codable, Equatable {
    let userID: String
    let firebaseUID: String
    let accessToken: String
    let refreshToken: String
    let expiresAt: Date
    let isNewUser: Bool
    let primaryMethod: AuthProvider
    /// When the session was issued by the exchange endpoint. Optional so
    /// previously-serialised sessions on disk still decode after the
    /// field was added. Powers the `age_days` parameter of
    /// `auth_session_restored`.
    let issuedAt: Date?

    init(
        userID: String,
        firebaseUID: String,
        accessToken: String,
        refreshToken: String,
        expiresAt: Date,
        isNewUser: Bool,
        primaryMethod: AuthProvider,
        issuedAt: Date? = nil
    ) {
        self.userID = userID
        self.firebaseUID = firebaseUID
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.isNewUser = isNewUser
        self.primaryMethod = primaryMethod
        self.issuedAt = issuedAt
    }
}

extension AppSession {
    var isExpired: Bool { Date() >= expiresAt }
}
