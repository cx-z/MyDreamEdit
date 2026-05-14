# Code Structure Redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Restructure the codebase into a hybrid architecture (App/Core/Features) while preserving runtime behavior and updating all related docs.

**Architecture:** Keep feature modules (`Feed`, `Comment`, `Profile`) isolated under `Features/*`, extract cross-domain concerns to `Core/*`, and centralize dependency wiring in `App/Composition`. Perform a move-first migration, then minimal naming and composition cleanup.

**Tech Stack:** Swift, UIKit, IGListKit, Nuke, Xcode file-system-synced project.

---

### Task 1: Create Directory Skeleton and Move Files

**Files:**
- Create: `Dreamova/App/**`, `Dreamova/Core/**`, `Dreamova/Features/**`, `Dreamova/Resources/**`
- Modify: file paths for all existing Swift source files
- Remove: `Dreamova/ViewController.swift` (if unused)

- [ ] **Step 1: Create target folders**
- [ ] **Step 2: Move app shell files into `App/`**
- [ ] **Step 3: Move feed/comment/profile files into `Features/`**
- [ ] **Step 4: Move cross-domain files into `Core/`**
- [ ] **Step 5: Move resources into `Resources/`**
- [ ] **Step 6: Remove dead template file**

### Task 2: Add Composition Root and Wire App Bootstrap

**Files:**
- Create: `Dreamova/App/Composition/AppDependencyContainer.swift`
- Modify: `Dreamova/App/SceneDelegate.swift`, `Dreamova/App/MainTabBarController.swift`, `Dreamova/Features/Feed/Presentation/Container/FeedContainerViewController.swift`

- [ ] **Step 1: Add `AppDependencyContainer` to create repositories/services**
- [ ] **Step 2: Inject dependencies via `MainTabBarController` initializer**
- [ ] **Step 3: Update `SceneDelegate` to build root from container**
- [ ] **Step 4: Keep `FeedContainerViewController` constructor DI-friendly**

### Task 3: Split Domain Files for Better Locality

**Files:**
- Create: `Dreamova/Features/Feed/Domain/Entities/FeedMediaResource.swift`
- Modify: `Dreamova/Features/Feed/Domain/Entities/FeedItem.swift`
- Create: `Dreamova/Features/Comment/Domain/Entities/CommentReply.swift`
- Modify: `Dreamova/Features/Comment/Domain/Entities/Comment.swift`

- [ ] **Step 1: Move media-related value types into dedicated file**
- [ ] **Step 2: Move comment reply entity into dedicated file**
- [ ] **Step 3: Verify references remain unchanged**

### Task 4: Update Architecture and Product Docs

**Files:**
- Modify: `docs/code-architecture.md`
- Modify: `docs/product-shape.md`
- Modify: `docs/ai-context-index.md`

- [ ] **Step 1: Update architecture doc with new directory map and boundaries**
- [ ] **Step 2: Add implementation mapping section to product doc**
- [ ] **Step 3: Update AI context index with latest architecture pointers**

### Task 5: Verify and Finalize

**Files:**
- Verify: moved Swift files and docs

- [ ] **Step 1: Run a compile-oriented verification command**
- [ ] **Step 2: Check lints for touched files**
- [ ] **Step 3: Confirm no stale paths in docs**
- [ ] **Step 4: Summarize migration outcome and residual risks**

