import Foundation
import UIKit

/// Maintains the rolling `session_id` injected into every envelope.
///
/// A new session starts on first access and whenever the App returns to the
/// foreground after spending at least `sessionTimeout` in the background.
/// All other state (start time, event count) is owned by the lifecycle
/// observer; this type only deals with the identifier.
nonisolated final class AnalyticsSessionTracker: @unchecked Sendable {
    static let shared = AnalyticsSessionTracker()

    /// Foreground-gap that triggers a new session. Matches Firebase Analytics default.
    static let sessionTimeout: TimeInterval = 30 * 60

    private let lock = NSLock()
    private var currentSessionID: String
    private var sessionStartedAt: Date
    private var lastBackgroundedAt: Date?

    private init() {
        self.currentSessionID = UUID().uuidString
        self.sessionStartedAt = Date()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWillEnterForeground),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    /// Returns the current session identifier, rotating it first if the
    /// previous foreground gap exceeded the timeout.
    func sessionID() -> String {
        lock.lock(); defer { lock.unlock() }
        return currentSessionID
    }

    /// Returns the timestamp at which the current session began.
    func startedAt() -> Date {
        lock.lock(); defer { lock.unlock() }
        return sessionStartedAt
    }

    /// Forcibly start a new session. Used by lifecycle observer when explicit
    /// rotation is required (e.g. user signs out).
    @discardableResult
    func startNewSession() -> String {
        lock.lock(); defer { lock.unlock() }
        currentSessionID = UUID().uuidString
        sessionStartedAt = Date()
        lastBackgroundedAt = nil
        return currentSessionID
    }

    @objc
    private func handleDidEnterBackground() {
        lock.lock(); defer { lock.unlock() }
        lastBackgroundedAt = Date()
    }

    @objc
    private func handleWillEnterForeground() {
        lock.lock(); defer { lock.unlock() }
        guard let backgroundedAt = lastBackgroundedAt else { return }
        let gap = Date().timeIntervalSince(backgroundedAt)
        if gap >= Self.sessionTimeout {
            currentSessionID = UUID().uuidString
            sessionStartedAt = Date()
        }
        lastBackgroundedAt = nil
    }
}
