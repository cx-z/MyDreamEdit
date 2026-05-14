import Foundation

nonisolated struct RemoteConfigObservedEvent: Sendable, Equatable {
    let name: String
    let parameters: [String: RemoteConfigEventValue]
}
