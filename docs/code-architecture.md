# Dreamova Code Architecture

> Read first: `docs/ai-context-index.md`

## 1. Overview

Dreamova is a UIKit + IGListKit iOS prototype. The codebase now uses a hybrid architecture:

- `App/*` for entry and composition root
- `Features/*` for business domains
- `Core/*` for cross-domain infrastructure
- `Resources/*` for bundled resources

The refactor goal is clear ownership boundaries while preserving current product behavior.

## 2. Top-Level Structure

```text
Dreamova/
  App/
  Core/
  Features/
  Resources/
  SharedUI/
  Info.plist
```

### 2.1 App Layer

- `App/AppDelegate.swift`
- `App/SceneDelegate.swift`
- `App/MainTabBarController.swift`
- `App/Composition/AppDependencyContainer.swift`
- `App/Composition/AnalyticsAuthBridge.swift`
- `App/Composition/AppRuntimeContextProvider.swift`
- `App/Composition/RemoteConfigAuthBridge.swift`
- `App/Composition/RemoteConfigMetricsBridge.swift`

Responsibilities:
- bootstraps window and root navigation
- wires repositories/services for feature controllers
- keeps concrete dependency construction out of feature UI

### 2.2 Core Layer

- `Core/Runtime/AppEnvironment.swift`
- `Core/Networking/Mock/MockIOBehavior.swift`
- `Core/Networking/Realtime/*` (reserved)
- `Core/Media/ImagePipeline/ImagePipeline.swift`
- `Core/Media/Playback/VideoPlaybackCoordinator.swift`
- `Core/Analytics/*` (analytics SDK; see spec/techsolution under `docs/superpowers/`)
  - `Client/` — `AnalyticsClient`, `Trackable`, `AnalyticsValue`, samplers, runtime flags, `ErrorAnalyticsEvent`
  - `Envelope/` — `AnalyticsEnvelope` (+ explicit `CodingKeys`), assembler, device/app/session/network context
  - `Transport/` — `AnalyticsTransportType` + `MockAnalyticsTransport` (the **single** mock boundary)
  - `Queue/` — in-memory queue, batcher, retry policy, rate limiter
  - `Storage/` — `DiskAnalyticsEventStore` (JSONL, `Library/Application Support/Analytics/`)
  - `Redaction/` — `AnalyticsRedactor` (email / phone / JWT / bearer scrubbing)
  - `Debug/` — `AnalyticsDebugMirror` (200-entry ring buffer + optional JSONL mirror), `AnalyticsLogSink`
  - `Lifecycle/` — `AnalyticsLifecycleObserver`, `AnalyticsScreenTrackable`, `AnalyticsImpressionTracker`, `AnalyticsScreenTracker`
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

Responsibilities:
- runtime environment access
- mock behavior contracts
- reusable media loading and playback coordination
- analytics SDK plumbing (queue, transport, storage, retry, redaction, sampling, lifecycle observation); domain events live in `Features/<Domain>/Data/Observability/` and conform to `Trackable`; cross-domain context is injected via `AnalyticsContextProviderType` so `Core/Analytics` never imports `Features/*`.
- remote config / AB plumbing (typed keys with defaults, DID/UID scopes, active/pending snapshots, mock transport boundary, auth-driven UID reset); the SDK does not depend on `Core/Analytics` at compile time. Observability is wired at the composition root via `RemoteConfigMetricsBridge`, which is the single file importing both Core SDKs.

> Headless test harness for `Core/Analytics` and `Core/RemoteConfig`: see `Package.swift` and `Tests/DreamovaAnalyticsCoreTests/`, `Tests/DreamovaRemoteConfigCoreTests/` at the repo root. Run with `swift test`. UIKit-bound files (e.g. `IDFVDeviceIDProvider`, the analytics lifecycle observers, and the auth/metrics bridges in `App/Composition/`) are excluded from the package and are exercised only when the iOS app target compiles inside `Dreamova.xcodeproj`.

### 2.3 Features Layer

#### Feed

- `Features/Feed/Domain/*`
  - entities: `FeedItem`, `FeedMediaResource`, `FeedMediaType`
  - value types: `FeedTabType`
  - policies: `FeedRuntimeFlags`
  - AIEditing:
    - entities: `FeedEditSession`, `FeedEditOperation`, `FeedEditPreviewState`, `FeedRenderJob`
    - value types: `FeedEditMode`, `FeedEditOperationType`
    - policies: `FeedEditRuntimeFlags`
- `Features/Feed/Data/*`
  - API contracts + mock/remote API
  - repository and request coalescing
  - mock providers, bootstrap cache, network monitor
  - network experience evaluator (path + request + media)
  - observability: `FeedMetricsRecorder` (thin facade over `AnalyticsClient`), `FeedAnalyticsEvent`, `FeedAnalyticsContextProvider`, `FeedImpressionTracker` (`feed_item_exposure` orchestrator), `AIEditAnalyticsEvent`
  - AIEditing:
    - API: `FeedEditSessionAPI`, `FeedEditPreviewAPI`, `FeedEditRenderAPI`
    - repository: `FeedEditRepository`
    - providers: `FeedEditMockScenarioProvider`, `FeedEditMockMediaProvider`, `FeedEditMockEngine`
    - stream: `MockPreviewStreamChannel`
