import XCTest
@testable import DreamovaAnalyticsCore

final class AnalyticsRedactorTests: XCTestCase {
    private let redactor = AnalyticsRedactor()

    func testRedactsEmailAddressesInsideFreeText() {
        let result = redactor.redact(parameters: [
            "note": .string("ping me at alice@example.com tomorrow")
        ])
        XCTAssertEqual(
            result["note"],
            .string("ping me at \(AnalyticsRedactor.redactedPlaceholder) tomorrow")
        )
    }

    func testRedactsE164PhoneNumbers() {
        let result = redactor.redact(parameters: [
            "msg": .string("call +14155550123 now")
        ])
        XCTAssertEqual(
            result["msg"],
            .string("call \(AnalyticsRedactor.redactedPlaceholder) now")
        )
    }

    func testRedactsJWTLikeStrings() {
        let jwt = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjMifQ.sFlKxw_TJZUR"
        let result = redactor.redact(parameters: [
            "token": .string("idToken=\(jwt)")
        ])
        XCTAssertEqual(
            result["token"],
            .string("idToken=\(AnalyticsRedactor.redactedPlaceholder)")
        )
    }

    func testRedactsBearerTokensCaseInsensitively() {
        let result = redactor.redact(parameters: [
            "auth": .string("Authorization: Bearer abc.def-ghi_jkl")
        ])
        XCTAssertEqual(
            result["auth"],
            .string("Authorization: \(AnalyticsRedactor.redactedPlaceholder)")
        )
    }

    func testNonStringValuesPassThroughUnchanged() {
        let input: [String: AnalyticsValue] = [
            "count": .int(7),
            "ratio": .double(0.42),
            "flag": .bool(true)
        ]
        let result = redactor.redact(parameters: input)
        XCTAssertEqual(result, input)
    }

    func testEmptyParametersReturnEmpty() {
        XCTAssertTrue(redactor.redact(parameters: [:]).isEmpty)
    }

    func testCustomPatternListCanBeInjected() {
        let oneoff = try! NSRegularExpression(pattern: "SECRET-\\d+")
        let custom = AnalyticsRedactor(patterns: [oneoff])
        let result = custom.redact(parameters: [
            "log": .string("event SECRET-42 received")
        ])
        XCTAssertEqual(
            result["log"],
            .string("event \(AnalyticsRedactor.redactedPlaceholder) received")
        )
        XCTAssertEqual(
            custom.redact(parameters: ["log": .string("alice@example.com")])["log"],
            .string("alice@example.com"),
            "custom redactor should not apply the default PII patterns"
        )
    }
}
