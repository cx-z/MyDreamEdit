import Foundation

/// Scrubs personally-identifying information from event parameters before
/// they reach the envelope assembler.
///
/// Operates as a value-level gate: for every `.string` value, the redactor
/// runs a small set of regexes (email, E.164 phone, JWT, Bearer token) and
/// replaces matched substrings with `__redacted__`. Non-string values pass
/// through unchanged.
///
/// Whitelisting (rejecting unknown keys) happens implicitly upstream: the
/// envelope assembler only reads keys from `Trackable.parameters`, so any
/// key not declared by the event is never emitted in the first place.
nonisolated struct AnalyticsRedactor: Sendable {
    static let redactedPlaceholder = "__redacted__"

    private let patterns: [NSRegularExpression]

    init(patterns: [NSRegularExpression] = AnalyticsRedactor.defaultPatterns()) {
        self.patterns = patterns
    }

    static func defaultPatterns() -> [NSRegularExpression] {
        let raw: [String] = [
            #"[\w._%+-]+@[\w.-]+\.[A-Za-z]{2,}"#,           // email
            #"\+?[1-9]\d{6,14}"#,                            // E.164 phone
            #"eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+"#, // JWT
            #"(?i)bearer\s+[A-Za-z0-9._-]+"#                 // bearer token
        ]
        return raw.compactMap { try? NSRegularExpression(pattern: $0) }
    }

    func redact(parameters: [String: AnalyticsValue]) -> [String: AnalyticsValue] {
        guard !parameters.isEmpty else { return parameters }
        var scrubbed: [String: AnalyticsValue] = [:]
        scrubbed.reserveCapacity(parameters.count)
        for (key, value) in parameters {
            scrubbed[key] = redactValue(value)
        }
        return scrubbed
    }

    private func redactValue(_ value: AnalyticsValue) -> AnalyticsValue {
        guard case let .string(raw) = value else { return value }
        return .string(scrubString(raw))
    }

    private func scrubString(_ input: String) -> String {
        guard !patterns.isEmpty else { return input }
        var result = input
        for regex in patterns {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(
                in: result,
                options: [],
                range: range,
                withTemplate: Self.redactedPlaceholder
            )
        }
        return result
    }
}
