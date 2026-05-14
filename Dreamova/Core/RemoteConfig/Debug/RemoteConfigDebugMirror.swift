import Foundation
import os

nonisolated final class RemoteConfigDebugMirror: @unchecked Sendable {
    struct Entry: Sendable, Equatable {
        let trigger: String
        let scope: String
        let outcome: String
        let durationMs: Int
        let serverVersion: String?
    }

    private let capacity: Int
    private let lock = OSAllocatedUnfairLock<[Entry]>(initialState: [])

    init(capacity: Int = 50) {
        self.capacity = capacity
    }

    func record(_ entry: Entry) {
        lock.withLock { buffer in
            buffer.append(entry)
            if buffer.count > capacity {
                buffer.removeFirst(buffer.count - capacity)
            }
        }
    }

    func snapshot() -> [Entry] {
        lock.withLock { $0 }
    }
}
