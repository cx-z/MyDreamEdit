import Foundation

protocol FeedNetworkExperienceEvaluatorType: AnyObject {
    var currentSnapshot: FeedNetworkExperienceSnapshot { get }

    @discardableResult
    func observe(_ observer: @escaping (FeedNetworkExperienceSnapshot) -> Void) -> UUID

    func removeObserver(_ token: UUID)
    func updatePathSignal(_ signal: FeedNetworkPathSignal)
    func reportCacheAvailability(hasUsableCache: Bool)
    func reportRequestSucceeded()
    func reportRequestFailed(error: Error)
    func reportVideoFirstFrame(succeeded: Bool)
    func resetSignalHistory()
}

final class FeedNetworkExperienceEvaluator: FeedNetworkExperienceEvaluatorType {
    static let shared = FeedNetworkExperienceEvaluator()

    private enum RequestOutcome {
        case success
        case timeout
        case rateLimited
        case serverFailure
    }

    private let lock = NSLock()
    private var observers: [UUID: (FeedNetworkExperienceSnapshot) -> Void] = [:]
    private var pathSignal: FeedNetworkPathSignal = .normal
    private var hasUsableCache = false
    private var recentRequestOutcomes: [RequestOutcome] = []
    private var recentVideoFirstFrameOutcomes: [Bool] = []
    private var snapshot = FeedNetworkExperienceSnapshot(
        state: .healthy,
        pathSignal: .normal,
        hasUsableCache: false,
        requestFailureRate: 0,
        videoFirstFrameFailureRate: 0
    )

    private let requestWindowSize = 12
    private let videoWindowSize = 8

    var currentSnapshot: FeedNetworkExperienceSnapshot {
        lock.lock()
        let value = snapshot
        lock.unlock()
        return value
    }

    @discardableResult
    func observe(_ observer: @escaping (FeedNetworkExperienceSnapshot) -> Void) -> UUID {
        let token = UUID()
        lock.lock()
        observers[token] = observer
        let current = snapshot
        lock.unlock()
        DispatchQueue.main.async {
            observer(current)
        }
        return token
    }

    func removeObserver(_ token: UUID) {
        lock.lock()
        observers.removeValue(forKey: token)
        lock.unlock()
    }

    func updatePathSignal(_ signal: FeedNetworkPathSignal) {
        mutateAndNotifyIfNeeded {
            pathSignal = signal
        }
    }

    func reportCacheAvailability(hasUsableCache: Bool) {
        mutateAndNotifyIfNeeded {
            self.hasUsableCache = hasUsableCache
        }
    }

    func reportRequestSucceeded() {
        mutateAndNotifyIfNeeded {
            appendRequestOutcome(.success)
        }
    }

    func reportRequestFailed(error: Error) {
        let outcome: RequestOutcome
        if let apiError = error as? FeedAPIError {
            switch apiError {
            case .timeout:
                outcome = .timeout
            case .rateLimited:
                outcome = .rateLimited
            case .unauthorized, .notFound, .server, .invalidMediaURL:
                outcome = .serverFailure
            }
        } else {
            outcome = .serverFailure
        }
        mutateAndNotifyIfNeeded {
            appendRequestOutcome(outcome)
        }
    }

    func reportVideoFirstFrame(succeeded: Bool) {
        mutateAndNotifyIfNeeded {
            recentVideoFirstFrameOutcomes.append(succeeded)
            if recentVideoFirstFrameOutcomes.count > videoWindowSize {
                recentVideoFirstFrameOutcomes.removeFirst(recentVideoFirstFrameOutcomes.count - videoWindowSize)
            }
        }
    }

    func resetSignalHistory() {
        mutateAndNotifyIfNeeded {
            recentRequestOutcomes.removeAll()
            recentVideoFirstFrameOutcomes.removeAll()
        }
    }

