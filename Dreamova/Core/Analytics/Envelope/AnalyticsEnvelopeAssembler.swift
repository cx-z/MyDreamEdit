import Foundation

/// Builds an `AnalyticsEnvelope` from a tracked event plus the current SDK state.
///
/// Assembly is deterministic given the same inputs; all sources of clock /
/// randomness / mutable state are injected. The assembler is invoked from
/// the pipeline serial queue which guarantees ordering.
///
/// ## Provider routing rules
/// Each `AnalyticsContextProviderType` returns a flat dictionary. Keys are
/// routed as follows:
/// - `user_id` -> sets the envelope `userID` if the caller hasn't supplied one
/// - `network_quality` -> sets the envelope `networkQuality`
/// - any other key -> collected into the envelope `runtimeFlags` dictionary
///
/// This convention lets a provider stay simple (just emit key/value pairs)
/// without the assembler needing to know which feature owns which contribution.
nonisolated struct AnalyticsEnvelopeAssembler: Sendable {
    private let appContext: AnalyticsAppContext
    private let deviceContext: AnalyticsDeviceContext
    private let sessionTracker: AnalyticsSessionTracker
    private let screenTracker: AnalyticsScreenTracker
    private let networkSnapshot: AnalyticsNetworkSnapshot
    private let clock: @Sendable () -> Date
    private let idGenerator: @Sendable () -> String

    init(
        appContext: AnalyticsAppContext,
        deviceContext: AnalyticsDeviceContext = AnalyticsDeviceContext.snapshot(),
        sessionTracker: AnalyticsSessionTracker = .shared,
        screenTracker: AnalyticsScreenTracker = .shared,
        networkSnapshot: AnalyticsNetworkSnapshot = .shared,
        clock: @escaping @Sendable () -> Date = { Date() },
        idGenerator: @escaping @Sendable () -> String = { UUID().uuidString }
    ) {
        self.appContext = appContext
        self.deviceContext = deviceContext
        self.sessionTracker = sessionTracker
        self.screenTracker = screenTracker
        self.networkSnapshot = networkSnapshot
        self.clock = clock
        self.idGenerator = idGenerator
    }

    func assemble(
        event: Trackable,
        userID: String?,
        contextProviders: [AnalyticsContextProviderType]
    ) -> AnalyticsEnvelope {
        var resolvedUserID: String? = userID
        var networkQuality: String?
        var runtimeFlags: [String: AnalyticsValue] = [:]

        for provider in contextProviders {
            for (key, value) in provider.currentContext() {
                switch key {
                case "user_id":
                    if resolvedUserID == nil, case let .string(raw) = value {
                        resolvedUserID = raw
                    }
                case "network_quality":
                    if case let .string(raw) = value {
                        networkQuality = raw
                    }
                default:
                    runtimeFlags[key] = value
                }
            }
        }

        let now = clock()
        let timestampMs = Int64(now.timeIntervalSince1970 * 1000)

        return AnalyticsEnvelope(
            eventName: event.name,
            eventTsMs: timestampMs,
            eventID: idGenerator(),
            schemaVersion: AnalyticsEnvelope.currentSchemaVersion,
            sdkVersion: AnalyticsEnvelope.currentSDKVersion,
            sessionID: sessionTracker.sessionID(),
            deviceID: deviceContext.deviceID,
            userID: resolvedUserID,
            appVersion: appContext.appVersion,
            appBuild: appContext.appBuild,
            bundleID: appContext.bundleID,
            env: appContext.env,
            os: deviceContext.os,
            osVersion: deviceContext.osVersion,
            deviceModel: deviceContext.deviceModel,
            locale: deviceContext.locale,
            timezone: deviceContext.timezone,
            networkType: networkSnapshot.currentNetworkType(),
            networkQuality: networkQuality,
            screenName: screenTracker.screenName(),
            referrerScreen: screenTracker.referrerScreen(),
            abVariants: [],
            runtimeFlags: runtimeFlags,
            parameters: event.parameters
        )
    }
}
