import XCTest
@testable import DreamovaRemoteConfigCore

private struct DemoConfig: Codable, Sendable, Equatable {
    let maxItems: Int
    let label: String
}

final class RemoteConfigDecoderTests: XCTestCase {
    func testDecodesBool() throws {
        let result: Bool = try RemoteConfigDecoder.decode(Bool.self, from: .bool(true))
        XCTAssertTrue(result)
    }

    func testDecodesIntFromIntCase() throws {
        let result: Int = try RemoteConfigDecoder.decode(Int.self, from: .int(7))
        XCTAssertEqual(result, 7)
    }

    func testDecodesIntFromIntegralDouble() throws {
        // server might marshal 7 as 7.0
        let result: Int = try RemoteConfigDecoder.decode(Int.self, from: .double(7.0))
        XCTAssertEqual(result, 7)
    }

    func testDecodesDoubleFromInt() throws {
        let result: Double = try RemoteConfigDecoder.decode(Double.self, from: .int(2))
        XCTAssertEqual(result, 2.0, accuracy: 1e-9)
    }

    func testDecodesStringArray() throws {
        let jv: JSONValue = .array([.string("a"), .string("b")])
        let result: [String] = try RemoteConfigDecoder.decode([String].self, from: jv)
        XCTAssertEqual(result, ["a", "b"])
    }

    func testDecodesStringIntDictionary() throws {
        let jv: JSONValue = .object(["k": .int(3)])
        let result: [String: Int] = try RemoteConfigDecoder.decode([String: Int].self, from: jv)
        XCTAssertEqual(result, ["k": 3])
    }

    func testDecodesNestedStruct() throws {
        let jv: JSONValue = .object([
            "maxItems": .int(5),
            "label": .string("demo")
        ])
        let result: DemoConfig = try RemoteConfigDecoder.decode(DemoConfig.self, from: jv)
        XCTAssertEqual(result, DemoConfig(maxItems: 5, label: "demo"))
    }

    func testThrowsOnTypeMismatch() {
        XCTAssertThrowsError(
            try RemoteConfigDecoder.decode(Int.self, from: .string("nope"))
        )
    }
}
