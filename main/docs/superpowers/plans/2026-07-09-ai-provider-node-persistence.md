# AI Provider Node Persistence Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Move Kwils Admin AI Provider configuration from admin-only mock state toward a real Node/SQLite metadata and audit backend without storing plaintext API keys.

**Architecture:** Add server-side AI provider tables, database methods, and admin routes protected by `x-admin-token`. Store provider metadata, masked key display, and a non-secret `kms-pending` reference only; do not call paid AI APIs or store usable secrets in this iteration.

**Tech Stack:** Express, TypeScript, Zod, SQLite, node:test, supertest.

---

### Task 1: Server Test Coverage

**Files:**
- Modify: `server/tests/admin.routes.test.ts`

- [ ] **Step 1: Write failing tests**

Add tests that assert:
- `GET /admin/ai-providers` returns built-in providers without plaintext keys.
- `POST /admin/ai-providers` accepts a custom provider and never returns or stores the submitted plaintext key.
- `GET /admin/ai-providers/audit` records metadata-only provider actions.
- routes require `x-admin-token` when configured.

- [ ] **Step 2: Run focused tests to verify RED**

Run: `npm test -- admin.routes.test.ts`

Expected: FAIL because `/admin/ai-providers` does not exist yet.

### Task 2: SQLite Schema And Database Methods

**Files:**
- Modify: `server/schema.sql`
- Modify: `server/src/db/database.ts`

- [ ] **Step 1: Add tables**

Add `ai_providers` and `ai_provider_audit_logs` with strict columns for metadata, masked key display, non-secret key reference, capabilities, default flag, custom flag, timestamps, and audit metadata.

- [ ] **Step 2: Add minimal methods**

Add methods to seed built-in providers, list providers, create custom provider, patch provider, delete custom provider, list audit logs, and record audit entries.

- [ ] **Step 3: Verify tests still fail only at routes if routes not wired**

Run: `npm test -- admin.routes.test.ts`

### Task 3: Admin Routes

**Files:**
- Modify: `server/src/routes/admin.routes.ts`

- [ ] **Step 1: Add request schemas**

Add Zod schemas for create, update, and test connection requests.

- [ ] **Step 2: Add routes**

Add:
- `GET /admin/ai-providers`
- `POST /admin/ai-providers`
- `PATCH /admin/ai-providers/:id`
- `DELETE /admin/ai-providers/:id`
- `GET /admin/ai-providers/audit`
- `POST /admin/ai-providers/test`

- [ ] **Step 3: Keep test connection honest**

Return a safe `not_connected` result when only `kms-pending` secret references exist. Do not attempt paid provider calls.

### Task 4: Verification And Report

**Files:**
- Create: `.claude/reports/2026-07-09-ai-provider-node-persistence-report.md`
- Modify: `docs/KWILS_CURRENT_STATUS.md`
- Modify: `docs/KWILS_CHANGELOG.md`

- [ ] **Step 1: Run focused verification**

Run: `cd server && npm test -- admin.routes.test.ts`

- [ ] **Step 2: Run broader backend verification**

Run:
- `cd server && npm run typecheck`
- `cd server && npm test`
- `cd server && npm run build`

- [ ] **Step 3: Record real/mock boundary**

Document that metadata persistence and audit are real, but usable encrypted secret storage/KMS and live Provider calls are still not connected.
