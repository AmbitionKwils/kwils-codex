# AI Provider Audit Trail Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make sensitive AI Provider configuration actions traceable in the current mock admin system without storing real secrets.

**Architecture:** Keep the existing in-memory provider store and add an in-memory append-only audit list beside it. API routes write redacted metadata-only audit events for create/update/key-update/test/delete, and the provider settings page reads a super-admin-only audit endpoint.

**Tech Stack:** Next.js App Router route handlers, TypeScript, React client component, Node `node:test` source-level regression tests.

---

### Task 1: Add Provider Audit Source Contract

**Files:**
- Modify: `apps/admin/lib/ai-providers.ts`
- Test: `apps/admin/lib/admin/ai-provider-config-source.test.mjs`

- [x] **Step 1: Define `AIProviderAuditLog`**

Add a metadata-only audit type with no key values.

- [x] **Step 2: Add append/list helpers**

Add `recordProviderAudit()` and `listProviderAuditLogs()` backed by process memory.

- [x] **Step 3: Extend source test**

Assert provider source defines the audit type/helpers and does not log `apiKey` values.

### Task 2: Write Audit Events In API Routes

**Files:**
- Modify: `apps/admin/app/api/admin/ai-providers/route.ts`
- Modify: `apps/admin/app/api/admin/ai-providers/[id]/route.ts`
- Modify: `apps/admin/app/api/admin/ai-providers/test/route.ts`
- Create: `apps/admin/app/api/admin/ai-providers/audit/route.ts`
- Test: `apps/admin/lib/admin/ai-provider-config-source.test.mjs`

- [x] **Step 1: Record create/update/delete/test events**

Use session email as actor; log changed field names only, never values.

- [x] **Step 2: Add GET audit endpoint**

Expose newest audit rows to `super_admin` only.

- [x] **Step 3: Extend source test**

Assert API routes call `recordProviderAudit` and audit endpoint exists.

### Task 3: Surface Audit In Provider UI

**Files:**
- Modify: `apps/admin/app/admin/(panel)/settings/ai-providers/AIProvidersClient.tsx`
- Test: `apps/admin/lib/admin/ai-provider-config-source.test.mjs`

- [x] **Step 1: Fetch audit logs with providers**

Keep provider load resilient if audit fetch fails.

- [x] **Step 2: Render recent audit card**

Show actor/action/provider/result/time without secret values.

- [x] **Step 3: Extend source test**

Assert the UI calls `/api/admin/ai-providers/audit` and displays `Provider 操作日志`.

### Task 4: Verify And Document

**Files:**
- Modify: `docs/KWILS_CURRENT_STATUS.md`
- Modify: `docs/KWILS_CHANGELOG.md`
- Modify: `docs/KWILS_TECH_DEBT.md`
- Modify: `docs/KWILS_ENGINEERING_BACKLOG.md`
- Modify: `docs/KWILS_NEXT_SPRINT_PLAN.md`
- Create: `.claude/reports/2026-07-03-ai-provider-audit-trail-report.md`

- [x] **Step 1: Update docs with real/mock boundary**

Document that audit is in-memory mock and production DB audit remains open.

- [x] **Step 2: Run verification**

Run focused source test, admin tests, typecheck, build, and protected opening/gate checks.
