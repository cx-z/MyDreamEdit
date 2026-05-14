# Dreamova Analytics SDK Design

## 1. Goal and Scope

Introduce a unified analytics SDK that monitors product and engineering data across the Dreamova app while keeping the demo working without a real backend.

Target capabilities:
- one ingestion pipeline for behavioral, lifecycle, performance, business, and non-fatal-error events
- production-like contract (envelope + batch + retry + persistence) so swapping the mock for a real backend is a composition-root change
- absorb the two existing recorders (`FeedMetricsRecorder`, `AuthMetricsRecorder`) without changing their call sites
- privacy-strict envelope: PII never leaves the device

Out of scope:
- real network upload (mock transport only)
- crash reporting (Crashlytics-style); non-fatal errors are emitted as events but fatal crashes stay out
- remote config / sampling delivery (V1 uses a static table; remote config integration is Phase 2)
- on-device debug UI panel (the ring buffer and optional JSONL mirror are the V1 inspection surface)

## 2. Design Principles

1. **Mock boundary stays at one file.** `MockAnalyticsTransport` is the only swap point. Queue, persistence, retry, envelope, redaction, sampling, and lifecycle observation are real implementations.
2. **Core stays Core.** The SDK lives under `Core/Analytics/*` and never imports `Features/*`. Cross-domain context (user ID, network quality) flows in via injected `AnalyticsContextProviderType` implementations.
3. **Type safety at domain, not at core.** Domain events conform to a small `Trackable` protocol; core transports `(name, parameters)`. This keeps domain-level compile-time safety while letting the core remain feature-agnostic and trivially mappable to any third-party Analytics SDK (Firebase, Mixpanel, Amplitude).
4. **Schema-first.** Every event carries a `schema_version`. Adding fields is backward compatible; renaming/removing requires bumping the version.
5. **Privacy strict.** Only fields declared by the domain event are emitted; PII patterns (email, phone, JWT, raw token) are scrubbed by `AnalyticsRedactor`.
6. **Backpressure must never reach the UI.** `track(_:)` is a synchronous, non-blocking enqueue; all pipeline work happens off the main thread.

## 3. Module Layout

### 3.1 New under `Core/Analytics/*`

```text
Dreamova/
  Core/
    Analytics/
      Client/
        AnalyticsClient.swift                    // shared facade + DI entry
        AnalyticsClientType.swift                // protocol for tests/swaps
        Trackable.swift                          // domain event protocol
        AnalyticsValue.swift                     // controlled parameter values
        AnalyticsContextProviderType.swift       // cross-domain envelope contributor
        AnalyticsSamplerType.swift
        StaticAnalyticsSampler.swift             // V1 static table
        AnalyticsSamplingTable.swift             // constant overrides per event name
      Envelope/
        AnalyticsEnvelope.swift                  // serialized payload struct
        AnalyticsEnvelopeAssembler.swift
        AnalyticsDeviceContext.swift             // IDFV / OS / locale / timezone / model
        AnalyticsAppContext.swift                // bundle / version / build / env
        AnalyticsSessionTracker.swift            // 30-min foreground-gap session boundary
      Transport/
        AnalyticsTransportType.swift
        AnalyticsTransportError.swift
        MockAnalyticsTransport.swift             // single mock boundary
        AnalyticsBatch.swift
      Queue/
        AnalyticsEventQueue.swift                // memory queue + trigger conditions
        AnalyticsRetryPolicy.swift               // exponential backoff + Retry-After
        AnalyticsRateLimiter.swift               // 60s/5fail -> pause 30s
        AnalyticsBatcher.swift                   // assembles batches up to 50/batch
      Storage/
        AnalyticsEventStoreType.swift
        DiskAnalyticsEventStore.swift            // JSONL append store
      Redaction/
        AnalyticsRedactor.swift                  // whitelist + PII regex gate
      Debug/
        AnalyticsDebugMirror.swift               // ring buffer + optional JSONL mirror
        AnalyticsLogSink.swift                   // os.Logger sink, on by default
      Lifecycle/
        AnalyticsLifecycleObserver.swift         // UIApplication notification bridge
        AnalyticsScreenTracker.swift             // screen_name / referrer_screen
        AnalyticsScreenTrackable.swift           // opt-in protocol for UIViewControllers
        AnalyticsImpressionTracker.swift         // dwell-based exposure helper
```

