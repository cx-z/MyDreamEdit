import Foundation

enum MockAPIError: LocalizedError {
    case simulatedTimeout
    case simulatedServer(code: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .simulatedTimeout:
            return "Request timed out (mock)"
        case let .simulatedServer(code, message):
            return "Server error \(code): \(message) (mock)"
        }
    }
}

struct MockIOBehavior {
    var delayNanoseconds: UInt64
    var shouldFail: Bool
    var shouldReturnEmpty: Bool

    static let `default` = MockIOBehavior(
        delayNanoseconds: 400_000_000,
        shouldFail: false,
        shouldReturnEmpty: false
    )
}
