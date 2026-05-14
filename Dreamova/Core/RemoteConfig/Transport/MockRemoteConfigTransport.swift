import Foundation

/// The single replacement point for swapping in a real backend.
///
/// Producers a `RemoteConfigFetchResponse` from pre-configured static maps,
/// optionally simulating delay and various failure modes. The runtime flags
/// at the top mirror the Analytics SDK's mock-flag convention.
nonisolated final class MockRemoteConfigTransport: RemoteConfigTransportType, @unchecked Sendable {
    enum FailureMode: Sendable, Equatable {
        case none
        case network
        case server(code: Int)
        case rateLimited(retryAfter: TimeInterval?)
    }

    private let didValues: [String: JSONValue]
    private let uidValues: [String: JSONValue]
    private let experimentAssignments: [String: String]
    private let failureMode: FailureMode
    private let simulatedDelayNanoseconds: UInt64
    private let respondsUnchanged: Bool

    init(
        didValues: [String: JSONValue] = MockRemoteConfigTransport.demoDIDValues,
        uidValues: [String: JSONValue] = MockRemoteConfigTransport.demoUIDValues,
        experimentAssignments: [String: String] = [:],
        failureMode: FailureMode = .none,
        simulatedDelayNanoseconds: UInt64 = 80_000_000,
        respondsUnchanged: Bool = false
    ) {
        self.didValues = didValues
        self.uidValues = uidValues
        self.experimentAssignments = experimentAssignments
        self.failureMode = failureMode
        self.simulatedDelayNanoseconds = simulatedDelayNanoseconds
        self.respondsUnchanged = respondsUnchanged
    }

    func fetch(_ request: RemoteConfigFetchRequest) async throws -> RemoteConfigFetchResponse {
        if simulatedDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: simulatedDelayNanoseconds)
        }
        switch failureMode {
        case .none:
            break
        case .network:
            throw RemoteConfigTransportError.network
        case let .server(code):
            throw RemoteConfigTransportError.serverFailure(code: code)
        case let .rateLimited(retryAfter):
            throw RemoteConfigTransportError.rateLimited(retryAfter: retryAfter)
        }

        let did = ConfigBundleDTO(
            version: "did-v\(UUID().uuidString.prefix(6))",
            values: respondsUnchanged ? [:] : didValues,
            experimentAssignments: experimentAssignments,
            unchanged: respondsUnchanged
        )
        let uid: ConfigBundleDTO?
        if request.userID != nil {
            uid = ConfigBundleDTO(
                version: "uid-v\(UUID().uuidString.prefix(6))",
                values: respondsUnchanged ? [:] : uidValues,
                experimentAssignments: experimentAssignments,
                unchanged: respondsUnchanged
            )
        } else {
            uid = nil
        }
        return RemoteConfigFetchResponse(did: did, uid: uid, serverTime: Date())
    }

    // Demo defaults so the SDK has something to return in development.
    static let demoDIDValues: [String: JSONValue] = [
        "feed_new_ui_enabled": .bool(false),
        "feed_prefetch_page_size": .int(0)
    ]

    static let demoUIDValues: [String: JSONValue] = [
        "welcome_bonus": .int(0)
    ]
}
