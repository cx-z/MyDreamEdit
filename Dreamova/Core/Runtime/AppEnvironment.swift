import Foundation

nonisolated struct AppEnvironment: Sendable {
    let values: [String: String]

    static var live: AppEnvironment {
        AppEnvironment(values: ProcessInfo.processInfo.environment)
    }

    func value(for key: String) -> String? {
        values[key]
    }
}
