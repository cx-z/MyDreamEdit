import Foundation

enum AuthProvider: String, Codable, CaseIterable {
    case apple
    case phoneOTP
    case emailOTP
    case password
}

extension AuthProvider {
    var displayName: String {
        switch self {
        case .apple: return "Apple"
        case .phoneOTP: return "Phone"
        case .emailOTP: return "Email"
        case .password: return "Password"
        }
    }
}
