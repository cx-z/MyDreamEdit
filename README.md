# Dreamova

Dreamova is a personal iOS project that re-implements, from scratch, a Feed-style content app with an embedded AI-editing flow. It is **not** a port of any company's source code — it is built against the public product surface in order to explore "if I were the full-time iOS engineer on this product, what would the client codebase look like?"

The repository is intentionally engineering-heavy: it treats the app as something that has to be evolved and maintained over time, not just a demo that runs.

## Stack

- **UI**: UIKit + IGListKit
- **Architecture**: `App` / `Features` / `Core` three-layer split, wired together at a single Composition Root
- **Async**: Swift Concurrency (`async/await`, `actor`, `@MainActor` by default)
- **Networking / IO**: protocol-driven; a Mock IO layer is bound by the same contract the real backend will use, so switching to a real backend only changes the Composition Root
- **In-house SDKs (under `Core/`)**:
  - `Analytics` — event envelope, batching, lifecycle/session tracking, queue, transport
  - `RemoteConfig` — config fetcher, evaluator, identity (IDFV), observability hooks
- **Build**: `Dreamova.xcodeproj` for the app target; `Package.swift` exposes the platform-independent core as SwiftPM libraries so they can be exercised with `swift test` on macOS without an iOS simulator

## Layout

```
Dreamova/
  App/                      App entry, AppDelegate, SceneDelegate, Composition Root
  Features/                 Feed, Comment, AI edit, Auth (UI + view models + mock IO)
  Core/                     Analytics SDK, RemoteConfig SDK, Runtime, shared primitives
  SharedUI/                 Cross-feature UI building blocks
  Resources/                Assets, Base.lproj
  Info.plist
Tests/
  DreamovaAnalyticsCoreTests/
  DreamovaRemoteConfigCoreTests/
docs/                       Architecture notes, interview write-ups, design specs
Package.swift               Headless test harness for the Core SDKs
Dreamova.xcodeproj          iOS app target
```

## Build & test

### App (iOS, Xcode)

Open `Dreamova.xcodeproj` in Xcode and run the `Dreamova` scheme on an iOS Simulator.

### Core SDKs (headless, macOS)

```bash
swift test
```

This runs the platform-independent slices of `Analytics` and `RemoteConfig` without needing the iOS toolchain. UIKit-dependent files are excluded from the SwiftPM target and live in the Xcode test bundle instead.

## Docs

Design intent and architectural rationale live under `docs/`:

- `docs/code-architecture.md` — overall code architecture
- `docs/product-shape.md` — what the product is and what the client needs to support
- `docs/mock-io-guideline.md` — rules the mock IO layer must honour
- `docs/interview/` — first-person write-ups of the trade-offs behind the design
- `docs/superpowers/specs/` and `docs/superpowers/plans/` — design specs and implementation plans for the Analytics and RemoteConfig SDKs

## License

This project is for personal study and interview preparation. No license is granted for redistribution.
