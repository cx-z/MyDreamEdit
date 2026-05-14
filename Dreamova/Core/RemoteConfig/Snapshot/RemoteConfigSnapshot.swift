import Foundation

nonisolated struct RemoteConfigSnapshot: Sendable, Equatable {
    let did: RemoteConfigBundle
    let uid: RemoteConfigBundle?
    let uidOwner: String?

    static let empty = RemoteConfigSnapshot(
        did: .empty,
        uid: nil,
        uidOwner: nil
    )

    func replacingDID(with bundle: RemoteConfigBundle) -> RemoteConfigSnapshot {
        RemoteConfigSnapshot(did: bundle, uid: uid, uidOwner: uidOwner)
    }

    func replacingUID(
        with bundle: RemoteConfigBundle?,
        owner: String?
    ) -> RemoteConfigSnapshot {
        RemoteConfigSnapshot(did: did, uid: bundle, uidOwner: owner)
    }

    func clearingUID() -> RemoteConfigSnapshot {
        replacingUID(with: nil, owner: nil)
    }
}
