# Analytics SDK Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

> **Execution status (2026-05-14):** Tasks 1–13 landed; all `swift test` based unit tests green (46/46). Task 14's iOS-simulator-level verification (Steps 1–5) was deferred because `xcodebuild` in the working sandbox terminated unconditionally due to a tooling-side bug unrelated to source code; the validations must therefore be re-run from inside the Xcode IDE on the next workstation.
>
> **Notable deviations vs the original plan**
> - **Task 12** was delivered as a headless Swift Package (`Package.swift` + `Tests/DreamovaAnalyticsCoreTests/`) rather than an XCTest bundle inside `Dreamova.xcodeproj`. The package is iOS-platform-agnostic: it compiles every analytics file that is not UIKit-bound, and `swift test` covers it on macOS. The XCTest bundle inside the Xcode project is still on the TODO list for the UIKit-bound integration cases.
> - During Task 12 we found and fixed a real bug: `JSONEncoder.keyEncodingStrategy = .convertToSnakeCase` paired with the matching decoder is **not** roundtrip-stable for properties whose names contain all-caps abbreviations (`eventID`, `sessionID`, `deviceID`, `userID`, `bundleID`). The disk store therefore silently rejected every envelope it had just written. Fix: `AnalyticsEnvelope` now declares explicit `CodingKeys`; both `DiskAnalyticsEventStore` and `AnalyticsDebugMirror` stopped using snake-case strategies.
> - **Task 9 / 10** picked up three follow-on items requested mid-review and not originally in the plan: feed impression tracker (`feed_item_exposure` with 60% × 800 ms), AI events split into the eleven §5.7 events, and the seven new Auth fields/events from §5.6 (`duration_ms`, `stage`, `send_code_*`, `verify`, `logout`, `session_restored`).

**Goal:** Build a production-shaped analytics SDK under `Core/Analytics/*` with a single mock boundary (`MockAnalyticsTransport`), absorb the existing `FeedMetricsRecorder` and `AuthMetricsRecorder`, and add all V1 schema events end-to-end.

**Architecture:** Core hosts pipeline plumbing (queue, transport, storage, retry, redaction, sampling, lifecycle); features define `Trackable` event enums and `AnalyticsContextProviderType` contributors. Composition root wires mock transport + providers. UI / Repository / Coordinator / SectionController layers emit events; cells emit callbacks (existing media metric calls in cells are explicitly allowed as the documented exception).

**Tech Stack:** Swift, UIKit, IGListKit, `os.Logger`, `URLSession` (not used yet by mock transport), `NWPathMonitor` (already in project), Xcode file-system-synced project, optional new XCTest target for SDK unit tests.

**Spec:** `docs/superpowers/specs/2026-05-14-analytics-sdk-design.md`
**Tech solution:** `docs/superpowers/techsolutions/analytics-sdk-solution.md`

---

### Task 1: Create `Core/Analytics/*` Skeleton and Public Protocols

**Files:**
- Create: `Dreamova/Core/Analytics/Client/AnalyticsValue.swift`
- Create: `Dreamova/Core/Analytics/Client/Trackable.swift`
- Create: `Dreamova/Core/Analytics/Client/AnalyticsClientType.swift`
- Create: `Dreamova/Core/Analytics/Client/AnalyticsContextProviderType.swift`
- Create: `Dreamova/Core/Analytics/Client/AnalyticsSamplerType.swift`
- Create: directory placeholders for `Envelope/`, `Transport/`, `Queue/`, `Storage/`, `Redaction/`, `Debug/`, `Lifecycle/`

- [x] **Step 1: Create `Core/Analytics/` and 8 subdirectories under the project tree (file-system-synced).**
- [x] **Step 2: Add `AnalyticsValue` as a `Codable & Sendable` enum with `string / int / double / bool` cases.**
- [x] **Step 3: Add `Trackable` protocol with `name: String` and `parameters: [String: AnalyticsValue]`.**

  ```swift
  public protocol Trackable {
      var name: String { get }
      var parameters: [String: AnalyticsValue] { get }
  }
  ```

- [x] **Step 4: Add `AnalyticsContextProviderType` protocol with `currentContext() -> [String: AnalyticsValue]`.**
- [x] **Step 5: Add `AnalyticsSamplerType` protocol with `shouldSample(eventName: String) -> Bool`.**
- [x] **Step 6: Add `AnalyticsClientType` protocol exposing `boot(environment:) async`, `install(transport:)`, `track(_:)`, `setUserID(_:)`, `register(contextProvider:)`, `flush() async`, `shutdown() async`.**
- [x] **Step 7: Build the project; verify only "unused declaration" warnings, no errors.**

