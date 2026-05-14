import Foundation

/// Public surface of the analytics SDK.
///
/// Production code should depend on this protocol (not the concrete
/// `AnalyticsClient`) so unit tests can swap in a stub.
///
/// The composition root is expected to call `install(transport:)` exactly
/// once early in app start; `boot(environment:)` then loads the persisted
/// queue and prepares the pipeline for `track(_:)` calls.
nonisolated protocol AnalyticsClientType: AnyObject, Sendable {
    /// Load persisted events from disk and prepare the pipeline. Idempotent.
    func boot(environment: AppEnvironment) async

    /// Install the transport that performs uploads. This is the single
    /// replacement point when switching from mock to a real backend.
    func install(transport: AnalyticsTransportType)

    /// Enqueue an event. Non-blocking; safe to call from any thread.
    func track(_ event: Trackable)

    /// Update the current user identifier. Pass `nil` on logout. The next
    /// envelope assembled after this call will reflect the change.
    func setUserID(_ id: String?)

    /// Register an envelope context contributor. Providers are queried
    /// every time an envelope is assembled.
    func register(contextProvider: AnalyticsContextProviderType)

    /// Force any in-memory events to be drained and uploaded. The call
    /// returns once the current batch attempt completes (success or failure).
    func flush() async

    /// Stop accepting new events and release timers. After this call,
    /// subsequent `track(_:)` calls are no-ops.
    func shutdown() async
}
