# Admin AI Provider Node Bridge Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the Admin AI Provider settings API prefer the real Node/SQLite Provider backend and fall back to clearly labeled in-memory mock only when Node env is missing or unreachable.

**Architecture:** Add a small server-side bridge under `apps/admin/lib/ai-providers-remote.ts` that mirrors the existing media remote pattern using `KWILS_API_BASE_URL` / `KWILS_NODE_API_BASE` and `KWILS_ADMIN_INTERNAL_TOKEN`. Update the existing Next API routes to call Node first, preserving current super-admin session checks and keeping API keys out of browser responses/logs.

**Tech Stack:** Next.js Route Handlers, TypeScript, node:test source tests, existing Node Admin Provider API.

---

### Task 1: Source Tests For Bridge Semantics

**Files:**
- Modify: `apps/admin/lib/admin/ai-provider-config-source.test.mjs`

- [ ] **Step 1: Add failing tests**

Add tests asserting:
- a new `lib/ai-providers-remote.ts` exists and reads `KWILS_API_BASE_URL` / `KWILS_NODE_API_BASE` plus `KWILS_ADMIN_INTERNAL_TOKEN`.
- all four Provider API routes import and call the remote bridge before mock fallback.
- route responses include a `source` marker: `node` when remote succeeds and `mock-memory` when falling back.
- source files do not include plaintext/demo API keys.

- [ ] **Step 2: Run tests to verify RED**

Run: `cd apps/admin && npm test -- lib/admin/ai-provider-config-source.test.mjs`

Expected: FAIL because `lib/ai-providers-remote.ts` does not exist yet and routes do not call it.

### Task 2: Remote Bridge

**Files:**
- Create: `apps/admin/lib/ai-providers-remote.ts`

- [ ] **Step 1: Implement server-side Node helper**

Create functions:
- `nodeAIProvidersConfigured()`
- `listRemoteAIProviders()`
- `createRemoteAIProvider(input)`
- `patchRemoteAIProvider(id, input)`
- `deleteRemoteAIProvider(id)`
- `testRemoteAIProvider(providerId)`
- `listRemoteAIProviderAudit()`

Each function should return `null` on missing env or unreachable Node, never throw secrets, and use `x-admin-token` only server-side.

### Task 3: Route Wiring

**Files:**
- Modify: `apps/admin/app/api/admin/ai-providers/route.ts`
- Modify: `apps/admin/app/api/admin/ai-providers/[id]/route.ts`
- Modify: `apps/admin/app/api/admin/ai-providers/audit/route.ts`
- Modify: `apps/admin/app/api/admin/ai-providers/test/route.ts`

- [ ] **Step 1: GET/POST routes**

Try Node bridge first. If it returns data, respond with `source: "node"`. If it returns null, use existing mock store and respond with `source: "mock-memory"`.

- [ ] **Step 2: PATCH/DELETE routes**

Try Node bridge first, preserve Node status/error when Node is configured and returns an explicit response. If Node is not configured/unreachable, use existing mock behavior.

- [ ] **Step 3: Test route**

Try Node `/admin/ai-providers/test` first. It should surface honest Node statuses such as `kms_not_connected`; fallback mock may still use current local connection behavior.

### Task 4: Verification And Docs

**Files:**
- Modify: `docs/KWILS_CURRENT_STATUS.md`
- Modify: `docs/KWILS_CHANGELOG.md`
- Modify: `docs/KWILS_ENGINEERING_BACKLOG.md`
- Create: `.claude/reports/2026-07-09-admin-ai-provider-node-bridge-report.md`

- [ ] **Step 1: Run admin verification**

Run:
- `cd apps/admin && npm test`
- `cd apps/admin && npm run typecheck`
- `cd apps/admin && npm run build`

- [ ] **Step 2: Run protected root checks**

Run:
- `npm run verify:opening`
- `npm run verify:gate`

- [ ] **Step 3: Record boundary**

Document that Provider settings now have a Node persistence path, but usable encrypted secret storage and real AI calls still require KMS/Secret Manager.