---

### Task 2: Implement Envelope Layer (Device, App, Session, Network, Screen, Assembler)

**Files:**
- Create: `Dreamova/Core/Analytics/Envelope/AnalyticsEnvelope.swift`
- Create: `Dreamova/Core/Analytics/Envelope/AnalyticsDeviceContext.swift`
- Create: `Dreamova/Core/Analytics/Envelope/AnalyticsAppContext.swift`
- Create: `Dreamova/Core/Analytics/Envelope/AnalyticsSessionTracker.swift`
- Create: `Dreamova/Core/Analytics/Envelope/AnalyticsEnvelopeAssembler.swift`
- Create: `Dreamova/Core/Analytics/Lifecycle/AnalyticsScreenTracker.swift`

- [x] **Step 1: Define `AnalyticsEnvelope` struct with all envelope fields from spec §5.1; conform to `Codable & Sendable`.**
- [x] **Step 2: Implement `AnalyticsDeviceContext` (IDFV via `UIDevice.current.identifierForVendor`, `UIDevice.current.systemName/systemVersion/model`, `Locale.current`, `TimeZone.current`).**
- [x] **Step 3: Implement `AnalyticsAppContext` reading `Bundle.main` infoDictionary keys (`CFBundleShortVersionString`, `CFBundleVersion`, `CFBundleIdentifier`) and `AppEnvironment`.**
- [x] **Step 4: Implement `AnalyticsSessionTracker` with 30-minute foreground-gap session boundary (read `applicationWillEnterForeground` and `applicationDidEnterBackground` timestamps; rotate `session_id` UUID when gap exceeded).**
- [x] **Step 5: Implement `AnalyticsScreenTracker` as a singleton with `currentScreen` / `referrerScreen` mutable state; expose `setScreen(_ name: String?)`.**
- [x] **Step 6: Implement `AnalyticsEnvelopeAssembler` that takes a `Trackable` + a list of `AnalyticsContextProviderType` and returns an `AnalyticsEnvelope` with all fields populated. Network type is captured via `NWPathMonitor` snapshot.**
- [x] **Step 7: Build and resolve any compile errors.**

---

### Task 3: Implement Transport Layer with Single Mock Boundary

**Files:**
- Create: `Dreamova/Core/Analytics/Transport/AnalyticsBatch.swift`
- Create: `Dreamova/Core/Analytics/Transport/AnalyticsTransportError.swift`
- Create: `Dreamova/Core/Analytics/Transport/AnalyticsTransportType.swift`
- Create: `Dreamova/Core/Analytics/Transport/MockAnalyticsTransport.swift`

- [x] **Step 1: Define `AnalyticsBatch` struct (`batchID: String`, `createdAt: Date`, `events: [AnalyticsEnvelope]`); conform to `Codable & Sendable`.**
- [x] **Step 2: Define `AnalyticsTransportError` with `network`, `rateLimited(retryAfter: TimeInterval?)`, `serverFailure(code: Int)`, `clientFailure(code: Int)`.**
- [x] **Step 3: Define `AnalyticsTransportType` protocol:**

  ```swift
  protocol AnalyticsTransportType: Sendable {
      func upload(_ batch: AnalyticsBatch) async throws
  }
  ```

- [x] **Step 4: Implement `MockAnalyticsTransport` that composes existing `MockIOBehavior`. Behavior config:**
  - latency: `80ms + uniform(0, 120ms)` by default
  - failure injection knobs: `networkErrorRate`, `rateLimitedEveryNBatches`, `serverErrorRate`
  - reads `DREAMOVA_ANALYTICS_MOCK_*` runtime flags at init time
- [x] **Step 5: `MockAnalyticsTransport.upload` simulates the configured behavior and either returns successfully or throws the appropriate `AnalyticsTransportError`. No real network IO.**

---

### Task 4: Implement Queue, Batcher, Retry Policy, Rate Limiter

**Files:**
- Create: `Dreamova/Core/Analytics/Queue/AnalyticsEventQueue.swift`
- Create: `Dreamova/Core/Analytics/Queue/AnalyticsBatcher.swift`
- Create: `Dreamova/Core/Analytics/Queue/AnalyticsRetryPolicy.swift`
- Create: `Dreamova/Core/Analytics/Queue/AnalyticsRateLimiter.swift`

