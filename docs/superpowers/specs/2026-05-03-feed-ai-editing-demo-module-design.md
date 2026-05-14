# Dreamova Feed AI Editing Demo Module Design

## 1. Goal and Scope

This design adds a production-like AI video editing workflow to `Feed -> MyWord` while keeping backend and models mocked.

Target capabilities:
- real-time preview for clothing color change and face swap
- asynchronous high-quality render after user confirms edits
- operation-based editing state (non-destructive, undo/redo ready)
- mock data sources that simulate real API/stream/job behavior

Out of scope:
- real model serving
- real account/auth and compliance checks
- true media upload pipeline

## 2. Design Principles

1. Keep existing architecture direction:
   - `App -> Features + Core`
   - `Features -> Core`
2. Keep feed/comment style of IO-like contracts:
   - `protocol API + repository + mock implementation`
3. Simulate real workflow, not static UI shortcuts:
   - session creation
   - operation submit/ack
   - preview stream updates
   - async render job and polling
4. Keep demo complexity controlled:
   - deterministic mock scenarios
   - reusable mock behavior controls

## 3. Recommended Module Split

### 3.1 Inside Existing Feed Feature (recommended)

Reason:
- AI editing is strongly coupled with feed card media interaction.
- Avoid introducing new cross-feature dependencies.
- Keep integration surface small for demo.

```text
Dreamova/
  Features/
    Feed/
      Domain/
        AIEditing/
          Entities/
            FeedEditSession.swift
            FeedEditOperation.swift
            FeedEditTarget.swift
            FeedEditPreviewState.swift
            FeedRenderJob.swift
          ValueTypes/
            FeedEditMode.swift
            FeedEditOperationType.swift
          Policies/
            FeedEditRuntimeFlags.swift
      Data/
        AIEditing/
          API/
            FeedEditSessionAPI.swift
            FeedEditPreviewAPI.swift
            FeedEditRenderAPI.swift
          DTO/
            FeedEditSessionDTO.swift
            FeedEditPreviewDTO.swift
            FeedEditRenderDTO.swift
          Repository/
            FeedEditRepository.swift
          Providers/
            FeedEditMockScenarioProvider.swift
            FeedEditMockMediaProvider.swift
          Stream/
            MockPreviewStreamChannel.swift
      Presentation/
        AIEditing/
          Coordinator/
            FeedEditCoordinator.swift
          Overlay/
            FeedEditOverlayView.swift
            FeedEditControlPanelView.swift
          ViewModel/
            FeedEditViewModel.swift
          Bridge/
            FeedCardEditActionBridge.swift
```

### 3.2 Core Extensions (shared infra only)

```text
Dreamova/
  Core/
    Networking/
      Realtime/
        RealtimeChannel.swift
        MockRealtimeChannel.swift
    Media/
      Editing/
        EditOperationSerializer.swift
```

Only put reusable primitives in `Core/*`; all feed-editing business stays in `Features/Feed/*`.

## 4. Component Responsibilities

### 4.1 Domain Components

- `FeedEditSession`: session identity, video identity, lifecycle status.
- `FeedEditOperation`: one edit action (change color / face swap / undo / redo).
- `FeedEditTarget`: target region abstraction (`personId`, `faceId`, `garmentPart`).
- `FeedEditPreviewState`: current preview metadata (version, stream URL/token, latency hint).
- `FeedRenderJob`: HQ render task status (`queued/running/succeeded/failed`).
- `FeedEditRuntimeFlags`: mock knobs (preview delay, failure ratio, jitter level, job timeout).

### 4.2 Data Components

- `FeedEditSessionAPI`:
  - create session
  - close session
  - fetch session detail
- `FeedEditPreviewAPI`:
  - submit operation patch
  - receive operation ack
  - subscribe preview updates
- `FeedEditRenderAPI`:
  - create render job
  - poll render status
  - fetch render artifact metadata
- `FeedEditRepository`:
  - hides multi-API orchestration from presentation
  - converts DTOs to domain entities
  - handles optimistic version sync and fallback
- `FeedEditMockScenarioProvider`:
  - deterministic scenario packs:
    - smooth network
    - weak network
    - intermittent failure
    - render delay spike
- `MockPreviewStreamChannel`:
  - simulates stream frame updates via timed events
  - emits status changes (`connecting`, `active`, `stalled`, `recovered`)

### 4.3 Presentation Components

- `FeedCardEditActionBridge`:
  - links existing `FeedItemCell` actions to editing entry points
- `FeedEditCoordinator`:
  - owns edit flow lifecycle (open/close editor, route events)
- `FeedEditViewModel`:
  - applies operation events
  - drives overlay state
  - requests preview and render
- `FeedEditOverlayView`:
  - floating buttons anchored in media area
- `FeedEditControlPanelView`:
  - controls for color presets, face source selection, confirm/cancel

## 5. Mock Data Source Design (Production-like)

Use mock providers as real IO simulation instead of static arrays in UI.

### 5.1 API Contract Examples

- `createSession(videoID: String) async throws -> FeedEditSessionResponse`
- `applyOperation(sessionID: String, patch: FeedEditOperationPatch) async throws -> FeedEditOperationAck`
- `subscribePreview(sessionID: String) -> AsyncThrowingStream<FeedEditPreviewFrame, Error>`
- `startRender(sessionID: String, version: Int) async throws -> FeedRenderJobResponse`
- `getRenderJob(jobID: String) async throws -> FeedRenderJobResponse`

### 5.2 Scenario-Driven Mock

`FeedEditMockScenarioProvider` should define data and behavior together:

- deterministic operation ack latency
- deterministic preview frame cadence
- deterministic failure points (for retry/rollback UI testing)
- optional quality score metadata to simulate HQ output validation

This keeps demo behavior reproducible and test-friendly.

### 5.3 Separation Rule

- `Mock data generation` and `mock transport behavior` must be separated:
  - content by `FeedEditMockMediaProvider`
  - IO behavior by `MockIOBehavior` + scenario config
- UI must depend only on repository or protocol, never mock concrete type.

## 6. End-to-End Simulated Flow

1. User taps edit button on MyWord feed item.
2. `FeedEditCoordinator` asks repository to create session.
3. ViewModel subscribes to preview channel.
4. User taps floating action (change clothing color / face).
5. ViewModel sends operation patch with increasing version.
6. Repository returns operation ack and emits new preview frame event.
7. User confirms -> start HQ render job.
8. ViewModel polls render status until succeeded/failed.
9. On success, feed media resource is replaced by rendered artifact URL.

## 7. Integration Points with Existing Code

Minimal integration plan:

- `FeedItemCell`:
  - add `onTapEdit` callback (same style as `onTapComment`)
- `FeedItemSectionController`:
  - forward edit action upward
- `FeedListViewController`:
  - route action to `FeedEditCoordinator`
- `AppDependencyContainer`:
  - construct `FeedEditRepository` with mock APIs
- `FeedRepository`:
  - no direct coupling to editing internals

This preserves current feed browsing behavior and adds editing as an incremental capability.

## 8. Why This Split Works for a Demo

1. **Realistic enough:** full request/session/stream/job pipeline shape.
2. **Still lightweight:** mock-only infra and deterministic providers.
3. **Future-ready:** replacing mock APIs with real APIs should be composition-root changes.
4. **Low coupling:** editing internals are isolated under `Feed/AIEditing`.
5. **Testable:** scenario provider enables repeatable success/failure paths.