### 3.2 New under `Features/*` (per domain)

```text
Features/
  Feed/Data/Observability/
    FeedAnalyticsEvent.swift                     // Trackable enum (evolves from FeedMetricEvent)
    FeedAnalyticsContextProvider.swift           // contributes network_quality
    FeedMetricsRecorder.swift                    // MOVED FROM Core/Observability/
  Auth/Data/Observability/
    AuthAnalyticsEvent.swift                     // Trackable enum (evolves from AuthEvent)
    AuthAnalyticsContextProvider.swift           // contributes user_id post sessionReady
    AuthMetricsRecorder.swift                    // already under Features/Auth; no move
  Feed/Data/AIEditing/Observability/
    FeedEditAnalyticsEvent.swift                 // new
  Profile/Data/Observability/                    // (created if any profile-level events emerge)
```

### 3.3 Removed / Moved

- `Core/Observability/FeedMetricsRecorder.swift` moves to `Features/Feed/Data/Observability/FeedMetricsRecorder.swift`.
- `Core/Observability/` directory is removed if empty after the move.
- `docs/code-architecture.md` section 2.2 Core layer drops `Core/Observability/...`; section 2.3 Feed and 2.3 Auth get `Data/Observability/...` lines.

## 4. Public API

### 4.1 Core types

```swift
public enum AnalyticsValue: Codable, Sendable {
    case string(String)
    case int(Int64)
    case double(Double)
    case bool(Bool)
}

public protocol Trackable {
    var name: String { get }
    var parameters: [String: AnalyticsValue] { get }
}

public protocol AnalyticsContextProviderType {
    func currentContext() -> [String: AnalyticsValue]
}

public protocol AnalyticsSamplerType {
    func shouldSample(eventName: String) -> Bool
}

public protocol AnalyticsClientType {
    func boot(environment: AppEnvironment) async
    func install(transport: AnalyticsTransportType)
    func track(_ event: Trackable)
    func setUserID(_ id: String?)
    func register(contextProvider: AnalyticsContextProviderType)
    func flush() async
    func shutdown() async
}
```

### 4.2 Domain event style (example)

```swift
enum FeedAnalyticsEvent: Trackable {
    case firstPageLoaded(tab: String, requestID: String, durationMs: Int, itemCount: Int, fromCache: Bool)
    case mediaVideoFirstFrame(itemID: String, durationMs: Int, succeeded: Bool, reason: String?)

    var name: String {
        switch self {
        case .firstPageLoaded:       return "feed_first_page_loaded"
        case .mediaVideoFirstFrame:  return "feed_media_video_first_frame"
        }
    }

    var parameters: [String: AnalyticsValue] { /* maps associated values */ }
}
```

### 4.3 Composition root wiring

```swift
// In AppDependencyContainer.installAnalyticsPipeline()
AnalyticsClient.shared.install(transport: MockAnalyticsTransport())  // single replacement point
AnalyticsClient.shared.register(contextProvider: AppRuntimeContextProvider(environment: environment))
AnalyticsClient.shared.register(contextProvider: AuthAnalyticsContextProvider(authRepository: authRepositoryInstance))
AnalyticsClient.shared.register(contextProvider: FeedAnalyticsContextProvider(networkExperience: ...))
```

## 5. Event Schema V1

Naming rule: `<domain>_<subject>_<verb_past_tense>`, snake_case. Envelope fields are auto-attached and not listed per event.

### 5.1 Envelope (every event)