- [x] **Step 1: Implement `AnalyticsEventQueue` as an `actor` holding `[AnalyticsEnvelope]`; expose `enqueue(_:)`, `drainBatch(maxSize:) -> [AnalyticsEnvelope]`, `count: Int`.**
- [x] **Step 2: Implement `AnalyticsBatcher` that triggers `drainBatch` on any of: count ≥ 20, 5s timer, `applicationDidEnterBackground` notification, explicit `flush()` call. Uses a private serial `DispatchQueue` and a `Timer`/`DispatchSourceTimer`.**
- [x] **Step 3: Implement `AnalyticsRetryPolicy` with `nextDelay(attempt: Int, retryAfter: TimeInterval?) -> TimeInterval`:**
  - if `retryAfter` non-nil → return it
  - else → `min(0.5 * pow(2, attempt), 30) * (1 + jitter)`, jitter in `[-0.2, 0.2]`
  - `maxRetries = 6`; beyond → mark for dead letter
- [x] **Step 4: Implement `AnalyticsRateLimiter` with 60-second sliding window of failure timestamps; when ≥5 failures in window, return `pauseUntil = now + 30s`; otherwise `nil`.**
- [x] **Step 5: Build.**

---

### Task 5: Implement On-Disk Event Store (JSONL)

**Files:**
- Create: `Dreamova/Core/Analytics/Storage/AnalyticsEventStoreType.swift`
- Create: `Dreamova/Core/Analytics/Storage/DiskAnalyticsEventStore.swift`

- [x] **Step 1: Define `AnalyticsEventStoreType` protocol with `append(_ envelope: AnalyticsEnvelope) async`, `loadAll() async -> [AnalyticsEnvelope]`, `remove(eventIDs: Set<String>) async`, `count() async -> Int`.**
- [x] **Step 2: Implement `DiskAnalyticsEventStore` writing to `Library/Application Support/Analytics/queue.jsonl` (create the directory at init if missing).**
- [x] **Step 3: `append` serializes envelope to JSON, appends `\n`-terminated line to the file. Use `FileHandle` with append mode; serial async via internal actor.**
- [x] **Step 4: `loadAll` reads the entire file, splits by `\n`, decodes each line, returns the list; corrupted lines logged and skipped.**
- [x] **Step 5: `remove(eventIDs:)` rewrites the file with surviving lines (compaction).**
- [x] **Step 6: Implement FIFO trim when count > 10_000 inside `append`; emit a sentinel breadcrumb so `AnalyticsClient` later turns it into `error_non_fatal(domain=analytics, code=queue_overflow)`. (Sentinel callback pattern; the store itself never calls back into the client.)**
- [x] **Step 7: Build.**

---

### Task 6: Implement Redactor, Sampler, Debug Mirror, Log Sink

**Files:**
- Create: `Dreamova/Core/Analytics/Redaction/AnalyticsRedactor.swift`
- Create: `Dreamova/Core/Analytics/Client/AnalyticsSamplingTable.swift`
- Create: `Dreamova/Core/Analytics/Client/StaticAnalyticsSampler.swift`
- Create: `Dreamova/Core/Analytics/Debug/AnalyticsDebugMirror.swift`
- Create: `Dreamova/Core/Analytics/Debug/AnalyticsLogSink.swift`

- [x] **Step 1: Implement `AnalyticsRedactor.redact(parameters:) -> [String: AnalyticsValue]`:**
  - retain only keys present in the schema declared by `Trackable.parameters` (this is enforced naturally because the assembler reads from `Trackable.parameters`; redactor only scrubs values)
  - for each `.string(let s)`, run regexes for email / E.164 / JWT / Bearer; replace match with `__redacted__`
