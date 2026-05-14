import Foundation

/// Contributes the current Feed-level network-experience state as
/// `network_quality` on every envelope.
///
/// `FeedNetworkExperienceEvaluator` is `@MainActor`-isolated (per the
/// project's default isolation rule), so the provider keeps a thread-safe
/// cached copy of the latest snapshot updated via the evaluator's
/// `observe` callback. Envelope assembly then reads the cache without ever
/// hopping back to the main thread.
nonisolated final class FeedAnalyticsContextProvider: AnalyticsContextProviderType, @unchecked Sendable {
    private let lock = NSLock()
    private var cachedNetworkQuality: String
    private let evaluator: FeedNetworkExperienceEvaluatorType
    private var observerToken: UUID?

    @MainActor
    init(evaluator: FeedNetworkExperienceEvaluatorType) {
        self.evaluator = evaluator
        self.cachedNetworkQuality = evaluator.currentSnapshot.state.rawValue
        self.observerToken = evaluator.observe { [weak self] snapshot in
            self?.update(state: snapshot.state.rawValue)
        }
    }

    func currentContext() -> [String: AnalyticsValue] {
        lock.lock()
        let value = cachedNetworkQuality
        lock.unlock()
        return ["network_quality": .string(value)]
    }

    private func update(state: String) {
        lock.lock()
        cachedNetworkQuality = state
        lock.unlock()
    }
}
