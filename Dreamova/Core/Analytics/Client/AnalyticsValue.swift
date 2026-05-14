import Foundation

/// Controlled parameter value type for analytics events.
///
/// Restricting parameter values to these four primitive cases keeps the
/// payload trivially JSON-serializable and prevents accidental injection of
/// types (e.g. raw objects) that have not been reviewed against the schema
/// and privacy whitelists.
nonisolated enum AnalyticsValue: Codable, Sendable, Hashable {
    case string(String)
    case int(Int64)
    case double(Double)
    case bool(Bool)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Bool.self) {
            self = .bool(value)
            return
        }
        if let value = try? container.decode(Int64.self) {
            self = .int(value)
            return
        }
        if let value = try? container.decode(Double.self) {
            self = .double(value)
            return
        }
        if let value = try? container.decode(String.self) {
            self = .string(value)
            return
        }
        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "Unsupported AnalyticsValue payload"
        )
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .string(value):
            try container.encode(value)
        case let .int(value):
            try container.encode(value)
        case let .double(value):
            try container.encode(value)
        case let .bool(value):
            try container.encode(value)
        }
    }
}

nonisolated extension AnalyticsValue {
    /// Convenience initialiser for callers using `Int` literals.
    static func int(_ value: Int) -> AnalyticsValue {
        .int(Int64(value))
    }
}