> **JSON encoding rule.** The envelope's on-disk and on-the-wire keys are exactly the snake_case names below. The implementation pins these via an explicit `CodingKeys` enum on `AnalyticsEnvelope` and **does not** rely on `JSONEncoder.keyEncodingStrategy = .convertToSnakeCase`. Reason: the automatic snake-case strategy is not roundtrip-stable for properties whose names contain ALL-CAPS abbreviations — `eventID` encodes to `event_id` but the matching `.convertFromSnakeCase` decodes `event_id` to `eventId`, not `eventID`, which silently breaks disk replay. Adding a new envelope field therefore requires adding it to the struct **and** to the `CodingKeys`.

| Field | Source |
| --- | --- |
| `event_name` | from `Trackable.name` |
| `event_ts_ms` | wall-clock at enqueue |
| `event_id` | uuid v4 |
| `schema_version` | constant, currently `1` |
| `sdk_version` | constant |
| `session_id` | from `AnalyticsSessionTracker` (30-min foreground-gap boundary) |
| `device_id` | IDFV |
| `user_id` | optional, contributed by `AuthAnalyticsContextProvider` after `sessionReady` |
| `app_version`, `app_build`, `bundle_id`, `env` | `AnalyticsAppContext` |
| `os`, `os_version`, `device_model`, `locale`, `timezone` | `AnalyticsDeviceContext` |
| `network_type` | from `NWPathMonitor` snapshot |
| `network_quality` | contributed by `FeedAnalyticsContextProvider` (`healthy` / `weak` / `serviceRateLimited` / `mediaDegraded` / `offline` / `serviceUnavailable`) |
| `screen_name`, `referrer_screen` | `AnalyticsScreenTracker` |
| `ab_variants` | reserved; empty in V1 |
| `runtime_flags` | optional snapshot of selected flags for debug correlation |

### 5.2 UI / behavior (domain: `ui`)

| Event | Parameters |
| --- | --- |
| `ui_button_tapped` | `element_id` |
| `ui_impression_started` | `element_id`, `position?` |
| `ui_impression_ended` | `element_id`, `duration_ms` |
| `ui_page_viewed` | `duration_since_launch_ms?` |
| `ui_page_left` | `dwell_ms` |

### 5.3 App lifecycle (domain: `app` / `session`)

| Event | Parameters |
| --- | --- |
| `app_launched` | `launch_type` (`cold`/`warm`), `launch_to_first_render_ms` |
| `app_foregrounded` | `background_duration_ms` |
| `app_backgrounded` | `foreground_duration_ms` |
| `session_started` | (just envelope `session_id`) |
| `session_ended` | `duration_ms`, `event_count` |

### 5.4 Feed experience (domain: `feed`, absorbs current `FeedMetricEvent`)

| Event | Parameters |
| --- | --- |
| `feed_first_page_loaded` | `tab`, `request_id`, `duration_ms`, `item_count`, `from_cache` |
| `feed_first_page_cache_hydrated` | `tab`, `item_count`, `cache_age_ms` |
| `feed_load_more_completed` | `tab`, `request_id`, `duration_ms`, `item_count` |
| `feed_request_retried` | `request_id`, `reason`, `attempt`, `delay_ms` |
| `feed_request_dropped` | `request_id`, `reason` |
| `feed_media_image_loaded` | `item_id`, `duration_ms`, `succeeded` |
| `feed_media_video_started` | `item_id` |
| `feed_media_video_first_frame` | `item_id`, `duration_ms`, `succeeded`, `reason?` |
| `feed_tab_switched` | `from_tab`, `to_tab` |
| `feed_item_exposure` | `item_id`, `tab`, `position`, `dwell_ms` |
| `feed_scroll_depth` | `tab`, `max_position`, `session_scroll_count` |

### 5.5 Feed actions (domain: `feed_action`)

