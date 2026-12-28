# Release Hygiene Audit Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Keep Kwils release evidence honest by removing stale shadow source files, validating the current state, and updating long-term release docs.

**Architecture:** Treat the current repository as authoritative. Do not dispatch Claude while the user has paused Claude usage. Preserve protected opening animation and beta gate invariants, then make the smallest source cleanup that improves release evidence quality.

**Tech Stack:** Next.js website, Next.js admin, Node/TypeScript server, Swift iOS app, shell/Xcode verification.

---

### Task 1: Audit Current State

**Files:**
- Inspect: `/Users/kwils/Documents/New project/AGENTS.md`
- Inspect: `/Users/kwils/Documents/New project/docs/KWILS_CURRENT_STATUS.md`
- Inspect: `/Users/kwils/Documents/New project/docs/KWILS_RELEASE_GATE.md`
- Inspect: `/Users/kwils/Documents/New project/ios/KwilsApp/Kwils.xcodeproj/project.pbxproj`

- [x] **Step 1: Confirm repository root**

Run:

```bash
pwd && ls -la
```

Expected: `/Users/kwils/Documents/New project` and product directories including `apps`, `server`, `ios`, and `docs`.

- [x] **Step 2: Run protected guards**

Run:

```bash
npm run verify:opening && npm run verify:gate
```

Expected: both guards print `OK`.

- [x] **Step 3: Scan for removed assistant and old 3D residue**

Run:

```bash
rg -n "Mavis|mavis|AskMavis|Ask Mavis|Kinetic Cat|COMMAND CENTER|Command Center|3D 多智能体|旧 3D 指挥中心" apps/admin/app apps/admin/lib server/src ios .github --glob '!**/*.test.mjs' --glob '!**/node_modules/**' || true
```

Expected: no output in product code.

### Task 2: Remove Stale Shadow Source

**Files:**
- Delete: `/Users/kwils/Documents/New project/ios/KwilsApp/Kwils/Features/CaptureService.swift.bak`
- Inspect: `/Users/kwils/Documents/New project/ios/KwilsApp/Kwils.xcodeproj/project.pbxproj`

- [x] **Step 1: Prove the backup is unreferenced**

Run:

```bash
rg -n "CaptureService\.swift\.bak|CaptureService\.swift" ios/KwilsApp/Kwils.xcodeproj/project.pbxproj ios/KwilsApp/project.yml ios/KwilsApp -g '!**/*.bak'
```

Expected: references only to `CaptureService.swift`, not `.bak`.

- [x] **Step 2: Delete the backup**

Delete:

```text
ios/KwilsApp/Kwils/Features/CaptureService.swift.bak
```

Expected: source scan no longer sees stale backup TODO/mock notes.

### Task 3: Verification

**Files:**
- Verify: root package scripts
- Verify: `/Users/kwils/Documents/New project/apps/admin`
- Verify: `/Users/kwils/Documents/New project/server`
- Verify: `/Users/kwils/Documents/New project/ios/KwilsApp`

- [x] **Step 1: Root verification**

Run:

```bash
npm run typecheck
npm run build
```

Expected: both exit 0.

- [x] **Step 2: Admin verification**

Run:

```bash
cd apps/admin && npm test && npm run typecheck && npm run build
```

Expected: 152/152 tests pass, typecheck/build exit 0.

- [x] **Step 3: Server verification**

Run:

```bash
cd server && npm test && npm run typecheck && npm run build
```

Expected: 82/82 tests pass, typecheck/build exit 0.

- [x] **Step 4: iOS verification**

Run:

```bash
xcodebuild test -project ios/KwilsApp/Kwils.xcodeproj -scheme Kwils -destination 'platform=iOS Simulator,name=iPhone 17'
```

Expected: 45/45 tests pass and `TEST SUCCEEDED`.

### Task 4: Documentation

**Files:**
- Modify: `/Users/kwils/Documents/New project/docs/KWILS_PRODUCT_VISION.md`
- Modify: `/Users/kwils/Documents/New project/docs/KWILS_MASTER_ROADMAP.md`
- Modify: `/Users/kwils/Documents/New project/docs/KWILS_ENGINEERING_BACKLOG.md`
- Modify: `/Users/kwils/Documents/New project/docs/KWILS_CURRENT_STATUS.md`
- Modify: `/Users/kwils/Documents/New project/docs/KWILS_RELEASE_GATE.md`
- Modify: `/Users/kwils/Documents/New project/docs/KWILS_CHANGELOG.md`
- Modify: `/Users/kwils/Documents/New project/docs/KWILS_TECH_DEBT.md`
- Modify: `/Users/kwils/Documents/New project/docs/KWILS_NEXT_SPRINT_PLAN.md`
- Create: `/Users/kwils/Documents/New project/.claude/reports/2026-07-03-codex-release-hygiene-audit-report.md`

- [x] **Step 1: Record exact evidence and boundaries**

Expected: docs state the backup deletion, fresh command results, and unchanged NOT READY release gate.

- [x] **Step 2: Keep next sprint focused**

Expected: docs keep the next work on real iPhone Field QA, production-env browser smoke, Production Chain evidence, and multi-instance SSE.