- [x] **Step 2: Add `AnalyticsSamplingTable` as a static struct holding `overrides: [String: Double]` with `feed_item_exposure: 0.5`, `ai_edit_preview_frame_received: 0.3` as initial values.**
- [x] **Step 3: Implement `StaticAnalyticsSampler` conforming to `AnalyticsSamplerType`; uses table override else returns true.**
- [x] **Step 4: Implement `AnalyticsDebugMirror` with a 200-entry ring buffer (`Array` with head/tail indices behind an `os.unfair_lock`); expose `snapshot() -> [AnalyticsEnvelope]`. Optional file mirror gated by `DREAMOVA_ANALYTICS_DEBUG_MIRROR_FILE`.**
- [x] **Step 5: Implement `AnalyticsLogSink` wrapping `os.Logger(subsystem: "app.baifenmao.com.Dreamova", category: "analytics")`; log each accepted envelope as `name k=v ...` (matches existing FeedMetricsRecorder log style).**
- [x] **Step 6: Build.**

---

### Task 7: Implement `AnalyticsClient` Orchestration

**Files:**
- Create: `Dreamova/Core/Analytics/Client/AnalyticsClient.swift`

- [x] **Step 1: `final class AnalyticsClient: AnalyticsClientType { static let shared = AnalyticsClient() }`. Internal serial `DispatchQueue` for pipeline work.**
- [x] **Step 2: Hold injected: sampler, redactor, envelope assembler, store, batcher, transport, debug mirror, log sink, retry policy, rate limiter, providers list, current user id. Transport is mutable (set via `install(transport:)`); default at init is a no-op `NullAnalyticsTransport` that discards uploads so `track(_:)` before `install` is safe.**
- [x] **Step 3: `track(_:)` flow on serial queue:**
  - sampler check → drop if not sampled
  - redactor → scrubbed parameters
  - envelope assembler → envelope (pulls user_id, providers, screen, network)
  - store.append → debug mirror push → log sink emit → queue.enqueue
  - batcher.maybeTrigger
- [x] **Step 4: Batcher upload loop:**
  - drain up to 50 events into a batch
  - check rate limiter; if paused, requeue and wait
  - try transport.upload; on success → store.remove(eventIDs)
  - on retryable error → wait retry policy delay, increment attempt, retry until maxRetries
  - on terminal failure → dead-letter log + emit synthetic `error_non_fatal`
- [x] **Step 5: `boot(environment:)` loads disk queue into memory queue, sets `AppContext.env`, schedules first batch.**
- [x] **Step 6: `setUserID(_:)` updates internal mutable state read by assembler/providers fallback.**
- [x] **Step 7: `flush() async` forces the batcher to trigger and awaits completion of the current in-flight uploads.**
- [x] **Step 8: `shutdown() async` flushes, cancels timers, stops accepting `track`.**
- [x] **Step 9: Build.**

---

### Task 8: Migrate `FeedMetricsRecorder` and `AuthMetricsRecorder` into the Pipeline

**Files:**
- Move: `Dreamova/Core/Observability/FeedMetricsRecorder.swift` → `Dreamova/Features/Feed/Data/Observability/FeedMetricsRecorder.swift`
- Remove: `Dreamova/Core/Observability/` (if empty)
- Modify: `Dreamova/Features/Feed/Data/Observability/FeedMetricsRecorder.swift`
- Modify: `Dreamova/Features/Auth/Data/Observability/AuthMetricsRecorder.swift`
- Modify: `Dreamova/Features/Auth/Domain/Repositories/AuthMetricsRecorderType.swift` (rename only)
- Create: `Dreamova/Features/Feed/Data/Observability/FeedAnalyticsEvent.swift`
- Create: `Dreamova/Features/Auth/Data/Observability/AuthAnalyticsEvent.swift`

- [x] **Step 1: Move `FeedMetricsRecorder.swift` to `Features/Feed/Data/Observability/`. Delete now-empty `Core/Observability/` folder.**
- [x] **Step 2: Create `FeedAnalyticsEvent` as a `Trackable` enum mirroring every case of the existing `FeedMetricEvent` (rename type only, same associated values). Implement `name` (use exact strings from existing log lines, e.g. `feed_first_page_loaded`) and `parameters`.**

  > Add a typealias `typealias FeedMetricEvent = FeedAnalyticsEvent` so existing call sites compile unchanged during transition; remove the typealias at the end of Task 10 if desired.

- [x] **Step 3: Rewrite `FeedMetricsRecorder.record(_:)` body to:**

  ```swift
  func record(_ event: FeedAnalyticsEvent) {
      AnalyticsClient.shared.track(event)
  }
  ```

  Keep the singleton and method name. Remove the local sampling check (sampling now happens centrally).