| Event | Parameters |
| --- | --- |
| `feed_action_pick_toggled` | `item_id`, `to_picked` |
| `feed_action_like_toggled` | `item_id`, `to_liked`, `like_count_after` |
| `feed_action_comment_opened` | `item_id` |
| `feed_action_comment_closed` | `item_id`, `dwell_ms`, `viewed_count`, `did_compose` |

### 5.6 Auth funnel (domain: `auth`, absorbs current `AuthEvent`)

| Event | Parameters |
| --- | --- |
| `auth_view_exposed` | — |
| `auth_method_tapped` | `method` |
| `auth_start` | `method` |
| `auth_send_code_requested` | `method` |
| `auth_send_code_succeeded` | `method` |
| `auth_send_code_failed` | `method`, `reason_code` |
| `auth_verify_code_failed` | `method`, `reason_code` |
| `auth_success` | `method`, `is_new_user`, `duration_ms` |
| `auth_fail` | `method`, `reason_code`, `stage` (`provider`/`firebase`/`exchange`) |
| `auth_logout` | `trigger` (`user`/`expired`) |
| `auth_session_restored` | `age_days` |

### 5.7 AI editing (domain: `ai_edit`)

| Event | Parameters |
| --- | --- |
| `ai_edit_entered` | `item_id` |
| `ai_edit_session_created` | `item_id`, `duration_ms`, `succeeded`, `reason?` |
| `ai_edit_operation_submitted` | `session_id`, `op_type`, `expected_version` |
| `ai_edit_operation_acked` | `session_id`, `op_type`, `version`, `duration_ms` |
| `ai_edit_operation_failed` | `session_id`, `op_type`, `reason_code` |
| `ai_edit_preview_frame_received` | `session_id`, `version`, `latency_ms` |
| `ai_edit_preview_stalled` | `session_id`, `version` |
| `ai_edit_render_started` | `session_id`, `target_version` |
| `ai_edit_render_succeeded` | `session_id`, `job_id`, `duration_ms`, `poll_count` |
| `ai_edit_render_failed` | `session_id`, `job_id`, `reason_code`, `poll_count` |
| `ai_edit_exited` | `session_id`, `dwell_ms`, `op_count`, `did_render` |

### 5.8 Performance supplement (domain: `perf`)

| Event | Parameters |
| --- | --- |
| `perf_memory_warning` | `level` (`UIApplication` memory warning) |
| `perf_fps_drop` | `min_fps`, `window_ms` (optional; Phase 2 if FPS monitor lands) |

`screen_name` is attached automatically by the envelope; no need to duplicate it in parameters.

### 5.9 Non-fatal errors (domain: `error`)

| Event | Parameters |
| --- | --- |
| `error_non_fatal` | `domain` (`auth`/`feed`/`ai_edit`/`analytics`/...), `code`, `recoverable`, `context_json?` |

`context_json` is opt-in and only passes through `AnalyticsRedactor`. Raw tokens, emails, phone numbers are stripped.

### 5.10 Funnels (derived, no extra event needed)

Funnels are computed at the analytics backend by joining base events on `session_id` / `device_id`:

- Auth: `auth_view_exposed` → `auth_method_tapped` → `auth_start` → `auth_success`
- Engagement: `feed_item_exposure` → `feed_action_pick_toggled` / `feed_action_like_toggled` / `feed_action_comment_opened`
- AI editing: `ai_edit_entered` → `ai_edit_operation_submitted` → `ai_edit_render_started` → `ai_edit_render_succeeded`
- Retention: `app_launched` grouped by `device_id` across days

## 6. Pipeline, Mock Boundary, and Reliability

### 6.1 Data flow

