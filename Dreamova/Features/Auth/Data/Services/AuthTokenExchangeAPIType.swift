import Foundation

protocol AuthTokenExchangeAPIType {
    func exchange(
        firebaseUID: String,
        firebaseIDToken: String,
        method: AuthProvider
    ) async throws -> AppSession
}