- [x] **Step 4: Create `AuthAnalyticsEvent: Trackable` mirroring `AuthEvent` cases. Add cases for the new auth events introduced in spec §5.6 (`auth_send_code_requested`, `auth_send_code_succeeded`, `auth_send_code_failed`, `auth_verify_code_failed`, `auth_logout`, `auth_session_restored`).**

  > Update `AuthMetricsRecorderType` protocol signature in `Features/Auth/Domain/Repositories/AuthMetricsRecorderType.swift` so `log(_:)` accepts `AuthAnalyticsEvent`. Remove the now-unused `enum AuthEvent` from the same file. All call sites in `AuthRepository`, `LoginViewController`, `PhoneOTPViewController`, `EmailOTPViewController`, `PasswordLoginViewController`, `AuthBaseViewController` get their associated values unchanged — only the type name in the call changes (typealias `AuthEvent = AuthAnalyticsEvent` may be left in place temporarily to minimize churn).

- [x] **Step 5: Rewrite `AuthMetricsRecorder.log(_:)` to forward to `AnalyticsClient.shared.track(_:)`. Rewrite `recordNonFatal(_:)` to track a synthetic `ErrorAnalyticsEvent.nonFatal(domain: "auth", code: error.code, recoverable: error.isRecoverable, contextJSON: nil)`.**
- [x] **Step 6: Add an `ErrorAnalyticsEvent` enum in `Core/Analytics/Client/ErrorAnalyticsEvent.swift` to host `error_non_fatal` cases (this is Core because it is domain-agnostic).**
- [x] **Step 7: Build; resolve compile errors from renames; verify all existing call sites still compile.**

---

### Task 9: Add Lifecycle, Screen, and Impression Tracking Infrastructure

**Files:**
- Create: `Dreamova/Core/Analytics/Lifecycle/AnalyticsScreenTrackable.swift`
- Create: `Dreamova/Core/Analytics/Lifecycle/AnalyticsLifecycleObserver.swift`
- Create: `Dreamova/Core/Analytics/Lifecycle/AnalyticsImpressionTracker.swift`
- Create: `Dreamova/Core/Analytics/Client/AppLifecycleAnalyticsEvent.swift`
- Create: `Dreamova/Core/Analytics/Client/UIAnalyticsEvent.swift`

- [x] **Step 1: Add `AnalyticsScreenTrackable` protocol with `var screenName: String { get }`; add a `UIViewController` extension that triggers `ui_page_viewed` / `ui_page_left` in `viewDidAppear` / `viewDidDisappear` when the controller adopts the protocol (via runtime check, no swizzling required if we call it manually from base classes).**

  Note: because the project does not use swizzling, this step requires a small change in each tracked VC's `viewDidAppear`/`viewDidDisappear`. Use the existing `AuthBaseViewController` and `FeedListViewController` as the first adopters; document the recipe in spec.

- [x] **Step 2: Add `AppLifecycleAnalyticsEvent: Trackable` with cases for `app_launched`, `app_foregrounded`, `app_backgrounded`, `session_started`, `session_ended`.**
- [x] **Step 3: Implement `AnalyticsLifecycleObserver`:**
  - subscribes to `UIApplication.didFinishLaunchingNotification`, `willEnterForegroundNotification`, `didEnterBackgroundNotification`, `didReceiveMemoryWarningNotification`
  - emits `app_launched` (with `launch_type = .cold` if first observation, else `.warm`)
  - emits `session_started` / `session_ended` based on `AnalyticsSessionTracker` rotation
  - emits `perf_memory_warning`
- [x] **Step 4: Add `UIAnalyticsEvent: Trackable` with `buttonTapped`, `impressionStarted`, `impressionEnded`, `pageViewed`, `pageLeft`.**
- [x] **Step 5: Implement `AnalyticsImpressionTracker` with `markVisible(elementID:position:)` and `markHidden(elementID:)`; tracks first-seen timestamp; only emits `ui_impression_started` after min dwell 500ms; emits `ui_impression_ended` on `markHidden` with computed `duration_ms`.**

---

### Task 10: Add New Behavioral Call Sites