```text
caller -> AnalyticsClient.track(event)
       -> Sampler                   per-name probability gate
       -> Redactor                  schema whitelist + PII scrubbing
       -> EnvelopeAssembler         attach context + ids + timestamps
       -> AnalyticsEventQueue       append in-memory
       -> DiskAnalyticsEventStore   append-only JSONL line
       -> Batcher                   triggers on N=20 / T=5s / fg-bg transition / flush()
       -> AnalyticsTransportType    upload
              success     -> compact queue and disk
              rateLimited -> wait Retry-After or backoff, then retry
              network/5xx -> RetryPolicy (exp backoff, jitter ±20%, max 6, cap 30s)
              4xx         -> drop, emit error_non_fatal(domain=analytics)
              >max retries-> dead letter (kept in-memory log, not retried)
       -> DebugMirror               ring buffer (+ optional JSONL mirror)
       -> AnalyticsLogSink          os.Logger (on by default)
```

`track(_:)` is non-blocking and returns synchronously after enqueueing onto a serial dispatch queue.

### 6.2 Transport contract (mock boundary)

```swift
struct AnalyticsBatch: Codable, Sendable {
    let batchID: String
    let createdAt: Date
    let events: [AnalyticsEnvelope]
}

enum AnalyticsTransportError: Error {
    case network
    case rateLimited(retryAfter: TimeInterval?)
    case serverFailure(code: Int)
    case clientFailure(code: Int)
}

protocol AnalyticsTransportType {
    func upload(_ batch: AnalyticsBatch) async throws
}
```

`MockAnalyticsTransport` is the only mock file. It composes the same `MockIOBehavior` already used elsewhere (`Core/Networking/Mock/MockIOBehavior.swift`) to simulate latency, network failure, rate limiting, and server failure. It does not perform any real I/O.

### 6.3 Reliability defaults

| Knob | V1 default | Notes |
| --- | --- | --- |
| Batch by count | 20 events | |
| Batch by time | 5 seconds | |
| Batch on lifecycle | foreground/background transitions | |
| Max events per batch | 50 (split otherwise) | |
| Retry backoff | `500ms * 2^attempt` + jitter ±20%, cap 30s | |
| `Retry-After` | overrides backoff when present | |
| Max retries | 6 | beyond → dead letter |
| Rate limiter | 5 failures within 60s pauses uploads for 30s | |
| Disk cap | 10,000 events | FIFO eviction emits `error_non_fatal(code=queue_overflow)` |
| Flush on background | yes, on `applicationDidEnterBackground` with `beginBackgroundTask`, up to 800ms | best-effort upload; remaining stays on disk |

### 6.4 Sampling

`StaticAnalyticsSampler` reads `AnalyticsSamplingTable` (a Swift constant) mapping event names to probabilities. Defaults are 1.0; high-volume names override:

```swift
static let overrides: [String: Double] = [
    "feed_item_exposure": 0.5,
    "ai_edit_preview_frame_received": 0.3
]
```

> Sampling rate must move to remote config once a config SDK exists. `RemoteConfigAnalyticsSampler` is a placeholder name; do not implement in V1. Swap point is `AppDependencyContainer`.

### 6.5 Persistence

- Format: JSON Lines, one envelope per line, append-only.
- Path: `Library/Application Support/Analytics/queue.jsonl` (not `Caches/`, because the OS may purge `Caches/` under storage pressure and queued events must survive across launches).
- All envelopes on disk are post-redaction.
- Write timing: each event is appended before the batch upload attempt.
- Compaction: on successful upload, the store rewrites the file with remaining unsent events.
- Boot replay: `AnalyticsClient.boot(environment:)` reads the file and enqueues unsent events into memory.
- Encryption: not required at demo stage (data is already redacted). The interface `AnalyticsEventStoreType` stays so a Keychain-or-SQLCipher store can replace it later.

### 6.6 Debug mirror

- Ring buffer of the most recent 200 envelopes (atomic snapshot read).
- Optional file mirror at `Library/Application Support/Analytics/debug-mirror.jsonl`, gated by `DREAMOVA_ANALYTICS_DEBUG_MIRROR_FILE` (default `false`).
- Mirror is fed **after** redaction and sampling, so it reflects what will actually be uploaded.
- `AnalyticsLogSink` is a separate side-channel writing through `os.Logger`, on by default for Xcode console visibility. Existing recorder log lines remain visible after absorption.

