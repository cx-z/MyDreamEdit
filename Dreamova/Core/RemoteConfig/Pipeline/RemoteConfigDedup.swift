import Foundation

/// Coalesces concurrent fetches that share the same scope key.
///
/// The first caller starts the underlying `Task`; subsequent callers with
/// the same `key` `await` the same task's result instead of triggering a
/// parallel run. After the task completes, the entry is removed so the next
/// call starts fresh work.
actor RemoteConfigDedup {
    private var inFlight: [String: Task<Sendable, Never>] = [:]

    func run<R: Sendable>(key: String, work: @Sendable @escaping () async -> R) async -> R {
        if let existing = inFlight[key] {
            return await existing.value as! R
        }
        let task = Task<Sendable, Never> {
            await work() as Sendable
        }
        inFlight[key] = task
        defer { inFlight[key] = nil }
        return await task.value as! R
    }
}
