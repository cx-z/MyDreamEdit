import Foundation

enum EmailValidator {
    private static let pattern = #"^[A-Z0-9a-z._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$"#

    static func isValid(_ email: String) -> Bool {
        email.range(of: pattern, options: .regularExpression) != nil
    }
}

enum PhoneValidator {
    private static let pattern = #"^\+?[0-9]{6,15}$"#

    static func isValidE164Like(_ phone: String) -> Bool {
        phone.range(of: pattern, options: .regularExpression) != nil
    }

    static func normalize(_ phone: String) -> String {
        var trimmed = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        trimmed.removeAll { $0 == " " || $0 == "-" }
        if !trimmed.hasPrefix("+"), !trimmed.isEmpty, trimmed.count >= 10 {
            return "+" + trimmed
        }
        return trimmed
    }
}

enum PasswordValidator {
    static let minimumLength = 6

    static func isAcceptable(_ password: String) -> Bool {
        password.count >= minimumLength
    }
}

enum VerificationCodeValidator {
    static let length = 6

    static func isValid(_ code: String) -> Bool {
        code.count == length && code.allSatisfy { $0.isNumber }
    }
}
