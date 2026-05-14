# Dreamova Remote Config SDK Design

## 1. Goal and Scope

Introduce a unified configuration / AB-experiment SDK that pulls values from a server on cold start and immediately after a successful login, while keeping the demo working without a real backend.

Target capabilities:
- one fetch pipeline serving both **DID-scoped** (device-level) and **UID-scoped** (account-level) configurations
- every configuration key carries a **typed default value** (`Bool` defaults to `false`, `Int` to `0`, dictionaries / arrays / structs to "empty"), so an unfetched / failed / decode-broken key never blocks the caller
- per-key **apply policy**: a freshly fetched value either becomes visible in the **current** process (`.immediate`) or only after the **next cold start** (`.nextColdStart`, the default)
- per-key **scope**: `.did` (default) survives logout; `.uid` is wiped the moment the user signs out or switches account
- production-like contract (request envelope + version token + persistence + retry) so swapping the mock transport for a real backend is a composition-root change
- pull-style, synchronous read API that matches the existing `FeedRuntimeFlags` / `AnalyticsRuntimeFlags` ergonomics

Out of scope (V1):
- real network upload (mock transport only)
- server-side bucketing logic (the SDK assumes the server has already computed the user's variant; the response carries the resolved values plus an audit-only `experiment_assignments` map)
- client-side reactive observation (`AsyncSequence` / Combine `Publisher`); business code reads on demand
- on-device debug UI panel (an in-memory ring buffer + os.Logger is the V1 inspection surface, same posture as `AnalyticsDebugMirror`)
- crash-time / kill-switch RCE primitives (these belong to a separate "kill-switch" feature, not this SDK)

## 2. Design Principles

1. **Mock boundary stays at one file.** `MockRemoteConfigTransport` is the only swap point. Snapshot management, persistence, retry, dedup, and lifecycle observation are real implementations.
2. **Core stays Core.** The SDK lives under `Core/RemoteConfig/*` and never imports `Features/*`. The auth subscription is installed at the composition root by an `RemoteConfigAuthBridge` (mirroring `AnalyticsAuthBridge`).
3. **Default values are sacred.** Every `RemoteConfigKey` declares a typed `defaultValue`. Reads never fail and never block. Network errors, decode errors, missing keys, and uninitialised snapshots all fall back to this default with an observability event.
4. **Apply policy is bound to the key.** "Take effect immediately vs. next cold start" is declared once where the key is defined, not at the call site. This eliminates "same key, different value in different files" bugs.
5. **Scope is bound to the key too.** `.did` vs `.uid` is a property of the key, not the call. Logout-time data hygiene is enforced by the SDK, not the business code.
6. **Privacy strict.** UID-scoped values are physically isolated per `userID` on disk and wiped on logout. The SDK never serves a previous account's UID-scoped values to a new account.

## 3. Module Layout

### 3.1 New under `Core/RemoteConfig/*`

```text
Dreamova/
  Core/
    RemoteConfig/
      Client/
        RemoteConfigClient.swift               // shared facade + DI entry
        RemoteConfigClientType.swift           // protocol for tests/swaps
        RemoteConfigKey.swift                  // typed key declaration
        RemoteConfigScope.swift                // .did / .uid
        RemoteConfigApplyPolicy.swift          // .nextColdStart / .immediate
        RemoteConfigError.swift                // decode / missing-session reasons
      Value/
        JSONValue.swift                        // internal Codable JSON tree
        RemoteConfigDecoder.swift              // JSONValue -> T (Decodable)
      Snapshot/
        RemoteConfigSnapshot.swift             // immutable did/uid bundle + version
        RemoteConfigSnapshotStore.swift        // double-buffered atomic swap
      Transport/
        RemoteConfigTransportType.swift
        RemoteConfigTransportError.swift
        MockRemoteConfigTransport.swift        // single mock boundary
        RemoteConfigFetchRequest.swift
        RemoteConfigFetchResponse.swift
      Pipeline/
        RemoteConfigPipelineActor.swift        // serialises fetch/promote/UID switch
        RemoteConfigRetryPolicy.swift          // 3-attempt exp backoff + jitter
        RemoteConfigDedup.swift                // per-scope in-flight Task coalescing
      Storage/
        RemoteConfigStoreType.swift
        RemoteConfigDiskStore.swift            // JSON files in Application Support
      Identity/
        RemoteConfigDeviceIDProviderType.swift
        IDFVDeviceIDProvider.swift             // UIKit-bound; excluded from SwiftPM
      Observability/
        RemoteConfigMetricsRecorderType.swift  // inverted analytics dep (no Core/Analytics import)
        RemoteConfigObservedEvent.swift        // SDK-local event payload + value enum
      Debug/
        RemoteConfigDebugMirror.swift          // ring buffer of last 50 fetches
        RemoteConfigLogSink.swift              // os.Logger sink
```

### 3.2 New under `App/Composition`

```text
App/
  Composition/
    RemoteConfigAuthBridge.swift              // mirrors AnalyticsAuthBridge
    RemoteConfigMetricsBridge.swift           // implements RemoteConfigMetricsRecorderType by calling AnalyticsClient.shared.track
```

### 3.3 New under `Features/*` (per domain)

Each feature owning configurable behaviour declares its keys in its own `Domain/Policies/` directory, next to the existing `*RuntimeFlags` files:

```text
Features/
  Feed/Domain/Policies/
    FeedRemoteConfig.swift                    // enum of typed RemoteConfigKey<T> values
  Auth/Domain/Policies/
    AuthRemoteConfig.swift
  ... (created on demand by each domain)
```

### 3.4 SwiftPM target

`Package.swift` gets a new library target `DreamovaRemoteConfigCore`:

- sources: `Dreamova/Core/RemoteConfig/**`
- excludes: `Identity/IDFVDeviceIDProvider.swift` (UIKit-dependent, covered by the future Xcode test target like analytics did)
- depends on: **nothing** at compile time (no dependency on `DreamovaAnalyticsCore`). Observability flows through the `RemoteConfigMetricsRecorderType` protocol; the bridge implementation lives in `App/`.

## 4. Public API

### 4.1 Core types

```swift
public enum RemoteConfigScope: Sendable, Hashable {
    case did
    case uid
}

public enum RemoteConfigApplyPolicy: Sendable, Hashable {
    case nextColdStart   // default
    case immediate
}

public struct RemoteConfigKey<T: Codable & Sendable & Equatable>: Sendable {
    public let name: String
    public let defaultValue: T
    public let scope: RemoteConfigScope
    public let applyPolicy: RemoteConfigApplyPolicy

    public init(
        name: String,
        defaultValue: T,
        scope: RemoteConfigScope = .did,
        applyPolicy: RemoteConfigApplyPolicy = .nextColdStart
    )
}

public protocol RemoteConfigClientType: AnyObject, Sendable {
    /// Synchronously load the persisted active snapshot from disk so the
    /// first `value(for:)` call sees real values. Idempotent. Call once at
    /// the very top of `AppDelegate.application(_:didFinishLaunchingWithOptions:)`.
    func bootSynchronously()

    /// Install the transport that performs fetches. Single replacement point.
    func install(transport: RemoteConfigTransportType)

    /// Install the metrics bridge so the SDK can emit observability events
    /// without importing `Core/Analytics`.
    func install(metrics: RemoteConfigMetricsRecorderType)

    /// Read a typed value. Never blocks, never throws.
    /// Resolution order for `.immediate` keys:  pending -> active -> default.
    /// Resolution order for `.nextColdStart`:   active  -> default.
    func value<T>(for key: RemoteConfigKey<T>) -> T

    /// Trigger a fetch of both DID and (if signed in) UID layers. Failures
    /// are silently retried per policy; callers do not await failure recovery.
    func refresh(trigger: RemoteConfigFetchTrigger) async

    /// Notify the SDK that the current user changed. `nil` means signed out.
    /// On UID change the SDK:
    ///   1. wipes the in-memory UID layer of the active and pending snapshots,
    ///   2. deletes the previous user's UID files from disk,
    ///   3. if `userID != nil`, loads the new user's persisted UID snapshot
    ///      (if any) and kicks off a fresh fetch.
    func setUserID(_ userID: String?)
}

public enum RemoteConfigFetchTrigger: String, Sendable {
    case appLaunch       // cold start
    case loginSuccess    // post sessionReady
    case manualRefresh   // debug / business-initiated
}
```

### 4.2 Key declaration style (example)

```swift
enum FeedRemoteConfig {
    static let enableNewFeedUI = RemoteConfigKey<Bool>(
        name: "feed_new_ui_enabled",
        defaultValue: false
        // scope defaults to .did, applyPolicy defaults to .nextColdStart
    )

    static let prefetchPageSize = RemoteConfigKey<Int>(
        name: "feed_prefetch_page_size",
        defaultValue: 0,
        scope: .did,
        applyPolicy: .immediate
    )

    static let pickRewardConfig = RemoteConfigKey<PickRewardConfig>(
        name: "pick_reward_v2",
        defaultValue: PickRewardConfig(maxDailyPicks: 0, multiplier: 1.0),
        scope: .uid,
        applyPolicy: .immediate
    )
}

struct PickRewardConfig: Codable, Sendable, Equatable {
    let maxDailyPicks: Int
    let multiplier: Double
}
```

Call site:

```swift
let on = RemoteConfigClient.shared.value(for: FeedRemoteConfig.enableNewFeedUI)
let cfg = RemoteConfigClient.shared.value(for: FeedRemoteConfig.pickRewardConfig)
```

### 4.3 Composition root wiring

```swift
// AppDelegate.application(_:didFinishLaunchingWithOptions:)
RemoteConfigClient.shared.bootSynchronously()
Task { await AnalyticsClient.shared.boot(environment: .live) }

// SceneDelegate.scene(_:willConnectTo:options:)
let container = AppDependencyContainer()
analyticsAuthBridge = container.installAnalyticsPipeline()
remoteConfigAuthBridge = container.installRemoteConfigPipeline()
AnalyticsLifecycleObserver.shared.start()
// ... auth restore etc.
```

`AppDependencyContainer.installRemoteConfigPipeline()` performs:

```swift
RemoteConfigClient.shared.install(transport: MockRemoteConfigTransport())
RemoteConfigClient.shared.install(metrics: RemoteConfigMetricsBridge())
let bridge = RemoteConfigAuthBridge(repository: authRepositoryInstance) { userID in
    RemoteConfigClient.shared.setUserID(userID)
}
return bridge
// NOTE: this method does NOT trigger the cold-start fetch. The bridge owns
// that responsibility (see below) so that, when a persisted session exists,
// the cold-start fetch is delayed until after `restoreSessionIfAvailable`
// completes and is dispatched once with both DID and UID layers.
```

`RemoteConfigAuthBridge` is responsible for both the cold-start fetch and post-login fetches. Its internal logic:

1. On `init`, the bridge records `hasIssuedColdStartFetch = false` and subscribes to `Notification.Name.authStateDidChange`.
2. **Cold-start fetch decision** is deferred until *one* of these two paths fires first:
   - `authStateDidChange` transitions to `.sessionReady` for the first time (the boot-time `restoreSessionIfAvailable` succeeded) → the bridge calls `setUserID(session.userID)` and then `refresh(trigger: .appLaunch)`. Set `hasIssuedColdStartFetch = true`.
   - The scene calls the bridge's `kickOffColdStartIfStillSignedOut()` helper after `restoreSessionIfAvailable` has finished without producing a `sessionReady` (no persisted session). The bridge then calls `refresh(trigger: .appLaunch)` (DID-only because `userID == nil`). Set `hasIssuedColdStartFetch = true`.
3. After `hasIssuedColdStartFetch == true`, subsequent `authStateDidChange` transitions are treated as user-driven:
   - Transition **into** `.sessionReady` → `setUserID(session.userID)` then `refresh(trigger: .loginSuccess)`.
   - Transition **into** `.signedOut` → `setUserID(nil)`; **no** fetch is triggered (matches §6.4).

This guarantees **exactly one fetch on cold start** regardless of whether a session restores, and the trigger label correctly reflects "cold start" vs "user just logged in".

`SceneDelegate.willConnectTo` now sequences:

```swift
let bridge = container.installRemoteConfigPipeline()
remoteConfigAuthBridge = bridge
Task {
    await authRepository.restoreSessionIfAvailable()
    bridge.kickOffColdStartIfStillSignedOut()
}
```

## 5. Value Type System

### 5.1 Allowed `T` for `RemoteConfigKey<T>`

`T` must conform to `Codable & Sendable & Equatable`. Supported in V1:

- primitives: `Bool`, `Int`, `Int64`, `Double`, `String`
- containers: `[T]`, `[String: T]` (where `T` is itself allowed)
- arbitrary `Decodable` structs (typical case for "dictionary" defaults)
- enums whose raw value is one of the primitives above

### 5.2 `JSONValue` (internal middle representation)

```swift
internal indirect enum JSONValue: Codable, Sendable, Hashable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])
}
```

`RemoteConfigDecoder` walks a `JSONValue` and produces `T` by feeding it through `JSONDecoder` on a re-encoded `Data` blob. Decode failures emit `remote_config_decode_failed { key, target_type }` and fall back to `defaultValue`.

Why not reuse `AnalyticsValue`? `AnalyticsValue` deliberately forbids nesting (events must be flat dot-paths for backend ETL). Configuration responses are the opposite: nesting is a primary use case.

## 6. Snapshots, Apply Policy, and Scope

### 6.1 Snapshot model

```swift
internal struct RemoteConfigSnapshot: Sendable {
    let did: RemoteConfigBundle
    let uid: RemoteConfigBundle?      // nil if not signed in or not yet loaded
    let uidOwner: String?             // the userID the `uid` bundle belongs to
}

internal struct RemoteConfigBundle: Sendable {
    let version: String               // server-issued opaque token; empty if never fetched
    let values: [String: JSONValue]
    let experimentAssignments: [String: String]
    let fetchedAt: Date?              // nil if loaded from default (never fetched)
}
```

`RemoteConfigSnapshotStore` holds two such snapshots: `active` (visible to `.nextColdStart` reads) and `pending` (visible to `.immediate` reads when present). Mutations are serialised through `RemoteConfigPipelineActor`; readers grab the immutable snapshot reference under a low-overhead lock (e.g. `OSAllocatedUnfairLock` on iOS 16+, falling back to `os_unfair_lock`) and release it before doing any JSON-decoding work. The lock window covers a single pointer load, not the decode itself.

### 6.2 Read resolution

Given `key` of scope `S` and apply policy `P`, with current snapshots `active` and `pending`:

1. Pick the bundle for `S`:
   - `S == .did` → `bundle.did`
   - `S == .uid` and `currentUserID == nil` → emit a rate-limited `remote_config_uid_read_without_session { key }` event and return `defaultValue` immediately.
   - `S == .uid` and `currentUserID != nil` but `bundle.uidOwner != currentUserID` (race window between `setUserID` and the next fetch landing) → treat as if the bundle is empty for this key (skip to `defaultValue`).
   - `S == .uid` and `currentUserID == bundle.uidOwner != nil` → `bundle.uid` (which may itself be `nil` if the new user has never had a UID snapshot persisted; in that case treat as empty bundle).
2. Resolution lookup against the chosen bundle (may be empty):
   - If `P == .immediate`: try `pending.bundle[key.name]`, else `active.bundle[key.name]`, else `defaultValue`.
   - If `P == .nextColdStart`: try `active.bundle[key.name]`, else `defaultValue`.
3. If a `JSONValue` is found, run it through `RemoteConfigDecoder` to `T`. On decode failure, emit `remote_config_decode_failed` and return `defaultValue`.

### 6.3 Cold-start promotion

`bootSynchronously` does **not** automatically promote `pending` → `active`. Promotion happens explicitly during boot:

1. Load `did.json` (the persisted active snapshot for DID) into `active.did`. Empty / missing / corrupt → empty bundle, emit `remote_config_snapshot_load_failed { scope: did }`.
2. If a persisted `did.pending.json` exists, atomically rename it over `did.json` and load **that** as `active.did`. Delete `did.pending.json` after. **This is the cold-start promotion.**
3. The UID layer is **not** loaded at boot. It is loaded lazily by `setUserID` when the auth layer reports `currentSession?.userID` (typically right after `AnalyticsAuthBridge` finishes its own session-restore wiring; see §7.3).

Result: the first `value(for:)` call already sees the most recent server snapshot from the previous run, exactly matching the "next cold start" promise.

### 6.4 UID switch / logout (data-hygiene contract)

These rules are **invariants** and override `applyPolicy`:

- `setUserID(nil)` (logout):
  - `active.uid = nil`, `active.uidOwner = nil`
  - `pending.uid = nil`
  - Delete `Library/Application Support/RemoteConfig/uid/<previousUID>.json` and `*.pending.json` (best effort).
  - Emit `remote_config_uid_reset { reason: "logout" }`.
- `setUserID(newUID)` while `active.uidOwner == nil`:
  - If `uid/<newUID>.json` exists on disk, load it into `active.uid`, set `active.uidOwner = newUID`. Else leave as `nil`.
  - Trigger an internal fetch (`scope: uid`, `trigger: .loginSuccess` if invoked from the auth bridge, else `.appLaunch`).
- `setUserID(newUID)` while `active.uidOwner == oldUID && newUID != oldUID` (rare: account swap with no logout):
  - Treat as `setUserID(nil)` immediately followed by `setUserID(newUID)`. Emit `remote_config_uid_reset { reason: "switch" }` instead of `"logout"`.

The "immediate logout reset" must be visible to **all** UID-scope reads (including those whose key has `applyPolicy == .nextColdStart`). The apply policy controls how fetched values become visible, not how user data is wiped.

### 6.5 Disk layout

```text
Library/Application Support/RemoteConfig/
  did.json                    # active DID snapshot
  did.pending.json            # pending DID snapshot (promoted on next boot)
  uid/<userID>.json           # active UID snapshot for one user
  uid/<userID>.pending.json   # pending UID snapshot for that user
  meta.json                   # last-known server time, schema version
```

Snapshot files are JSON-encoded `PersistedSnapshot` records:

```swift
internal struct PersistedSnapshot: Codable {
    let version: String
    let values: [String: JSONValue]
    let experimentAssignments: [String: String]
    let fetchedAt: Date
    let schemaVersion: Int          // == 1 for V1; bumped on incompatible struct changes
}
```

All writes are atomic (`Data.write(to: options: .atomic)`). On read decode failure the offending file is renamed to `<file>.corrupt.<timestamp>` for postmortem and treated as missing.

## 7. Pipeline, Fetch Contract, and Lifecycle

### 7.1 Data flow

```text
trigger (cold start / login / manual)
  -> RemoteConfigPipelineActor.refresh(trigger:)
       -> RemoteConfigDedup            coalesce concurrent in-flight Task per scope key
       -> Build RemoteConfigFetchRequest(did, uid?, knownKeys, activeVersion?)
       -> RemoteConfigTransportType.fetch(_:)
                success  -> decode -> RemoteConfigSnapshotStore.publishPending(...)
                304-like -> no snapshot change, refresh fetchedAt only
                failure  -> RetryPolicy (3 attempts, 2/4/8s + jitter), then give up
       -> Persist pending bundles to disk (did.pending.json / uid/<UID>.pending.json)
       -> Apply policy is enforced at read time, not here
       -> RemoteConfigDebugMirror      record fetch summary
       -> RemoteConfigLogSink          os.Logger
       -> RemoteConfigMetricsRecorderType.record(...)  (delegates to AnalyticsClient via the bridge)
```

`refresh(trigger:)` is `async` but never `throws`; callers may `await` it for ordering but failures are absorbed internally and become observability events.

### 7.2 Transport contract (mock boundary)

```swift
public protocol RemoteConfigTransportType: Sendable {
    func fetch(_ request: RemoteConfigFetchRequest) async throws -> RemoteConfigFetchResponse
}

public struct RemoteConfigFetchRequest: Codable, Sendable {
    public let did: String
    public let userID: String?
    public let appVersion: String
    public let buildNumber: String
    public let os: String
    public let locale: String
    public let knownKeys: [String]
    public let didActiveVersion: String?
    public let uidActiveVersion: String?
}

public struct RemoteConfigFetchResponse: Codable, Sendable {
    public let did: ConfigBundleDTO            // always present
    public let uid: ConfigBundleDTO?           // present iff request.userID != nil
    public let serverTime: Date
}

public struct ConfigBundleDTO: Codable, Sendable {
    public let version: String
    public let values: [String: JSONValue]
    public let experimentAssignments: [String: String]
    public let unchanged: Bool                 // when true, server signals "no diff since `activeVersion`"
}
```

`MockRemoteConfigTransport` returns a static map of example values for a fixed list of demo keys, optionally simulating delay / failure through `MockIOBehavior`-style flags (see `Core/Networking/Mock/MockIOBehavior.swift` for the existing pattern).

### 7.3 Lifecycle integration

```text
AppDelegate.didFinishLaunchingWithOptions
  -> RemoteConfigClient.shared.bootSynchronously()   // load active snapshot from disk
  -> Task { AnalyticsClient.shared.boot(...) }

SceneDelegate.willConnectTo
  -> container.installAnalyticsPipeline()
  -> bridge = container.installRemoteConfigPipeline()
       -> RemoteConfigClient.shared.install(transport: MockRemoteConfigTransport())
       -> RemoteConfigClient.shared.install(metrics: RemoteConfigMetricsBridge())
       -> RemoteConfigAuthBridge(repository:)         // subscribes to authStateDidChange
  -> Task {
        await authRepository.restoreSessionIfAvailable()
        // If a persisted session loaded, the bridge already saw the
        // .sessionReady transition above and issued refresh(.appLaunch).
        // Otherwise we ask the bridge to fire a DID-only cold-start fetch:
        bridge.kickOffColdStartIfStillSignedOut()
     }

Path A — cold start WITH persisted session:
  restoreSessionIfAvailable() finds a non-expired session
    -> AuthRepository transitions to .sessionReady(session)
    -> NotificationCenter.authStateDidChange fires
    -> RemoteConfigAuthBridge:
         hasIssuedColdStartFetch was false
         1. RemoteConfigClient.shared.setUserID(session.userID)
         2. Task { await RemoteConfigClient.shared.refresh(trigger: .appLaunch) }
         hasIssuedColdStartFetch = true
  kickOffColdStartIfStillSignedOut() observes hasIssuedColdStartFetch == true -> no-op

Path B — cold start WITHOUT persisted session:
  restoreSessionIfAvailable() finds no/expired session
    -> no transition to .sessionReady fires
  kickOffColdStartIfStillSignedOut():
    hasIssuedColdStartFetch was false
    -> Task { await RemoteConfigClient.shared.refresh(trigger: .appLaunch) }   // DID-only
    hasIssuedColdStartFetch = true

User logs in via LoginViewController flow (anytime after cold start completes):
  -> AuthRepository transitions to .sessionReady(session)
  -> NotificationCenter.authStateDidChange fires
  -> RemoteConfigAuthBridge:
       hasIssuedColdStartFetch is already true
       1. RemoteConfigClient.shared.setUserID(session.userID)
       2. Task { await RemoteConfigClient.shared.refresh(trigger: .loginSuccess) }

User logs out:
  -> AuthRepository transitions to .signedOut
  -> RemoteConfigAuthBridge.setUserID(nil)
       -> SDK wipes UID layer + deletes uid/<previousUID>.* files
       -> no fetch is triggered
```

### 7.4 Retry, dedup, and failure model

- **Retry**: per fetch attempt, up to **3 retries** (so up to 4 total tries). Delay schedule `2s / 4s / 8s` plus 0–1s uniform jitter. After exhausting retries the pipeline gives up and waits for the next trigger.
- **Concurrent dedup**: at most one in-flight `Task` per **scope-mask** (`{did}` / `{did, uid}`). If `refresh(trigger:)` is called while another fetch with the same scope mask is in flight, the second caller `await`s the result of the in-flight `Task` rather than firing a parallel request. The `trigger` of the first caller is what gets recorded in `remote_config_fetch_start`; later callers piggyback silently.
- **No background refresh in V1.** No timer-based polling. Triggers are cold start, login success, and manual `refresh(trigger: .manualRefresh)`.
- **Network errors**: `RemoteConfigTransportError.network`, `.serverFailure(code)`, `.rateLimited(retryAfter)` are all retryable per `RemoteConfigRetryPolicy`; `.decoding` and `.protocolMismatch` are non-retryable and emit `remote_config_fetch_failed { reason_code: "decode" }`.
- **Partial success**: if the response has a valid `did` block but a malformed `uid` block (or vice versa), the valid block is published; the malformed one emits a decode error and the existing snapshot stays in place.

## 8. Observability

The SDK emits events through `RemoteConfigMetricsRecorderType`, defined with **SDK-local** payload types so the SDK does not import `Core/Analytics` at compile time:

```swift
public protocol RemoteConfigMetricsRecorderType: Sendable {
    func record(_ event: RemoteConfigObservedEvent)
}

public struct RemoteConfigObservedEvent: Sendable {
    public let name: String                               // "remote_config_fetch_success" etc.
    public let parameters: [String: RemoteConfigEventValue]
}

public enum RemoteConfigEventValue: Sendable, Hashable {
    case string(String)
    case int(Int64)
    case double(Double)
    case bool(Bool)
}
```

`RemoteConfigMetricsBridge` in `App/Composition/` is the only production implementation. It maps each `RemoteConfigObservedEvent` to a `Trackable` carrying `[String: AnalyticsValue]` (one-to-one mapping of the four cases) and calls `AnalyticsClient.shared.track(_:)`. This bridge is the **only** file in the codebase that imports both `Core/RemoteConfig` and `Core/Analytics`.

Event catalog:

| Event | Parameters |
| --- | --- |
| `remote_config_fetch_start` | `scope` (`did`/`uid`/`both`), `trigger` |
| `remote_config_fetch_success` | `scope`, `duration_ms`, `key_count`, `server_version`, `unchanged` |
| `remote_config_fetch_failed` | `scope`, `reason_code`, `attempt` |
| `remote_config_snapshot_promoted` | `scope`, `key_count` |
| `remote_config_uid_reset` | `reason` (`logout`/`switch`) |
| `remote_config_decode_failed` | `key`, `target_type` |
| `remote_config_uid_read_without_session` | `key` (rate-limited: at most one per key per 60s) |
| `remote_config_snapshot_load_failed` | `scope`, `reason_code` |

These follow the existing analytics naming convention (`<domain>_<subject>_<verb_past_tense>`). The SDK itself **does not** import `Core/Analytics`; the bridge in `App/` is the only place that imports both.

### 8.1 Debug mirror

`RemoteConfigDebugMirror` keeps the last 50 fetch summaries in memory (`trigger`, `scope`, `duration_ms`, `outcome`, `server_version`) for live inspection during development. No on-disk mirror in V1.

## 9. SwiftPM and Test Strategy

### 9.1 New target

`Package.swift` declares a new library target alongside `DreamovaAnalyticsCore`:

```swift
.library(name: "DreamovaRemoteConfigCore", targets: ["DreamovaRemoteConfigCore"])

.target(
    name: "DreamovaRemoteConfigCore",
    path: "Dreamova",
    exclude: [
        // UIKit-dependent; integration-tested via XCTest in the app project.
        "Core/RemoteConfig/Identity/IDFVDeviceIDProvider.swift",
        "App/Composition/RemoteConfigAuthBridge.swift",
        "App/Composition/RemoteConfigMetricsBridge.swift"
    ],
    sources: [
        "Core/RemoteConfig",
        "Core/Runtime/AppEnvironment.swift"
    ],
    swiftSettings: [
        .unsafeFlags(["-default-isolation", "MainActor"])
    ]
)

.testTarget(
    name: "DreamovaRemoteConfigCoreTests",
    dependencies: ["DreamovaRemoteConfigCore"],
    path: "Tests/DreamovaRemoteConfigCoreTests",
    swiftSettings: [
        .unsafeFlags(["-default-isolation", "MainActor"])
    ]
)
```

The remote-config target does **not** depend on `DreamovaAnalyticsCore`. Observability is injected at run time via `RemoteConfigMetricsRecorderType`, so the two libraries stay independently buildable and testable.

### 9.2 Test surface (covered by `swift test`)

- `RemoteConfigDecoder`: round-trips for `Bool` / `Int` / `Double` / `String` / `[String]` / `[String: Int]` / arbitrary `Decodable` struct; decode-failure → default-fallback path.
- `RemoteConfigSnapshotStore`: resolution order (`pending → active → default`) for both apply policies; UID resolution returns default when `uidOwner` mismatches.
- `RemoteConfigDiskStore`: write / read / corrupt-file rename / atomic-promotion ( `*.pending.json` → main file).
- `RemoteConfigPipelineActor`:
  - cold-start promotion picks up `did.pending.json`
  - `setUserID(nil)` wipes UID layer regardless of apply policy
  - `setUserID("B")` after `setUserID("A")` purges A's files and loads B's
  - concurrent `refresh()` calls coalesce to a single transport call
- `RemoteConfigRetryPolicy`: schedule `2/4/8s ± jitter`, gives up after 3 retries.
- `MockRemoteConfigTransport`: returns the configured static map; respects injected delay/failure flags.

UIKit-bound integration (IDFV reader, auth bridge, app delegate wiring) is left to the future XCTest target inside `Dreamova.xcodeproj`, matching the analytics SDK pattern.

## 10. Migration / Adoption

V1 ships with **zero** default keys declared. Each domain adds its own `*RemoteConfig.swift` file under `Features/<Domain>/Domain/Policies/` as features need server-driven values. Until a key is added, the SDK is dormant aside from the cold-start fetch (which will return an empty value map and no-op).

The first realistic adoption candidates (not part of the SDK's own V1):
- migrate select `FeedRuntimeFlags` and `AnalyticsRuntimeFlags` entries that ProductOps wants to flip without shipping a new build
- AB experiments for the AI editing demo (e.g. preview quality tier)
- account-level rewards / pick limits (UID scope, `applyPolicy = .immediate`)

These migrations are tracked as separate plans, not as part of this design.

## 11. Open Questions / Future Work

- **Remote-driven schema upgrade.** Bumping `PersistedSnapshot.schemaVersion` currently invalidates persisted snapshots. A migrator hook should be added when V2 introduces breaking field changes.
- **Streaming push.** A long-lived WebSocket / SSE channel could replace polling for very latency-sensitive flags. Not in V1.
- **Reactive observation.** `AsyncSequence`-based change notification could be added without breaking the synchronous read API. Held back until a real consumer requests it.
- **On-device debug panel.** A QA-only UI to inspect both snapshots and force a refresh — likely small enough to ship in V2.
- **Multi-uid retention.** V1 deletes the previous user's UID files on logout. If the product later supports fast account switching, a "keep last N users" cache could amortise re-fetch latency.
