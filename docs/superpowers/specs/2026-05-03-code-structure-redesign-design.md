# Dreamova Code Structure Redesign (Plan A)

## Context

The current code files are mostly flattened under `Dreamova/`, which increases navigation cost and blurs module ownership as the project grows.

This redesign introduces a hybrid structure:

- business domains are organized under `Features/*`
- cross-domain capabilities are moved to `Core/*`
- app bootstrap and dependency composition are isolated in `App/*`

## Goals

1. Make file ownership explicit by feature/domain.
2. Keep app behavior unchanged while refactoring structure.
3. Create stable dependency boundaries for future iterations.
4. Keep documentation synchronized with implementation changes.

## Non-goals

- No product behavior expansion.
- No API contract changes.
- No migration to new UI frameworks or state managers.

## Target Directory Structure

```text
Dreamova/
  App/
    AppDelegate.swift
    SceneDelegate.swift
    MainTabBarController.swift
    Composition/
      AppDependencyContainer.swift

  Core/
    Runtime/
      AppEnvironment.swift
    Networking/
      Mock/
        MockIOBehavior.swift
    Media/
      ImagePipeline/
        ImagePipeline.swift
      Playback/
        VideoPlaybackCoordinator.swift
    Observability/
      FeedMetricsRecorder.swift

  SharedUI/
    (reserved)

  Features/
    Feed/
      Domain/
      Data/
      Presentation/
    Comment/
      Domain/
      Data/
      Presentation/
    Profile/
      Presentation/

  Resources/
    Assets.xcassets
    Base.lproj/

  Info.plist
```

## Module Responsibilities

### App

- entry points and scene lifecycle
- app-level navigation shell
- composition root for dependency wiring

### Core

- reusable infrastructure and runtime capabilities
- no dependency on `Features/*`

### Features

- `Feed`, `Comment`, `Profile` domain logic and presentation
- each feature follows `Domain/Data/Presentation`

### SharedUI

- reusable UI components only (no business logic)

## Dependency Boundaries

- `App` can import `Features`, `Core`, `SharedUI`.
- `Features` can import `Core`, `SharedUI`.
- `Core` must not import `Features`.
- `Feature A` should not directly depend on `Feature B` internals.
- `Presentation -> Domain/Data` is one-way dependency.

## Migration Strategy

1. Create target folders.
2. Move existing files without behavior change.
3. Introduce composition root (`AppDependencyContainer`) for wiring.
4. Split oversized domain files for better locality (`FeedItem`, `Comment` models).
5. Remove template dead file (`ViewController.swift`) if unused.
6. Run build/lint verification and update docs.

## Risks and Mitigations

- **Risk:** type rename causes compile break.
  - **Mitigation:** preserve existing public names where possible; only rename file paths unless boundary gain is clear.
- **Risk:** resource path mismatch in Xcode.
  - **Mitigation:** keep resources under project sync root and validate `Info.plist` path.
- **Risk:** hidden coupling across features.
  - **Mitigation:** use composition root and protocol-based injection at feature boundaries.

## Documentation Impact

The following docs must be updated in the same change set:

- `docs/code-architecture.md` (new structure and dependency rules)
- `docs/product-shape.md` (implementation mapping section)
- `docs/ai-context-index.md` (reading order and new architecture references)

