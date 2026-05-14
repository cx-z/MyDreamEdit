import XCTest
@testable import DreamovaRemoteConfigCore

final class JSONValueTests: XCTestCase {
    func testDecodesPrimitives() throws {
        let data = Data(#"{"b":true,"i":42,"d":3.14,"s":"hi","n":null}"#.utf8)
        let decoded = try JSONDecoder().decode([String: JSONValue].self, from: data)
        XCTAssertEqual(decoded["b"], .bool(true))
        XCTAssertEqual(decoded["i"], .int(42))
        XCTAssertEqual(decoded["d"], .double(3.14))
        XCTAssertEqual(decoded["s"], .string("hi"))
        XCTAssertEqual(decoded["n"], .null)
    }

    func testDecodesNestedObjectsAndArrays() throws {
        let data = Data(#"{"arr":[1,"two",false],"obj":{"k":[true]}}"#.utf8)
        let decoded = try JSONDecoder().decode([String: JSONValue].self, from: data)
        XCTAssertEqual(decoded["arr"], .array([.int(1), .string("two"), .bool(false)]))
        XCTAssertEqual(decoded["obj"], .object(["k": .array([.bool(true)])]))
    }

    func testRoundTripsThroughJSONEncoder() throws {
        let value: JSONValue = .object([
            "flag": .bool(true),
            "count": .int(7),
            "ratio": .double(0.5),
            "items": .array([.string("a"), .null])
        ])
        let data = try JSONEncoder().encode(value)
        let decoded = try JSONDecoder().decode(JSONValue.self, from: data)
        XCTAssertEqual(decoded, value)
    }

    func testIntegerPrefersIntOverDouble() throws {
        let data = Data(#"[1, 2, 3]"#.utf8)
        let decoded = try JSONDecoder().decode(JSONValue.self, from: data)
        XCTAssertEqual(decoded, .array([.int(1), .int(2), .int(3)]))
    }

    func testFractionalNumberDecodesAsDouble() throws {
        let data = Data(#"1.5"#.utf8)
        let decoded = try JSONDecoder().decode(JSONValue.self, from: data)
        XCTAssertEqual(decoded, .double(1.5))
    }
}