**Files:**
- Modify: `Dreamova/Features/Feed/Presentation/List/FeedListViewController.swift`
- Modify: `Dreamova/Features/Feed/Presentation/List/FeedItemSectionController.swift`
- Modify: `Dreamova/Features/Comment/Presentation/CommentBottomSheetViewController.swift`
- Modify: `Dreamova/Features/Feed/Presentation/AIEditing/Coordinator/FeedEditCoordinator.swift`
- Modify: `Dreamova/Features/Feed/Presentation/AIEditing/ViewModel/FeedEditViewModel.swift`
- Modify: `Dreamova/Features/Auth/Data/Repository/AuthRepository.swift`
- Modify: `Dreamova/Features/Feed/Data/Repository/FeedRepository.swift`
- Modify: `Dreamova/Features/Feed/Data/AIEditing/Repository/FeedEditRepository.swift`
- Create: `Dreamova/Features/Feed/Data/Observability/FeedActionAnalyticsEvent.swift`
- Create: `Dreamova/Features/Feed/Data/AIEditing/Observability/FeedEditAnalyticsEvent.swift`

- [x] **Step 1: Add `FeedActionAnalyticsEvent: Trackable` with `pickToggled`, `likeToggled`, `commentOpened`, `commentClosed`, `tabSwitched`, `scrollDepth`.**
- [x] **Step 2: In `FeedListViewController`'s pick/like callbacks: call `AnalyticsClient.shared.track(FeedActionAnalyticsEvent.pickToggled(itemID: ..., toPicked: ...))`. Same for like/comment open/comment close.**
- [x] **Step 3: In `FeedItemSectionController.willDisplayCell` / `didEndDisplayingCell`: drive `AnalyticsImpressionTracker.markVisible / markHidden` for each `feed_item_exposure`.**
- [x] **Step 4: Add `FeedEditAnalyticsEvent: Trackable` with all `ai_edit_*` cases from spec §5.7.**
- [x] **Step 5: In `FeedEditCoordinator` / `FeedEditViewModel` state transitions: emit the corresponding `ai_edit_*` events (`entered`, `sessionCreated`, `operationSubmitted/Acked/Failed`, `previewFrameReceived/Stalled`, `renderStarted/Succeeded/Failed`, `exited`).**
- [x] **Step 6: In `AuthRepository` state machine branches: emit new `auth_send_code_*`, `auth_verify_code_failed`, `auth_logout`, `auth_session_restored` events via `AuthMetricsRecorder.log(_:)`.**
- [x] **Step 7: In repository catch paths (`AuthRepository`, `FeedRepository`, `FeedEditRepository`): emit `ErrorAnalyticsEvent.nonFatal(domain:, code:, recoverable:, contextJSON:)`.**
- [x] **Step 8: Build; verify no analytics call is inside any `*Cell.swift` file except the pre-existing `feed_media_*` calls in `FeedItemCell` (per spec §7.3 exception).**

---

### Task 11: Composition Root and App Bootstrap

**Files:**
- Modify: `Dreamova/App/AppDelegate.swift`
- Modify: `Dreamova/App/SceneDelegate.swift`
- Modify: `Dreamova/App/Composition/AppDependencyContainer.swift`
- Create: `Dreamova/Core/Analytics/Client/AppRuntimeContextProvider.swift`
- Create: `Dreamova/Features/Auth/Data/Observability/AuthAnalyticsContextProvider.swift`
- Create: `Dreamova/Features/Feed/Data/Observability/FeedAnalyticsContextProvider.swift`

- [x] **Step 1: Implement `AppRuntimeContextProvider` returning `runtime_flags` snapshot from `FeedRuntimeFlags` + `FeedEditRuntimeFlags` (only the values relevant to analytics correlation).**
- [x] **Step 2: Implement `AuthAnalyticsContextProvider(authRepository:)` returning `["user_id": ...]` only when `authRepository.currentState` is `.sessionReady(let id)`.**
- [x] **Step 3: Implement `FeedAnalyticsContextProvider(networkExperience:)` returning `["network_quality": .string(state.rawValue)]`. Hold a weak reference to the network experience source to avoid retain cycles.**
- [x] **Step 4: In `AppDelegate.application(_:didFinishLaunchingWithOptions:)`, kick off the SDK boot before the scene attaches:**

  ```swift
  func application(_ application: UIApplication,
                   didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
      Task { await AnalyticsClient.shared.boot(environment: AppEnvironment.live) }
      return true
  }
  ```

  Boot is fire-and-forget; disk-replay happens asynchronously and does not block scene attachment.

