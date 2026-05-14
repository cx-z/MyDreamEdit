# Dreamova AI Context Index

## Purpose

This document is the **single entry point** for AI agents working in this repository.

Before implementing, refactoring, or reviewing code, read this file first, then read the linked documents in order.

## Required Reading Order

1. `docs/product-shape.md`
   - Understand product goals, user flows, and feature boundaries.

2. `docs/code-architecture.md`
   - Understand code module structure, dependencies, and layering rules.
   - Current structure follows `Dreamova/App + Core + Features + Resources`.

3. `docs/mock-io-guideline.md`
   - Follow mock-data-as-real-IO requirements and migration constraints.

4. `docs/doc-sync-policy.md`
   - Enforce documentation updates whenever code changes.

5. `docs/superpowers/specs/2026-05-03-code-structure-redesign-design.md`
   - Reference design rationale for the hybrid file architecture refactor.

6. `docs/superpowers/specs/2026-05-03-feed-ai-editing-demo-module-design.md`
   - Reference module split and mock-IO flow for Feed AI editing demo.

7. `docs/superpowers/specs/2026-05-14-analytics-sdk-design.md`
   - Analytics SDK design — event schema, envelope, pipeline, redaction, sampling, mock-boundary contract.

8. `docs/superpowers/techsolutions/analytics-sdk-solution.md`
   - Tech solution companion to the analytics spec — module walkthrough, adoption recipes, and the headless `swift test` harness.

9. `docs/superpowers/specs/2026-05-14-remote-config-sdk-design.md`
   - Remote Config / AB SDK design — typed keys with default values, DID/UID scopes, active/pending dual snapshots, apply-policy semantics, mock-boundary fetch contract, and auth-bridge integration.

## Interview Materials (Optional)

1. `docs/interview/interview-project-background.md`
   - Chinese preface for the interview folder — why this repo exists, what it reproduces, and how the other interview docs fit together.

2. `docs/interview/interview-product-and-architecture-overview.md`
   - Chinese macro-level summary of Dreamova's product shape and engineering architecture, plus a per-module reusability assessment for a startup with a likely product-shape pivot.

3. `docs/interview/interview-fulltime-ios-rationale.md`
   - Chinese first-person walkthrough of what the author can take ownership of as a full-time iOS engineer at Dreamova — engineering responsibilities, division of labor with AI tooling, debt handling, deliverable milestones, and honest self-scoping.

4. `docs/interview/interview-architecture-and-solution.md`
   - Chinese interview script focused on architecture, pagination, and video-fetching strategy.

5. `docs/interview/interview-tech-map-and-common-questions.md`
   - Chinese technology map and high-frequency interview questions with answer points.

6. `docs/interview/interview-growth-pyramid-pick-rewards.md`
   - Chinese growth-strategy proposal for Pick-derivation + pyramid rewards, used for product-perspective interview follow-ups.

## Task Execution Protocol (for AI)

For every task:

1. Read all files in **Required Reading Order**.
2. Execute documentation update checks via `docs/doc-sync-policy.md`.

Detailed execution checklist lives in:
- `docs/doc-sync-policy.md` (single source of truth for post-change doc sync)

## Priority Rules

When documents conflict, use this precedence:

1. Latest explicit user instruction
2. `docs/doc-sync-policy.md` (for code-doc consistency gate)
3. `docs/mock-io-guideline.md` (for data access and IO-shape rules)
4. `docs/code-architecture.md` (for module and dependency rules)
5. `docs/product-shape.md` (for product behavior and scope)

If a task requires breaking any rule, do not silently proceed; explain the conflict and propose options.

## Maintenance Rule

When adding a new project-level guideline under `docs/`, update this index immediately:

- add the new file to **Required Reading Order**
- add one-line purpose description
- keep this index concise; detailed rules should live in their source guideline