    private func appendRequestOutcome(_ outcome: RequestOutcome) {
        recentRequestOutcomes.append(outcome)
        if recentRequestOutcomes.count > requestWindowSize {
            recentRequestOutcomes.removeFirst(recentRequestOutcomes.count - requestWindowSize)
        }
    }

    private func mutateAndNotifyIfNeeded(_ mutation: () -> Void) {
        lock.lock()
        mutation()
        let updatedSnapshot = makeSnapshot()
        let changed = !isSameSnapshot(lhs: snapshot, rhs: updatedSnapshot)
        snapshot = updatedSnapshot
        let callbacks = changed ? Array(observers.values) : []
        lock.unlock()

        guard changed else { return }
        DispatchQueue.main.async {
            callbacks.forEach { $0(updatedSnapshot) }
        }
    }

    private func makeSnapshot() -> FeedNetworkExperienceSnapshot {
        let requestFailureRate = Self.failureRate(of: recentRequestOutcomes)
        let videoFailureRate = Self.failureRate(of: recentVideoFirstFrameOutcomes)
        let state = classifyState(
            pathSignal: pathSignal,
            hasUsableCache: hasUsableCache,
            requestOutcomes: recentRequestOutcomes,
            videoOutcomes: recentVideoFirstFrameOutcomes
        )
        return FeedNetworkExperienceSnapshot(
            state: state,
            pathSignal: pathSignal,
            hasUsableCache: hasUsableCache,
            requestFailureRate: requestFailureRate,
            videoFirstFrameFailureRate: videoFailureRate
        )
    }

    private func classifyState(
        pathSignal: FeedNetworkPathSignal,
        hasUsableCache: Bool,
        requestOutcomes: [RequestOutcome],
        videoOutcomes: [Bool]
    ) -> FeedNetworkExperienceState {
        if pathSignal == .offline {
            return hasUsableCache ? .offlineWithCache : .offlineNoCache
        }

        let requestSample = requestOutcomes.suffix(8)
        let timeoutCount = requestSample.filter { $0 == .timeout }.count
        let rateLimitedCount = requestSample.filter { $0 == .rateLimited }.count
        let serverFailureCount = requestSample.filter { $0 == .serverFailure }.count
        let successCount = requestSample.filter { $0 == .success }.count
        let requestFailureRate = Self.failureRate(of: requestSample)

        if rateLimitedCount >= 2 {
            return .serviceRateLimited
        }
        if requestSample.count >= 3, successCount == 0, timeoutCount + serverFailureCount >= 3 {
            return .serviceUnavailable
        }

        let videoSample = videoOutcomes.suffix(6)
        let videoFailureRate = Self.failureRate(of: videoSample)
        if videoSample.count >= 3, videoFailureRate >= 0.5 {
            return .mediaDegraded
        }

        if pathSignal.isWeak || timeoutCount >= 2 || requestFailureRate >= 0.5 {
            return .weakConnection
        }

        return .healthy
    }

    private func isSameSnapshot(
        lhs: FeedNetworkExperienceSnapshot,
        rhs: FeedNetworkExperienceSnapshot
    ) -> Bool {
        lhs.state == rhs.state &&
        lhs.pathSignal == rhs.pathSignal &&
        lhs.hasUsableCache == rhs.hasUsableCache &&
        abs(lhs.requestFailureRate - rhs.requestFailureRate) < 0.0001 &&
        abs(lhs.videoFirstFrameFailureRate - rhs.videoFirstFrameFailureRate) < 0.0001
    }

    private static func failureRate<C: Collection>(of outcomes: C) -> Double where C.Element == RequestOutcome {
        guard !outcomes.isEmpty else { return 0 }
        let failedCount = outcomes.filter { $0 != .success }.count
        return Double(failedCount) / Double(outcomes.count)
    }

    private static func failureRate<C: Collection>(of outcomes: C) -> Double where C.Element == Bool {
        guard !outcomes.isEmpty else { return 0 }
        let failedCount = outcomes.filter { !$0 }.count
        return Double(failedCount) / Double(outcomes.count)
    }
}
