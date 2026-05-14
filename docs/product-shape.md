# Dreamova Product Shape

> Read first: `docs/ai-context-index.md`

## 1. Product Positioning

Dreamova is an iOS content-feed app prototype built with UIKit.  
The current version focuses on validating a short-video/image feed experience with lightweight social interactions and a two-level comment model.

Core goals in this phase:
- Validate feed browsing behavior
- Validate basic engagement actions (Pick/Like/Comment)
- Validate comment interaction in a bottom sheet
- Validate AI editing interaction loop in MyWord feed cards (session -> preview -> render)

This app still uses mock data by default, but now supports switching to a remote feed API for integration testing.

## 2. Target Platform and UI Framework

- Platform: iOS
- App style: Native mobile app
- UI framework: UIKit (pure code layout, no Storyboard)
- List framework: IGListKit
- Navigation shell: `UITabBarController` + `UINavigationController`

## 2.1 Implementation Module Mapping

To keep this product shape scalable, the implementation is organized as:

- `Dreamova/App`: app entry, scene bootstrap, dependency composition
- `Dreamova/Features/Feed`: feed domain/data/presentation
- `Dreamova/Features/Comment`: comment domain/data/presentation
- `Dreamova/Features/Profile`: profile presentation
- `Dreamova/Features/Auth`: authentication domain/data/presentation (mock backend + UI)
- `Dreamova/Core`: cross-domain runtime/media/mock/observability
- `Dreamova/Resources`: assets and localized resource bundles

This document defines behavior and UX scope; detailed code boundaries live in `docs/code-architecture.md`.

## 3. Information Architecture

### Main Tabs

The app root is a `UITabBarController` with 2 tabs:

1. **Feed**
2. **Profile**

### Feed Sub-tabs

Inside Feed page (`FeedContainerViewController`), there is a top segmented control with 2 sub-tabs:

1. **Discovery**
2. **MyWord**

Each sub-tab has an independent feed list with isolated:
- data set
- list state
- scroll position

Switching tabs is implemented by hiding/showing corresponding child view controllers.

## 4. Core User Flows

### 4.1 Browse Feed

User enters Feed tab and sees Discovery list by default.  
Each feed item is presented as a fixed-height card.

Feed loading resilience in current build:
- when remote API responds `429`, client retries with exponential backoff + jitter
- if `Retry-After` exists, it is honored before next retry
- first-page bootstrap cache can hydrate UI before remote response arrives
- network experience uses multi-signal evaluation (path/request/media) instead of binary online/offline

### 4.2 Pick Action

On a feed card:
- tap Pick to toggle picked state
- button label/icon switches between `Pick`/`Picked` and `bookmark`/`bookmark.fill`

### 4.3 Like Action

On a feed card:
- tap Like to toggle liked state
- when liked: `likeCount + 1`
- when unliked: `likeCount - 1` (minimum 0)
- button label/icon switches between `Like`/`Liked` and `heart`/`heart.fill`

### 4.4 Comment Action

On a feed card:
- tap Comment to open comments bottom sheet
- comment action is bubbled from section/cell to list controller (cell does not present directly)

Comment panel behavior:
- `UISheetPresentationController` presentation
- default `.medium()`, supports `.large()`
- title: `Comments`
- close button
- comment list
- input area + send button (UI only in this phase)

### 4.5 Authentication Flow (Soft Sign-in)

Login is non-blocking: browsing the feed never requires a session.

Entry point:
- `Profile` tab shows the current auth state.
- Tap `Sign in` -> presents a modal login flow.
- When signed in, the same button switches to `Sign out`.

Supported login methods (V1):
- `Continue with Apple` (mocked credential -> Firebase ID token -> backend exchange)
- `Continue with Phone` (Firebase Phone Auth-style send/verify)
- `Continue with Email` (broker OTP -> Firebase custom token)
- `Use Email & Password` (Firebase email/password)

Session lifecycle:
- Repository state machine: `signedOut → authenticating → firebaseAuthed → sessionExchanging → sessionReady|failed`.
- Successful login persists an `AppSession` to local storage (UserDefaults in demo; Keychain in production).
- App launch restores any non-expired session and emits `sessionReady` without user interaction.

Demo conventions (mock behavior):
- Verification code is always `123456` for Phone and Email flows.
- Any well-formed email/phone is accepted.
- Password must be 6+ chars; the literal value `wrong` simulates a credential failure.

### 4.6 AI Edit Action (MyWord Feed Only)

