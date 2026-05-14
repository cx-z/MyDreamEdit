import Foundation

/// Thin facade that forwards Auth-domain events into the unified analytics
/// pipeline. The non-fatal-error path is rewritten to emit
/// `error_non_fatal` via the SDK's shared `ErrorAnalyticsEvent`, so all
/// non-fatal errors flow through the same backend channel.
final class AuthMetricsRecorder: AuthMetricsRecorderType {
    static let shared = AuthMetricsRecorder()

    private let client: AnalyticsClientType

    init(client: AnalyticsClientType = AnalyticsClient.shared) {
        self.client = client
    }

    func log(_ event: AuthAnalyticsEvent) {
        client.track(event)
    }

    func recordNonFatal(error: AuthError) {
        client.track(
            ErrorAnalyticsEvent.nonFatal(
                domain: "auth",
                code: error.code,
                recoverable: error.isRecoverable,
                contextJSON: nil
            )
        )
    }
}
