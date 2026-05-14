import Foundation

/// Conforming types describe a single analytics event.
///
/// Domain features define their own `Trackable` enums; the Core SDK transports
/// the resulting `(name, parameters)` pair without knowing the feature semantics.
/// Adopters are expected to keep `name` strings stable across releases unless
/// the event's `schema_version` is bumped explicitly.
nonisolated protocol Trackable: Sendable {
    var name: String { get }
    var parameters: [String: AnalyticsValue] { get }
}
