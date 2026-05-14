import Foundation

/// Typed declaration of a single configuration key.
///
/// `scope` and `applyPolicy` are bound to the key at declaration time so
/// every call site that reads the key sees the same routing rules. The
/// `defaultValue` is what callers receive when (a) the key has never been
/// fetched, (b) the fetched value failed to decode into `T`, or (c) the key
/// is `.uid`-scoped and there is no current session.
nonisolated struct RemoteConfigKey<T: Codable & Sendable & Equatable>: Sendable {
    let name: String
    let defaultValue: T
    let scope: RemoteConfigScope
    let applyPolicy: RemoteConfigApplyPolicy

    init(
        name: String,
        defaultValue: T,
        scope: RemoteConfigScope = .did,
        applyPolicy: RemoteConfigApplyPolicy = .nextColdStart
    ) {
        self.name = name
        self.defaultValue = defaultValue
        self.scope = scope
        self.applyPolicy = applyPolicy
    }
}
