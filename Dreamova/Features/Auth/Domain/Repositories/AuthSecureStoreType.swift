import Foundation

protocol AuthSecureStoreType {
    func save(session: AppSession) throws
    func loadSession() throws -> AppSession?
    func clearSession() throws
}
