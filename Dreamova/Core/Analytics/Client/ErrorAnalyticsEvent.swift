import Foundation

/// Domain-agnostic non-fatal error event.
///
/// Lives in `Core/Analytics` (not under any feature) because both Core SDK
/// internals (queue overflow, dead-letter spill) and every feature
/// (`AuthRepository.catch`, `FeedRepository.catch`, ...) emit through it.
///
/// `contextJSON` is optional and gets scrubbed by `AnalyticsRedactor` just
/// like any other string parameter, so passing back-end error messages
/// verbatim is safe.
nonisolated enum ErrorAnalyticsEvent: Trackable {
    case nonFatal(domain: String, code: String, recoverable: Bool, contextJSON: String?)

    var name: String { "error_non_fatal" }

    var parameters: [String: AnalyticsValue] {
        switch self {
        case let .nonFatal(domain, code, recoverable, contextJSON):
            var values: [String: AnalyticsValue] = [
                "domain": .string(domain),
                "code": .string(code),
                "recoverable": .bool(recoverable)
            ]
            if let contextJSON = contextJSON {
                values["context_json"] = .string(contextJSON)
            }
            return values
        }
    }
}
