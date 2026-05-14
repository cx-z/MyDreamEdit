import Foundation

/// Maintains the current and previous screen names for envelope assembly.
///
/// Drives the `screen_name` / `referrer_screen` envelope fields. Updated
/// explicitly by view controllers via the `AnalyticsScreenTrackable` opt-in
/// protocol; no swizzling is involved.
nonisolated final class AnalyticsScreenTracker: @unchecked Sendable {
    static let shared = AnalyticsScreenTracker()

    private let lock = NSLock()
    private var currentScreen: String?
    private var previousScreen: String?

    private init() {}

    /// Push a new screen as current and demote the previous current to
    /// `referrer_screen`. Passing `nil` clears the current screen but keeps
    /// the previous referrer.
    func setScreen(_ name: String?) {
        lock.lock(); defer { lock.unlock() }
        if let name = name {
            previousScreen = currentScreen
            currentScreen = name
        } else {
            currentScreen = nil
        }
    }

    /// Returns the current screen name, if any.
    func screenName() -> String? {
        lock.lock(); defer { lock.unlock() }
        return currentScreen
    }

    /// Returns the previous screen name, if any.
    func referrerScreen() -> String? {
        lock.lock(); defer { lock.unlock() }
        return previousScreen
    }
}
