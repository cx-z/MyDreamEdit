import Foundation

/// Probability-based sampler driven by an in-memory table.
///
/// Look-ups are O(1). Random draws use `SystemRandomNumberGenerator` per call
/// to keep tests deterministic in a per-test scope when paired with a seeded
/// override.
nonisolated final class StaticAnalyticsSampler: AnalyticsSamplerType, @unchecked Sendable {
    private let overrides: [String: Double]
    private let defaultRate: Double
    private let lock = NSLock()
    private var generator: any RandomNumberGenerator

    init(
        overrides: [String: Double] = AnalyticsSamplingTable.overrides,
        defaultRate: Double = 1.0,
        generator: any RandomNumberGenerator = SystemRandomNumberGenerator()
    ) {
        self.overrides = overrides
        self.defaultRate = max(0, min(defaultRate, 1))
        self.generator = generator
    }

    func shouldSample(eventName: String) -> Bool {
        let rate = overrides[eventName] ?? defaultRate
        if rate >= 1 { return true }
        if rate <= 0 { return false }
        lock.lock(); defer { lock.unlock() }
        return Double.random(in: 0..<1, using: &generator) < rate
    }
}