In MyWord feed cards, user can tap `Edit` to open a floating AI edit panel on media area.

Current demo supports:
- change clothing color (preset buttons)
- change face target (preset buttons)
- confirm HQ render

Interaction model:
- edit action opens a mock edit session first
- each operation is sent as async IO-like request and gets versioned ack
- preview updates come from a mock stream channel (simulated realtime)
- HQ render runs as async job with polling (`queued/running/succeeded/failed`)
- on render success, card media play URL is replaced by rendered artifact URL

## 5. Feed Content Shape

Each feed card contains:
- media area (image/video rendering with fallback states)
- author name
- title text
- interaction bar with Pick/Like/Comment/Edit

For MyWord cards in edit mode:
- floating overlay panel is displayed over media area
- panel includes clothing/face controls and render action
- panel status shows session state and latest version

Layout characteristics:
- single-column flow
- fixed item height `520pt`
- auto-play only when visible area ratio reaches threshold (default `0.6`)
- network degradation can disable auto-play and shrink prefetch window by state:
  - `healthy`: normal prefetch window
  - `weak/serviceRateLimited/mediaDegraded`: weak prefetch window
  - `offline/serviceUnavailable`: prefetch window `0`
- video playback has first-frame timeout fallback (default `2.5s`)

## 6. Comment Content Shape

Comment model supports only 2 levels:

1. Top-level comment (`Comment`)
2. Reply (`CommentReply`)

No third-level nested replies.

Display rule:
- one section corresponds to one top-level comment
- first row is the top-level comment
- subsequent rows are replies
- reply rows have left indentation (`32pt`)

## 7. Data Source Strategy (Current Phase)

- Discovery feed: at least 10 items
- MyWord feed: at least 8 items
- each feed item's comment panel: 3~5 top-level comments
- each top-level comment: 0~3 replies

Default data is local mock data generated by providers.  
If runtime environment variable `DREAMOVA_FEED_BASE_URL` is provided, feed list requests switch to remote API mode.

Runtime tuning flags:
- `DREAMOVA_WEAK_NETWORK_DEGRADE` (`true|false`, default `true`)
- `DREAMOVA_DISABLE_AUTOPLAY_ON_WEAK_NETWORK` (`true|false`, default `true`)
- `DREAMOVA_PREFETCH_WINDOW_NORMAL` (default `8`)
- `DREAMOVA_PREFETCH_WINDOW_WEAK` (default `3`)
- `DREAMOVA_AUTOPLAY_VISIBLE_RATIO` (default `0.6`)
- `DREAMOVA_BOOTSTRAP_CACHE_TTL` seconds (default `600`)
- `DREAMOVA_VIDEO_FIRST_FRAME_TIMEOUT` seconds (default `2.5`)
- `DREAMOVA_FEED_METRIC_SAMPLE_RATE` (`0~1`, default `1`)
- `DREAMOVA_AI_EDIT_SESSION_INIT_DELAY_MS` (default `320`)
- `DREAMOVA_AI_EDIT_OPERATION_ACK_DELAY_MS` (default `180`)
- `DREAMOVA_AI_EDIT_PREVIEW_EMIT_DELAY_MS` (default `240`)
- `DREAMOVA_AI_EDIT_RENDER_POLL_DELAY_MS` (default `600`)
- `DREAMOVA_AI_EDIT_RENDER_SUCCESS_POLLS` (default `3`)
- `DREAMOVA_AI_EDIT_FAIL_OPERATION` (`true|false`, default `false`)
- `DREAMOVA_AI_EDIT_FAIL_RENDER` (`true|false`, default `false`)

## 8. Performance Targets (Current Validation)

- warm start first visible content render: target `< 1.5s`
- image load failure rate: target `< 1%`
- video first-frame time P95 (Wi-Fi): target `< 1.2s`

## 9. Out-of-Scope in Current Version

- real authentication backend (Firebase + token exchange + email OTP broker are mocked)
- upload/transcode pipeline for media assets
- adaptive multi-CDN dispatch and regional scheduling
- ABR fine tuning and QoE strategy
- full observability platform integration
- persistence/sync
- analytics and recommendation strategy
- real AI backend/model serving for editing (demo uses mock APIs and mock stream)

## 10. Suggested Evolution Path

Potential next phases:
- implement comment send + optimistic update
- add user profile details and picked/liked history
- add full auth + signed media URL refresh
- add empty/loading/error states across feed and comments