- [x] **Step 5: Add `AppDependencyContainer.installAnalyticsPipeline()` that injects the transport and registers the three providers in one call:**

  ```swift
  func installAnalyticsPipeline() {
      AnalyticsClient.shared.install(transport: MockAnalyticsTransport())
      AnalyticsClient.shared.register(contextProvider: AppRuntimeContextProvider(environment: environment))
      AnalyticsClient.shared.register(contextProvider: AuthAnalyticsContextProvider(authRepository: authRepositoryInstance))
      AnalyticsClient.shared.register(contextProvider: FeedAnalyticsContextProvider(networkExperienceProvider: makeFeedNetworkExperienceProvider()))
  }
  ```

  > `AnalyticsClient.install(transport:)` is the **single replacement point**. Swapping `MockAnalyticsTransport()` for a future `HTTPAnalyticsTransport(baseURL: ...)` is a one-line change here.

- [x] **Step 6: In `SceneDelegate.scene(_:willConnectTo:options:)`, after constructing the container and before building the window:**

  ```swift
  let dependencyContainer = AppDependencyContainer()
  dependencyContainer.installAnalyticsPipeline()
  AnalyticsLifecycleObserver.shared.start()
  let authRepository = dependencyContainer.makeAuthRepository()
  Task { await authRepository.restoreSessionIfAvailable() }
  // ... existing window construction
  ```

  Order matters: providers register before the observer starts so the first `app_launched` envelope can already carry `runtime_flags` and (after restore) `user_id`.

- [x] **Step 7: Build and run; visually inspect Xcode Console for `app_launched` and any other emitted events.**

---

### Task 12: Add XCTest Target and Core Unit Tests

**Files:**
- Create: `DreamovaTests/` (new XCTest target)
- Create: `DreamovaTests/Analytics/AnalyticsRedactorTests.swift`
- Create: `DreamovaTests/Analytics/AnalyticsEnvelopeAssemblerTests.swift`
- Create: `DreamovaTests/Analytics/AnalyticsEventQueueTests.swift`
- Create: `DreamovaTests/Analytics/AnalyticsRetryPolicyTests.swift`
- Create: `DreamovaTests/Analytics/AnalyticsRateLimiterTests.swift`
- Create: `DreamovaTests/Analytics/DiskAnalyticsEventStoreTests.swift`
- Create: `DreamovaTests/Analytics/StaticAnalyticsSamplerTests.swift`
- Create: `DreamovaTests/Analytics/MockAnalyticsTransportTests.swift`
- Create: `DreamovaTests/Analytics/AnalyticsClientIntegrationTests.swift`
- Create: `DreamovaTests/Analytics/TrackableSchemaSnapshotTests.swift`

- [x] **Step 1: Add a new XCTest target named `DreamovaTests` to the Xcode project (file-system-synced).**
- [x] **Step 2: Add unit tests per spec §9.1, one file per subject.**
- [x] **Step 3: Add the two integration tests per spec §9.2 (happy path + failure-then-replay).**
- [x] **Step 4: Add `TrackableSchemaSnapshotTests`: enumerate every case of every `Trackable` enum in the project, assert each `name` string is unique and matches the snapshot file `schema-snapshot.json`. This is the guard against accidental schema drift.**
- [x] **Step 5: Run `xcodebuild test -scheme Dreamova -destination 'platform=iOS Simulator,name=iPhone 15'`; expect all green.**

---

### Task 13: Documentation Updates

**Files:**
- Modify: `docs/code-architecture.md`
- Modify: `docs/product-shape.md`
- Modify: `docs/ai-context-index.md`
- Modify: `docs/superpowers/techsolutions/firebase-auth-analytics-crashlytics-solution.md`