## 7. Migration of Existing Recorders

### 7.1 File moves and renames

| Before | After |
| --- | --- |
| `Core/Observability/FeedMetricsRecorder.swift` | `Features/Feed/Data/Observability/FeedMetricsRecorder.swift` |
| `Core/Observability/` (directory) | removed if empty |
| `enum FeedMetricEvent` | `enum FeedAnalyticsEvent: Trackable` (renamed; same cases) |
| `enum AuthEvent` | `enum AuthAnalyticsEvent: Trackable` (renamed; same cases) |
| `protocol AuthMetricsRecorderType` | kept as-is, signature stable |

### 7.2 Behavior preservation

- `FeedMetricsRecorder.shared.record(_:)` continues to exist; its body becomes a one-line forward to `AnalyticsClient.shared.track(...)`.
- `AuthMetricsRecorder.shared.log(_:)` and `recordNonFatal(_:)` continue to exist; `recordNonFatal` maps to `error_non_fatal` event.
- All existing call sites compile without changes (only `FeedMetricEvent` name change is internal; the recorder facade hides it).
- `os.Logger` output stays observable in Xcode Console because the SDK keeps `AnalyticsLogSink` on by default.

### 7.3 New call sites

Call sites for events introduced in §5 are added at the upper-orchestration layer only:

| Event group | Owner |
| --- | --- |
| `app_*`, `session_*` | `AnalyticsLifecycleObserver` started from `AppDelegate` |
| `ui_page_viewed`, `ui_page_left` | view controllers that adopt `AnalyticsScreenTrackable` (no swizzling) |
| `ui_impression_*` | `AnalyticsImpressionTracker` driven by `willDisplayCell` / `didEndDisplayingCell` in section controllers |
| `feed_action_*` | `FeedListViewController` (pick/like) and `CommentBottomSheetViewController` (comment) |
| `ai_edit_*` | `FeedEditCoordinator` and `FeedEditViewModel` state transitions |
| Auth additions | `AuthRepository` state machine branches |
| `error_non_fatal` | `AuthRepository`, `FeedRepository`, `FeedEditRepository` catch paths |

**Constraint (call-site rule):**

- Behavioral and business events (`ui_*`, `feed_action_*`, `ai_edit_*`, `auth_*`, `feed_tab_switched`, `feed_scroll_depth`, `feed_item_exposure`) must be emitted at section controller, coordinator, repository, or composition-root level. Cells emit callbacks; upper layers translate them into analytics events.
- Pre-existing media performance events (`feed_media_image_loaded`, `feed_media_video_started`, `feed_media_video_first_frame`) are emitted from `FeedItemCell` because they observe in-cell AVPlayer / Nuke callbacks. They keep their current call sites and flow through `FeedMetricsRecorder` (now a thin facade over the new pipeline). No semantic change.

This split avoids reuse pollution and duplicate fires for behavioral events while not forcing an artificial detour for cell-local media observations.

### 7.4 Boot order

```text
1. AnalyticsClient.shared.boot(environment:)          // load disk queue, prepare sinks
2. AppDependencyContainer constructed
3. container.installAnalyticsContextProviders()       // Auth + Feed + AppRuntime providers
4. AnalyticsLifecycleObserver.shared.start()          // app_launched / session_started
5. SceneDelegate builds the root window
```

`AnalyticsLifecycleObserver` starts after providers register so that `app_launched` already carries `user_id` if `AuthRepository.restoreSessionIfAvailable()` recovered a session.

## 8. Privacy and Redaction

- Schema whitelist is generated from each `Trackable` enum's declared parameter map; unknown keys are dropped before envelope assembly.
- Value-level scrubber runs regexes for email, E.164 phone, JWT (`eyJ\w*\.\w*\.\w*`), and `Bearer ...`. Matches are replaced with `__redacted__`.
- `context_json` on `error_non_fatal` runs through both gates.
- `user_id` is **not hashed** at demo stage to keep debugging simple. Production deployment switches `AuthAnalyticsContextProvider` to a hashing implementation; this is a one-line composition-root change.
- IDFA is **never** read. Only IDFV.