- `Features/Feed/Presentation/*`
  - container/list controllers
  - section controllers and cells
  - AIEditing:
    - coordinator: `FeedEditCoordinator`
    - view-model: `FeedEditViewModel`
    - overlay: `FeedEditOverlayView`, `FeedEditControlPanelView`
    - bridge: `FeedCardEditActionBridge`

#### Comment

- `Features/Comment/Domain/*`
  - entities: `Comment`, `CommentReply`
- `Features/Comment/Data/*`
  - API contracts + repository + mock provider
- `Features/Comment/Presentation/*`
  - bottom sheet controller
  - section controller + comment/reply cells

#### Profile

- `Features/Profile/Presentation/ProfileViewController.swift`
  - injects `AuthRepositoryType`
  - observes `Notification.Name.authStateDidChange`
  - presents the login flow on demand and shows current session metadata

#### Auth

- `Features/Auth/Domain/*`
  - entities: `AppSession`, `AuthError`
  - value types: `AuthProvider`, `AuthState`
  - policies: `AuthInputValidators` (`EmailValidator`, `PhoneValidator`, `PasswordValidator`, `VerificationCodeValidator`)
  - protocols: `AuthRepositoryType`, `AuthSecureStoreType`, `AuthMetricsRecorderType`
- `Features/Auth/Data/*`
  - services (remote contracts): `FirebaseAuthServiceType`, `AuthTokenExchangeAPIType`, `AuthOTPBrokerAPIType`
  - mocks (single mock boundary): `MockFirebaseAuthService`, `MockAuthTokenExchangeAPI`, `MockAuthOTPBrokerAPI`
  - storage: `UserDefaultsAuthSecureStore` (replace with Keychain in production)
  - observability: `AuthMetricsRecorder` (thin facade over `AnalyticsClient`), `AuthAnalyticsEvent`
  - repository: `AuthRepository` orchestrates state machine and finalization (emits auth funnel events per spec §5.6)
- `Features/Auth/Presentation/*`
  - login entry: `LoginViewController`
  - flows: `PhoneOTPViewController`, `EmailOTPViewController`, `PasswordLoginViewController`
  - shared: `AuthBaseViewController`, `AuthLoadingOverlay`, `CountdownButton`

### 2.4 Resources Layer

- `Resources/Assets.xcassets`
- `Resources/Base.lproj`

## 3. Dependency Rules

Allowed dependency direction:

- `App -> Features + Core + SharedUI`
- `Features -> Core + SharedUI`
- `Core` must not depend on `Features`

In feature internals:

- `Presentation -> Domain/Data`
- `Data` does not depend on `Presentation`
- cross-feature access should happen through app-level composition, not direct feature-internal imports

## 4. Composition Root

`AppDependencyContainer` is the composition root for this phase:

- creates `FeedRepository` with `FeedAPIProvider.makeDefault(environment:)`
- creates `CommentRepository` with `MockCommentAPI`
- creates `FeedEditRepository` with mock APIs sharing one `FeedEditMockEngine`
- creates a single shared `AuthRepository` instance wired with mocked Firebase + token-exchange + email-OTP broker
- installs `RemoteConfigClient.shared` with `IDFVDeviceIDProvider`, `MockRemoteConfigTransport`, and `RemoteConfigMetricsBridge`; returns a `RemoteConfigAuthBridge` for the scene to retain
- passes repositories into `FeedContainerViewController` and `ProfileViewController`

This keeps environment switching and mock/remote wiring at app level.

## 5. Interaction Flow

Feed comment event propagation:

1. `FeedItemCell` emits `onTapComment`
2. `FeedItemSectionController` forwards `onCommentTapped(item)`
3. `FeedListViewController` presents `CommentBottomSheetViewController`

The presentation responsibility remains in view controller layer.

Feed AI edit event propagation (MyWord):

1. `FeedItemCell` emits `FeedCardEditAction`.
2. `FeedItemSectionController` forwards edit action with `FeedItem`.
3. `FeedListViewController` routes event to `FeedEditCoordinator`.
4. `FeedEditViewModel` uses `FeedEditRepository` for session, preview stream, and render job.
5. Coordinator state callback triggers section reload and rendered artifact URL replacement.

Auth flow propagation:

1. `ProfileViewController` checks `AuthRepository.currentState` and presents `LoginViewController` modally.
2. `LoginViewController` either calls `loginWithApple()` directly or pushes `Phone`/`Email`/`Password` sub-controllers.
3. Each sub-controller drives the repository through `send code -> verify -> finalize`.
4. `AuthRepository` runs a state machine (`signedOut → authenticating → firebaseAuthed → sessionExchanging → sessionReady|failed`) and posts `Notification.Name.authStateDidChange` on every transition.
5. UI observers (Profile) refresh based on the published state; login screens dismiss on `sessionReady`.

## 6. IO-Shape and Data Strategy

Mock-data-as-IO constraints remain defined in:

- `docs/mock-io-guideline.md` (SSOT)

Current implementation keeps async contracts (`async throws`) and repository boundaries for feed/comment/edit paths.

## 7. Architectural Constraints

- Pure code UI layout, no storyboard page composition for app flow
- IGList section controller instance-per-object mapping
- Stable `ListDiffable` identity and deterministic equality
- Runtime flags and multi-state network degradation remain in Feed domain policy layer

## 8. Near-Term Evolution

- move mutable interaction state away from domain entities when entering production-hardening phase
- introduce use-case services for feed/comment operations if logic grows
- expand `SharedUI` with reusable loading/error/empty components
