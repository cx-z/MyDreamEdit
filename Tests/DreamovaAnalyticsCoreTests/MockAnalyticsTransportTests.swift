import XCTest
@testable import DreamovaAnalyticsCore

final class MockAnalyticsTransportTests: XCTestCase {
    private static func batch(count: Int = 1) -> AnalyticsBatch {
        let envelopes = (0..<count).map { _ in Self.makeEnvelope() }
        return AnalyticsBatch(
            batchID: UUID().uuidString,
            createdAt: Date(),
            events: envelopes
        )
    }

    func testNeverFailsWhenAllErrorRatesAreZero() async throws {
        let transport = MockAnalyticsTransport(
            baseDelayNanoseconds: 0,
            jitterDelayNanoseconds: 1,
            networkErrorRate: 0,
            serverErrorRate: 0,
            rateLimitedEveryN: 0
        )
        for _ in 0..<8 {
            try await transport.upload(Self.batch())
        }
    }

    func testRateLimitedEveryNTriggersOnNthBatchWithRetryAfter() async {
        let transport = MockAnalyticsTransport(
            baseDelayNanoseconds: 0,
            jitterDelayNanoseconds: 1,
            networkErrorRate: 0,
            serverErrorRate: 0,
            rateLimitedEveryN: 1
        )
        do {
            try await transport.upload(Self.batch())
            XCTFail("expected rateLimited error")
        } catch let error as AnalyticsTransportError {
            switch error {
            case let .rateLimited(retryAfter):
                XCTAssertEqual(retryAfter ?? -1, 1.0, accuracy: 1e-6)
            default:
                XCTFail("expected .rateLimited, got \(error)")
            }
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    func testNetworkErrorRateOfOneAlwaysThrowsNetworkError() async {
        let transport = MockAnalyticsTransport(
            baseDelayNanoseconds: 0,
            jitterDelayNanoseconds: 1,
            networkErrorRate: 1.0,
            serverErrorRate: 0,
            rateLimitedEveryN: 0
        )
        do {
            try await transport.upload(Self.batch())
            XCTFail("expected network error")
        } catch let error as AnalyticsTransportError {
            switch error {
            case .network:
                break // expected
            default:
                XCTFail("expected .network, got \(error)")
            }
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    func testServerErrorRateOfOneAlwaysThrowsServerError() async {
        let transport = MockAnalyticsTransport(
            baseDelayNanoseconds: 0,
            jitterDelayNanoseconds: 1,
            networkErrorRate: 0,
            serverErrorRate: 1.0,
            rateLimitedEveryN: 0
        )
        do {
            try await transport.upload(Self.batch())
            XCTFail("expected server error")
        } catch let error as AnalyticsTransportError {
            switch error {
            case let .serverFailure(code):
                XCTAssertEqual(code, 500)
            default:
                XCTFail("expected .serverFailure, got \(error)")
            }
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    static func makeEnvelope() -> AnalyticsEnvelope {
        AnalyticsEnvelope(
            eventName: "ev",
            eventTsMs: 0,
            eventID: UUID().uuidString,
            schemaVersion: AnalyticsEnvelope.currentSchemaVersion,
            sdkVersion: AnalyticsEnvelope.currentSDKVersion,
            sessionID: "s",
            deviceID: "d",
            userID: nil,
            appVersion: "1.0",
            appBuild: "1",
            bundleID: "test",
            env: "test",
            os: "macOS",
            osVersion: "14.0",
            deviceModel: "Mac",
            locale: "en_US",
            timezone: "UTC",
            networkType: "wifi",
            networkQuality: nil,
            screenName: nil,
            referrerScreen: nil,
            abVariants: [],
            runtimeFlags: [:],
            parameters: [:]
        )
    }
}
