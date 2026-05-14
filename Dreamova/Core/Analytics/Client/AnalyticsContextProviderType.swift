import Foundation

/// Contributes envelope fields owned by a domain that the SDK Core does not
/// (and must not) depend on directly. For example, `user_id` is contributed by
/// the Auth feature, and `network_quality` is contributed by the Feed feature.
///
/// Implementations are queried synchronously on the analytics pipeline queue
/// each time an envelope is assembled, so they must be cheap and non-blocking.
nonisolated protocol AnalyticsContextProviderType: AnyObject, Sendable {
    func currentContext() -> [String: AnalyticsValue]
}
