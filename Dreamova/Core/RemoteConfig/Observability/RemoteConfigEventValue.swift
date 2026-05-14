import Foundation

nonisolated enum RemoteConfigEventValue: Sendable, Hashable {
    case string(String)
    case int(Int64)
    case double(Double)
    case bool(Bool)
}

extension RemoteConfigEventValue {
    static func int(_ value: Int) -> RemoteConfigEventValue {
        .int(Int64(value))
    }
}
