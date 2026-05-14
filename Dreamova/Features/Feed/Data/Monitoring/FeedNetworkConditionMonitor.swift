import Foundation
import Network

protocol FeedNetworkConditionMonitorType: AnyObject {
    var pathSignal: FeedNetworkPathSignal { get }
    var isWeakNetwork: Bool { get }

    @discardableResult
    func observe(_ observer: @escaping (_ pathSignal: FeedNetworkPathSignal) -> Void) -> UUID

    func removeObserver(_ token: UUID)
}

final class FeedNetworkConditionMonitor: FeedNetworkConditionMonitorType {
    static let shared = FeedNetworkConditionMonitor()

    private let monitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "app.baifenmao.com.Dreamova.feed.network-monitor")
    private let lock = NSLock()
    private var observers: [UUID: (FeedNetworkPathSignal) -> Void] = [:]
    private var currentPathSignal: FeedNetworkPathSignal = .normal

    var pathSignal: FeedNetworkPathSignal {
        lock.lock()
        let value = currentPathSignal
        lock.unlock()
        return value
    }

    var isWeakNetwork: Bool {
        pathSignal.isWeak
    }

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            self?.handlePathUpdate(path)
        }
        monitor.start(queue: monitorQueue)
    }

    deinit {
        monitor.cancel()
    }

    @discardableResult
    func observe(_ observer: @escaping (_ pathSignal: FeedNetworkPathSignal) -> Void) -> UUID {
        let token = UUID()
        lock.lock()
        observers[token] = observer
        let currentValue = currentPathSignal
        lock.unlock()
        DispatchQueue.main.async {
            observer(currentValue)
        }
        return token
    }

    func removeObserver(_ token: UUID) {
        lock.lock()
        observers.removeValue(forKey: token)
        lock.unlock()
    }

    private func handlePathUpdate(_ path: NWPath) {
        let nextSignal = Self.derivePathSignal(path: path)
        lock.lock()
        let changed = nextSignal != currentPathSignal
        currentPathSignal = nextSignal
        let callbacks = observers.values
        lock.unlock()

        guard changed else { return }
        DispatchQueue.main.async {
            callbacks.forEach { $0(nextSignal) }
        }
    }

    private static func derivePathSignal(path: NWPath) -> FeedNetworkPathSignal {
        if path.status != .satisfied {
            return .offline
        }
        if path.isConstrained {
            return .constrained
        }
        if path.isExpensive {
            return .expensive
        }
        return .normal
    }
}
