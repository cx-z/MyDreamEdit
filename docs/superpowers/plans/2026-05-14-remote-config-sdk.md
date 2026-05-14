# Remote Config SDK Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a production-shaped Remote Config / AB-experiment SDK under `Core/RemoteConfig/*` with typed keys, default values, DID/UID scopes, dual active/pending snapshots, and a single mock transport boundary, integrated with the existing `AuthRepository` + `AnalyticsClient`.

**Architecture:** Core hosts pipeline plumbing (snapshot store, transport, disk store, retry, dedup, debug). Domain features declare `RemoteConfigKey<T>` values. Composition root wires the mock transport, the auth bridge, and the metrics bridge (the single file that imports both `Core/RemoteConfig` and `Core/Analytics`).

**Tech Stack:** Swift 5.9, UIKit, `os.Logger`, `OSAllocatedUnfairLock` (iOS 16+), `URLSession` (not used by V1 mock), Swift Package Manager headless test harness (`swift test`), XCTest.

**Spec:** `docs/superpowers/specs/2026-05-14-remote-config-sdk-design.md`

---

## Convention Notes (read before starting any task)

1. All files in `Core/RemoteConfig/*` use the project's existing posture: top of file `import Foundation` (and `import os` where logging is needed); types are declared with `nonisolated` where they don't need `MainActor`; mutable singletons use `final class ... @unchecked Sendable` with internal actor isolation. See `Core/Analytics/Client/AnalyticsClient.swift` for the canonical pattern.
2. Tests use XCTest, `@testable import DreamovaRemoteConfigCore`. One assertion topic per test function. Run with `swift test --filter DreamovaRemoteConfigCoreTests` from the repo root.
3. **No comment narration of code.** Only add a comment when it explains a non-obvious decision (e.g. why `OSAllocatedUnfairLock` and not `actor`).
4. After every code-changing task, `swift test` must pass for all `DreamovaRemoteConfigCoreTests` (newly added + any older ones). Failing tests block further tasks.
5. Filesystem-synced Xcode project: simply creating a `.swift` file under `Dreamova/Core/RemoteConfig/...` is sufficient for Xcode to pick it up. No `.xcodeproj` edits.

---

## File Structure

Files to be created (in dependency order):

```text
Dreamova/Core/RemoteConfig/
  Value/
    JSONValue.swift
    RemoteConfigDecoder.swift
  Client/
    RemoteConfigScope.swift
    RemoteConfigApplyPolicy.swift
    RemoteConfigKey.swift
    RemoteConfigError.swift
    RemoteConfigFetchTrigger.swift
    RemoteConfigClientType.swift
    RemoteConfigClient.swift
  Snapshot/
    RemoteConfigBundle.swift
    RemoteConfigSnapshot.swift
    RemoteConfigSnapshotStore.swift
  Storage/
    PersistedSnapshot.swift
    RemoteConfigStoreType.swift
    RemoteConfigDiskStore.swift
  Transport/
    RemoteConfigFetchRequest.swift
    RemoteConfigFetchResponse.swift
    RemoteConfigTransportError.swift
    RemoteConfigTransportType.swift
    MockRemoteConfigTransport.swift
  Pipeline/
    RemoteConfigRetryPolicy.swift
    RemoteConfigDedup.swift
    RemoteConfigPipelineActor.swift
  Identity/
    RemoteConfigDeviceIDProviderType.swift
    IDFVDeviceIDProvider.swift            # UIKit, SwiftPM-excluded
  Observability/
    RemoteConfigEventValue.swift
    RemoteConfigObservedEvent.swift
    RemoteConfigMetricsRecorderType.swift
    NoopRemoteConfigMetricsRecorder.swift
  Debug/
    RemoteConfigDebugMirror.swift
    RemoteConfigLogSink.swift

Dreamova/App/Composition/
  RemoteConfigAuthBridge.swift             # UIKit, SwiftPM-excluded
  RemoteConfigMetricsBridge.swift          # imports both SDKs, SwiftPM-excluded

Tests/DreamovaRemoteConfigCoreTests/      (new directory; one test file per code unit)
```

Files to be modified:

```text
Package.swift                              # add DreamovaRemoteConfigCore target
Dreamova/App/AppDelegate.swift             # call RemoteConfigClient.shared.bootSynchronously()
Dreamova/App/SceneDelegate.swift           # wire bridge and kickOff sequence
Dreamova/App/Composition/AppDependencyContainer.swift  # installRemoteConfigPipeline()
docs/code-architecture.md                  # document Core/RemoteConfig layer
```

---

## Task 1: Bootstrap `DreamovaRemoteConfigCore` SwiftPM Target

**Files:**
- Modify: `Package.swift`
- Create: `Dreamova/Core/RemoteConfig/Value/.gitkeep` (placeholder so the directory exists before sources are added — Swift package fails if the `path` resolves to a missing directory)
- Create: `Tests/DreamovaRemoteConfigCoreTests/PackageBootstrapTests.swift`

- [ ] **Step 1: Create the RemoteConfig subdirectories on disk** (so `Package.swift` can reference them):

```bash
mkdir -p Dreamova/Core/RemoteConfig/{Value,Client,Snapshot,Storage,Transport,Pipeline,Identity,Observability,Debug}
mkdir -p Tests/DreamovaRemoteConfigCoreTests
touch Dreamova/Core/RemoteConfig/Value/.gitkeep
```

- [ ] **Step 2: Update `Package.swift` to add the new library + test target.** Add the library to `products`, and append two new targets after the existing analytics target. The full file should now read:

```swift
// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DreamovaAnalytics",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "DreamovaAnalyticsCore", targets: ["DreamovaAnalyticsCore"]),
        .library(name: "DreamovaRemoteConfigCore", targets: ["DreamovaRemoteConfigCore"])
    ],
    targets: [
        .target(
            name: "DreamovaAnalyticsCore",
            path: "Dreamova",
            exclude: [
                "Core/Analytics/Lifecycle/AnalyticsLifecycleObserver.swift",
                "Core/Analytics/Lifecycle/AnalyticsScreenTrackable.swift",
                "Core/Analytics/Envelope/AnalyticsDeviceContext.swift",
                "Core/Analytics/Envelope/AnalyticsSessionTracker.swift",
                "Core/Analytics/Queue/AnalyticsBatcher.swift",
                "Core/Analytics/Client/AnalyticsClient.swift",
                "Core/Analytics/Envelope/AnalyticsEnvelopeAssembler.swift"
            ],
            sources: [
                "Core/Analytics",
                "Core/Runtime/AppEnvironment.swift"
            ],
            swiftSettings: [
                .unsafeFlags(["-default-isolation", "MainActor"])
            ]
        ),
        .testTarget(
            name: "DreamovaAnalyticsCoreTests",
            dependencies: ["DreamovaAnalyticsCore"],
            path: "Tests/DreamovaAnalyticsCoreTests",
            swiftSettings: [
                .unsafeFlags(["-default-isolation", "MainActor"])
            ]
        ),
        .target(
            name: "DreamovaRemoteConfigCore",
            path: "Dreamova",
            exclude: [
                "Core/RemoteConfig/Identity/IDFVDeviceIDProvider.swift"
            ],
            sources: [
                "Core/RemoteConfig"
            ],
            swiftSettings: [
                .unsafeFlags(["-default-isolation", "MainActor"])
            ]
        ),
        .testTarget(
            name: "DreamovaRemoteConfigCoreTests",
            dependencies: ["DreamovaRemoteConfigCore"],
            path: "Tests/DreamovaRemoteConfigCoreTests",
            swiftSettings: [
                .unsafeFlags(["-default-isolation", "MainActor"])
            ]
        )
    ]
)
```

