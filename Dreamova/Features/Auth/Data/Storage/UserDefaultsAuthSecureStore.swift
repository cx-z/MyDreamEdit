import Foundation

/// Demo-grade session store backed by `UserDefaults`.
///
/// In production, replace with a Keychain-backed implementation that conforms
/// to `AuthSecureStoreType`. The repository depends only on the protocol so
/// this swap requires no business-layer changes.
final class UserDefaultsAuthSecureStore: AuthSecureStoreType {
    private let defaults: UserDefaults
    private let storageKey: String

    init(
        defaults: UserDefaults = .standard,
        storageKey: String = "com.dreamova.auth.session"
    ) {
        self.defaults = defaults
        self.storageKey = storageKey
    }

    func save(session: AppSession) throws {
        let data = try JSONEncoder().encode(session)
        defaults.set(data, forKey: storageKey)
    }

    func loadSession() throws -> AppSession? {
        guard let data = defaults.data(forKey: storageKey) else { return nil }
        return try JSONDecoder().decode(AppSession.self, from: data)
    }

    func clearSession() throws {
        defaults.removeObject(forKey: storageKey)
    }
}
