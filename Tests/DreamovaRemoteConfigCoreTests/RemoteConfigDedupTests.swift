import XCTest
@testable import DreamovaRemoteConfigCore

final class RemoteConfigDedupTests: XCTestCase {
    func testConcurrentCallsSameKeyCoalesce() async {
        let dedup = RemoteConfigDedup()
        actor Counter { var n = 0; func inc() { n += 1 }; func value() -> Int { n } }
        let counter = Counter()

        async let a: Int = dedup.run(key: "did") {
            try? await Task.sleep(nanoseconds: 50_000_000)
            await counter.inc()
            return 1
        }
        async let b: Int = dedup.run(key: "did") {
            try? await Task.sleep(nanoseconds: 50_000_000)
            await counter.inc()
            return 2
        }
        _ = await (a, b)
        let calls = await counter.value()
        XCTAssertEqual(calls, 1)
    }

    func testDifferentKeysRunInParallel() async {
        let dedup = RemoteConfigDedup()
        actor Counter { var n = 0; func inc() { n += 1 }; func value() -> Int { n } }
        let counter = Counter()

        async let a: Int = dedup.run(key: "did") {
            try? await Task.sleep(nanoseconds: 10_000_000)
            await counter.inc()
            return 1
        }
        async let b: Int = dedup.run(key: "uid:alice") {
            try? await Task.sleep(nanoseconds: 10_000_000)
            await counter.inc()
            return 2
        }
        _ = await (a, b)
        let calls = await counter.value()
        XCTAssertEqual(calls, 2)
    }
}
