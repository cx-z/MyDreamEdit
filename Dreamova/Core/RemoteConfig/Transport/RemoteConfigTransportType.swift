import Foundation

nonisolated protocol RemoteConfigTransportType: Sendable {
    func fetch(_ request: RemoteConfigFetchRequest) async throws -> RemoteConfigFetchResponse
}