## 9. Testing Strategy

### 9.0 Test harness layout (V1)

V1 ships unit tests as a headless Swift Package (`Package.swift` + `Tests/DreamovaAnalyticsCoreTests/`). The package compiles every analytics file that is not UIKit-bound and exposes them as `DreamovaAnalyticsCore` so the test target can `@testable import` them. Run with `swift test` from the repo root; no iOS simulator or `xcodebuild` involvement, so the loop also works on machines where the Xcode toolchain is currently broken. UIKit-bound files (`AnalyticsLifecycleObserver`, `AnalyticsScreenTrackable`, `AnalyticsDeviceContext`, `AnalyticsBatcher`, `AnalyticsSessionTracker`) plus the two files that transitively depend on them (`AnalyticsClient`, `AnalyticsEnvelopeAssembler`) are excluded; their integration tests are deferred to a future XCTest bundle inside `Dreamova.xcodeproj`.

### 9.1 Unit tests

| Subject | Key cases |
| --- | --- |
| `AnalyticsRedactor` | drops unknown keys; scrubs PII regex hits; recurses into nested dictionaries |
| `AnalyticsEnvelopeAssembler` | required fields present; `session_id` rolls on 30-min foreground gap; `user_id` only when provider supplies it |
| `AnalyticsEventQueue` | each of the four batch triggers is independently reproducible |
| `AnalyticsRetryPolicy` | backoff sequence correct; `Retry-After` overrides; 6 retries then dead letter; jitter within ±20% |
| `AnalyticsRateLimiter` | 5 failures in 60s pause for 30s; resumes after |
| `DiskAnalyticsEventStore` | append-on-enqueue, readable on boot; 10k FIFO eviction emits `queue_overflow` |
| `StaticAnalyticsSampler` | overridden names sample at expected probability (statistical); non-overridden names always pass |
| `MockAnalyticsTransport` | injected behaviors translate to typed `AnalyticsTransportError` |
| Each `Trackable` enum | `name` strings are unique within the project; `parameters` contains no PII; snapshot test pins names |

### 9.2 Integration tests

1. **Happy path end-to-end.** With `MockAnalyticsTransport(behavior: .success)`, `track` 25 events; assert one batch of 20 sent at N trigger and one batch of 5 sent at the next 5s trigger; disk queue empty afterwards.
2. **Failure then replay.** Inject failures, `track` 30 events; disk queue retains them; swap to success transport; call `boot()` to simulate relaunch; assert all events upload and ring buffer matches.

### 9.3 Smoke tests

- Concurrency: 100 tasks each enqueueing 100 events, total uploaded count equals 10,000.
- App resign-active flush: events emitted within 800ms of background still upload best-effort; remainder stays on disk.

### 9.4 Not in V1

- Throughput / memory SLO.
- Long-running soak.
- Real network upload.

## 10. Integration Points with Existing Code

| Touchpoint | Change |
| --- | --- |
| `AppDelegate` | call `AnalyticsClient.shared.boot(environment:)` before scene setup |
| `SceneDelegate` | no change |
| `AppDependencyContainer` | construct `AnalyticsClient`, wire `MockAnalyticsTransport`, register three `AnalyticsContextProviderType` instances |
| `MainTabBarController` | no change |
| `FeedListViewController` | invoke `FeedAnalytics.actionPickToggled / actionLikeToggled / commentOpened` |
| `FeedItemSectionController` | drive `AnalyticsImpressionTracker` via `willDisplay` / `didEndDisplaying` |
| `FeedItemCell` | keeps existing `feed_media_*` recorder calls (exception per §7.3); does not add new behavioral analytics calls |
| `CommentBottomSheetViewController` | emit `feed_action_comment_closed` on `viewWillDisappear` |
| `AuthRepository` | emit added auth events on state transitions |
| `FeedEditCoordinator` / `FeedEditViewModel` | emit `ai_edit_*` events |
| `FeedRepository`, `FeedEditRepository`, `AuthRepository` | emit `error_non_fatal` on catch paths |

