import XCTest
@testable import DreamovaAnalyticsCore

final class StaticAnalyticsSamplerTests: XCTestCase {
    func testSampleRateOneAlwaysReturnsTrue() {
        let sampler = StaticAnalyticsSampler(overrides: ["always": 1.0], defaultRate: 0.0)
        for _ in 0..<100 {
            XCTAssertTrue(sampler.shouldSample(eventName: "always"))
        }
    }

    func testSampleRateZeroAlwaysReturnsFalse() {
        let sampler = StaticAnalyticsSampler(overrides: ["never": 0.0], defaultRate: 1.0)
        for _ in 0..<100 {
            XCTAssertFalse(sampler.shouldSample(eventName: "never"))
        }
    }

    func testUnlistedEventFallsBackToDefaultRate() {
        let always = StaticAnalyticsSampler(overrides: [:], defaultRate: 1.0)
        let never = StaticAnalyticsSampler(overrides: [:], defaultRate: 0.0)
        XCTAssertTrue(always.shouldSample(eventName: "missing"))
        XCTAssertFalse(never.shouldSample(eventName: "missing"))
    }

    func testSamplingTableExposesExpectedHighVolumeRates() {
        XCTAssertEqual(AnalyticsSamplingTable.overrides["feed_item_exposure"], 0.5)
        XCTAssertEqual(AnalyticsSamplingTable.overrides["ai_edit_preview_frame_received"], 0.3)
    }

    func testProbabilisticRateRoughlyMatchesDeclaredFraction() {
        let sampler = StaticAnalyticsSampler(overrides: ["bucket": 0.5], defaultRate: 1.0)
        var kept = 0
        let iterations = 4_000
        for _ in 0..<iterations where sampler.shouldSample(eventName: "bucket") {
            kept += 1
        }
        let observed = Double(kept) / Double(iterations)
        XCTAssertEqual(observed, 0.5, accuracy: 0.05, "observed sample rate \(observed) should be near 0.5")
    }
}
