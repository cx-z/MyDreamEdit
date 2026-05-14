import Foundation

protocol AuthMetricsRecorderType {
    func log(_ event: AuthAnalyticsEvent)
    func recordNonFatal(error: AuthError)
}