## 11. Acceptance Checklist

- [ ] All existing `FeedMetricsRecorder.shared.record(...)` and `AuthMetricsRecorder.shared.log(...)` call sites compile unchanged and continue to emit equivalent content to Xcode Console.
- [ ] `FeedMetricsRecorder.swift` is under `Features/Feed/Data/Observability/`; `Core/Observability/` is empty and removed.
- [ ] `docs/code-architecture.md` reflects the move and the new `Core/Analytics/*` tree.
- [ ] `docs/product-shape.md` section 9 (Out-of-Scope) removes "analytics and recommendation strategy" (analytics part) and section 7 adds a one-line mention of the analytics SDK.
- [ ] `docs/ai-context-index.md` references this spec.
- [ ] V1 schema events from §5 are all callable and visible in the ring buffer when triggered.
- [ ] Boot replay: events queued before app kill are uploaded on next launch.
- [ ] With injected mock failure rate, the UI remains unblocked and no event is silently lost (either uploaded eventually or visible in the dead-letter log).
- [ ] Redactor strips email, phone, JWT, and Bearer-token forms in `context_json`.
- [ ] Swap of `MockAnalyticsTransport` to a future `HTTPAnalyticsTransport` requires changes only inside `AppDependencyContainer` (verified by inspection).
- [ ] `firebase-auth-analytics-crashlytics-solution.md` section 12 gains an "Analytics mock boundary" subsection cross-linking to this spec.

## 12. Future Work (out of V1)

- Remote-config-driven sampling table (`RemoteConfigAnalyticsSampler`) once a configuration SDK is introduced.
- Encrypted on-disk queue (Keychain-wrapped key + SQLCipher or equivalent) for production builds.
- Hashing `user_id` at the contributor layer for production builds.
- On-device debug UI panel reading from the ring buffer.
- Crashlytics-style fatal crash bridge (separate concern; non-fatals already covered).
- FPS / scrolling jank metrics under `perf_*`.
- A/B variant assignment plumbing once experimentation infra exists; `ab_variants` envelope field is reserved.

## 13. Risks and Mitigations

- **Risk:** event volume from `feed_item_exposure` overwhelms the queue in a long feed session.
  - **Mitigation:** sampling table sets it to `0.5`; impression tracker requires a minimum dwell threshold before firing.
- **Risk:** disk write on every `track` adds latency.
  - **Mitigation:** writes happen on the serial pipeline queue, not the main thread; `track(_:)` returns after memory enqueue. If write IO ever becomes a bottleneck, the store interface allows swapping to a batched-write SQLite implementation without business changes.
- **Risk:** misuse from cells / views emits duplicate events.
  - **Mitigation:** §7.3 constraint codified; code review checklist mentions it; a SwiftLint custom rule can be added in a later phase.
- **Risk:** envelope contributors return stale data (e.g., old `user_id` after logout).
  - **Mitigation:** providers read live state from their source of truth (`AuthRepository.currentState`); `AnalyticsClient.setUserID(nil)` is called explicitly on `auth_logout`.

## 14. Documentation Impact

The following docs must be updated in the same change set that lands the SDK:

- `docs/code-architecture.md` — add `Core/Analytics/*`; move `FeedMetricsRecorder` under Feed; note dependency rules; add `Trackable` and `AnalyticsContextProviderType` as core extension points.
- `docs/product-shape.md` — adjust §9 Out-of-Scope to drop the analytics item; add a one-line mention in §7.
- `docs/ai-context-index.md` — add this spec to the Required Reading Order.
- `docs/superpowers/techsolutions/firebase-auth-analytics-crashlytics-solution.md` — add a subsection under §12 describing the analytics mock boundary and cross-link to this spec.
