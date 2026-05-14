# Dreamova Documentation Sync Policy

## Purpose

This document defines mandatory rules for keeping implementation and documentation consistent.

Any AI agent (or developer) changing code must review and update related docs in the same task.

## Scope

This policy applies when changes affect:
- product behavior
- page flow or UX states
- architecture or module boundaries
- data flow and IO contracts
- naming conventions and file responsibilities

## Single Source of Truth Rule (SSOT)

When the same topic is mentioned across multiple docs under `docs/`:

- keep **one** document as the source of truth with full details
- in all other docs, remove duplicated details
- keep only a short index-style reference pointing to the source doc

Examples:
- detailed mock IO rules should live in `docs/mock-io-guideline.md`
- architecture docs should reference mock IO rules, not duplicate full rule text

If duplicated details are found, clean them in the same task.

## Mandatory Rules After Code Changes

After modifying code, always do all of the following:

1. Review `docs/product-shape.md`
   - Confirm the implemented behavior still matches product definition.
   - If behavior changed, update product doc immediately.

2. Review `docs/code-architecture.md`
   - Confirm modules, dependencies, and responsibilities still match implementation.
   - If structure changed, update architecture doc immediately.

3. Review `docs/mock-io-guideline.md` when data flow is touched
   - Confirm mock-as-IO rules are still satisfied.
   - If flow changed, update this guideline or call out deviation.

4. Review `docs/ai-context-index.md`
   - Ensure newly added/updated docs are reflected in reading order and checklist.
   - Ensure cross-doc references follow SSOT and do not duplicate detailed blocks.

## Change Categories and Required Doc Updates

### Product Behavior Changed

Examples:
- new user interaction
- changed action semantics
- new states (loading/error/empty)

Required updates:
- `docs/product-shape.md`
- optional: `docs/code-architecture.md` if implementation boundaries changed

### Architecture/Layering Changed

Examples:
- new protocol/repository/service
- dependency direction changes
- module split/merge

Required updates:
- `docs/code-architecture.md`
- `docs/ai-context-index.md` if new guideline/spec file is added

### Mock IO / Data Pipeline Changed

Examples:
- request/response contract changes
- mock failure/delay strategy changes
- repository call path changes

Required updates:
- `docs/mock-io-guideline.md`
- `docs/code-architecture.md`

## Completion Checklist (Required Before Claiming Done)

- [ ] Code changes are implemented and verified.
- [ ] `product-shape.md` reviewed, and updated if needed.
- [ ] `code-architecture.md` reviewed, and updated if needed.
- [ ] `mock-io-guideline.md` reviewed when data flow changed.
- [ ] `ai-context-index.md` updated when docs set changed.
- [ ] Duplicate information across docs is consolidated to a single detailed source (SSOT).
- [ ] No known mismatch remains between code and docs.

## Non-Compliance Rule

If implementation is updated without corresponding doc sync, the task is considered incomplete.
