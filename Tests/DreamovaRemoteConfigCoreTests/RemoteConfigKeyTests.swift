import XCTest
@testable import DreamovaRemoteConfigCore

final class RemoteConfigKeyTests: XCTestCase {
    func testDefaultsAreDIDAndNextColdStart() {
        let key = RemoteConfigKey<Bool>(name: "x", defaultValue: false)
        XCTAssertEqual(key.scope, .did)
        XCTAssertEqual(key.applyPolicy, .nextColdStart)
    }

    func testExplicitScopeAndPolicyPersist() {
        let key = RemoteConfigKey<Int>(
            name: "y",
            defaultValue: 0,
            scope: .uid,
            applyPolicy: .immediate
        )
        XCTAssertEqual(key.scope, .uid)
        XCTAssertEqual(key.applyPolicy, .immediate)
    }

    func testFetchTriggerRawValues() {
        XCTAssertEqual(RemoteConfigFetchTrigger.appLaunch.rawValue, "app_launch")
        XCTAssertEqual(RemoteConfigFetchTrigger.loginSuccess.rawValue, "login_success")
        XCTAssertEqual(RemoteConfigFetchTrigger.manualRefresh.rawValue, "manual_refresh")
    }
}
