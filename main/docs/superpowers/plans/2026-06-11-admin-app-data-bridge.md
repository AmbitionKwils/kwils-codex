# Kwils Admin App Data Bridge Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make Kwils Admin resource actions write to the same backend data that the iOS app reads.

**Architecture:** Add a small admin API surface to the existing Express server and route the Next.js admin resource API through it. The admin UI remains generic, but production data comes from `KWILS_API_BASE_URL`; local fallback keeps the existing mock store usable during backend outages.

**Tech Stack:** Express, node:sqlite `DatabaseSync`, zod validation, Next.js route handlers, Swift iOS API client consumers.

---

### Task 1: Server Admin Resource API

**Files:**
- Modify: `server/schema.sql`
- Modify: `server/src/db/database.ts`
- Create: `server/src/routes/admin.routes.ts`
- Modify: `server/src/app.ts`
- Test: `server/tests/admin.routes.test.ts`

- [ ] **Step 1: Write failing tests**

Test `GET /admin/resources/users`, `PATCH /admin/resources/users/:id`, `GET /admin/resources/content`, and `PATCH /admin/resources/content/:id`.

- [ ] **Step 2: Verify tests fail**

Run `npm test -- admin.routes.test.ts` from `server/`. Expected failure: admin routes return 404 because they do not exist.

- [ ] **Step 3: Add schema columns and admin route**

Add `users.status`, `posts.status`, `videos.visibility`, `venues`, `devices`, and admin resource list/patch DB methods.

- [ ] **Step 4: Verify server tests pass**

Run `npm test -- admin.routes.test.ts` and relevant existing route tests.

### Task 2: Admin Frontend Bridge

**Files:**
- Modify: `apps/admin/app/api/admin/resource/[slug]/route.ts`
- Modify: `apps/admin/lib/admin/data/resources.ts`
- Test: typecheck/build

- [ ] **Step 1: Add backend client inside the route handler**

Route `GET` and `PATCH` to `${KWILS_API_BASE_URL}/admin/resources/:slug`.

- [ ] **Step 2: Preserve mock fallback**

If the backend is unavailable or returns 404 for an unsupported slug, keep the existing in-memory store behavior.

- [ ] **Step 3: Verify admin build**

Run `npm run typecheck` and `npm run build` in `apps/admin`.

### Task 3: App Visibility Behavior

**Files:**
- Modify: `server/src/db/database.ts`
- Existing app code reads the same `/community/feed`, `/posts/:id`, `/videos` endpoints.

- [ ] **Step 1: Filter hidden content from app endpoints**

Make feed/detail/like/favorite ignore posts where `posts.status != 'published'`.

- [ ] **Step 2: Block banned users from login-sensitive actions**

Return a clear error for banned users at login and authenticated writes.

- [ ] **Step 3: Verify product route tests**

Run `npm test -- product.routes.test.ts`.

### Task 4: Deployment

**Files:**
- Private GitHub repo: `AmbitionKwils/kwils-admin`
- ECS auto deploy timer: `kwils-admin-auto-deploy.timer`

- [ ] **Step 1: Run full verification**

Run server tests and admin build locally.

- [ ] **Step 2: Push to private repo**

Push `main`; ECS timer will pull, build, and restart.

- [ ] **Step 3: Verify production**

Check `https://api.kwils.cn/health`, `https://admin.kwils.cn/admin/login`, and an admin resource action.

