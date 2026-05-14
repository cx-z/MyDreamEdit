import Foundation

/// The serialised payload for a single tracked event.
///
/// On-the-wire keys use snake_case to match the schema in design spec §5.1
/// (e.g. `event_name`, `event_ts_ms`, `device_id`). Mappings are declared
/// explicitly via `CodingKeys` rather than `JSONEncoder.keyEncodingStrategy =
/// .convertToSnakeCase`, because Swift's snake-case roundtrip is lossy for
/// properties whose names contain ALL-CAPS abbreviations: `eventID` encodes
/// as `event_id` but `.convertFromSnakeCase` would decode that into `eventId`,
/// not `eventID`, and the on-disk replay queue would fail to load every
/// envelope it had just written.
nonisolated struct AnalyticsEnvelope: Codable, Sendable, Equatable {
    let eventName: String
    let eventTsMs: Int64
    let eventID: String
    let schemaVersion: Int
    let sdkVersion: String

    let sessionID: String
    let deviceID: String?
    let userID: String?

    let appVersion: String
    let appBuild: String
    let bundleID: String
    let env: String

    let os: String
    let osVersion: String
    let deviceModel: String
    let locale: String
    let timezone: String

    let networkType: String
    let networkQuality: String?

    let screenName: String?
    let referrerScreen: String?

    let abVariants: [String]
    let runtimeFlags: [String: AnalyticsValue]

    let parameters: [String: AnalyticsValue]

    enum CodingKeys: String, CodingKey {
        case eventName = "event_name"
        case eventTsMs = "event_ts_ms"
        case eventID = "event_id"
        case schemaVersion = "schema_version"
        case sdkVersion = "sdk_version"
        case sessionID = "session_id"
        case deviceID = "device_id"
        case userID = "user_id"
        case appVersion = "app_version"
        case appBuild = "app_build"
        case bundleID = "bundle_id"
        case env
        case os
        case osVersion = "os_version"
        case deviceModel = "device_model"
        case locale
        case timezone
        case networkType = "network_type"
        case networkQuality = "network_quality"
        case screenName = "screen_name"
        case referrerScreen = "referrer_screen"
        case abVariants = "ab_variants"
        case runtimeFlags = "runtime_flags"
        case parameters
    }
}

nonisolated extension AnalyticsEnvelope {
    /// Schema version currently emitted. Bump when introducing a backwards-incompatible change.
    static let currentSchemaVersion: Int = 1

    /// SDK version is detached from the App version on purpose - the SDK
    /// surface may iterate independently of the App release cadence.
    static let currentSDKVersion: String = "1.0.0"
}
