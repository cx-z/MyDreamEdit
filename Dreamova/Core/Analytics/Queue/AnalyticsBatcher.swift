import Foundation
import UIKit

/// Decides when to trigger a drain-and-upload cycle.
///
/// Owns no business state. Coordinates four trigger sources:
/// - count threshold (`signalEventEnqueued(currentCount:)`)
/// - periodic timer (default 5s)
/// - `applicationDidEnterBackground` notification (best-effort flush with
///   `beginBackgroundTask`)
/// - manual `flushNow()` call (used by `AnalyticsClient.flush()`)
///
/// The actual drain & upload work runs in `onDrainSignal`, which is supplied
/// by the `AnalyticsClient` because it owns the queue and transport.
nonisolated final class AnalyticsBatcher: @unchecked Sendable {
    /// Number of queued events that triggers an immediate drain.
    let countThreshold: Int
    /// Periodic drain interval.
    let interval: TimeInterval
    /// Max in-flight wait for background flush before iOS suspends the task.
    let backgroundFlushBudget: TimeInterval

    /// Invoked on the batcher's internal queue when any trigger fires.
    var onDrainSignal: (@Sendable () async -> Void)?

    private let queue = DispatchQueue(label: "app.baifenmao.com.Dreamova.analytics.batcher", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var isStarted = false

    init(
        countThreshold: Int = 20,
        interval: TimeInterval = 5,
        backgroundFlushBudget: TimeInterval = 0.8
    ) {
        self.countThreshold = countThreshold
        self.interval = interval
        self.backgroundFlushBudget = backgroundFlushBudget
    }

    deinit {
        stop()
    }

    /// Starts the periodic timer and lifecycle observers. Idempotent.
    func start() {
        queue.async { [weak self] in
            guard let self = self, !self.isStarted else { return }
            self.isStarted = true
            self.installTimer()
            self.installLifecycleObservers()
        }
    }

    func stop() {
        queue.async { [weak self] in
            guard let self = self else { return }
            self.timer?.cancel()
            self.timer = nil
            NotificationCenter.default.removeObserver(self)
            self.isStarted = false
        }
    }

    /// Called immediately after `track(_:)` enqueues an envelope.
    func signalEventEnqueued(currentCount: Int) {
        guard currentCount >= countThreshold else { return }
        fireDrain()
    }

    /// Called from `AnalyticsClient.flush()`.
    func flushNow() {
        fireDrain()
    }

    private func installTimer() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        let interval = self.interval
        timer.schedule(deadline: .now() + interval, repeating: interval)
        timer.setEventHandler { [weak self] in
            self?.fireDrain()
        }
        timer.resume()
        self.timer = timer
    }

    private func installLifecycleObservers() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
    }

    /// `NotificationCenter` posts `UIApplication.didEnterBackgroundNotification`
    /// on the main thread, so `MainActor.assumeIsolated` is safe and avoids a
    /// hop just to call `beginBackgroundTask`.
    @objc
    private func handleDidEnterBackground() {
        MainActor.assumeIsolated {
            let app = UIApplication.shared
            var taskID: UIBackgroundTaskIdentifier = .invalid
            taskID = app.beginBackgroundTask(withName: "analytics.flush") {
                app.endBackgroundTask(taskID)
                taskID = .invalid
            }

            let budgetNanos = UInt64(backgroundFlushBudget * 1_000_000_000)
            Task { [weak self] in
                guard let self = self else { return }
                await withTaskGroup(of: Void.self) { group in
                    group.addTask { await self.onDrainSignal?() }
                    group.addTask {
                        try? await Task.sleep(nanoseconds: budgetNanos)
                    }
                    await group.next()
                    group.cancelAll()
                }
                await MainActor.run {
                    if taskID != .invalid {
                        app.endBackgroundTask(taskID)
                    }
                }
            }
        }
    }

    private func fireDrain() {
        guard let onDrainSignal = onDrainSignal else { return }
        Task.detached(priority: .utility) {
            await onDrainSignal()
        }
    }
}
