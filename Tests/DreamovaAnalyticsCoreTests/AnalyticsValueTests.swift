import XCTest
@testable import DreamovaAnalyticsCore

final class AnalyticsValueTests: XCTestCase {
    func testCodableRoundTripPreservesEachCase() throws {
        let originals: [AnalyticsValue] = [
            .string("hello"),
            .int(42),
            .double(3.14),
            .bool(true)
        ]

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        for value in originals {
            let data = try encoder.encode(value)
            let decoded = try decoder.decode(AnalyticsValue.self, from: data)
            XCTAssertEqual(value, decoded, "round-trip should preserve \(value)")
        }
    }

    func testIntegerConvenienceInitialiserPromotesToInt64() {
        let value: AnalyticsValue = .int(7)
        guard case let .int(stored) = value else {
            return XCTFail("expected .int case")
        }
        XCTAssertEqual(stored, Int64(7))
    }

    func testCodableEncodesAsBareScalarsNotTaggedWrappers() throws {
        let stringJSON = try JSONEncoder().encode(AnalyticsValue.string("x"))
        let intJSON = try JSONEncoder().encode(AnalyticsValue.int(1))
        let boolJSON = try JSONEncoder().encode(AnalyticsValue.bool(false))

        XCTAssertEqual(String(data: stringJSON, encoding: .utf8), "\"x\"")
        XCTAssertEqual(String(data: intJSON, encoding: .utf8), "1")
        XCTAssertEqual(String(data: boolJSON, encoding: .utf8), "false")
    }
}