(`IDFVDeviceIDProvider.swift` is in the `exclude` list now even though it doesn't exist yet — that's fine; SwiftPM ignores entries that don't match a file. The placeholder reservation prevents accidentally including it later.)

- [ ] **Step 3: Add a smoke test** so `swift test --filter DreamovaRemoteConfigCoreTests` has something to run. Create `Tests/DreamovaRemoteConfigCoreTests/PackageBootstrapTests.swift`:

```swift
import XCTest
@testable import DreamovaRemoteConfigCore

final class PackageBootstrapTests: XCTestCase {
    func testTargetCompiles() {
        XCTAssertTrue(true, "DreamovaRemoteConfigCore target builds")
    }
}
```

- [ ] **Step 4: Build and run.**

```bash
swift build
swift test --filter DreamovaRemoteConfigCoreTests
```

Expected:
- `swift build` succeeds.
- `swift test --filter DreamovaRemoteConfigCoreTests` reports `Test Suite 'DreamovaRemoteConfigCoreTests.xctest' passed`, 1/1 tests passed.
- The pre-existing `DreamovaAnalyticsCoreTests` are unaffected: `swift test` (no filter) should still pass everything.

---

## Task 2: `JSONValue` — Internal JSON Tree

**Files:**
- Create: `Dreamova/Core/RemoteConfig/Value/JSONValue.swift`
- Create: `Tests/DreamovaRemoteConfigCoreTests/JSONValueTests.swift`

- [ ] **Step 1: Write the failing tests first.** Create `Tests/DreamovaRemoteConfigCoreTests/JSONValueTests.swift`:

```swift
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
```

- [ ] **Step 2: Run the tests; expect compile errors.** `swift test --filter JSONValueTests` should fail with "cannot find 'JSONValue' in scope".

- [ ] **Step 3: Implement `JSONValue`.** Create `Dreamova/Core/RemoteConfig/Value/JSONValue.swift`:

```swift
import Foundation

/// Internal JSON tree used as the on-the-wire and on-disk representation of
/// a configuration value before it is decoded into the caller's declared `T`.
///
/// `Int` is preferred over `Double` for integral numbers so that
/// `RemoteConfigKey<Int>` reads do not lose precision on a value the server
/// happened to send without a fractional part.
nonisolated indirect enum JSONValue: Codable, Sendable, Hashable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
            return
        }
        if let value = try? container.decode(Bool.self) {
            self = .bool(value)
            return
        }
        if let value = try? container.decode(Int64.self) {
            self = .int(value)
            return
        }
        if let value = try? container.decode(Double.self) {
            self = .double(value)
            return
        }
        if let value = try? container.decode(String.self) {
            self = .string(value)
            return
        }
        if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
            return
        }
        if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
            return
        }
        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "Unsupported JSON shape"
        )
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case let .bool(value):
            try container.encode(value)
        case let .int(value):
            try container.encode(value)
        case let .double(value):
            try container.encode(value)
        case let .string(value):
            try container.encode(value)
        case let .array(value):
            try container.encode(value)
        case let .object(value):
            try container.encode(value)
        }
    }
}
```

- [ ] **Step 4: Run the tests; expect PASS.**

```bash
swift test --filter JSONValueTests
```

Expected: 5/5 tests pass.

- [ ] **Step 5: Run the full suite to ensure nothing else broke.**

```bash
swift test
```

Expected: all analytics + remote-config tests pass.

---

## Task 3: `RemoteConfigDecoder` — `JSONValue` → `T`

**Files:**
- Create: `Dreamova/Core/RemoteConfig/Value/RemoteConfigDecoder.swift`
- Create: `Tests/DreamovaRemoteConfigCoreTests/RemoteConfigDecoderTests.swift`

- [ ] **Step 1: Write the failing tests.** Create `Tests/DreamovaRemoteConfigCoreTests/RemoteConfigDecoderTests.swift`:

```swift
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
```

- [ ] **Step 2: Run; expect compile error.**

- [ ] **Step 3: Implement.** Create `Dreamova/Core/RemoteConfig/Value/RemoteConfigDecoder.swift`:

```swift
import Foundation

/// Decodes a `JSONValue` into the caller's declared `T`.
///
/// Strategy: re-encode the `JSONValue` back to a JSON `Data` blob, then run
/// `JSONDecoder` on that blob. This delegates schema/coercion rules to
/// Foundation rather than re-implementing them.
enum RemoteConfigDecoder {
    static func decode<T: Decodable>(_ type: T.Type, from value: JSONValue) throws -> T {
        let data = try JSONEncoder().encode(value)
        return try JSONDecoder().decode(T.self, from: data)
    }
}
```

- [ ] **Step 4: Run tests; expect PASS** (`swift test --filter RemoteConfigDecoderTests`). 8/8 pass.

- [ ] **Step 5: Run full suite; expect PASS.**

---

## Task 4: Small Value Types (Scope, ApplyPolicy, Key, Error, FetchTrigger)

**Files:**
- Create: `Dreamova/Core/RemoteConfig/Client/RemoteConfigScope.swift`
- Create: `Dreamova/Core/RemoteConfig/Client/RemoteConfigApplyPolicy.swift`
- Create: `Dreamova/Core/RemoteConfig/Client/RemoteConfigKey.swift`
- Create: `Dreamova/Core/RemoteConfig/Client/RemoteConfigError.swift`
- Create: `Dreamova/Core/RemoteConfig/Client/RemoteConfigFetchTrigger.swift`
- Create: `Tests/DreamovaRemoteConfigCoreTests/RemoteConfigKeyTests.swift`

- [ ] **Step 1: Write the failing tests.**

```swift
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
```

- [ ] **Step 2: Run; expect compile errors.**

- [ ] **Step 3: Implement `RemoteConfigScope.swift`.**

```swift
import Foundation

nonisolated enum RemoteConfigScope: String, Sendable, Hashable {
    case did
    case uid
}
```

- [ ] **Step 4: Implement `RemoteConfigApplyPolicy.swift`.**

```swift
import Foundation

nonisolated enum RemoteConfigApplyPolicy: String, Sendable, Hashable {
    case nextColdStart = "next_cold_start"
    case immediate
}
```

- [ ] **Step 5: Implement `RemoteConfigKey.swift`.**

```swift
import Foundation

/// Typed declaration of a single configuration key.
///
/// `scope` and `applyPolicy` are bound to the key at declaration time so
/// every call site that reads the key sees the same routing rules. The
/// `defaultValue` is what callers receive when (a) the key has never been
/// fetched, (b) the fetched value failed to decode into `T`, or (c) the key
/// is `.uid`-scoped and there is no current session.
nonisolated struct RemoteConfigKey<T: Codable & Sendable & Equatable>: Sendable {
    let name: String
    let defaultValue: T
    let scope: RemoteConfigScope
    let applyPolicy: RemoteConfigApplyPolicy

    init(
        name: String,
        defaultValue: T,
        scope: RemoteConfigScope = .did,
        applyPolicy: RemoteConfigApplyPolicy = .nextColdStart
    ) {
        self.name = name
        self.defaultValue = defaultValue
        self.scope = scope
        self.applyPolicy = applyPolicy
    }
}
```

- [ ] **Step 6: Implement `RemoteConfigError.swift`.**

```swift
import Foundation

nonisolated enum RemoteConfigError: Error, Sendable, Equatable {
    case missingSession
    case decodingFailed(key: String, targetType: String)
}
```

- [ ] **Step 7: Implement `RemoteConfigFetchTrigger.swift`.**

```swift
import Foundation

nonisolated enum RemoteConfigFetchTrigger: String, Sendable {
    case appLaunch = "app_launch"
    case loginSuccess = "login_success"
    case manualRefresh = "manual_refresh"
}
```

- [ ] **Step 8: Run tests; expect 3/3 PASS.** Run full suite.

---

## Task 5: `RemoteConfigBundle` and `RemoteConfigSnapshot`

**Files:**
- Create: `Dreamova/Core/RemoteConfig/Snapshot/RemoteConfigBundle.swift`
- Create: `Dreamova/Core/RemoteConfig/Snapshot/RemoteConfigSnapshot.swift`
- Create: `Tests/DreamovaRemoteConfigCoreTests/RemoteConfigSnapshotTests.swift`

- [ ] **Step 1: Failing tests.**

```swift
import XCTest
@testable import DreamovaRemoteConfigCore

final class RemoteConfigSnapshotTests: XCTestCase {
    func testEmptyDIDBundleHasNoValues() {
        let bundle = RemoteConfigBundle.empty
        XCTAssertEqual(bundle.version, "")
        XCTAssertTrue(bundle.values.isEmpty)
        XCTAssertNil(bundle.fetchedAt)
    }

    func testEmptySnapshotHasNoUID() {
        let snap = RemoteConfigSnapshot.empty
        XCTAssertTrue(snap.did.values.isEmpty)
        XCTAssertNil(snap.uid)
        XCTAssertNil(snap.uidOwner)
    }

    func testReplacingDIDKeepsUIDIntact() {
        let uid = RemoteConfigBundle(
            version: "v1",
            values: ["k": .bool(true)],
            experimentAssignments: [:],
            fetchedAt: Date()
        )
        let snap = RemoteConfigSnapshot(
            did: .empty,
            uid: uid,
            uidOwner: "u1"
        )
        let didNext = RemoteConfigBundle(
            version: "v2",
            values: ["x": .int(1)],
            experimentAssignments: [:],
            fetchedAt: Date()
        )
        let next = snap.replacingDID(with: didNext)
        XCTAssertEqual(next.did.version, "v2")
        XCTAssertEqual(next.uid?.version, "v1")
        XCTAssertEqual(next.uidOwner, "u1")
    }

    func testClearingUIDRemovesOwner() {
        let snap = RemoteConfigSnapshot(
            did: .empty,
            uid: RemoteConfigBundle(
                version: "v1",
                values: ["k": .bool(true)],
                experimentAssignments: [:],
                fetchedAt: Date()
            ),
            uidOwner: "u1"
        )
        let cleared = snap.clearingUID()
        XCTAssertNil(cleared.uid)
        XCTAssertNil(cleared.uidOwner)
        XCTAssertTrue(cleared.did.values.isEmpty)
    }
}
```

- [ ] **Step 2: Run; expect compile errors.**

- [ ] **Step 3: Implement `RemoteConfigBundle.swift`.**

```swift
import Foundation

nonisolated struct RemoteConfigBundle: Sendable, Equatable {
    let version: String
    let values: [String: JSONValue]
    let experimentAssignments: [String: String]
    let fetchedAt: Date?

    static let empty = RemoteConfigBundle(
        version: "",
        values: [:],
        experimentAssignments: [:],
        fetchedAt: nil
    )
}
```

- [ ] **Step 4: Implement `RemoteConfigSnapshot.swift`.**

```swift
import Foundation

nonisolated struct RemoteConfigSnapshot: Sendable, Equatable {
    let did: RemoteConfigBundle
    let uid: RemoteConfigBundle?
    let uidOwner: String?

    static let empty = RemoteConfigSnapshot(
        did: .empty,
        uid: nil,
        uidOwner: nil
    )

    func replacingDID(with bundle: RemoteConfigBundle) -> RemoteConfigSnapshot {
        RemoteConfigSnapshot(did: bundle, uid: uid, uidOwner: uidOwner)
    }

    func replacingUID(
        with bundle: RemoteConfigBundle?,
        owner: String?
    ) -> RemoteConfigSnapshot {
        RemoteConfigSnapshot(did: did, uid: bundle, uidOwner: owner)
    }

    func clearingUID() -> RemoteConfigSnapshot {
        replacingUID(with: nil, owner: nil)
    }
}
```

- [ ] **Step 5: Run tests; expect 4/4 PASS.** Run full suite.

---

## Task 6: `RemoteConfigSnapshotStore` — Read Resolution + Lock

**Files:**
- Create: `Dreamova/Core/RemoteConfig/Snapshot/RemoteConfigSnapshotStore.swift`
- Create: `Tests/DreamovaRemoteConfigCoreTests/RemoteConfigSnapshotStoreTests.swift`

- [ ] **Step 1: Failing tests.** This is the heart of the SDK — test resolution rules carefully.

```swift
import XCTest
@testable import DreamovaRemoteConfigCore

final class RemoteConfigSnapshotStoreTests: XCTestCase {
    private func makeStore(
        active: RemoteConfigSnapshot = .empty,
        pending: RemoteConfigSnapshot = .empty
    ) -> RemoteConfigSnapshotStore {
        let store = RemoteConfigSnapshotStore()
        store.replaceActive(with: active)
        store.replacePending(with: pending)
        return store
    }

    func testNextColdStartReadsActiveOnly() {
        let active = RemoteConfigSnapshot(
            did: RemoteConfigBundle(
                version: "v1",
                values: ["flag": .bool(true)],
                experimentAssignments: [:],
                fetchedAt: Date()
            ),
            uid: nil,
            uidOwner: nil
        )
        let pending = RemoteConfigSnapshot(
            did: RemoteConfigBundle(
                version: "v2",
                values: ["flag": .bool(false)],
                experimentAssignments: [:],
                fetchedAt: Date()
            ),
            uid: nil,
            uidOwner: nil
        )
        let store = makeStore(active: active, pending: pending)
        let key = RemoteConfigKey<Bool>(name: "flag", defaultValue: false)
        XCTAssertTrue(store.value(for: key, currentUserID: nil))
    }

    func testImmediatePrefersPending() {
        let active = RemoteConfigSnapshot(
            did: RemoteConfigBundle(
                version: "v1",
                values: ["flag": .bool(true)],
                experimentAssignments: [:],
                fetchedAt: Date()
            ),
            uid: nil,
            uidOwner: nil
        )
        let pending = RemoteConfigSnapshot(
            did: RemoteConfigBundle(
                version: "v2",
                values: ["flag": .bool(false)],
                experimentAssignments: [:],
                fetchedAt: Date()
            ),
            uid: nil,
            uidOwner: nil
        )
        let store = makeStore(active: active, pending: pending)
        let key = RemoteConfigKey<Bool>(
            name: "flag",
            defaultValue: true,
            applyPolicy: .immediate
        )
        XCTAssertFalse(store.value(for: key, currentUserID: nil))
    }

    func testImmediateFallsBackToActiveWhenPendingMissing() {
        let active = RemoteConfigSnapshot(
            did: RemoteConfigBundle(
                version: "v1",
                values: ["flag": .bool(true)],
                experimentAssignments: [:],
                fetchedAt: Date()
            ),
            uid: nil,
            uidOwner: nil
        )
        let store = makeStore(active: active, pending: .empty)
        let key = RemoteConfigKey<Bool>(
            name: "flag",
            defaultValue: false,
            applyPolicy: .immediate
        )
        XCTAssertTrue(store.value(for: key, currentUserID: nil))
    }

    func testReturnsDefaultWhenKeyAbsent() {
        let store = makeStore()
        let key = RemoteConfigKey<Int>(name: "missing", defaultValue: 42)
        XCTAssertEqual(store.value(for: key, currentUserID: nil), 42)
    }

    func testReturnsDefaultOnDecodeFailure() {
        let active = RemoteConfigSnapshot(
            did: RemoteConfigBundle(
                version: "v1",
                values: ["n": .string("oops")],
                experimentAssignments: [:],
                fetchedAt: Date()
            ),
            uid: nil,
            uidOwner: nil
        )
        let store = makeStore(active: active)
        let key = RemoteConfigKey<Int>(name: "n", defaultValue: 99)
        XCTAssertEqual(store.value(for: key, currentUserID: nil), 99)
    }

    func testUIDKeyReturnsDefaultWhenNoSession() {
        let snap = RemoteConfigSnapshot(
            did: .empty,
            uid: RemoteConfigBundle(
                version: "v1",
                values: ["k": .int(7)],
                experimentAssignments: [:],
                fetchedAt: Date()
            ),
            uidOwner: "leftover"
        )
        let store = makeStore(active: snap)
        let key = RemoteConfigKey<Int>(
            name: "k",
            defaultValue: 0,
            scope: .uid
        )
        XCTAssertEqual(store.value(for: key, currentUserID: nil), 0)
    }

    func testUIDKeyReturnsDefaultWhenOwnerMismatches() {
        let snap = RemoteConfigSnapshot(
            did: .empty,
            uid: RemoteConfigBundle(
                version: "v1",
                values: ["k": .int(7)],
                experimentAssignments: [:],
                fetchedAt: Date()
            ),
            uidOwner: "alice"
        )
        let store = makeStore(active: snap)
        let key = RemoteConfigKey<Int>(
            name: "k",
            defaultValue: 0,
            scope: .uid
        )
        XCTAssertEqual(store.value(for: key, currentUserID: "bob"), 0)
    }

    func testUIDKeyReturnsValueWhenOwnerMatches() {
        let snap = RemoteConfigSnapshot(
            did: .empty,
            uid: RemoteConfigBundle(
                version: "v1",
                values: ["k": .int(7)],
                experimentAssignments: [:],
                fetchedAt: Date()
            ),
            uidOwner: "alice"
        )
        let store = makeStore(active: snap)
        let key = RemoteConfigKey<Int>(
            name: "k",
            defaultValue: 0,
            scope: .uid
        )
        XCTAssertEqual(store.value(for: key, currentUserID: "alice"), 7)
    }
}
```

- [ ] **Step 2: Run; expect compile error.**

- [ ] **Step 3: Implement `RemoteConfigSnapshotStore.swift`.**

```swift
import Foundation
import os

/// Holds the two snapshots — `active` and `pending` — that back every read.
///
/// Writes happen on the pipeline actor; reads happen synchronously from any
/// thread. The lock window only covers a single pointer load of the snapshot
/// struct, so JSON decoding never runs under the lock.
nonisolated final class RemoteConfigSnapshotStore: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock<State>(initialState: State())
    private let logger = Logger(subsystem: "app.baifenmao.com.Dreamova", category: "remoteconfig.snapshot")

    private struct State: Sendable {
        var active: RemoteConfigSnapshot = .empty
        var pending: RemoteConfigSnapshot = .empty
    }

    func replaceActive(with snapshot: RemoteConfigSnapshot) {
        lock.withLock { $0.active = snapshot }
    }

    func replacePending(with snapshot: RemoteConfigSnapshot) {
        lock.withLock { $0.pending = snapshot }
    }

    func mutateActive(_ transform: (RemoteConfigSnapshot) -> RemoteConfigSnapshot) {
        lock.withLock { $0.active = transform($0.active) }
    }

    func mutatePending(_ transform: (RemoteConfigSnapshot) -> RemoteConfigSnapshot) {
        lock.withLock { $0.pending = transform($0.pending) }
    }

    func currentActive() -> RemoteConfigSnapshot {
        lock.withLock { $0.active }
    }

    func currentPending() -> RemoteConfigSnapshot {
        lock.withLock { $0.pending }
    }

    /// Resolve a typed value per §6.2 of the spec. The optional onMissingUID
    /// callback lets the pipeline emit `remote_config_uid_read_without_session`
    /// without re-checking conditions in the call site.
    func value<T>(
        for key: RemoteConfigKey<T>,
        currentUserID: String?,
        onMissingUIDSession: ((_ keyName: String) -> Void)? = nil,
        onDecodeFailure: ((_ keyName: String, _ target: String) -> Void)? = nil
    ) -> T {
        let snapshots = lock.withLock { ($0.active, $0.pending) }
        let (active, pending) = snapshots

        if key.scope == .uid {
            guard let user = currentUserID, !user.isEmpty else {
                onMissingUIDSession?(key.name)
                return key.defaultValue
            }
            if active.uidOwner != user {
                return key.defaultValue
            }
        }

        let jsonValue: JSONValue?
        switch key.applyPolicy {
        case .immediate:
            jsonValue = jsonValueFor(key: key, in: pending)
                ?? jsonValueFor(key: key, in: active)
        case .nextColdStart:
            jsonValue = jsonValueFor(key: key, in: active)
        }

        guard let resolved = jsonValue else {
            return key.defaultValue
        }
        do {
            return try RemoteConfigDecoder.decode(T.self, from: resolved)
        } catch {
            onDecodeFailure?(key.name, String(describing: T.self))
            logger.debug("decode failed for key \(key.name, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return key.defaultValue
        }
    }

    private func jsonValueFor<T>(
        key: RemoteConfigKey<T>,
        in snapshot: RemoteConfigSnapshot
    ) -> JSONValue? {
        switch key.scope {
        case .did:
            return snapshot.did.values[key.name]
        case .uid:
            return snapshot.uid?.values[key.name]
        }
    }
}
```

- [ ] **Step 4: Run tests; expect 8/8 PASS.** Then full suite green.

---

## Task 7: `PersistedSnapshot`, `RemoteConfigStoreType`, `RemoteConfigDiskStore`

**Files:**
- Create: `Dreamova/Core/RemoteConfig/Storage/PersistedSnapshot.swift`
- Create: `Dreamova/Core/RemoteConfig/Storage/RemoteConfigStoreType.swift`
- Create: `Dreamova/Core/RemoteConfig/Storage/RemoteConfigDiskStore.swift`
- Create: `Tests/DreamovaRemoteConfigCoreTests/RemoteConfigDiskStoreTests.swift`

- [ ] **Step 1: Failing tests.**

```swift
import XCTest
@testable import DreamovaRemoteConfigCore

final class RemoteConfigDiskStoreTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "remote-config-tests-\(UUID().uuidString)",
            isDirectory: true
        )
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    func testWriteAndReadDIDActive() throws {
        let store = RemoteConfigDiskStore(rootURL: tempDir)
        let bundle = makeBundle(version: "v1", value: .bool(true))
        try store.writeDIDActive(bundle: bundle)
        let loaded = try store.readDIDActive()
        XCTAssertEqual(loaded?.version, "v1")
        XCTAssertEqual(loaded?.values["k"], .bool(true))
    }

    func testReadingMissingDIDActiveReturnsNil() throws {
        let store = RemoteConfigDiskStore(rootURL: tempDir)
        XCTAssertNil(try store.readDIDActive())
    }

    func testCorruptFileGetsQuarantinedAndReturnsNil() throws {
        let store = RemoteConfigDiskStore(rootURL: tempDir)
        let didURL = tempDir.appendingPathComponent("did.json")
        try Data("garbage".utf8).write(to: didURL)
        XCTAssertNil(try store.readDIDActive())
        let quarantined = try FileManager.default.contentsOfDirectory(atPath: tempDir.path)
            .filter { $0.hasPrefix("did.json.corrupt.") }
        XCTAssertEqual(quarantined.count, 1)
    }

    func testPromoteDIDPendingRenamesAndReturnsBundle() throws {
        let store = RemoteConfigDiskStore(rootURL: tempDir)
        let pending = makeBundle(version: "v2", value: .int(7))
        try store.writeDIDPending(bundle: pending)
        let promoted = try store.promoteDIDPendingIfPresent()
        XCTAssertEqual(promoted?.version, "v2")
        XCTAssertNil(try store.readDIDPending(), "pending file should be gone after promotion")
        XCTAssertEqual(try store.readDIDActive()?.version, "v2")
    }

    func testWriteAndReadUIDActiveIsolatedPerUser() throws {
        let store = RemoteConfigDiskStore(rootURL: tempDir)
        try store.writeUIDActive(userID: "alice", bundle: makeBundle(version: "vA", value: .int(1)))
        try store.writeUIDActive(userID: "bob", bundle: makeBundle(version: "vB", value: .int(2)))
        XCTAssertEqual(try store.readUIDActive(userID: "alice")?.version, "vA")
        XCTAssertEqual(try store.readUIDActive(userID: "bob")?.version, "vB")
    }

    func testDeleteUIDRemovesBothFiles() throws {
        let store = RemoteConfigDiskStore(rootURL: tempDir)
        try store.writeUIDActive(userID: "alice", bundle: makeBundle(version: "vA", value: .int(1)))
        try store.writeUIDPending(userID: "alice", bundle: makeBundle(version: "vA2", value: .int(2)))
        store.deleteUID(userID: "alice")
        XCTAssertNil(try store.readUIDActive(userID: "alice"))
        XCTAssertNil(try store.readUIDPending(userID: "alice"))
    }

    private func makeBundle(version: String, value: JSONValue) -> PersistedSnapshot {
        PersistedSnapshot(
            version: version,
            values: ["k": value],
            experimentAssignments: [:],
            fetchedAt: Date(timeIntervalSince1970: 1_700_000_000),
            schemaVersion: PersistedSnapshot.currentSchemaVersion
        )
    }
}
```

- [ ] **Step 2: Run; expect compile error.**

- [ ] **Step 3: Implement `PersistedSnapshot.swift`.**

```swift
import Foundation

/// On-disk representation of a single config bundle (DID or per-UID).
nonisolated struct PersistedSnapshot: Codable, Sendable, Equatable {
    static let currentSchemaVersion: Int = 1

    let version: String
    let values: [String: JSONValue]
    let experimentAssignments: [String: String]
    let fetchedAt: Date
    let schemaVersion: Int

    func asBundle() -> RemoteConfigBundle {
        RemoteConfigBundle(
            version: version,
            values: values,
            experimentAssignments: experimentAssignments,
            fetchedAt: fetchedAt
        )
    }
}

extension RemoteConfigBundle {
    func asPersisted() -> PersistedSnapshot {
        PersistedSnapshot(
            version: version,
            values: values,
            experimentAssignments: experimentAssignments,
            fetchedAt: fetchedAt ?? Date(),
            schemaVersion: PersistedSnapshot.currentSchemaVersion
        )
    }
}
```

- [ ] **Step 4: Implement `RemoteConfigStoreType.swift`.**

```swift
import Foundation

/// Disk-layer protocol used by the pipeline actor.
///
/// The protocol is `Sendable` because the pipeline calls these from an
/// `actor`; implementations must be internally thread-safe.
nonisolated protocol RemoteConfigStoreType: Sendable {
    func readDIDActive() throws -> PersistedSnapshot?
    func readDIDPending() throws -> PersistedSnapshot?
    func writeDIDActive(bundle: PersistedSnapshot) throws
    func writeDIDPending(bundle: PersistedSnapshot) throws
    func promoteDIDPendingIfPresent() throws -> PersistedSnapshot?

    func readUIDActive(userID: String) throws -> PersistedSnapshot?
    func readUIDPending(userID: String) throws -> PersistedSnapshot?
    func writeUIDActive(userID: String, bundle: PersistedSnapshot) throws
    func writeUIDPending(userID: String, bundle: PersistedSnapshot) throws
    func promoteUIDPendingIfPresent(userID: String) throws -> PersistedSnapshot?

    func deleteUID(userID: String)
}
```

- [ ] **Step 5: Implement `RemoteConfigDiskStore.swift`.**

```swift
import Foundation
import os

/// JSON-on-disk implementation rooted at
/// `Library/Application Support/RemoteConfig/` (configurable for tests).
nonisolated final class RemoteConfigDiskStore: RemoteConfigStoreType, @unchecked Sendable {
    static let defaultDirectoryName = "RemoteConfig"

    private let rootURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let logger = Logger(subsystem: "app.baifenmao.com.Dreamova", category: "remoteconfig.disk")

    init(rootURL: URL = RemoteConfigDiskStore.defaultRootURL()) {
        self.rootURL = rootURL
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
        try? FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(
            at: rootURL.appendingPathComponent("uid", isDirectory: true),
            withIntermediateDirectories: true
        )
    }

    static func defaultRootURL() -> URL {
        let fm = FileManager.default
        let base = (try? fm.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? fm.temporaryDirectory
        return base.appendingPathComponent(defaultDirectoryName, isDirectory: true)
    }

    // MARK: DID

    func readDIDActive() throws -> PersistedSnapshot? {
        try readSnapshot(at: didActiveURL)
    }

    func readDIDPending() throws -> PersistedSnapshot? {
        try readSnapshot(at: didPendingURL)
    }

    func writeDIDActive(bundle: PersistedSnapshot) throws {
        try writeSnapshot(bundle, at: didActiveURL)
    }

    func writeDIDPending(bundle: PersistedSnapshot) throws {
        try writeSnapshot(bundle, at: didPendingURL)
    }

    func promoteDIDPendingIfPresent() throws -> PersistedSnapshot? {
        guard let pending = try readSnapshot(at: didPendingURL) else { return nil }
        try replace(file: didPendingURL, ontoActive: didActiveURL)
        return pending
    }

    // MARK: UID

    func readUIDActive(userID: String) throws -> PersistedSnapshot? {
        try readSnapshot(at: uidActiveURL(for: userID))
    }

    func readUIDPending(userID: String) throws -> PersistedSnapshot? {
        try readSnapshot(at: uidPendingURL(for: userID))
    }

    func writeUIDActive(userID: String, bundle: PersistedSnapshot) throws {
        try writeSnapshot(bundle, at: uidActiveURL(for: userID))
    }

    func writeUIDPending(userID: String, bundle: PersistedSnapshot) throws {
        try writeSnapshot(bundle, at: uidPendingURL(for: userID))
    }

    func promoteUIDPendingIfPresent(userID: String) throws -> PersistedSnapshot? {
        let pendingURL = uidPendingURL(for: userID)
        guard let pending = try readSnapshot(at: pendingURL) else { return nil }
        try replace(file: pendingURL, ontoActive: uidActiveURL(for: userID))
        return pending
    }

    func deleteUID(userID: String) {
        let safe = sanitize(userID)
        try? FileManager.default.removeItem(at: uidActiveURL(forSanitized: safe))
        try? FileManager.default.removeItem(at: uidPendingURL(forSanitized: safe))
    }

    // MARK: Private

    private var didActiveURL: URL { rootURL.appendingPathComponent("did.json") }
    private var didPendingURL: URL { rootURL.appendingPathComponent("did.pending.json") }

    private func uidActiveURL(for userID: String) -> URL {
        uidActiveURL(forSanitized: sanitize(userID))
    }
    private func uidPendingURL(for userID: String) -> URL {
        uidPendingURL(forSanitized: sanitize(userID))
    }
    private func uidActiveURL(forSanitized userID: String) -> URL {
        rootURL.appendingPathComponent("uid", isDirectory: true)
            .appendingPathComponent("\(userID).json")
    }
    private func uidPendingURL(forSanitized userID: String) -> URL {
        rootURL.appendingPathComponent("uid", isDirectory: true)
            .appendingPathComponent("\(userID).pending.json")
    }

    /// User IDs come from the auth layer; we still strip path separators and
    /// quote chars before using them as filenames so a malformed value cannot
    /// escape the directory.
    private func sanitize(_ userID: String) -> String {
        userID.replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .replacingOccurrences(of: "..", with: "_")
            .replacingOccurrences(of: "\"", with: "_")
    }

    private func readSnapshot(at url: URL) throws -> PersistedSnapshot? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        do {
            let decoded = try decoder.decode(PersistedSnapshot.self, from: data)
            guard decoded.schemaVersion == PersistedSnapshot.currentSchemaVersion else {
                logger.error("snapshot schema mismatch at \(url.path, privacy: .public); quarantining")
                quarantine(url: url)
                return nil
            }
            return decoded
        } catch {
            logger.error("decode failed at \(url.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            quarantine(url: url)
            return nil
        }
    }

    private func writeSnapshot(_ snapshot: PersistedSnapshot, at url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let data = try encoder.encode(snapshot)
        try data.write(to: url, options: .atomic)
    }

    private func replace(file source: URL, ontoActive target: URL) throws {
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: source, to: target)
    }

    private func quarantine(url: URL) {
        let stamp = Int(Date().timeIntervalSince1970)
        let quarantined = url.deletingLastPathComponent()
            .appendingPathComponent("\(url.lastPathComponent).corrupt.\(stamp)")
        try? FileManager.default.moveItem(at: url, to: quarantined)
    }
}
```

- [ ] **Step 6: Run tests; expect 6/6 PASS.** Then full suite green.

---

## Task 8: Observability Protocol + Local Event Types

**Files:**
- Create: `Dreamova/Core/RemoteConfig/Observability/RemoteConfigEventValue.swift`
- Create: `Dreamova/Core/RemoteConfig/Observability/RemoteConfigObservedEvent.swift`
- Create: `Dreamova/Core/RemoteConfig/Observability/RemoteConfigMetricsRecorderType.swift`
- Create: `Dreamova/Core/RemoteConfig/Observability/NoopRemoteConfigMetricsRecorder.swift`
- Create: `Tests/DreamovaRemoteConfigCoreTests/RemoteConfigObservabilityTests.swift`

- [ ] **Step 1: Failing tests.**

```swift
import XCTest
@testable import DreamovaRemoteConfigCore

final class RemoteConfigObservabilityTests: XCTestCase {
    func testNoopRecorderDoesNotCrashOnRecord() {
        let recorder = NoopRemoteConfigMetricsRecorder()
        recorder.record(RemoteConfigObservedEvent(
            name: "remote_config_fetch_start",
            parameters: ["scope": .string("did")]
        ))
    }

    func testEventValueEqualityAcrossCases() {
        XCTAssertEqual(RemoteConfigEventValue.string("x"), .string("x"))
        XCTAssertEqual(RemoteConfigEventValue.int(1), .int(1))
        XCTAssertEqual(RemoteConfigEventValue.double(1.5), .double(1.5))
        XCTAssertEqual(RemoteConfigEventValue.bool(true), .bool(true))
        XCTAssertNotEqual(RemoteConfigEventValue.int(1), .double(1))
    }
}
```

- [ ] **Step 2: Run; compile error.**

- [ ] **Step 3: Implement `RemoteConfigEventValue.swift`.**

```swift
import Foundation

nonisolated enum RemoteConfigEventValue: Sendable, Hashable {
    case string(String)
    case int(Int64)
    case double(Double)
    case bool(Bool)
}

extension RemoteConfigEventValue {
    static func int(_ value: Int) -> RemoteConfigEventValue {
        .int(Int64(value))
    }
}
```

- [ ] **Step 4: Implement `RemoteConfigObservedEvent.swift`.**

```swift
import Foundation

nonisolated struct RemoteConfigObservedEvent: Sendable, Equatable {
    let name: String
    let parameters: [String: RemoteConfigEventValue]
}
```

- [ ] **Step 5: Implement `RemoteConfigMetricsRecorderType.swift`.**

```swift
import Foundation

nonisolated protocol RemoteConfigMetricsRecorderType: Sendable {
    func record(_ event: RemoteConfigObservedEvent)
}
```

- [ ] **Step 6: Implement `NoopRemoteConfigMetricsRecorder.swift`.**

```swift
import Foundation

/// Default recorder used until the App composition root installs the real
/// bridge. Drops every event silently.
nonisolated final class NoopRemoteConfigMetricsRecorder: RemoteConfigMetricsRecorderType, @unchecked Sendable {
    func record(_ event: RemoteConfigObservedEvent) { }
}
```

- [ ] **Step 7: Run tests; 2/2 PASS.** Full suite green.

---

## Task 9: Debug Mirror + Log Sink

**Files:**
- Create: `Dreamova/Core/RemoteConfig/Debug/RemoteConfigDebugMirror.swift`
- Create: `Dreamova/Core/RemoteConfig/Debug/RemoteConfigLogSink.swift`
- Create: `Tests/DreamovaRemoteConfigCoreTests/RemoteConfigDebugMirrorTests.swift`

- [ ] **Step 1: Failing test.**

```swift
import XCTest
@testable import DreamovaRemoteConfigCore

final class RemoteConfigDebugMirrorTests: XCTestCase {
    func testRingBufferKeepsLatestEntriesOnly() {
        let mirror = RemoteConfigDebugMirror(capacity: 3)
        for i in 0..<5 {
            mirror.record(RemoteConfigDebugMirror.Entry(
                trigger: "app_launch",
                scope: "did",
                outcome: "success",
                durationMs: i,
                serverVersion: "v\(i)"
            ))
        }
        let snapshot = mirror.snapshot()
        XCTAssertEqual(snapshot.count, 3)
        XCTAssertEqual(snapshot.map(\.durationMs), [2, 3, 4])
    }
}
```

- [ ] **Step 2: Run; compile error.**

- [ ] **Step 3: Implement `RemoteConfigDebugMirror.swift`.**

```swift
import Foundation
import os

nonisolated final class RemoteConfigDebugMirror: @unchecked Sendable {
    struct Entry: Sendable, Equatable {
        let trigger: String
        let scope: String
        let outcome: String
        let durationMs: Int
        let serverVersion: String?
    }

    private let capacity: Int
    private let lock = OSAllocatedUnfairLock<[Entry]>(initialState: [])

    init(capacity: Int = 50) {
        self.capacity = capacity
    }

    func record(_ entry: Entry) {
        lock.withLock { buffer in
            buffer.append(entry)
            if buffer.count > capacity {
                buffer.removeFirst(buffer.count - capacity)
            }
        }
    }

    func snapshot() -> [Entry] {
        lock.withLock { $0 }
    }
}
```

- [ ] **Step 4: Implement `RemoteConfigLogSink.swift`.**

```swift
import Foundation
import os

nonisolated final class RemoteConfigLogSink: @unchecked Sendable {
    private let logger = Logger(subsystem: "app.baifenmao.com.Dreamova", category: "remoteconfig.event")

    func record(_ event: RemoteConfigObservedEvent) {
        logger.debug("event=\(event.name, privacy: .public) params=\(self.describe(event.parameters), privacy: .public)")
    }

    private func describe(_ parameters: [String: RemoteConfigEventValue]) -> String {
        let pairs = parameters.keys.sorted().map { key -> String in
            switch parameters[key]! {
            case let .string(value): return "\(key)=\(value)"
            case let .int(value):    return "\(key)=\(value)"
            case let .double(value): return "\(key)=\(value)"
            case let .bool(value):   return "\(key)=\(value)"
            }
        }
        return "[" + pairs.joined(separator: " ") + "]"
    }
}
```

- [ ] **Step 5: Run tests; 1/1 PASS.** Full suite green.

---

## Task 10: Transport Layer (DTOs, Mock)

**Files:**
- Create: `Dreamova/Core/RemoteConfig/Transport/RemoteConfigFetchRequest.swift`
- Create: `Dreamova/Core/RemoteConfig/Transport/RemoteConfigFetchResponse.swift`
- Create: `Dreamova/Core/RemoteConfig/Transport/RemoteConfigTransportError.swift`
- Create: `Dreamova/Core/RemoteConfig/Transport/RemoteConfigTransportType.swift`
- Create: `Dreamova/Core/RemoteConfig/Transport/MockRemoteConfigTransport.swift`
- Create: `Tests/DreamovaRemoteConfigCoreTests/MockRemoteConfigTransportTests.swift`

- [ ] **Step 1: Failing tests.**

```swift
import XCTest
@testable import DreamovaRemoteConfigCore

final class MockRemoteConfigTransportTests: XCTestCase {
    func testReturnsConfiguredDIDBundle() async throws {
        let response = try await MockRemoteConfigTransport(
            didValues: ["flag": .bool(true)],
            uidValues: ["welcome_bonus": .int(10)],
            failureMode: .none,
            simulatedDelayNanoseconds: 0
        ).fetch(.demoRequest(userID: "alice"))
        XCTAssertEqual(response.did.values["flag"], .bool(true))
        XCTAssertEqual(response.uid?.values["welcome_bonus"], .int(10))
    }

    func testReturnsNilUIDWhenRequestHasNoUserID() async throws {
        let response = try await MockRemoteConfigTransport(
            didValues: ["a": .int(1)],
            uidValues: ["b": .int(2)],
            failureMode: .none,
            simulatedDelayNanoseconds: 0
        ).fetch(.demoRequest(userID: nil))
        XCTAssertNotNil(response.did)
        XCTAssertNil(response.uid)
    }

    func testFailureModeNetworkThrows() async {
        let transport = MockRemoteConfigTransport(
            didValues: [:],
            uidValues: [:],
            failureMode: .network,
            simulatedDelayNanoseconds: 0
        )
        do {
            _ = try await transport.fetch(.demoRequest(userID: nil))
            XCTFail("expected network error")
        } catch let error as RemoteConfigTransportError {
            XCTAssertEqual(error, .network)
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }
}

private extension RemoteConfigFetchRequest {
    static func demoRequest(userID: String?) -> RemoteConfigFetchRequest {
        RemoteConfigFetchRequest(
            did: "device-123",
            userID: userID,
            appVersion: "1.0",
            buildNumber: "1",
            os: "iOS 18.0",
            locale: "en_US",
            knownKeys: ["flag"],
            didActiveVersion: nil,
            uidActiveVersion: nil
        )
    }
}
```

- [ ] **Step 2: Run; compile error.**

- [ ] **Step 3: Implement `RemoteConfigFetchRequest.swift`.**

```swift
import Foundation

nonisolated struct RemoteConfigFetchRequest: Codable, Sendable {
    let did: String
    let userID: String?
    let appVersion: String
    let buildNumber: String
    let os: String
    let locale: String
    let knownKeys: [String]
    let didActiveVersion: String?
    let uidActiveVersion: String?
}
```

- [ ] **Step 4: Implement `RemoteConfigFetchResponse.swift`.**

```swift
import Foundation

nonisolated struct RemoteConfigFetchResponse: Codable, Sendable {
    let did: ConfigBundleDTO
    let uid: ConfigBundleDTO?
    let serverTime: Date
}

nonisolated struct ConfigBundleDTO: Codable, Sendable {
    let version: String
    let values: [String: JSONValue]
    let experimentAssignments: [String: String]
    let unchanged: Bool
}
```

- [ ] **Step 5: Implement `RemoteConfigTransportError.swift`.**

```swift
import Foundation

nonisolated enum RemoteConfigTransportError: Error, Sendable, Equatable {
    case network
    case rateLimited(retryAfter: TimeInterval?)
    case serverFailure(code: Int)
    case clientFailure(code: Int)
    case decoding
    case protocolMismatch
}

extension RemoteConfigTransportError {
    var isRetryable: Bool {
        switch self {
        case .network, .serverFailure, .rateLimited:
            return true
        case .clientFailure, .decoding, .protocolMismatch:
            return false
        }
    }
}
```

- [ ] **Step 6: Implement `RemoteConfigTransportType.swift`.**

```swift
import Foundation

nonisolated protocol RemoteConfigTransportType: Sendable {
    func fetch(_ request: RemoteConfigFetchRequest) async throws -> RemoteConfigFetchResponse
}
```

- [ ] **Step 7: Implement `MockRemoteConfigTransport.swift`.**

```swift
import Foundation

/// The single replacement point for swapping in a real backend.
///
/// Producers a `RemoteConfigFetchResponse` from pre-configured static maps,
/// optionally simulating delay and various failure modes. The runtime flags
/// at the top mirror the Analytics SDK's mock-flag convention.
nonisolated final class MockRemoteConfigTransport: RemoteConfigTransportType, @unchecked Sendable {
    enum FailureMode: Sendable, Equatable {
        case none
        case network
        case server(code: Int)
        case rateLimited(retryAfter: TimeInterval?)
    }

    private let didValues: [String: JSONValue]
    private let uidValues: [String: JSONValue]
    private let experimentAssignments: [String: String]
    private let failureMode: FailureMode
    private let simulatedDelayNanoseconds: UInt64

    init(
        didValues: [String: JSONValue] = MockRemoteConfigTransport.demoDIDValues,
        uidValues: [String: JSONValue] = MockRemoteConfigTransport.demoUIDValues,
        experimentAssignments: [String: String] = [:],
        failureMode: FailureMode = .none,
        simulatedDelayNanoseconds: UInt64 = 80_000_000
    ) {
        self.didValues = didValues
        self.uidValues = uidValues
        self.experimentAssignments = experimentAssignments
        self.failureMode = failureMode
        self.simulatedDelayNanoseconds = simulatedDelayNanoseconds
    }

    func fetch(_ request: RemoteConfigFetchRequest) async throws -> RemoteConfigFetchResponse {
        if simulatedDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: simulatedDelayNanoseconds)
        }
        switch failureMode {
        case .none:
            break
        case .network:
            throw RemoteConfigTransportError.network
        case let .server(code):
            throw RemoteConfigTransportError.serverFailure(code: code)
        case let .rateLimited(retryAfter):
            throw RemoteConfigTransportError.rateLimited(retryAfter: retryAfter)
        }

        let did = ConfigBundleDTO(
            version: "did-v\(UUID().uuidString.prefix(6))",
            values: didValues,
            experimentAssignments: experimentAssignments,
            unchanged: false
        )
        let uid: ConfigBundleDTO?
        if request.userID != nil {
            uid = ConfigBundleDTO(
                version: "uid-v\(UUID().uuidString.prefix(6))",
                values: uidValues,
                experimentAssignments: experimentAssignments,
                unchanged: false
            )
        } else {
            uid = nil
        }
        return RemoteConfigFetchResponse(did: did, uid: uid, serverTime: Date())
    }

    // Demo defaults so the SDK has something to return in development.
    static let demoDIDValues: [String: JSONValue] = [
        "feed_new_ui_enabled": .bool(false),
        "feed_prefetch_page_size": .int(0)
    ]

    static let demoUIDValues: [String: JSONValue] = [
        "welcome_bonus": .int(0)
    ]
}
```

- [ ] **Step 8: Run tests; 3/3 PASS.** Full suite green.

---

## Task 11: `RemoteConfigRetryPolicy`

**Files:**
- Create: `Dreamova/Core/RemoteConfig/Pipeline/RemoteConfigRetryPolicy.swift`
- Create: `Tests/DreamovaRemoteConfigCoreTests/RemoteConfigRetryPolicyTests.swift`

- [ ] **Step 1: Failing tests.**

```swift
import XCTest
@testable import DreamovaRemoteConfigCore

final class RemoteConfigRetryPolicyTests: XCTestCase {
    func testScheduleHonoursBaseAndExponentialGrowth() {
        let policy = RemoteConfigRetryPolicy(maxRetries: 3, baseDelay: 2, jitterFraction: 0)
        XCTAssertEqual(policy.nextDelay(attempt: 0), 2, accuracy: 1e-6)
        XCTAssertEqual(policy.nextDelay(attempt: 1), 4, accuracy: 1e-6)
        XCTAssertEqual(policy.nextDelay(attempt: 2), 8, accuracy: 1e-6)
    }

    func testCanRetryHonoursMax() {
        let policy = RemoteConfigRetryPolicy(maxRetries: 3, baseDelay: 1, jitterFraction: 0)
        XCTAssertTrue(policy.canRetry(currentAttempt: 0))
        XCTAssertTrue(policy.canRetry(currentAttempt: 2))
        XCTAssertFalse(policy.canRetry(currentAttempt: 3))
    }

    func testJitterStaysInBand() {
        let policy = RemoteConfigRetryPolicy(maxRetries: 3, baseDelay: 1, jitterFraction: 0.5)
        for _ in 0..<200 {
            let delay = policy.nextDelay(attempt: 0)
            XCTAssertGreaterThanOrEqual(delay, 1.0 - 1e-9)
            XCTAssertLessThanOrEqual(delay, 2.0 + 1e-9)
        }
    }
}
```

- [ ] **Step 2: Run; compile error.**

- [ ] **Step 3: Implement.**

```swift
import Foundation

/// Per-spec §7.4: up to 3 retries, 2s/4s/8s schedule, additive 0..1s jitter.
nonisolated struct RemoteConfigRetryPolicy: Sendable {
    let maxRetries: Int
    let baseDelay: TimeInterval
    let jitterFraction: Double

    static let `default` = RemoteConfigRetryPolicy(
        maxRetries: 3,
        baseDelay: 2,
        jitterFraction: 0.5
    )

    /// `attempt = 0` is the first retry after the initial failure.
    /// The result is `base * 2^attempt + uniform(0, jitterFraction*base*2^attempt)`.
    func nextDelay(attempt: Int) -> TimeInterval {
        let exponential = baseDelay * pow(2.0, Double(attempt))
        guard jitterFraction > 0 else { return exponential }
        let jitter = Double.random(in: 0...(exponential * jitterFraction))
        return exponential + jitter
    }

    func canRetry(currentAttempt: Int) -> Bool {
        currentAttempt < maxRetries
    }
}
```

- [ ] **Step 4: Run tests; 3/3 PASS.** Full suite green.

---

## Task 12: `RemoteConfigDedup`

**Files:**
- Create: `Dreamova/Core/RemoteConfig/Pipeline/RemoteConfigDedup.swift`
- Create: `Tests/DreamovaRemoteConfigCoreTests/RemoteConfigDedupTests.swift`

- [ ] **Step 1: Failing tests.**

```swift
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
```

- [ ] **Step 2: Run; compile error.**

- [ ] **Step 3: Implement.**

```swift
import Foundation

/// Coalesces concurrent fetches that share the same scope key.
///
/// The first caller starts the underlying `Task`; subsequent callers with
/// the same `key` `await` the same task's result instead of triggering a
/// parallel run. After the task completes, the entry is removed so the next
/// call starts fresh work.
actor RemoteConfigDedup {
    private var inFlight: [String: Task<Sendable, Never>] = [:]

    func run<R: Sendable>(key: String, work: @Sendable @escaping () async -> R) async -> R {
        if let existing = inFlight[key] {
            return await existing.value as! R
        }
        let task = Task<Sendable, Never> {
            await work() as Sendable
        }
        inFlight[key] = task
        defer { inFlight[key] = nil }
        return await task.value as! R
    }
}
```

- [ ] **Step 4: Run tests; 2/2 PASS.** Full suite green.

---

## Task 13: Device ID Provider Protocol + Static Test Impl

**Files:**
- Create: `Dreamova/Core/RemoteConfig/Identity/RemoteConfigDeviceIDProviderType.swift`
- Create: `Tests/DreamovaRemoteConfigCoreTests/Stubs/StaticDeviceIDProvider.swift`

(`IDFVDeviceIDProvider.swift` will be added in Task 16 — UIKit-bound, SwiftPM-excluded.)

- [ ] **Step 1: Implement the protocol.** Create `Dreamova/Core/RemoteConfig/Identity/RemoteConfigDeviceIDProviderType.swift`:

```swift
import Foundation

nonisolated protocol RemoteConfigDeviceIDProviderType: Sendable {
    /// Stable per-device identifier. Implementations should return the same
    /// string across app launches on the same device. Empty string is a
    /// permitted "unknown" value; the pipeline will fall back to a synthetic
    /// UUID stored in `UserDefaults` so requests still have a `did`.
    func currentDeviceID() -> String
}
```

- [ ] **Step 2: Implement the static test stub** at `Tests/DreamovaRemoteConfigCoreTests/Stubs/StaticDeviceIDProvider.swift`:

```swift
import Foundation
@testable import DreamovaRemoteConfigCore

final class StaticDeviceIDProvider: RemoteConfigDeviceIDProviderType, @unchecked Sendable {
    let deviceID: String
    init(deviceID: String = "test-device-id") {
        self.deviceID = deviceID
    }
    func currentDeviceID() -> String { deviceID }
}
```

(No additional test for the protocol; it's just a contract. The stub gets exercised by later pipeline tests.)

- [ ] **Step 3: Build.** `swift build` succeeds.

---

## Task 14: `RemoteConfigPipelineActor` — The Brain

**Files:**
- Create: `Dreamova/Core/RemoteConfig/Pipeline/RemoteConfigPipelineActor.swift`
- Create: `Tests/DreamovaRemoteConfigCoreTests/RemoteConfigPipelineActorTests.swift`

This is the most complex task. The actor owns the snapshot store, transport, retry, dedup, disk store, and emits observability events. It coordinates:
- `bootSynchronously`-equivalent disk load + DID cold-start promotion
- `setUserID(_:)` UID-layer swap with disk wipe + new-user lazy load + new-user fetch
- `refresh(trigger:)` → request → retry → publish pending + persist + dispatch events

- [ ] **Step 1: Failing tests (one happy path + four invariants).**

```swift
import XCTest
@testable import DreamovaRemoteConfigCore

final class RemoteConfigPipelineActorTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "remote-config-pipeline-tests-\(UUID().uuidString)",
            isDirectory: true
        )
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    func testFetchPopulatesPendingForImmediateAndActiveAfterPromotion() async throws {
        let store = RemoteConfigSnapshotStore()
        let disk = RemoteConfigDiskStore(rootURL: tempDir)
        let recorder = RecordingMetrics()
        let actor = RemoteConfigPipelineActor(
            snapshotStore: store,
            diskStore: disk,
            deviceIDProvider: StaticDeviceIDProvider(),
            metrics: recorder,
            knownKeys: ["flag"]
        )
        await actor.install(transport: MockRemoteConfigTransport(
            didValues: ["flag": .bool(true)],
            uidValues: [:],
            failureMode: .none,
            simulatedDelayNanoseconds: 0
        ))

        await actor.bootSynchronously()
        await actor.refresh(trigger: .appLaunch)

        let immediate = RemoteConfigKey<Bool>(
            name: "flag",
            defaultValue: false,
            applyPolicy: .immediate
        )
        let coldStart = RemoteConfigKey<Bool>(name: "flag", defaultValue: false)

        XCTAssertTrue(store.value(for: immediate, currentUserID: nil))
        XCTAssertFalse(
            store.value(for: coldStart, currentUserID: nil),
            ".nextColdStart should still see the empty active snapshot"
        )

        let pending = try disk.readDIDPending()
        XCTAssertEqual(pending?.values["flag"], .bool(true))
    }

    func testSecondColdStartPromotesPendingIntoActive() async throws {
        // First run lands a pending bundle.
        let firstActor = makeActor(
            transport: MockRemoteConfigTransport(
                didValues: ["flag": .bool(true)],
                uidValues: [:],
                failureMode: .none,
                simulatedDelayNanoseconds: 0
            )
        )
        await firstActor.actor.bootSynchronously()
        await firstActor.actor.refresh(trigger: .appLaunch)

        // Second cold start uses the same disk.
        let secondActor = makeActor(transport: MockRemoteConfigTransport(
            didValues: ["flag": .bool(false)],
            uidValues: [:],
            failureMode: .network,
            simulatedDelayNanoseconds: 0
        ))
        await secondActor.actor.bootSynchronously()

        let coldStart = RemoteConfigKey<Bool>(name: "flag", defaultValue: false)
        XCTAssertTrue(
            secondActor.store.value(for: coldStart, currentUserID: nil),
            "previous pending should have been promoted to active on boot"
        )
    }

    func testLogoutClearsUIDLayerEvenForNextColdStartKey() async {
        let bag = makeActor(transport: MockRemoteConfigTransport(
            didValues: [:],
            uidValues: ["k": .int(7)],
            failureMode: .none,
            simulatedDelayNanoseconds: 0
        ))
        await bag.actor.bootSynchronously()
        await bag.actor.setUserID("alice")
        await bag.actor.refresh(trigger: .loginSuccess)

        // Promote pending so we have an active UID bundle (simulating a previous run that booted with this pending).
        await bag.actor.debugForceColdStartPromotion()
        let key = RemoteConfigKey<Int>(
            name: "k",
            defaultValue: 0,
            scope: .uid
        )
        XCTAssertEqual(bag.store.value(for: key, currentUserID: "alice"), 7)

        await bag.actor.setUserID(nil)
        XCTAssertEqual(bag.store.value(for: key, currentUserID: nil), 0)
    }

    func testRefreshDedupsConcurrentInFlightSameScope() async {
        let counter = CallCountingTransport(
            innerDIDValues: ["a": .int(1)],
            innerUIDValues: [:]
        )
        let bag = makeActor(transport: counter)
        await bag.actor.bootSynchronously()

        async let one: Void = bag.actor.refresh(trigger: .appLaunch)
        async let two: Void = bag.actor.refresh(trigger: .manualRefresh)
        _ = await (one, two)

        let calls = await counter.callCount()
        XCTAssertEqual(calls, 1)
    }

    func testFailedFetchKeepsExistingSnapshot() async {
        let bag = makeActor(transport: MockRemoteConfigTransport(
            didValues: [:],
            uidValues: [:],
            failureMode: .network,
            simulatedDelayNanoseconds: 0
        ))
        await bag.actor.bootSynchronously()
        await bag.actor.refresh(trigger: .appLaunch)

        let key = RemoteConfigKey<Bool>(name: "flag", defaultValue: false)
        XCTAssertFalse(bag.store.value(for: key, currentUserID: nil))
    }

    // MARK: helpers

    private struct ActorBag {
        let actor: RemoteConfigPipelineActor
        let store: RemoteConfigSnapshotStore
        let disk: RemoteConfigDiskStore
    }

    private func makeActor(transport: RemoteConfigTransportType) -> ActorBag {
        let store = RemoteConfigSnapshotStore()
        let disk = RemoteConfigDiskStore(rootURL: tempDir)
        let actor = RemoteConfigPipelineActor(
            snapshotStore: store,
            diskStore: disk,
            deviceIDProvider: StaticDeviceIDProvider(),
            metrics: RecordingMetrics(),
            knownKeys: ["flag", "k", "a"],
            retryPolicy: RemoteConfigRetryPolicy(maxRetries: 0, baseDelay: 0, jitterFraction: 0)
        )
        // The actor's `install(transport:)` is an isolated method; drive it
        // via a semaphore-blocked Task so the actor is fully wired before
        // the caller proceeds.
        let semaphore = DispatchSemaphore(value: 0)
        Task {
            await actor.install(transport: transport)
            semaphore.signal()
        }
        semaphore.wait()
        return ActorBag(actor: actor, store: store, disk: disk)
    }
}

private final class RecordingMetrics: RemoteConfigMetricsRecorderType, @unchecked Sendable {
    private let lock = NSLock()
    private var events: [RemoteConfigObservedEvent] = []
    func record(_ event: RemoteConfigObservedEvent) {
        lock.lock(); defer { lock.unlock() }
        events.append(event)
    }
}

private actor CallCountingTransport: RemoteConfigTransportType {
    private let innerDIDValues: [String: JSONValue]
    private let innerUIDValues: [String: JSONValue]
    private var calls: Int = 0

    init(innerDIDValues: [String: JSONValue], innerUIDValues: [String: JSONValue]) {
        self.innerDIDValues = innerDIDValues
        self.innerUIDValues = innerUIDValues
    }

    func callCount() -> Int { calls }

    func fetch(_ request: RemoteConfigFetchRequest) async throws -> RemoteConfigFetchResponse {
        calls += 1
        try? await Task.sleep(nanoseconds: 50_000_000)
        return RemoteConfigFetchResponse(
            did: ConfigBundleDTO(
                version: "v1",
                values: innerDIDValues,
                experimentAssignments: [:],
                unchanged: false
            ),
            uid: request.userID == nil ? nil : ConfigBundleDTO(
                version: "uv1",
                values: innerUIDValues,
                experimentAssignments: [:],
                unchanged: false
            ),
            serverTime: Date()
        )
    }
}
```

- [ ] **Step 2: Run; expect compile errors (pipeline actor not implemented).**

- [ ] **Step 3: Implement the actor.** Create `Dreamova/Core/RemoteConfig/Pipeline/RemoteConfigPipelineActor.swift`:

```swift
import Foundation
import os

/// Serialises all mutations to the snapshot store. Reads stay synchronous
/// and lock-free; only writes go through this actor.
///
/// Per spec §7: boot loads disk + promotes any DID pending file, `setUserID`
/// wipes-or-loads the UID layer, `refresh` triggers a fetch + writes the
/// pending bundle (apply-policy gating happens at read time, not here).
actor RemoteConfigPipelineActor {
    private let snapshotStore: RemoteConfigSnapshotStore
    private let diskStore: RemoteConfigStoreType
    private let deviceIDProvider: RemoteConfigDeviceIDProviderType
    private var metrics: RemoteConfigMetricsRecorderType
    private let debugMirror: RemoteConfigDebugMirror
    private let logSink: RemoteConfigLogSink
    private let retryPolicy: RemoteConfigRetryPolicy
    private let dedup = RemoteConfigDedup()
    private let logger = Logger(subsystem: "app.baifenmao.com.Dreamova", category: "remoteconfig.pipeline")
    private let knownKeys: [String]
    private let appVersionProvider: @Sendable () -> (version: String, build: String, os: String, locale: String)

    private var transport: RemoteConfigTransportType = NullTransport()
    private var currentUserID: String?

    init(
        snapshotStore: RemoteConfigSnapshotStore,
        diskStore: RemoteConfigStoreType,
        deviceIDProvider: RemoteConfigDeviceIDProviderType,
        metrics: RemoteConfigMetricsRecorderType = NoopRemoteConfigMetricsRecorder(),
        debugMirror: RemoteConfigDebugMirror = RemoteConfigDebugMirror(),
        logSink: RemoteConfigLogSink = RemoteConfigLogSink(),
        knownKeys: [String] = [],
        retryPolicy: RemoteConfigRetryPolicy = .default,
        appVersionProvider: @Sendable @escaping () -> (version: String, build: String, os: String, locale: String) = { ("1.0", "1", "iOS", Locale.current.identifier) }
    ) {
        self.snapshotStore = snapshotStore
        self.diskStore = diskStore
        self.deviceIDProvider = deviceIDProvider
        self.metrics = metrics
        self.debugMirror = debugMirror
        self.logSink = logSink
        self.knownKeys = knownKeys
        self.retryPolicy = retryPolicy
        self.appVersionProvider = appVersionProvider
    }

    // MARK: Configuration

    func install(transport: RemoteConfigTransportType) {
        self.transport = transport
    }

    func install(metrics: RemoteConfigMetricsRecorderType) {
        self.metrics = metrics
    }

    // MARK: Boot

    /// Loads the DID active file; promotes any pending file to active first
    /// (spec §6.3). The UID layer is intentionally NOT loaded here — that
    /// happens lazily via `setUserID(_:)` once the auth layer reports a
    /// session.
    func bootSynchronously() async {
        do {
            if let promoted = try diskStore.promoteDIDPendingIfPresent() {
                snapshotStore.mutateActive { snapshot in
                    snapshot.replacingDID(with: promoted.asBundle())
                }
                emit("remote_config_snapshot_promoted", [
                    "scope": .string("did"),
                    "key_count": .int(Int64(promoted.values.count))
                ])
            } else if let active = try diskStore.readDIDActive() {
                snapshotStore.mutateActive { snapshot in
                    snapshot.replacingDID(with: active.asBundle())
                }
            }
        } catch {
            emit("remote_config_snapshot_load_failed", [
                "scope": .string("did"),
                "reason_code": .string("io_error")
            ])
            logger.error("boot disk load failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Test-only helper that simulates the next cold-start: promote any
    /// pending bundle (DID + current UID) into active.
    func debugForceColdStartPromotion() async {
        do {
            if let promoted = try diskStore.promoteDIDPendingIfPresent() {
                snapshotStore.mutateActive { $0.replacingDID(with: promoted.asBundle()) }
            }
            if let user = currentUserID,
               let promoted = try diskStore.promoteUIDPendingIfPresent(userID: user) {
                snapshotStore.mutateActive { $0.replacingUID(with: promoted.asBundle(), owner: user) }
            }
            snapshotStore.replacePending(with: .empty)
        } catch {
            logger.error("force promote failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: UID management

    func setUserID(_ userID: String?) async {
        let previous = currentUserID
        if previous == userID { return }
        currentUserID = userID

        if previous != nil && previous != userID {
            // Wipe UID layer for the outgoing user.
            snapshotStore.mutateActive { $0.clearingUID() }
            snapshotStore.mutatePending { $0.clearingUID() }
            if let oldUser = previous {
                diskStore.deleteUID(userID: oldUser)
            }
            let reason: String = (userID == nil) ? "logout" : "switch"
            emit("remote_config_uid_reset", ["reason": .string(reason)])
        }

        if let user = userID {
            do {
                // Promote any per-user pending file first.
                if let promoted = try diskStore.promoteUIDPendingIfPresent(userID: user) {
                    snapshotStore.mutateActive { $0.replacingUID(with: promoted.asBundle(), owner: user) }
                    emit("remote_config_snapshot_promoted", [
                        "scope": .string("uid"),
                        "key_count": .int(Int64(promoted.values.count))
                    ])
                } else if let active = try diskStore.readUIDActive(userID: user) {
                    snapshotStore.mutateActive { $0.replacingUID(with: active.asBundle(), owner: user) }
                } else {
                    snapshotStore.mutateActive { $0.replacingUID(with: nil, owner: user) }
                }
            } catch {
                emit("remote_config_snapshot_load_failed", [
                    "scope": .string("uid"),
                    "reason_code": .string("io_error")
                ])
            }
        }
    }

    // MARK: Refresh

    func refresh(trigger: RemoteConfigFetchTrigger) async {
        let user = currentUserID
        let scopeKey = (user == nil) ? "did" : "did+uid:\(user!)"
        let scopeLabel = (user == nil) ? "did" : "both"

        await dedup.run(key: scopeKey) { [weak self] in
            await self?.performFetch(trigger: trigger, scopeLabel: scopeLabel)
        }
    }

    private func performFetch(trigger: RemoteConfigFetchTrigger, scopeLabel: String) async {
        let started = Date()
        emit("remote_config_fetch_start", [
            "scope": .string(scopeLabel),
            "trigger": .string(trigger.rawValue)
        ])

        let request = buildRequest()
        let outcome = await uploadWithRetries(request: request)

        switch outcome {
        case let .success(response):
            await applyResponse(response, trigger: trigger, scopeLabel: scopeLabel, startedAt: started)
        case let .failed(reason, attempt):
            emit("remote_config_fetch_failed", [
                "scope": .string(scopeLabel),
                "reason_code": .string(reason),
                "attempt": .int(Int64(attempt))
            ])
            debugMirror.record(RemoteConfigDebugMirror.Entry(
                trigger: trigger.rawValue,
                scope: scopeLabel,
                outcome: "failed",
                durationMs: Int(Date().timeIntervalSince(started) * 1000),
                serverVersion: nil
            ))
        }
    }

    private enum FetchOutcome {
        case success(RemoteConfigFetchResponse)
        case failed(reason: String, attempt: Int)
    }

    private func uploadWithRetries(request: RemoteConfigFetchRequest) async -> FetchOutcome {
        var attempt = 0
        while true {
            do {
                let response = try await transport.fetch(request)
                return .success(response)
            } catch let error as RemoteConfigTransportError {
                let reason = reasonCode(for: error)
                if !error.isRetryable || !retryPolicy.canRetry(currentAttempt: attempt) {
                    return .failed(reason: reason, attempt: attempt)
                }
                let delay = retryPolicy.nextDelay(attempt: attempt)
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                attempt += 1
            } catch {
                return .failed(reason: "unknown", attempt: attempt)
            }
        }
    }

    private func applyResponse(
        _ response: RemoteConfigFetchResponse,
        trigger: RemoteConfigFetchTrigger,
        scopeLabel: String,
        startedAt: Date
    ) async {
        // DID
        let didBundle = RemoteConfigBundle(
            version: response.did.version,
            values: response.did.values,
            experimentAssignments: response.did.experimentAssignments,
            fetchedAt: response.serverTime
        )
        snapshotStore.mutatePending { $0.replacingDID(with: didBundle) }
        do {
            try diskStore.writeDIDPending(bundle: didBundle.asPersisted())
        } catch {
            logger.error("write did.pending failed: \(error.localizedDescription, privacy: .public)")
        }

        // UID (if present)
        if let user = currentUserID, let dto = response.uid {
            let uidBundle = RemoteConfigBundle(
                version: dto.version,
                values: dto.values,
                experimentAssignments: dto.experimentAssignments,
                fetchedAt: response.serverTime
            )
            snapshotStore.mutatePending { $0.replacingUID(with: uidBundle, owner: user) }
            do {
                try diskStore.writeUIDPending(userID: user, bundle: uidBundle.asPersisted())
            } catch {
                logger.error("write uid.pending failed: \(error.localizedDescription, privacy: .public)")
            }
        }

        let totalKeys = response.did.values.count + (response.uid?.values.count ?? 0)
        let durationMs = Int(Date().timeIntervalSince(startedAt) * 1000)
        emit("remote_config_fetch_success", [
            "scope": .string(scopeLabel),
            "duration_ms": .int(Int64(durationMs)),
            "key_count": .int(Int64(totalKeys)),
            "server_version": .string(response.did.version),
            "unchanged": .bool(response.did.unchanged)
        ])
        debugMirror.record(RemoteConfigDebugMirror.Entry(
            trigger: trigger.rawValue,
            scope: scopeLabel,
            outcome: "success",
            durationMs: durationMs,
            serverVersion: response.did.version
        ))
    }

    private func buildRequest() -> RemoteConfigFetchRequest {
        let active = snapshotStore.currentActive()
        let version = appVersionProvider()
        return RemoteConfigFetchRequest(
            did: deviceIDProvider.currentDeviceID(),
            userID: currentUserID,
            appVersion: version.version,
            buildNumber: version.build,
            os: version.os,
            locale: version.locale,
            knownKeys: knownKeys,
            didActiveVersion: active.did.version.isEmpty ? nil : active.did.version,
            uidActiveVersion: active.uid?.version
        )
    }

    private func reasonCode(for error: RemoteConfigTransportError) -> String {
        switch error {
        case .network: return "network"
        case .rateLimited: return "rate_limited"
        case let .serverFailure(code): return "server_\(code)"
        case let .clientFailure(code): return "client_\(code)"
        case .decoding: return "decode"
        case .protocolMismatch: return "protocol"
        }
    }

    private func emit(_ name: String, _ parameters: [String: RemoteConfigEventValue]) {
        let event = RemoteConfigObservedEvent(name: name, parameters: parameters)
        metrics.record(event)
        logSink.record(event)
    }
}

private struct NullTransport: RemoteConfigTransportType {
    func fetch(_ request: RemoteConfigFetchRequest) async throws -> RemoteConfigFetchResponse {
        throw RemoteConfigTransportError.network
    }
}
```

- [ ] **Step 4: Run pipeline actor tests.**

```bash
swift test --filter RemoteConfigPipelineActorTests
```

Expected: 5/5 pass.

- [ ] **Step 5: Run full suite.** All tests green.

---

## Task 15: `RemoteConfigClientType` and `RemoteConfigClient`

**Files:**
- Create: `Dreamova/Core/RemoteConfig/Client/RemoteConfigClientType.swift`
- Create: `Dreamova/Core/RemoteConfig/Client/RemoteConfigClient.swift`
- Create: `Tests/DreamovaRemoteConfigCoreTests/RemoteConfigClientTests.swift`

- [ ] **Step 1: Failing tests.**

```swift
import XCTest
@testable import DreamovaRemoteConfigCore

final class RemoteConfigClientTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() {
        super.setUp()
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "remote-config-client-tests-\(UUID().uuidString)",
            isDirectory: true
        )
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: tempDir)
        super.tearDown()
    }

    func testValueReturnsDefaultBeforeBoot() {
        let client = makeClient()
        let key = RemoteConfigKey<Int>(name: "n", defaultValue: 42)
        XCTAssertEqual(client.value(for: key), 42)
    }

    func testBootSynchronouslyLoadsPersistedActive() throws {
        let disk = RemoteConfigDiskStore(rootURL: tempDir)
        try disk.writeDIDActive(bundle: PersistedSnapshot(
            version: "v1",
            values: ["flag": .bool(true)],
            experimentAssignments: [:],
            fetchedAt: Date(),
            schemaVersion: PersistedSnapshot.currentSchemaVersion
        ))

        let client = makeClient()
        client.bootSynchronously()

        let key = RemoteConfigKey<Bool>(name: "flag", defaultValue: false)
        XCTAssertTrue(client.value(for: key))
    }

    func testValueForImmediateKeyReflectsPendingAfterRefresh() async {
        let client = makeClient(transport: MockRemoteConfigTransport(
            didValues: ["x": .int(99)],
            uidValues: [:],
            failureMode: .none,
            simulatedDelayNanoseconds: 0
        ))
        client.bootSynchronously()
        await client.refresh(trigger: .appLaunch)
        let key = RemoteConfigKey<Int>(
            name: "x",
            defaultValue: 0,
            applyPolicy: .immediate
        )
        XCTAssertEqual(client.value(for: key), 99)
    }

    func testSetUserIDClearsUIDLayer() async {
        let client = makeClient(transport: MockRemoteConfigTransport(
            didValues: [:],
            uidValues: ["k": .int(7)],
            failureMode: .none,
            simulatedDelayNanoseconds: 0
        ))
        client.bootSynchronously()
        client.setUserID("alice")
        await client.refresh(trigger: .loginSuccess)

        // simulate cold start so the .nextColdStart UID key sees the value
        await client.debugForceColdStartPromotionForTesting()

        let key = RemoteConfigKey<Int>(name: "k", defaultValue: 0, scope: .uid)
        XCTAssertEqual(client.value(for: key), 7)

        client.setUserID(nil)
        XCTAssertEqual(client.value(for: key), 0)
    }

    private func makeClient(
        transport: RemoteConfigTransportType = MockRemoteConfigTransport(
            didValues: [:], uidValues: [:],
            failureMode: .none,
            simulatedDelayNanoseconds: 0
        )
    ) -> RemoteConfigClient {
        let client = RemoteConfigClient(
            snapshotStore: RemoteConfigSnapshotStore(),
            diskStore: RemoteConfigDiskStore(rootURL: tempDir),
            deviceIDProvider: StaticDeviceIDProvider()
        )
        client.install(transport: transport)
        return client
    }
}
```

- [ ] **Step 2: Run; compile error.**

- [ ] **Step 3: Implement `RemoteConfigClientType.swift`.**

```swift
import Foundation

nonisolated protocol RemoteConfigClientType: AnyObject, Sendable {
    func bootSynchronously()
    func install(transport: RemoteConfigTransportType)
    func install(metrics: RemoteConfigMetricsRecorderType)
    func value<T>(for key: RemoteConfigKey<T>) -> T
    func refresh(trigger: RemoteConfigFetchTrigger) async
    func setUserID(_ userID: String?)
}
```

- [ ] **Step 4: Implement `RemoteConfigClient.swift`.**

```swift
import Foundation
import os

/// Public facade and shared singleton for the Remote Config SDK.
///
/// Reads are synchronous and lock-free (apart from a one-pointer-load lock
/// inside the snapshot store). Writes — refresh, set-user, boot — go through
/// the internal `RemoteConfigPipelineActor`.
nonisolated final class RemoteConfigClient: RemoteConfigClientType, @unchecked Sendable {
    static let shared = RemoteConfigClient()

    private let snapshotStore: RemoteConfigSnapshotStore
    private let diskStore: RemoteConfigStoreType
    private let deviceIDProvider: RemoteConfigDeviceIDProviderType
    private let pipeline: RemoteConfigPipelineActor
    private let currentUserIDLock = OSAllocatedUnfairLock<String?>(initialState: nil)
    private let logger = Logger(subsystem: "app.baifenmao.com.Dreamova", category: "remoteconfig.client")

    init(
        snapshotStore: RemoteConfigSnapshotStore = RemoteConfigSnapshotStore(),
        diskStore: RemoteConfigStoreType = RemoteConfigDiskStore(),
        deviceIDProvider: RemoteConfigDeviceIDProviderType = DefaultDeviceIDProvider(),
        knownKeys: [String] = []
    ) {
        self.snapshotStore = snapshotStore
        self.diskStore = diskStore
        self.deviceIDProvider = deviceIDProvider
        self.pipeline = RemoteConfigPipelineActor(
            snapshotStore: snapshotStore,
            diskStore: diskStore,
            deviceIDProvider: deviceIDProvider,
            knownKeys: knownKeys
        )
    }

    // MARK: Setup

    func bootSynchronously() {
        // Pipeline boot is async; we drive it with a semaphore so the call
        // site can rely on the active snapshot being ready before the first
        // value(for:) read. The work is pure disk IO and finishes in <5ms in
        // production.
        let semaphore = DispatchSemaphore(value: 0)
        Task { [pipeline] in
            await pipeline.bootSynchronously()
            semaphore.signal()
        }
        semaphore.wait()
    }

    func install(transport: RemoteConfigTransportType) {
        Task { [pipeline] in
            await pipeline.install(transport: transport)
        }
    }

    func install(metrics: RemoteConfigMetricsRecorderType) {
        Task { [pipeline] in
            await pipeline.install(metrics: metrics)
        }
    }

    // MARK: Reads

    func value<T>(for key: RemoteConfigKey<T>) -> T {
        let user = currentUserIDLock.withLock { $0 }
        return snapshotStore.value(
            for: key,
            currentUserID: user
        )
    }

    // MARK: Writes

    func refresh(trigger: RemoteConfigFetchTrigger) async {
        await pipeline.refresh(trigger: trigger)
    }

    func setUserID(_ userID: String?) {
        currentUserIDLock.withLock { $0 = userID }
        Task { [pipeline] in
            await pipeline.setUserID(userID)
        }
    }

    // MARK: Test hooks

    func debugForceColdStartPromotionForTesting() async {
        await pipeline.debugForceColdStartPromotion()
    }
}

/// Stand-in device-ID provider used when the App composition root hasn't
/// supplied one yet. Reads/writes a UUID in `UserDefaults` so the value is
/// stable across launches within the same install.
nonisolated final class DefaultDeviceIDProvider: RemoteConfigDeviceIDProviderType, @unchecked Sendable {
    private let key = "com.dreamova.remoteconfig.fallback_device_id"
    func currentDeviceID() -> String {
        let defaults = UserDefaults.standard
        if let existing = defaults.string(forKey: key) {
            return existing
        }
        let fresh = UUID().uuidString
        defaults.set(fresh, forKey: key)
        return fresh
    }
}
```

- [ ] **Step 5: Run client tests; 4/4 PASS.**

- [ ] **Step 6: Run full suite.** All tests green.

---

## Task 16: `IDFVDeviceIDProvider` (UIKit-bound, SwiftPM-excluded)

**Files:**
- Create: `Dreamova/Core/RemoteConfig/Identity/IDFVDeviceIDProvider.swift`

(This file is in the `Package.swift` `exclude` list from Task 1, so `swift test` does not see it. The file builds inside the iOS app target.)

- [ ] **Step 1: Implement.**

```swift
import Foundation
import UIKit

/// Production `did` provider. Reads `UIDevice.current.identifierForVendor`
/// once and caches the result. Empty / nil IDFV (rare; happens during early
/// startup before the device is unlocked the first time) falls back to a
/// stable UUID stored in `UserDefaults` so requests still have a `did`.
nonisolated final class IDFVDeviceIDProvider: RemoteConfigDeviceIDProviderType, @unchecked Sendable {
    private let fallbackKey = "com.dreamova.remoteconfig.idfv_fallback_did"
    private let cacheLock = OSAllocatedUnfairLock<String?>(initialState: nil)

    func currentDeviceID() -> String {
        if let cached = cacheLock.withLock({ $0 }) {
            return cached
        }
        let resolved: String
        if let idfv = UIDevice.current.identifierForVendor?.uuidString, !idfv.isEmpty {
            resolved = idfv
        } else {
            let defaults = UserDefaults.standard
            if let fallback = defaults.string(forKey: fallbackKey) {
                resolved = fallback
            } else {
                let fresh = UUID().uuidString
                defaults.set(fresh, forKey: fallbackKey)
                resolved = fresh
            }
        }
        cacheLock.withLock { $0 = resolved }
        return resolved
    }
}
```

- [ ] **Step 2: Build the Xcode project** (from inside Xcode IDE — `swift test` does not compile this file). No new tests added; UIKit-bound integration is verified manually in Task 19's smoke test.

---

## Task 17: `RemoteConfigAuthBridge`

**Files:**
- Create: `Dreamova/App/Composition/RemoteConfigAuthBridge.swift`

This file is also UIKit-bound; not added to the SwiftPM target.

- [ ] **Step 1: Implement.**

```swift
import Foundation

/// Wires the Remote Config SDK to the `AuthRepository` lifecycle.
///
/// Responsibilities per spec §4.3:
/// 1. Owns the "cold-start fetch decision". The very first `.sessionReady`
///    transition OR the explicit `kickOffColdStartIfStillSignedOut()` call
///    issues exactly one `.appLaunch` refresh.
/// 2. After cold start, normal `.sessionReady` transitions issue
///    `.loginSuccess` refreshes; `.signedOut` transitions issue `setUserID(nil)`
///    and no fetch.
@MainActor
final class RemoteConfigAuthBridge {
    private let repository: AuthRepositoryType
    private let client: RemoteConfigClientType
    private var observer: NSObjectProtocol?
    private var hasIssuedColdStartFetch: Bool = false

    init(
        repository: AuthRepositoryType,
        client: RemoteConfigClientType = RemoteConfigClient.shared
    ) {
        self.repository = repository
        self.client = client
        observer = NotificationCenter.default.addObserver(
            forName: .authStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            MainActor.assumeIsolated {
                self?.handleStateChange(notification: notification)
            }
        }
    }

    deinit {
        if let observer = observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    /// Called by the scene after `restoreSessionIfAvailable()` finishes. If
    /// the bridge has not yet fired the cold-start fetch (because the auth
    /// state machine never reached `.sessionReady`), kick off a DID-only
    /// `.appLaunch` fetch.
    func kickOffColdStartIfStillSignedOut() {
        guard !hasIssuedColdStartFetch else { return }
        hasIssuedColdStartFetch = true
        Task { await client.refresh(trigger: .appLaunch) }
    }

    private func handleStateChange(notification: Notification) {
        guard let state = notification.userInfo?[AuthNotificationKey.state] as? AuthState else {
            return
        }
        switch state {
        case let .sessionReady(session):
            client.setUserID(session.userID)
            if hasIssuedColdStartFetch {
                Task { await client.refresh(trigger: .loginSuccess) }
            } else {
                hasIssuedColdStartFetch = true
                Task { await client.refresh(trigger: .appLaunch) }
            }
        case .signedOut:
            client.setUserID(nil)
        case .authenticating, .firebaseAuthed, .sessionExchanging, .failed:
            // Intermediate states do not affect user identity for config.
            break
        }
    }
}
```

(Note: this file imports `AuthRepositoryType`, `AuthState`, `AuthNotificationKey`, `Notification.Name.authStateDidChange` from the existing Auth feature. No new imports beyond `Foundation`.)

---

## Task 18: `RemoteConfigMetricsBridge`

**Files:**
- Create: `Dreamova/App/Composition/RemoteConfigMetricsBridge.swift`

- [ ] **Step 1: Implement.**

```swift
import Foundation

/// The single production implementation of `RemoteConfigMetricsRecorderType`.
///
/// Maps the SDK-local `RemoteConfigObservedEvent` shape into a `Trackable`
/// and forwards it to `AnalyticsClient.shared.track(_:)`. This is the only
/// place in the codebase that imports both Core SDKs simultaneously.
nonisolated final class RemoteConfigMetricsBridge: RemoteConfigMetricsRecorderType, @unchecked Sendable {
    func record(_ event: RemoteConfigObservedEvent) {
        let mapped = RemoteConfigBridgeEvent(
            name: event.name,
            parameters: event.parameters.mapValues(Self.map(_:))
        )
        AnalyticsClient.shared.track(mapped)
    }

    private static func map(_ value: RemoteConfigEventValue) -> AnalyticsValue {
        switch value {
        case let .string(v): return .string(v)
        case let .int(v):    return .int(v)
        case let .double(v): return .double(v)
        case let .bool(v):   return .bool(v)
        }
    }
}

private struct RemoteConfigBridgeEvent: Trackable, Sendable {
    let name: String
    let parameters: [String: AnalyticsValue]
}
```

---

## Task 19: `AppDependencyContainer` + `SceneDelegate` + `AppDelegate` Wiring

**Files:**
- Modify: `Dreamova/App/AppDelegate.swift`
- Modify: `Dreamova/App/SceneDelegate.swift`
- Modify: `Dreamova/App/Composition/AppDependencyContainer.swift`

- [ ] **Step 1: Update `AppDelegate.swift`.** Insert the synchronous boot **before** the analytics task. The full updated `application(_:didFinishLaunchingWithOptions:)` body:

```swift
func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
    RemoteConfigClient.shared.bootSynchronously()
    Task {
        await AnalyticsClient.shared.boot(environment: .live)
    }
    return true
}
```

- [ ] **Step 2: Update `AppDependencyContainer.swift`.** Add a new method `installRemoteConfigPipeline()`:

```swift
@MainActor
func installRemoteConfigPipeline() -> RemoteConfigAuthBridge {
    RemoteConfigClient.shared.install(transport: MockRemoteConfigTransport())
    RemoteConfigClient.shared.install(metrics: RemoteConfigMetricsBridge())
    let bridge = RemoteConfigAuthBridge(repository: authRepositoryInstance)
    return bridge
}
```

(Place this method right below the existing `installAnalyticsPipeline()` for symmetry.)

- [ ] **Step 3: Update `SceneDelegate.swift`** to retain the bridge and sequence the cold-start kick-off:

```swift
import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private var analyticsAuthBridge: AnalyticsAuthBridge?
    private var remoteConfigAuthBridge: RemoteConfigAuthBridge?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        let dependencyContainer = AppDependencyContainer()
        analyticsAuthBridge = dependencyContainer.installAnalyticsPipeline()
        let rcBridge = dependencyContainer.installRemoteConfigPipeline()
        remoteConfigAuthBridge = rcBridge
        AnalyticsLifecycleObserver.shared.start()
        let authRepository = dependencyContainer.makeAuthRepository()
        Task {
            await authRepository.restoreSessionIfAvailable()
            await MainActor.run { rcBridge.kickOffColdStartIfStillSignedOut() }
        }
        window.rootViewController = MainTabBarController(dependencyContainer: dependencyContainer)
        window.makeKeyAndVisible()
        self.window = window
    }
}
```

- [ ] **Step 4: Switch the singleton's device-ID provider to IDFV** by adding an init helper that the composition root calls. Modify `Dreamova/App/Composition/AppDependencyContainer.swift`'s `installRemoteConfigPipeline()`:

Actually `RemoteConfigClient.shared` is a singleton created with `DefaultDeviceIDProvider()`. To switch it to `IDFVDeviceIDProvider`, expose a one-shot init on the client:

Update `RemoteConfigClient.swift` to add:

```swift
func installDeviceIDProvider(_ provider: RemoteConfigDeviceIDProviderType) {
    Task { [pipeline] in
        await pipeline.installDeviceIDProvider(provider)
    }
}
```

And in `RemoteConfigPipelineActor.swift`, add:

```swift
private var deviceIDProviderOverride: RemoteConfigDeviceIDProviderType?

func installDeviceIDProvider(_ provider: RemoteConfigDeviceIDProviderType) {
    deviceIDProviderOverride = provider
}

private var effectiveDeviceIDProvider: RemoteConfigDeviceIDProviderType {
    deviceIDProviderOverride ?? deviceIDProvider
}
```

…and replace `deviceIDProvider.currentDeviceID()` in `buildRequest()` with `effectiveDeviceIDProvider.currentDeviceID()`.

Then in `installRemoteConfigPipeline()`:

```swift
@MainActor
func installRemoteConfigPipeline() -> RemoteConfigAuthBridge {
    RemoteConfigClient.shared.installDeviceIDProvider(IDFVDeviceIDProvider())
    RemoteConfigClient.shared.install(transport: MockRemoteConfigTransport())
    RemoteConfigClient.shared.install(metrics: RemoteConfigMetricsBridge())
    return RemoteConfigAuthBridge(repository: authRepositoryInstance)
}
```

- [ ] **Step 5: Build the iOS app target in Xcode.** Run the app once and verify in the console (search for `subsystem:app.baifenmao.com.Dreamova category:remoteconfig.event`):

Expected log lines on cold start with no session:
```
event=remote_config_fetch_start params=[scope=did trigger=app_launch]
event=remote_config_fetch_success params=[duration_ms=… key_count=2 scope=did server_version=did-v… unchanged=false]
```

Expected on subsequent cold starts:
```
event=remote_config_snapshot_promoted params=[key_count=2 scope=did]
event=remote_config_fetch_start params=[scope=did trigger=app_launch]
event=remote_config_fetch_success params=[…]
```

If a user logs in:
```
event=remote_config_fetch_start params=[scope=both trigger=login_success]
event=remote_config_fetch_success params=[scope=both …]
```

If a user logs out:
```
event=remote_config_uid_reset params=[reason=logout]
```

- [ ] **Step 6: Run `swift test`** one final time to ensure nothing in `DreamovaAnalyticsCore` or `DreamovaRemoteConfigCore` regressed.

```bash
swift test
```

Expected: every previously-passing test still passes; no new failures.

---

## Task 20: Documentation Sync

**Files:**
- Modify: `docs/code-architecture.md`

Per `docs/doc-sync-policy.md`, an architecture-affecting change (new Core layer) requires updating `code-architecture.md`.

- [ ] **Step 1: Insert a new sub-section under `### 2.2 Core Layer` immediately after the analytics paragraph.** Add:

```markdown
- `Core/RemoteConfig/*` (remote config / AB SDK; see spec `docs/superpowers/specs/2026-05-14-remote-config-sdk-design.md`)
  - `Client/` — `RemoteConfigClient`, `RemoteConfigClientType`, `RemoteConfigKey<T>`, `RemoteConfigScope`, `RemoteConfigApplyPolicy`, `RemoteConfigFetchTrigger`, `RemoteConfigError`
  - `Value/` — `JSONValue` (internal JSON tree), `RemoteConfigDecoder`
  - `Snapshot/` — `RemoteConfigBundle`, `RemoteConfigSnapshot`, `RemoteConfigSnapshotStore` (atomic active/pending swap with `OSAllocatedUnfairLock`)
  - `Storage/` — `PersistedSnapshot`, `RemoteConfigStoreType`, `RemoteConfigDiskStore` (JSON files in `Library/Application Support/RemoteConfig/`)
  - `Transport/` — `RemoteConfigTransportType` + `MockRemoteConfigTransport` (the **single** mock boundary)
  - `Pipeline/` — `RemoteConfigPipelineActor`, `RemoteConfigRetryPolicy`, `RemoteConfigDedup`
  - `Identity/` — `RemoteConfigDeviceIDProviderType`, `IDFVDeviceIDProvider` (UIKit-only; SwiftPM-excluded)
  - `Observability/` — `RemoteConfigObservedEvent`, `RemoteConfigEventValue`, `RemoteConfigMetricsRecorderType` (inverted dep; no `Core/Analytics` import)
  - `Debug/` — `RemoteConfigDebugMirror` (50-entry ring buffer), `RemoteConfigLogSink`
```

- [ ] **Step 2: Update Responsibilities bullet under §2.2.** Append:

```markdown
- remote config / AB plumbing (typed keys with defaults, DID/UID scopes, active/pending snapshots, mock transport boundary, auth-driven UID reset); the SDK does not depend on `Core/Analytics` at compile time. Observability is wired at the composition root via `RemoteConfigMetricsBridge`, which is the single file importing both Core SDKs.
```

- [ ] **Step 3: Update §2.1 App Layer** file list:

```markdown
- `App/Composition/RemoteConfigAuthBridge.swift`
- `App/Composition/RemoteConfigMetricsBridge.swift`
```

- [ ] **Step 4: Update §4 Composition Root.** Append a bullet:

```markdown
- installs `RemoteConfigClient.shared` with `IDFVDeviceIDProvider`, `MockRemoteConfigTransport`, and `RemoteConfigMetricsBridge`; returns a `RemoteConfigAuthBridge` for the scene to retain
```

- [ ] **Step 5: Confirm `docs/ai-context-index.md` already references the spec** (added during brainstorming; no change needed).

---

## Self-Review Checklist (run after the plan is fully written, before handing off)

- [ ] **Spec coverage:** Every section of `docs/superpowers/specs/2026-05-14-remote-config-sdk-design.md` maps to at least one task. Reference table:

  | Spec section | Task(s) |
  | --- | --- |
  | §3 Module Layout | Task 1 (PM target) + Tasks 2–18 (per file) |
  | §4.1 Core types | Task 4 (key/scope/policy/trigger), Task 15 (client) |
  | §4.2 Key declaration style | (documented only; no SDK code) |
  | §4.3 Composition root wiring | Task 19 |
  | §5 Value type system | Tasks 2, 3 |
  | §6.1 Snapshot model | Task 5 |
  | §6.2 Read resolution | Task 6 |
  | §6.3 Cold-start promotion | Tasks 7, 14 |
  | §6.4 UID switch / logout | Tasks 14, 17 |
  | §6.5 Disk layout | Task 7 |
  | §7.1 Data flow | Task 14 |
  | §7.2 Transport contract | Task 10 |
  | §7.3 Lifecycle integration | Tasks 17, 19 |
  | §7.4 Retry, dedup, failure | Tasks 11, 12, 14 |
  | §8 Observability | Tasks 8, 9, 14, 18 |
  | §9 SwiftPM + tests | Tasks 1 (target) + every task's tests |
  | §10 Migration / adoption | (no SDK-side code) |
  | §11 Future work | out of scope |

- [ ] **Placeholder scan:** No "TBD", "implement later", or "handle edge cases" in any task. Every step has the actual code or command.
- [ ] **Type consistency:**
  - `RemoteConfigClientType.bootSynchronously()` is called by `AppDelegate` (Task 19) and tested in Task 15 — matches the protocol.
  - `RemoteConfigAuthBridge.kickOffColdStartIfStillSignedOut()` is defined in Task 17 and called by `SceneDelegate` in Task 19 — matches.
  - `RemoteConfigPipelineActor.install(transport:)` / `install(metrics:)` / `installDeviceIDProvider(_:)` are defined in Tasks 14 and 19 — matches.
  - `RemoteConfigSnapshotStore.value(for:currentUserID:onMissingUIDSession:onDecodeFailure:)` (Task 6) is called by `RemoteConfigClient.value(for:)` (Task 15) — the client passes a non-nil `currentUserID` and lets the optional closures default to `nil`. Pipeline emits the observability events directly when it sees patterns the store can't (i.e. on fetch paths). The "uid_read_without_session" event is therefore emitted from inside `value(for:)`'s store call by wiring its closures to the metrics recorder. **Action: Task 15 must wire the two closures.** Update `RemoteConfigClient.value(for:)` to wire them; ensure the metrics recorder is reachable from the synchronous read path. Since `metrics` is owned by the pipeline actor and reads are sync, the client should hold its own reference to the recorder set via `install(metrics:)`. Update plan Task 15 implementation to also store `metrics` on the client. (See "Type consistency fix" patch below.)

### Type consistency fix (apply during Task 15)

When implementing `RemoteConfigClient` in Task 15, add a stored property for the metrics recorder and rate-limited UID-read tracking. Replace the `value(for:)` implementation in Task 15 Step 4 with:

```swift
private let metricsLock = OSAllocatedUnfairLock<RemoteConfigMetricsRecorderType>(
    initialState: NoopRemoteConfigMetricsRecorder()
)
private let uidReadRateLock = OSAllocatedUnfairLock<[String: Date]>(initialState: [:])

func install(metrics: RemoteConfigMetricsRecorderType) {
    metricsLock.withLock { $0 = metrics }
    Task { [pipeline] in
        await pipeline.install(metrics: metrics)
    }
}

func value<T>(for key: RemoteConfigKey<T>) -> T {
    let user = currentUserIDLock.withLock { $0 }
    return snapshotStore.value(
        for: key,
        currentUserID: user,
        onMissingUIDSession: { [weak self] keyName in
            self?.recordUIDReadWithoutSession(keyName: keyName)
        },
        onDecodeFailure: { [weak self] keyName, targetType in
            self?.recordDecodeFailure(keyName: keyName, targetType: targetType)
        }
    )
}

private func recordUIDReadWithoutSession(keyName: String) {
    let now = Date()
    let shouldEmit: Bool = uidReadRateLock.withLock { last in
        if let stamp = last[keyName], now.timeIntervalSince(stamp) < 60 {
            return false
        }
        last[keyName] = now
        return true
    }
    guard shouldEmit else { return }
    let recorder = metricsLock.withLock { $0 }
    recorder.record(RemoteConfigObservedEvent(
        name: "remote_config_uid_read_without_session",
        parameters: ["key": .string(keyName)]
    ))
}

private func recordDecodeFailure(keyName: String, targetType: String) {
    let recorder = metricsLock.withLock { $0 }
    recorder.record(RemoteConfigObservedEvent(
        name: "remote_config_decode_failed",
        parameters: [
            "key": .string(keyName),
            "target_type": .string(targetType)
        ]
    ))
}
```

This keeps the synchronous read path fully sync (no `await`) while still wiring observability for the two read-time events identified in spec §8.

---

## Execution Handoff

Plan complete and saved to `docs/superpowers/plans/2026-05-14-remote-config-sdk.md`. Two execution options:

**1. Subagent-Driven (recommended)** — dispatch a fresh subagent per task, review between tasks, fast iteration.

**2. Inline Execution** — execute tasks in this session using executing-plans, batch execution with checkpoints.
