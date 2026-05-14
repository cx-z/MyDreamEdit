import Foundation

nonisolated enum RemoteConfigApplyPolicy: String, Sendable, Hashable {
    case nextColdStart = "next_cold_start"
    case immediate
}
