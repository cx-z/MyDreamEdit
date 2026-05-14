import Foundation
import os

nonisolated final class RemoteConfigLogSink: @unchecked Sendable {
    private let logger = Logger(subsystem: "app.baifenmao.com.Dreamova", category: "remoteconfig.event")

    func record(_ event: RemoteConfigObservedEvent) {
        logger.debug("event=\(event.name, privacy: .public) params=\(self.describe(event.parameters), privacy: .public)")
    }

    private func describe(_ parameters: [String: RemoteConfigEventValue]) -> String {
        let pairs = parameters.keys.sorted().map { key -> String in
            switch parameters[key]! {
            case let .string(value): return "\(key)=\(value)"
            case let .int(value):    return "\(key)=\(value)"
            case let .double(value): return "\(key)=\(value)"
            case let .bool(value):   return "\(key)=\(value)"
            }
        }
        return "[" + pairs.joined(separator: " ") + "]"
    }
}