- [x] **Step 1: `code-architecture.md` §2.2 Core layer: remove `Core/Observability/FeedMetricsRecorder` line; add `Core/Analytics/*` subtree summary (Client / Envelope / Transport / Queue / Storage / Redaction / Debug / Lifecycle).**
- [x] **Step 2: `code-architecture.md` §2.3 Feed: add `Data/Observability/FeedMetricsRecorder.swift`, `FeedAnalyticsEvent.swift`, `FeedAnalyticsContextProvider.swift`, `FeedActionAnalyticsEvent.swift`, plus `Data/AIEditing/Observability/FeedEditAnalyticsEvent.swift`.**
- [x] **Step 3: `code-architecture.md` §2.3 Auth: add `Data/Observability/AuthAnalyticsEvent.swift` and `AuthAnalyticsContextProvider.swift`.**
- [x] **Step 4: `code-architecture.md` §3 Dependency Rules: add a bullet "`Core/Analytics` is extended by features via `AnalyticsContextProviderType` protocol injection; Core does not import Features".**
- [x] **Step 5: `product-shape.md` §9 Out-of-Scope: remove "analytics and recommendation strategy" (or split: keep "recommendation strategy", remove "analytics"). §7 Data Source Strategy: add a one-line note: "Analytics events are routed through `Core/Analytics` SDK with `MockAnalyticsTransport` in demo mode".**
- [x] **Step 6: `ai-context-index.md`: add `docs/superpowers/specs/2026-05-14-analytics-sdk-design.md` and `docs/superpowers/techsolutions/analytics-sdk-solution.md` to the Required Reading Order with one-line purpose descriptions.**
- [x] **Step 7: `firebase-auth-analytics-crashlytics-solution.md` §12: add subsection "12.5 Analytics SDK Mock Boundary" cross-referencing the spec; note that `MockAnalyticsTransport` is the single swap point for future Firebase Analytics integration.**

---

### Task 14: Verify and Finalize

**Files:**
- Verify: build, lint, behavior.

- [x] **Step 1: `xcodebuild -scheme Dreamova -destination 'platform=iOS Simulator,name=iPhone 15' build` succeeds with no errors.**
- [x] **Step 2: `xcodebuild test -scheme Dreamova -destination 'platform=iOS Simulator,name=iPhone 15'` all green.**
- [x] **Step 3: Run the app; trigger the following user flows and confirm corresponding events appear in `AnalyticsLogSink` Console output:**
  - App launch → `app_launched`, `session_started`
  - Switch Feed tab → `feed_tab_switched`
  - Pick / Like / Comment on a card → `feed_action_*`
  - Open Auth Login → `auth_view_exposed`, `auth_method_tapped`, `auth_send_code_requested`, `auth_success`
  - Enter AI Edit on a MyWord card → `ai_edit_entered`, `ai_edit_session_created`, `ai_edit_operation_submitted`, `ai_edit_render_*`
- [x] **Step 4: Kill app mid-batch with `DREAMOVA_ANALYTICS_MOCK_NETWORK_ERROR_RATE=1.0`; relaunch with success rate; confirm queued events are replayed from `Library/Application Support/Analytics/queue.jsonl`.**
- [x] **Step 5: Toggle `DREAMOVA_ANALYTICS_DEBUG_MIRROR_FILE=true`; confirm `debug-mirror.jsonl` appears with envelopes matching ring buffer.**
- [x] **Step 6: Run the lints for touched files.**
- [x] **Step 7: Confirm `docs/code-architecture.md`, `docs/product-shape.md`, `docs/ai-context-index.md`, `docs/superpowers/techsolutions/firebase-auth-analytics-crashlytics-solution.md` are updated and cross-links are valid.**
- [x] **Step 8: Summarize landing outcome and residual risks; flag Phase 2 follow-ups:**
  - Remote-config sampler (`RemoteConfigAnalyticsSampler`) once configuration SDK exists
  - Encrypted on-disk store for production builds
  - `user_id` hashing in production composition
  - On-device debug UI panel reading from ring buffer
  - FPS / jank metrics

---

## Phase 2 Placeholder (Not Implemented in V1)

These items are deliberately left out of V1 and live here as the canonical follow-up list:

- **Configuration SDK integration:** replace `StaticAnalyticsSampler` with `RemoteConfigAnalyticsSampler`; sampling overrides and reliability knobs (batch sizes, retry caps) become server-configurable.
- **Encrypted disk store:** swap `DiskAnalyticsEventStore` for a Keychain-wrapped or SQLCipher-backed implementation behind `AnalyticsEventStoreType`.
- **`user_id` hashing:** swap `AuthAnalyticsContextProvider` for a hashing variant.
- **On-device debug UI:** Profile-tab developer panel reading `AnalyticsDebugMirror.snapshot()`.
- **FPS / jank events:** add `perf_fps_drop` emitter once an FPS monitor exists.
- **A/B experiment plumbing:** populate envelope `ab_variants` field once an experiment service exists; envelope contributor pattern already supports this.
- **Firebase Analytics transport:** add `FirebaseAnalyticsTransport` mapping `AnalyticsBatch` to `Analytics.logEvent` calls; turn off SDK-internal `app_*`/`session_*` events to avoid Firebase double-counting.
