# Mock IO Guideline (for Future AI Refactors)

## 1. Background and Goal

Current project uses local mock data directly in view/controller layer.  
New requirement: keep using mock data for now, but the data-fetching flow must look like real IO/network access.

This means:
- upstream call sites should behave as if they are calling network APIs
- implementation can still return fake/mock payloads internally
- architecture should allow seamless switch to real backend later

## 2. Core Principle

**Call path should be production-like, data source can be fake.**

Allowed:
- async API definitions
- request/response models
- repository/service abstraction
- simulated delay/error/empty states

Not allowed:
- UI controllers directly reading static arrays as final architecture
- business logic tightly coupled to a concrete mock provider

## 3. Architecture Contract

Future code changes should follow this layering:

1. **API Protocol Layer**  
   Define network-like API contracts (e.g. `FeedAPI`, `CommentAPI`)

2. **Data Source Implementation Layer**  
   Provide `Mock...API` implementations that conform to protocols but return mock payloads

3. **Repository / UseCase Layer (optional but preferred)**  
   Normalize data mapping and isolate API details from UI

4. **UI Layer**  
   View controllers depend on protocol/repository, not on concrete mock providers

Dependency direction must stay:
UI -> Protocol/Repository -> API Protocol -> Mock Implementation

For realtime-like features (e.g. AI preview), the same rule applies to stream contracts:
UI -> Repository -> Stream/API Protocol -> Mock Stream Implementation

## 4. Interface Requirements

### 4.1 Async Semantics

Use async IO-like signatures. Recommended patterns:
- `async throws`
- completion callbacks (if needed for compatibility)

Even with mock data, API should support:
- loading lifecycle
- success result
- failure result

### 4.2 Request/Response Modeling

Define explicit request/response structs where meaningful:
- request includes tab type, pagination cursor/page, filters
- response includes list payload + pagination metadata placeholder

Even if pagination is not fully used now, keep placeholders to avoid API redesign later.

For long-running operations, include job-shape placeholders:
- start-job request/response
- polling response with status/progress
- terminal success/failure payload

### 4.3 Error Modeling

Define a lightweight domain error enum (e.g. `NetworkError`, `DataError`) and allow mock API to throw:
- timeout-like error
- decoding-like error (simulated)
- server-like error (simulated code/message)

Use deterministic toggles or config for testability.

## 5. Mock Behavior Requirements

Mock API should support configurable behavior:
- artificial delay (e.g. 200~800ms)
- success rate / forced failure
- empty response mode
- deterministic seed (optional) for reproducible tests

The goal is to test UI state transitions, not only happy path rendering.

## 6. Migration Strategy to Real Backend

When backend is ready, migration should only require:
- replacing `Mock...API` with `Real...API`
- updating dependency injection wiring

It should **not** require large rewrites in:
- view controllers
- section controllers
- cell rendering logic

## 7. Dependency Injection Rules

- Avoid constructing concrete mock provider directly in controllers
- Inject API/repository via initializer
- Provide default mock implementation only at composition root (app/container layer)

This keeps code testable and environment-switch friendly.

## 8. Scope Guidance for Near-Term Refactor

Refactor priority for this project:
1. Feed list fetching path
2. Comment list fetching path
3. Unified loading/error/empty state handling in list screens

Out of scope for this step:
- real auth
- real upload/send comment API
- full offline caching

## 9. Acceptance Checklist (AI Must Satisfy)

- [ ] UI no longer directly depends on static mock arrays as primary source
- [ ] feed/comment fetching APIs are async and network-like
- [ ] mock implementation conforms to protocol contracts
- [ ] at least one simulated delay path exists
- [ ] at least one simulated failure path exists
- [ ] controller level can switch mock/real implementation without business rewrite
- [ ] architecture and naming remain clear for future backend migration

## 10. Naming Suggestion (Recommended)

To keep consistency, prefer names like:
- `FeedAPI`, `CommentAPI`
- `MockFeedAPI`, `MockCommentAPI`
- `FeedRepository`, `CommentRepository`
- `FeedRequest`, `FeedResponse`, `CommentRequest`, `CommentResponse`

If existing names differ, keep semantics equivalent and document mapping.

## 11. Priority Rule for Future AI Changes

When conflict appears between short-term convenience and long-term IO-like abstraction:
- choose IO-like abstraction
- keep UI boundary clean
- avoid shortcuting data flow in controllers

This document is a binding guideline for upcoming code modifications in this project.
