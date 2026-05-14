import Foundation
import os

/// Bridges accepted envelopes to `os.Logger`, preserving the Xcode Console
/// experience that engineers expect from the legacy `FeedMetricsRecorder` /
/// `AuthMetricsRecorder` log lines.
///
/// Output format: `event_name key1=value1 key2=value2 ...`. Keys are sorted
/// alphabetically so log lines are diff-friendly across builds.
nonisolated struct AnalyticsLogSink: Sendable {
    private let logger: Logger

    init(category: String = "analytics") {
        self.logger = Logger(subsystem: "app.baifenmao.com.Dreamova", category: category)
    }

    func record(_ envelope: AnalyticsEnvelope) {
        let line = Self.format(envelope: envelope)
        logger.info("\(line, privacy: .public)")
    }

    static func format(envelope: AnalyticsEnvelope) -> String {
        var fragments: [String] = [envelope.eventName]
        let sortedParameters = envelope.parameters.sorted { $0.key < $1.key }
        for (key, value) in sortedParameters {
            fragments.append("\(key)=\(format(value: value))")
        }
        return fragments.joined(separator: " ")
    }

    private static func format(value: AnalyticsValue) -> String {
        switch value {
        case let .string(raw): return raw
        case let .int(raw): return String(raw)
        case let .double(raw): return String(raw)
        case let .bool(raw): return raw ? "true" : "false"
        }
    }
}
