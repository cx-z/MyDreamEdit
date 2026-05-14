import Foundation
import Network

/// Tracks the current network interface type for envelope assembly.
///
/// Maintains its own `NWPathMonitor` so the analytics layer never reaches
/// into the Feed-feature monitor. This keeps `Core/Analytics` independent of
/// `Features/*` per the architecture rules.
nonisolated final class AnalyticsNetworkSnapshot: @unchecked Sendable {
    static let shared = AnalyticsNetworkSnapshot()

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "app.baifenmao.com.Dreamova.analytics.network", qos: .utility)
    private let lock = NSLock()
    private var currentType: String = "unknown"

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            self?.applyPath(path)
        }
        monitor.start(queue: queue)
    }

    /// Returns the current network type as a coarse string.
    /// Possible values: `wifi`, `cellular`, `wired`, `loopback`, `other`,
    /// `offline`, `unknown`.
    func currentNetworkType() -> String {
        lock.lock(); defer { lock.unlock() }
        return currentType
    }

    private func applyPath(_ path: NWPath) {
        let resolved = Self.classify(path: path)
        lock.lock(); defer { lock.unlock() }
        currentType = resolved
    }

    private static func classify(path: NWPath) -> String {
        guard path.status == .satisfied else {
            return "offline"
        }
        if path.usesInterfaceType(.wifi) { return "wifi" }
        if path.usesInterfaceType(.cellular) { return "cellular" }
        if path.usesInterfaceType(.wiredEthernet) { return "wired" }
        if path.usesInterfaceType(.loopback) { return "loopback" }
        return "other"
    }
}
