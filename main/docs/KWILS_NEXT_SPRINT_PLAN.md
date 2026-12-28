# Kwils Next Sprint Plan

Updated: 2026-08-09

## 2026-08-09 Priority Order

1. Run signed-in physical-iPhone network acceptance when the operator is available: launch, authentication refresh, recording list, upload initiation, offline/online recovery, and timeout copy.
2. Connect one physical Edge Gateway adapter and prove device discovery, preview, start/pause/resume/stop, finalized manifest, checksum, transfer, and exact Replay playback.
3. Add field measurements for tap-to-device-selector, reconnect time, long-file transfer, and recovery from gateway interruption.
4. Continue Replay responsiveness and visual consistency after the network/device evidence is archived. Keep Live work last.
5. Exercise Replay with a large real-device library and archive tap-to-detail plus first-scroll frame timing; the duplicate/per-item persistence bottleneck is already removed in source.

## 2026-08-05 Immediate Priorities

1. Run the local reference Edge Gateway and the installed iOS build on the same LAN, complete pairing, preview, start/pause/resume/stop, checksum-verified download, and exact Replay playback. Verification: archived real-device LAN evidence; no cloud deployment.
2. Connect the first approved industrial camera and prove preview, control, reconnect, storage failure, hardware checksum, timecode, and long-file transfer. Verification: archived physical-hardware evidence and exact Replay playback.
3. Add a DJI adapter only after the target model and approved SDK terms are fixed. Verification: the same hardware matrix as the industrial-camera path.
4. Complete paired-iPhone Replay acceptance for real local playback, edit/export/share, deletion recovery, relaunch, and weak-network recovery.
5. Keep Live deferred until recording and Replay pass the physical gates above.

## Current Sprint Direction

Replay, Capture, and long-running video-AI work now have shared typed presentation models plus deterministic UI proofs for their critical failure/recovery, record/save/handoff, and cross-page task loops. The existing release tooling remains available, but until deployment approval or production credentials are provided, engineering continues on software-only product quality and does not rerun unrelated website guards. External release blockers remain (in priority order, max 5):

1. Configure production Admin authentication (`ADMIN_LOGIN_EMAIL`, scrypt `ADMIN_LOGIN_PASSWORD_HASH`, strong `ADMIN_JWT_SECRET`), deploy the current Admin build, then verify that development accounts are rejected and the stale old AI Agent/orb UI is gone. Current online Admin remains P0 vulnerable until this deployment happens.
2. ~~Add Release Cockpit tracking for the latest `production-browser-smoke` archive/review state~~ — done 2026-07-02(「Production Smoke Evidence」溯源卡 + 纯归约 + 7 测试,见 CHANGELOG)。
3. After the auth-safe Admin deployment, run `browser-smoke:production-env` against the real deployed admin URL with the authorized account, then import and review the generated summary.
4. Logged-in real-device production chain validation: open `/admin/media/dashboard` -> `Production Chain Evidence`, copy `npm run production-chain:qa -- --operator "<operator-name>"`, add the 8 evidence files listed in the panel, rerun with `npm run production-chain:qa -- --resume runs/production-chain/<timestamp> --operator "<operator-name>"`, paste the generated `SUMMARY.md` or `SUMMARY.json`, then have a reviewer accept it.
5. Shared event bus plan for multi-instance SSE.

Software-only execution order:

1. Add a real background-completion notification strategy(APNs or an explicitly local-only fallback) without claiming foreground SSE continues while the App is suspended.
2. Run the App against the deployed API with an authorized test account when one is available; verify upload -> remote video -> AI result -> Replay without deploying or changing production configuration.
3. Use the connected physical iPhone to close interruption, backgrounding, weak-network resume, and real-camera evidence through the existing Field QA path.

## Completed Since Last Plan

- Enterprise AI task activity loop (2026-07-25): a persistent actionable activity band now exposes failed and running AI work across the App and opens Replay directly at the filtered AI Task Center. One typed presentation source drives progress, errors, local/cloud execution, Provider/model, related recording, retry, and confirmed cancellation. New tasks require explicit recording selection instead of silently targeting the first asset, and local-first Replay is no longer login-gated. Verified with 68/68 unit tests and 3/3 Replay/Capture/AI XCUITests. Remaining: background completion delivery and authorized deployed-API/device evidence.
- Enterprise Capture lifecycle (2026-07-25): one typed state/presentation path now drives both Capture entry surfaces from permission and device preparation through recording, finalize, local save, Replay handoff, success, and recovery. The fake timed “回放已生成” flow is removed. A deterministic simulated-camera XCUITest proves the complete user loop; 63/63 unit tests and the combined Replay/Capture 2/2 UI suite pass. A minimal `npm run ios:device-install` command now builds, installs, and launches the verified Debug version on the first ready paired iPhone without printing device identifiers. The paired phone was disconnected during this run, so physical installation remains pending until reconnection; full Field QA still remains a separate release boundary.
- Enterprise Replay pipeline presentation (2026-07-25): one typed 14-phase model now drives title, detail, progress, tone, recovery, and accessibility across Today, Replay, Profile, Media Workbench, and detail. A DEBUG-only deterministic UI scenario proves upload failure -> retry -> progress -> honest terminal result. Verified 59/59 unit tests and 1/1 XCUITest on iPhone 17 simulator. Remaining: authorized deployed-API validation and real-device interruption evidence, not more Replay status plumbing.
- Replay in-context recovery (2026-07-25): typed recovery is derived from real upload and AI queues, the library and video detail expose exact reasons and direct actions, login remains a real authentication gate, retries target original tasks, and audit/persistence happen before execution. Multi-job retry excludes non-recoverable jobs. The progress presentation and first UI automation are now completed by the enterprise Replay item above. Remaining: authorized deployed-API validation.
- Unified Capture release pipeline (2026-07-25): new recordings now follow one owned, persisted path from Capture through resumable multipart upload, remote-video hydration, cloud AI queue, and Replay status. Duplicate legacy upload/auto-edit launches are removed for new recordings while old recordings retain compatibility. Upload and AI execution are single-flight under concurrent wakeups, cloud jobs cannot start before `remoteVideoID`, and cancelled jobs ignore late results. Verified full iOS 54/54 plus exact-once multipart completion and fresh-Store restart recovery coverage. Remaining: physical-iPhone interruption/relaunch evidence and deployed `/media/uploads/*` contract verification.
- Foreground AI-job realtime loop (2026-07-25): Node now provides a Bearer-authenticated user stream with server-side `userId` filtering; iOS consumes it while active, ignores its own sync echo, refreshes on admin retry/cancel, reconnects with bounded backoff, and automatically falls back to active-job polling. `NWPathMonitor` now supplies the real connection type and upload-policy decision. Verified iOS 48/48, Node 95/95, server typecheck/build. Remaining: production proxy evidence, multi-instance shared bus, APNs background notification, and physical-device weak-network QA.
- Explicit Capture mode loop (2026-07-25): `比赛` / `训练` / `自由录制` now use one canonical typed model from both iOS Capture entry surfaces through recording persistence, media session/asset state, Node sync validation, and Admin operator labels. Mode is frozen during a recording, and dead quality/storage/AI setup toggles plus fixed `4K/60` claims were removed. Verified iOS 46/46, Node 93/93, Admin 167/167, server/admin typecheck and production builds. Remaining: physical-iPhone camera and weak-network Field QA evidence, not more mode plumbing.
- Enterprise AI Provider operations workspace (2026-07-25): `/admin/settings/ai-providers` now uses a route-aware master/detail control surface instead of rendering six full forms at once. It shows default/fallback order, credential readiness, active model, priority, persisted connection health, unsaved state, explicit save/test/key feedback, and two-step custom-Provider deletion. Connection tests persist structured status, time, latency, discovered model count, and redacted result message through SQLite/Node DTO/Admin bridge; Base URL or API Key changes clear stale health. Verified in software-only scope with Provider source contract 13/13, full Admin 167/167, Node 92/92, both TypeScript checks, and both production builds. Remaining: auth-safe Admin deployment followed by desktop/mobile and real Provider online verification.
- Admin AI Provider Gateway + persistent fallback priority (latest 2026-07-25): Gateway behavior, Admin smoke UI, request-level fallback switch, and SQLite-backed `fallbackPriority` are implemented; lower priority numbers are tried first. Verified server 92/92, Provider source contract 10/10, server/admin typecheck/build. Remaining: streaming, tool calling, retry/backoff, production KMS/Secret Manager, real Provider credentials, pricing/cost accounting, prompt templates, and cost display.
- Admin AI Provider local encrypted Secret Store (2026-07-09, Codex continuation; Claude paused): Node Provider API keys can now be stored as local AES-GCM encrypted refs when `KWILS_AI_PROVIDER_SECRET_KEY` is configured. `/admin/ai-providers/test` can decrypt only on the server and run a real OpenAI-compatible `/models` connectivity probe, while responses/audit/UI stay redacted and distinguish `local_encrypted` from `kms_pending`. Verified with RED->GREEN server coverage, server 87/87, server typecheck/build, admin 159/159, admin typecheck/build, protected opening/gate checks, and sensitive scan. Remaining: cloud KMS/Secret Manager, key rotation, advanced fallback policy, real provider production credentials, and cost accounting.
- Admin AI Provider Node bridge (2026-07-09, Codex after Claude pause): Next admin Provider API routes now use a server-side bridge to Node `/admin/ai-providers` first and fall back to mock only when Node env is absent or unreachable. Responses are explicitly labeled `source: "node"` or `source: "mock-memory"`, and the internal token stays server-side. Verified with provider source tests 158/158, admin typecheck/build, server 86/86, and protected opening/gate checks. Remaining: KMS/Secret Manager, real provider connection testing, live model invocation, and production cost/log accounting.
- Admin AI Provider source visibility (2026-07-09, Codex continuation): `/admin/settings/ai-providers` now shows Provider 数据源, 审计来源, local encrypted status, and KMS 待接入 status so operators can distinguish Node-backed metadata, mock fallback, server-local encrypted keys, and still-pending KMS rows. Verified with provider source tests 159/159, admin typecheck/build, and protected opening/gate checks. Remaining: connect production KMS/Secret Manager and live model calls.

- AI Provider audit trail (2026-07-03, Codex after Claude pause): Provider create/update/API-key-update/delete/test-connection now writes metadata-only in-memory audit rows, `GET /api/admin/ai-providers/audit` exposes recent rows to super_admin, and `/admin/settings/ai-providers` shows a `Provider 操作日志` card. Verified with focused source regression tests plus admin test/typecheck/build and protected opening/gate checks. Remaining: durable DB audit and KMS-backed key storage.

- AI Provider key-honesty hardening (2026-07-03, Codex after Claude pause): built-in cloud providers no longer seed fake `DEMO_*` keys, `/admin/settings/ai-providers` shows `未配置 Key` until an admin enters a key, and the page copy states the current storage is mock-only and production needs DB + KMS. Verified with a focused source regression test plus admin test/typecheck/build and protected opening/gate checks. Remaining: real durable provider storage and real provider API credentials.

- Codex release-hygiene audit after Claude pause (2026-07-03): confirmed Claude should not be used until the user reauthorizes it, re-ran the highest-signal validation set, and removed stale `ios/KwilsApp/Kwils/Features/CaptureService.swift.bak` after confirming Xcode does not reference it. Verified: protected opening/gate guards, root typecheck/build, admin 152/152 + typecheck/build, server 82/82 + typecheck/build, iOS 45/45 simulator tests, and old assistant/old 3D residue scan. Remaining: the same real-evidence P0s.

- iOS Field QA Guided Evidence Wizard (2026-07-03, Codex takeover after Claude stayed idle): Media Workbench -> `现场 QA` now shows the same 7 ids and evidence paths used by `device-field-qa.sh` / release cockpit, keeps screenshot items blocked until a human supplies files, and copies a redacted `Field QA Evidence Guide` for `evidence/field-release-qa-summary.txt`. Verified: focused iOS tests 3/3 after RED failure. Remaining: real iPhone evidence files and reviewer acceptance.

- Production Chain `SUMMARY.json` Import Hardening (2026-07-03, Codex takeover after Claude did not report): `/admin/media/dashboard` can now paste the generated `SUMMARY.json` as well as `SUMMARY.md`. The parser only counts `PASS` rows with non-empty evidence, keeps `MANUAL` / `BLOCKED` / malformed JSON missing, enforces `environment=production-chain`, and redacts stream-key/signed-token shapes before display/archive. Verified: focused tests 36/36, admin 152/152, typecheck, build, fallback/live-local browser smokes, protected opening/gate checks, and product-code old-assistant/old-3D residue scan. Remaining: real iPhone production-chain files and reviewer acceptance.

- Production Chain Operator UI + Reviewer Handoff polish (2026-07-03): `/admin/media/dashboard` now shows exact create/resume runner commands, safe copy buttons, `SUMMARY.md` paste guidance, and the 8 required evidence file names from shared definitions; incomplete summaries are explicitly `BLOCKED` only. The Release Reviewer Pack next actions and JSON now include the runner commands and `docs/KWILS_PRODUCTION_CHAIN_QA.md`. Verified: focused tests 38/38. Remaining: real iPhone production-chain files and reviewer acceptance.

- Production Chain Real Runner (2026-07-03): root command `npm run production-chain:qa` now creates/resumes a timestamped `runs/production-chain/<timestamp>/` folder with `SUMMARY.md` and `SUMMARY.json`, the exact 8 production-chain ids, PASS/MANUAL/BLOCKED classification, defensive redaction, and a safe admin import block that cannot make incomplete evidence READY. Verified: focused runner tests 4/4 and a local BLOCKED example run. Remaining: real iPhone production-chain files and reviewer acceptance.

- Production Chain Evidence Wizard (2026-07-02): added the 8-item production-chain evidence parser/evaluator, dashboard intake panel, release-check provenance, reviewer-pack integration, browser-smoke assertions, and docs/report. Verified: focused tests 14/14, admin 143/143, typecheck, build, fallback/live-local browser smokes, production-env missing-config BLOCKED evidence, and root opening/gate guards. Remaining: a real logged-in iPhone production-chain run and reviewer accepted evidence.

- Goal progress/action cockpit refinement (2026-07-02): added the shared `apps/admin/lib/admin/goal-progress.ts` source, [KWILS_GOAL_PROGRESS.md](KWILS_GOAL_PROGRESS.md), dashboard progress card, full release-check progress panel, structured P0-P4 action objects(owner/evidence/link/command), and a safe command-copy button that does not read env or touch secrets. Admin smoke now guards the dashboard entry, release-check panel, doc/source percentage consistency, and copy safety. Verified: admin 111/111, typecheck, build, root verify:opening/gate.

- Production Smoke evidence import and cockpit tracking (2026-07-02): `browser-smoke:production-env` now writes redacted `SUMMARY.md` / `SUMMARY.json` for PASS/FAIL/BLOCKED, `/admin/media/dashboard` has a client-safe import panel that archives only recognized production summaries to `environment=production-browser-smoke`, and `/admin/release-check` shows the latest production-smoke archive/review state in the Production Smoke Evidence card. Fallback/live-local/failing summaries are forced to BLOCKED. Verified: helper/import/provenance tests, admin 129/129, typecheck, build, fallback/live-local browser smokes, root verify:opening/gate. Remaining: a real production-env run with authorized QA credentials.

- Closed-loop release-readiness re-audit (2026-07-02, `.claude/tasks/2026-07-02-release-ready-closed-loop-task.md`): re-ran the full fast-check suite (`verify:opening`/`verify:gate`, admin typecheck/86 tests/build/both browser smokes, server typecheck/82 tests/build) and both required residue scans fresh — all clean, no contract mismatch found between admin and Node routes. Found and fixed (with Codex) a real evidence-safety gap in `device-field-qa.sh`: install/launch `devicectl --json-output` was persisting raw JSON before redaction; now routed through a temp file + redaction step, with the exit trap hardened to also clean up those raw temp files on interruption. Re-verified live against the real paired iPhone (detection/build/install/launch PASS, redaction and `--resume` both confirmed). No other source changes were needed. See `.claude/reports/2026-07-02-release-ready-closed-loop-report.md`.

- Real-device Field QA runner (2026-07-01): `npm run ios:field-qa` (`ios/KwilsApp/scripts/device-field-qa.sh`, see [KWILS_FIELD_QA.md](KWILS_FIELD_QA.md)) makes item 1 below executable instead of an unstructured manual task. It detects a paired physical iPhone (devicectl + xctrace text-only fallback), builds/installs/launches using existing signing, and writes a redacted, git-ignored evidence folder feeding the existing release-evidence archive (`environment: device-field-qa`). Follow-up hardening now redacts full physical-device UDIDs and backend-internal-token env-var names in generated evidence, existing local runs were scrubbed, and `--resume runs/field-qa/<timestamp>` refreshes the same evidence folder after operators add manual screenshots/text. Verified live against a real device across multiple runs, hitting genuine first-install-trust and Wi-Fi-tunnel-flakiness errors that it reported honestly. It does not perform the manual capture/upload/live-relay/admin-visibility checks themselves — those still require a human with the device, listed as a checklist in the script's output.

- Production-env admin browser smoke entry (2026-07-02): `cd apps/admin && npm run browser-smoke:production-env` now requires explicit `https://` `ADMIN_BROWSER_SMOKE_BASE_URL` plus runtime QA login env, then checks deployed admin pages for live labels/no demo markers/no DOM secret leakage. Safety paths are verified locally (missing URL, missing credentials, non-HTTPS URL all BLOCKED exit 2). No real production URL/credential was used yet, so this is an executable entry, not completed production evidence.

- iOS local product smoke (2026-07-01): `xcodebuild build`+`test` on iPhone 17 sim → BUILD/TEST SUCCEEDED, 42/42; app installs + launches offline/local and renders honestly (`本地录像`, honest login/SSO/live-relay/AI/storage/payment copy, no `服务器待上线` user copy, no hardcoded token). Local Node via Xcode DEBUG `KWILS_API_BASE_URL` env (no secrets). Now a repeatable product-flow smoke via `npm run ios:smoke` that verifies genuine reachability + honesty (negative + positive static scans, then a 5-surface walk — today/replay/record+live-relay-entry/arena/profile — checking process-alive AND a DEBUG-only os.Logger render marker per surface via `simctl spawn log stream`, Profile requiring `detail=unauthenticated`, plus per-surface screenshots) and the stray `CaptureService.swift.bak` was removed. Remaining: real iPhone Capture/live/production chain (P0); no macOS CI runner was added (kept local-only to avoid paid runner minutes).

- Fully removed remaining old assistant routes, components, API handlers, and `lib` modules.
- Re-verified admin: 86/86 tests, typecheck, and production build.
- Re-verified server: 82/82 tests, typecheck, and build.
- Re-verified iOS: 42/42 simulator tests, including active-job polling decision, field-release QA diagnostics, and the explicit live-relay state model (unauthenticated/backendUnavailable/relayUnavailable/requestFailed/configured/ready).
- Added iOS Field Release QA: Media Workbench -> `现场 QA` now summarizes capture/upload/remoteVideoId/network/local AI/cloud AI readiness and provides a copyable release-check summary.
- Added admin QA Evidence Workbench: `/admin/media/dashboard` now turns production preflight plus manual QA requirements into an operable local draft with status/evidence/owner fields and redacted copy text.
- Re-verified iOS after Field Release QA: 39/39 simulator tests.
- Updated release gate to reflect that local automation is green but physical-device/prod validation is still required.
- Fixed App live-center cloud relay UX so unauthenticated access prompts login instead of claiming the server is offline; simulator runtime walkthrough confirmed the corrected message.
- Added Admin Browser Smoke (`cd apps/admin && npm run browser-smoke`) for `/admin/login`, `/admin/media/config`, `/admin/release-check`, and `/admin/media/dashboard`, with DOM checks for no old assistant/old-3D residue, no internal token/header/API-key-looking exposure, and honest unconfigured-backend states. It caught and fixed a fallback-copy token-env-name leak.

## Completed Sprint Goal

Turn the admin media console from a read-only visibility layer into an operational control surface.

## Completed

- AI job retry/cancel backend operation, audit logging, admin proxy route, UI actions, tests, and build verification.
- Admin retry/cancel UX polish: loading state, disabled state, success/failure notice, cancellation confirmation, error copy, and focused unit tests.
- App AI job status pullback from `GET /media/jobs`, including stale sync protection and iOS media workbench refresh wiring.
- App queue resume guard after remote merge, so non-runnable cloud video jobs are not executed without remote video context.
- Recording session metadata sync from iOS to Node to admin recordings, replacing hardcoded recording specs with real resolution/frame rate/session/camera/capture/failure fields.

## Acceptance Criteria

- `PATCH /admin/media/ai-jobs/:id` supports `retry` and `cancel`.
- Wrong or missing `x-admin-token` returns 401.
- `retry` resets failed jobs safely, increments retry count, clears error, and writes audit.
- `cancel` only works for active jobs and writes audit.
- Invalid state/action returns clear error code.
- Failed-jobs and AI-jobs admin pages call real operations and show success/failure feedback.
- Cancelling an active job requires inline confirmation before the live request is sent.
- Full server/admin typecheck, tests, and builds pass.

## Next Sprint Goal

Prove the media loop on a real device and production-like environment.

## Next Acceptance Criteria

- Real iPhone: record -> save -> exactly one upload begins/resumes -> cloud AI waits for the returned remote video id -> Replay and Admin show the same recording/job state.
- Interrupt the upload by backgrounding, relaunching, and changing Wi-Fi/cellular state; no duplicate multipart completion or duplicate standard AI job set may be created.
- Real iPhone: use Media Workbench -> `现场 QA` after each run; unresolved blocked/warning items must be resolved or explicitly accepted before beta.
- Weak network: paused/interrupted upload resumes or fails with clear copy; no fake success state.
- Admin live env: `KWILS_API_BASE_URL`/`KWILS_ADMIN_INTERNAL_TOKEN` configured server-side, token not exposed to browser, media pages show live labels.
- SSE proxy works through the deployed reverse proxy, or release docs explicitly mark it as local/single-instance only.
- Admin QA Evidence Workbench is filled with real evidence, copied from redacted text, archived outside the browser, and remains free of tokens/API keys.
- Browser smoke covers 8 admin pages in fallback, configured/live-local Node, and now has a production/preproduction mode. The production mode must be run with explicit runtime env and should show live backend labels, no demo data markers, and no DOM secret leakage.
- Server/admin/iOS verification stays green after any change.

## Next Best Task After Cleanup

- Execute the new iOS `现场 QA` gate on a real iPhone after one successful capture/upload/AI cycle, then paste the summary into the admin QA Evidence Workbench and archive the redacted output.
- Configured/live-local browser smoke is done (`browser-smoke:live-local`); production-env command and Admin import now exist, so the next step is to add release-check cockpit tracking, then run it with an authorized deployed admin URL and QA credentials and archive the redacted output into release evidence.


---
## 2026-06-20 · 移除旧助手壳 + 旧 3D 指挥中心
- 删除旧助手页面、API、配置页、首页 3D 舞台、助手库、包导出、顶部按钮、模块入口和导航组。
- 保留并中性化:`/admin/settings/ai-providers` 改读新建的中性 `lib/ai-providers`(纯内存、无 fs,杀掉 Turbopack NFT 警告)+ 新 `/api/admin/ai-providers[/[id]|/test]`;命名为 AI Operations Provider。
- 后台首页改为中性 Hero,突出 Media Operations(媒体控制台/AI任务/失败任务)。
- 删除旧助手/旧指挥中心全局 CSS 死代码。
- 验证:admin typecheck 0、`next build` 成功且无旧助手/NFT 警告、无旧助手路由产出;server 仍 47/47。
- 当时下一步 recording session metadata 已完成;当前下一步是 admin AI job UX polish。

---
## 2026-06-20 · App 拉回后台 AI Job 状态
- 已完成:App 从 `/media/jobs` 拉回后台 retry/cancel 后的 AI job 状态。
- 已完成:后端用 `updatedAt` 拦截旧 App sync 覆盖后台新状态。
- 已完成:iOS 媒体工作台/AI 任务中心自动刷新并支持下拉刷新。
- 当时下一步交接任务已完成:recording session metadata now persists and renders in admin recordings.

---
## 2026-06-20 · 真实录制会话元数据闭环
- 已完成:App 录制资产同步真实 `resolution/frameRate/sessionState/cameraSlotIds/activeSlotId/captureMode/failureReason`。
- 已完成:Node schema/migration/`/media/sync` 持久化上述字段。
- 已完成:Admin recordings 用真实元数据展示规格、机位、模式、会话状态和失败原因。
- 已验证:server 49/49、admin typecheck/build、iOS 37/37。
- 下一步交接任务:Polish admin AI job retry/cancel UX with success toasts, disabled-state copy, and optional confirmation for cancellation.


---
## 2026-06-18 · App 拉回后端 AI Job 状态(闭环)
- 后端:新增 `GET /media/jobs`(鉴权,仅返回当前用户的 AI jobs;复用 `database.listUserMediaAIJobs`,LEFT JOIN media_assets 出 asset_title)。与 Codex 并行实现去重后保留单一路由/方法。
- iOS:`MediaStore.refreshRemoteAIJobs()` GET /media/jobs → `mergeRemoteAIJobs` 合并后台改动(state/progress/error/retry_count),更新 asset.aiState;在 AI 任务中心 `.task` + 下拉 `.refreshable`、媒体工作台进入时调用。**闭环增强**:合并后调 `resumeAIQueue()`,后台 retry 置为 queued 的任务在 App 端真正重新执行,不再停留在旧单向 push 状态。
- 测试:server 50/50(含 /media/jobs 未登录 401、只返回本人、admin retry→queued、admin cancel→cancelled 经 /media/jobs 端到端;并保留 multipart 严格校验与 retry/cancel PATCH 测试)。
- 验证:server typecheck/test/build 通过;admin typecheck/build 通过、无旧助手/NFT 残留;iOS xcodebuild 通过(见交付清单)。
- 仍 mock/预留:`/media/jobs` 读 media_ai_jobs 表(由 App push 落库),非实时推送;后台 retry/cancel 仅改 DB 状态,App 需进入页面/下拉才拉取(无服务端主动 push/长连接)。
- 下一步:assets/exports 的运维操作(如重新上传)闭环;或服务端事件推送(SSE/WebSocket)做近实时同步。


---
## 2026-06-21 · 媒体 AI Job 近实时同步(SSE)+ admin 实时接入 + 媒体页 smoke
**真实功能**
- server:`MediaEventBus`(进程内广播)+ `GET /admin/media/events`(x-admin-token SSE 流,含 heartbeat、retry: 重连提示、interval.unref 不阻塞退出)。`PATCH /admin/media/ai-jobs/:id`(retry/cancel)与 `POST /media/sync` 写库后 `publish` `media_ai_job.updated` / `media_asset.updated`。测试 56/56(新增事件总线/SSE 鉴权/retry·cancel·sync 触发事件 6 项)。
- admin:Next 同源代理 `GET /api/admin/media/events`(校验管理员登录 → 用 token 连 Node,token 不进浏览器);`MediaLiveBanner`(EventSource + 纯 reducer `media-events-client.mjs`)接入 /admin/media/ai-jobs 与 /failed-jobs:有新状态显示「N 条新状态更新·点击刷新」(router.refresh 重新拉真实数据,非假实时),断线显示「正在重连」,未连后端显示「未连接实时事件流」。admin 测试 17/17(新增实时 reducer 5 项 + 媒体页 smoke 5 项)。
- 媒体页 smoke(`media-pages-smoke.test.mjs`,可重复跑、无需浏览器):六页存在、全树无旧助手/旧 3D 指挥中心残留、recordings 不再硬编码 1080p、ai-jobs/failed-jobs 含 retry/cancel 操作区与实时横幅。
- env:`.env.example` 去掉无用的旧助手命名 env;补 `KWILS_NODE_API_BASE` 别名说明 + 媒体控制台「配齐→真实+SSE / 缺→演示数据且明确标注」行为。

**mock / 预留**
- SSE 为进程内单实例广播(无 Redis/多副本扇出);admin 范围广播(非按 user/角色细分)。
- 浏览器实时仅 ai-jobs/failed-jobs 两页接入;其它媒体页仍靠进入/手动刷新。
- 实时 HTTP 流的端到端测试用「事件总线投递 + 鉴权 401 + 帧格式」覆盖(SSE 长连用 supertest 直测会挂,故未做真连读流断言)。

**风险 / 待 Codex 验收**
- 多实例部署时 SSE 需共享总线(Redis pub/sub 或 sticky)。
- EventSource 通过 Next 代理透传上游 ReadableStream,需在真实部署确认不被缓冲(已设 no-transform / X-Accel-Buffering: no)。
- iOS 本轮未改(App 仍用 /media/jobs 拉取 + resumeAIQueue 闭环);App 侧实时(SSE/长连)为后续。

**命名**:全程统一使用「旧助手 / 旧 3D 指挥中心」,无任何旧产品名残留。


---
## 2026-06-28 · 发布就绪:admin 媒体页 smoke 增强 + 生产预检面板 + iOS 轮询有界确认
**真实功能**
- admin smoke(`media-pages-smoke.test.mjs`,纯 Node、可重复)新增:六数据页均有 live/demo 标识(LiveBadge);列表页 DataTable 均有 empty 空态(避免空白页);recordings 暴露真实采集元数据(r.resolution / 帧率 / 机位 / 模式 / 会话状态,非固定 1080p);**admin 内部 token 不进浏览器**(MediaLiveBanner 走同源 `/api/admin/media/events` 代理、不含 token;代理路由服务端注入 token)。
- 修复:`/admin/media/audit` 的 DataTable 缺 empty 空态(真实空白页风险)→ 补「还没有媒体审计记录」。
- 生产预检:`lib/media/media-preflight.mjs` 纯函数 `buildPreflightReport`(Node API/SSE/失败任务 门禁 pass·warn·fail + 发布前 QA 必检清单 + blockers)+ `MediaPreflightPanel.tsx` 紧凑面板,接入 `/admin/media/dashboard`(在 Media Health 下方)。
- iOS:确认 `JobStatusRefreshCoordinator` **有界轮询**(无活跃任务即 break、`.onDisappear` 停),不做无限后台轮询;本轮未改 iOS。

**mock / 预留**
- 历史状态:当时未引入 Playwright 浏览器 smoke,仅有纯 Node smoke;2026-06-30 已补齐核心 fallback 页面 browser smoke,剩余为 configured/live Node 路径。
- 预检为只读汇总,不自动修复;真实门禁仍需人工确认 QA 清单。

**验证**:server typecheck + 56/56 + build;admin 30/30 + typecheck + build;iOS 未改(保持 39/39);旧名残留扫描源码为空;保留项(multipart 严格校验×4、retry/cancel×2、/media/jobs、SSE)全在。

**命名**:全程统一「旧 3D 指挥中心」中性词,无任何旧产品名残留。

---
## 2026-06-28 · 发布证据模板完成
- 已完成:`media-release-evidence.mjs` + 测试 + 类型声明 + Dashboard Preflight 面板接入。
- 已验证:admin 34/34、typecheck、build。
- 下一步最短路径:拿真实 iPhone 和生产环境跑一遍,把每条证据填进模板;没有证据的项继续按 blocker 处理。

---
## 2026-06-28 · QA Evidence Workbench 完成
- 已完成:`MediaReleaseEvidencePanel.tsx` 可操作工作台、本机 localStorage 草稿、复制/手动复制 fallback、PASS 但无证据仍 blocked 的纯逻辑。
- 已验证:admin 37/37、typecheck、build。
- 下一步最短路径:真实 iPhone + 生产 Node/SSE/存储检查 → 填入工作台 → 归档脱敏输出。

## 2026-06-28 · 发布证据归档落真实后端
- 已完成:`media_release_evidence` SQLite 表 + `KwilsDatabase` 读写方法;Node `POST/GET /admin/media/release-evidence`(x-admin-token,入库前服务端再脱敏);admin `remote.ts` 归档/列表 + 同源代理路由 `app/api/admin/media/release-evidence/route.ts`(校验登录、令牌仅服务端注入);`MediaReleaseEvidencePanel` 新增「归档到后端」按钮,未配置后端时如实提示「只能本机草稿」。
- 已验证:server typecheck + 59/59(新增归档落库/列表、再脱敏、token 守卫 3 项);admin typecheck + 38/38 + build;运行中 admin 预览端到端确认代理鉴权与未配置降级路径。
- 真实 vs 本地:SQLite 落库为真实功能且有测试;生产需服务端配置 `KWILS_API_BASE_URL` + `KWILS_ADMIN_INTERNAL_TOKEN` 后才生效。审批流程与面板内「历史归档列表」尚未做。
- 下一步最短路径:① 面板内展示最近归档列表(GET 已就绪,只差 UI);② 归档审批/签字流程;③ 真实 iPhone + 生产环境跑 QA 并把脱敏证据归档。

## 2026-06-28 · 发布证据归档可查/可审最小闭环
- 已完成:面板新增「最近归档记录(后端)」——挂载后 GET 列表、展示最近 5 条(时间/操作人/环境/结论/ready/阻塞·提醒数/短 id)、归档成功自动刷新、加载/空/错误/未配置态齐全、未配置后端如实显示「后端未配置,暂无历史归档」。单条详情:Node `GET /admin/media/release-evidence/:id`(x-admin-token,404 明确)+ admin 同源代理 `app/api/admin/media/release-evidence/[id]/route.ts`(校验登录、令牌仅服务端注入)+ `remote.ts getReleaseEvidence(id)`;列表点开展开脱敏 `evidence_text` 与 `summary_json` 摘要,浏览器源码不含 token。
- 已验证:server typecheck + 61/61(新增 GET-by-id 成功/404、by-id token 守卫)+ build;admin typecheck + 39/39(新增历史列表 + by-id 代理 smoke)+ build;旧助手/旧 3D 残留扫描为空;运行中 admin 预览端到端确认历史区块与未配置降级路径。
- 真实 vs 本地:列表/详情/再脱敏/登录代理/内部 token 守卫均为真实功能且有测试;生产需配置 env 后生效。审批/签字流程仍未做。
- 仍阻塞(发布门禁未转 READY):真实 iPhone 现场 QA、生产 env 配置、生产 SSE/存储验证。
- 下一步最短路径:① 归档审批/签字(状态机 + 审计);② 真实设备 + 生产环境产出并归档脱敏证据;③ 生产 SSE/存储核验。

## 2026-06-28 · 发布证据审批/签字工作流
- 已完成:`media_release_evidence` 增 `reviewer/review_decision(pending·accepted·rejected·needs_changes)/review_note/reviewed_at`(SQLite `ensureColumn` 迁移,兼容现有库);Node token-guarded `PATCH /admin/media/release-evidence/:id/review`(reviewer 必填、退回/需修改必须填意见、未知 id 404、非法 400、token 401、入库前再脱敏);admin `remote.reviewReleaseEvidence` + 登录代理 `app/api/admin/media/release-evidence/[id]/review/route.ts`;面板单条详情加审批控件(reviewer/决定/意见/提交)、列表显示审批状态 badge、提交成功刷新列表与详情、未配置后端如实报错。
- 已验证:server typecheck + 65/65(新增 accepted 成功、缺 note/非法输入 400、未知 id 404、token 守卫 4 项)+ build;admin typecheck + 40/40(新增审批 smoke)+ build;旧产品名精准残留扫描 0;运行中 admin 预览端到端确认审批区块 + 503/400 诚实路径。
- 真实 vs 本地:审批字段/路由/登录代理/UI 控件/再脱敏均为真实功能且有测试;生产需配置 env 后生效。
- 仍阻塞(发布门禁未转 READY):真实 iPhone 现场 QA、生产 env 配置、生产 SSE/存储验证。
- 下一步最短路径:① 审批与发布门禁联动(只有 accepted 才允许标记 RC 通过)+ 审批历史/审计行;② 真实设备 + 生产环境产出证据并走完归档→审批闭环;③ 生产 SSE/存储核验。

## 2026-06-28 · 审批接入发布门禁 + 审批审计闭环
- 已完成:`media_release_evidence_reviews` 审计表(每次审批追加、永不覆盖)+ `listReleaseEvidenceReviews/countAcceptedReleaseEvidence`;`reviewReleaseEvidence` 更新最新快照同时追加历史;Node token-guarded `GET /admin/media/release-evidence/:id/reviews`(未知 id 404)与 `GET /admin/media/release-evidence-gate`(`{acceptedCount,hasAccepted}`)。`buildPreflightReport` 增 `acceptedEvidence` 入参 → `release-evidence-accepted` 门禁项(无 accepted 即 blocker,RC 不可过;不传则向后兼容)。admin `remote.listReleaseEvidenceReviews/getReleaseEvidenceGate` + 登录代理 `app/api/admin/media/release-evidence/[id]/reviews/route.ts`;dashboard 服务端算门禁喂给 preflight+两个面板;面板显示 `accepted evidence required: found/missing` 门禁横幅 + 单条审批历史时间线;未配置后端如实 missing。
- 已验证:server typecheck + 70/70(新增 历史追加+倒序、reviews 404、reviews token 守卫、accepted 门禁 true/false、gate token 守卫 5 项)+ build;admin typecheck + 45/45(reducer 门禁 3 + smoke 2)+ build;旧产品名精准残留扫描 0;运行中 admin 预览端到端确认门禁横幅 + preflight 阻塞项 + reviews 503 诚实路径。
- 真实 vs 本地:审计表/reviews 路由/gate 路由/门禁感知 preflight/登录代理/UI 均为真实功能且有测试;生产需配置 env 后生效。
- 仍阻塞(发布门禁未转 READY):真实 iPhone 现场 QA、生产 env 配置、生产 SSE/存储验证。
- 下一步最短路径:① 把 `release-evidence-accepted` 同时纳入「发布检查」系统页(目前在媒体控制台预检);② 真实设备 + 生产环境跑完 归档→审批→accepted 闭环;③ 生产 SSE/存储核验。

## 2026-06-28 · accepted evidence 门禁同步到系统发布检查页
- 已完成:`media-preflight.mjs` 抽出纯函数 `releaseEvidenceGateItem({live,hasAccepted,acceptedCount})`(共用展示逻辑,未配置/无 accepted 均 blocked,绝不假装通过);新增服务端组件 `app/admin/(panel)/[section]/ReleaseCheckGate.tsx` 复用 `getReleaseEvidenceGate()`(令牌仅服务端),渲染「发布证据已审批通过(accepted)」门禁项(`通过 · found(N)` / `阻塞 · missing`);section 页仅对 `release-check` 渲染,置于 RC 清单上方(最小改动,不重构资源页)。
- 已验证:admin typecheck + 50/50(新增 releaseEvidenceGateItem 4 项 + release-check smoke 1 项)+ build;server 未改(70/70 不变);旧产品名精准残留扫描 0;运行中 admin 预览端到端确认 `/admin/release-check` 渲染门禁横幅 + 未配置→`阻塞 · missing` 诚实路径。
- 真实 vs 本地:门禁项/共用纯函数/服务端 token-guarded 取数均真实且有测试;配置后端后反映真实 accepted 状态。
- 仍阻塞(发布门禁未转 READY):真实 iPhone 现场 QA、生产 env 配置、生产 SSE/存储验证。
- 下一步最短路径:① 真实设备 + 生产环境跑完 归档→审批→accepted 闭环并截图归档;② 生产 SSE 反代/对象存储配额真机核验;③ 把 accepted 门禁与 RC「结论」联动(accepted 缺失时整页结论自动置 blocked)。

## 2026-06-28 · 发布检查整页结论受门禁压制
- 已完成:纯函数 `lib/admin/release-check-summary.mjs buildReleaseCheckSummary({gate,rows})`(+ `.d.mts`)把 accepted 门禁与 RC 行折叠成整页判断 —— 门禁 missing/blocked 时整页一律 blocked、绝不显示「全部通过」;门禁 found 时按行结果计算(P0→blocked / P1→warn / 否则 ready)并展示 acceptedCount。`ReleaseCheckGate.tsx` 升级为顶部「发布结论(RC Overall)」卡:总状态 + 可发布/不可发布 chip + 阻塞原因(含「发布证据未被 accepted,RC 不可通过」)+ 门禁明细 + 统计;服务端 `listRows("release-check")` 取行、`getReleaseEvidenceGate()` 取门禁(令牌仅服务端)。现有表格行不粗暴改失败,用整页结论 + 门禁阻塞区分「单项通过」与「整页未通过」。
- 已验证:admin typecheck + 56/56(新增 buildReleaseCheckSummary 5 项 + 整页结论 smoke 1 项)+ build;server 未改(70/70 不变);旧产品名精准残留扫描 0;运行中 admin 预览端到端确认 `/admin/release-check` 顶部「未通过 · 不可发布」+ 行表仍显示单项状态。
- 真实 vs 本地:整页结论/共用纯函数/服务端取行+门禁均真实且有测试;配置后端后反映真实 accepted + 真实行状态。
- 仍阻塞(发布门禁未转 READY):真实 iPhone 现场 QA、生产 env 配置、生产 SSE/存储验证。
- 下一步最短路径:① 真实设备 + 生产环境产出并归档→审批→accepted,看整页结论翻 ready;② 生产 SSE/存储核验;③ 把 RC 行的人工状态也接真实后端(目前 seed + 内存)。

## 2026-06-28 · Release Check 单项真实持久化 + 审计历史
- 已完成:server 新增 append-only `release_check_history` 表 + `listReleaseCheckItems/getReleaseCheckItem/patchReleaseCheckItem(复用 admin_resource_rows 落 status/owner/evidence/notes/updated_by/updated_at + 每次追加历史)/listReleaseCheckHistory`;token-guarded `GET /admin/release-check/items`、`PATCH /admin/release-check/items/:id`(status 枚举 + updatedBy 必填 + evidence/notes/owner/updatedBy 再脱敏)、`GET /admin/release-check/items/:id/history`(未知 id 404)。admin `remote` 三个客户端 + 登录代理三条;新 `ReleaseCheckPanel` 替换通用资源表(可编辑单项状态/责任人/证据/备注 + 操作人 updatedBy + 保存 + 单项审计历史时间线 + 保存后 router.refresh 重算整页结论);`ReleaseCheckGate` 整页结论改读真实后端行,仍用唯一 `buildReleaseCheckSummary`。
- 已验证:server typecheck + 75/75(新增持久化+历史、历史倒序、严格校验 400/404、证据脱敏、token 守卫 5 项)+ build;admin typecheck + 57/57(新增持久化 smoke)+ build;精准旧产品名残留扫描 0;运行中 admin 预览端到端确认编辑面板 + 未配置诚实 503 保存 + 演示种子降级 + 单项历史代理。
- 真实 vs 本地:SQLite 单项落库 + append-only 审计 + token-guarded 路由 + 登录代理 + 编辑保存 UI 均真实且有测试;未配置后端时为演示种子 + 保存 503(诚实降级,不假装落库)。
- 仍阻塞(发布门禁未转 READY):真实 iPhone 现场 QA、生产 env 配置、生产 SSE/存储验证。
- 下一步最短路径:① 配置 Node env 后跑通"单项保存→历史→整页结论翻动"真实闭环并截图;② 真实设备 + 生产环境产出证据走完归档→审批→accepted;③ 生产 SSE/存储核验。

## 2026-06-28 · 运行环境与发布预检入口(Runtime Readiness)
- 已完成:`/admin/media/config` 顶部新增运行环境诊断面板(不新建导航)。server token-guarded `GET /admin/runtime/health`(只回 `{ ok, oss:{configured}, storageQuotaBytes }` 非敏感布尔,绝不回 secret,兼作探活)。admin 纯函数 `lib/admin/runtime-readiness.mjs buildRuntimeReadiness`(+ `.d.mts`)汇总 Node base/token 是否配置、探活、release-check 是否真实、审计历史是否可读、发布证据 accepted 门禁、SSE、OSS/存储 → checks + READY/WARN/BLOCKED + 下一步 + 可复制 env 模板(token 用 `<same-internal-token-as-node>` 占位)。`remote.getRuntimeHealth()`(令牌仅服务端;只显示 host)。`RuntimeReadinessPanel` 服务端组件复用 eventsConfigured/getReleaseEvidenceGate/getReleaseCheckItems/listReleaseCheckItemHistory,不重复造判定。
- 已验证:server typecheck + 78/78(新增 health 不泄密/oss 布尔/token 守卫 3 项)+ build;admin typecheck + 65/65(reducer 7 + 入口 smoke 1)+ build;精准旧产品名残留扫描 0;运行中 admin 预览端到端确认 `/admin/media/config` 面板 BLOCKED + 每项修复 + env 模板占位(无真实 token)。
- 真实 vs 诚实降级:诊断 reducer / 探活 / 只显示 host / 复用既有门禁 均真实且有测试;token 只报 configured/missing、OSS 只报 configured/missing(不连真实 OSS);它只是诊断/预检入口,READY 仅代表诊断项满足,不代表生产已配置。
- 仍阻塞(发布门禁未转 READY):真实 iPhone 现场 QA、生产 env 配置、生产 SSE/存储验证。
- 下一步最短路径:① 在真实部署平台按面板提示配置 env,看面板从 BLOCKED → READY;② 真实设备 + 生产环境产出证据;③ 生产 SSE/存储核验。

## 2026-06-29 · 运行环境预检一键生成脱敏证据包
- 已完成:纯函数 `lib/admin/runtime-readiness-evidence.mjs`(+ `.d.mts`)把 RuntimeReadiness report 转成脱敏 JSON snapshot + Markdown/文本(结论 READY/WARN/BLOCKED、阻塞/警告/未知、下一步、generatedAt ISO、source=/admin/media/config、占位 env 模板);`redactEvidenceSecrets` 纵深防御,连内部 token env 名/header 名也不进证据包,占位符保留;READY 不输出 env 模板。新增小客户端组件 `RuntimeEvidenceActions`(复制证据文本 + 下载 .md/.json,浏览器内 Blob 不上传,明确"不等于生产发布批准"),只收服务端已脱敏字符串。`RuntimeReadinessPanel` 下方挂载。
- 已验证:admin typecheck + 71/71(证据 5 项 + 入口 smoke 1)+ build;server 未改(78/78);verify:opening ✓、verify:gate ✓;精准旧产品名残留扫描 0;运行中 admin 预览端到端确认证据区块 + 结论 + 占位符(无真实 token)。
- 真实 vs 诚实降级:证据生成/脱敏/复制下载 均真实且有测试;它只是脱敏预检证据沟通件,不批准生产、不配置任何东西;发布门禁未 READY。
- 下一步最短路径:① 真实部署平台配置 env 后导出证据看 BLOCKED→READY;② 真实设备 + 生产证据;③ 生产 SSE/存储核验。

## 2026-06-29 · 预检证据一键接入发布证据归档/审批闭环
- 已完成:纯函数 `buildRuntimeReadinessArchivePayload(evidence,{operator})` 把脱敏证据映射成已有归档 POST 契约(environment=runtime-readiness;READY→READY / WARN→READY_WITH_WARNINGS / BLOCKED→BLOCKED;ready 仅 READY;blockers/warnings 取自 snapshot 不重解析 markdown;evidenceText 用已脱敏 markdown;operator 默认 Runtime Readiness)。`RuntimeEvidenceActions` 新增「归档预检证据」+「归档操作人」小输入,复用同源 `/api/admin/media/release-evidence` 代理 POST,成功显示归档 id + 提示仍需 reviewer accepted,失败/未配置明确「未归档」,客户端不含 token。
- 已验证:admin typecheck + 76/76(归档映射 4 项 + 归档 smoke 1)+ build;server 未改(78/78);verify:opening ✓、verify:gate ✓;精准旧产品名残留扫描 0;运行中 admin 预览端到端确认归档按钮经现有代理、未配置时诚实「未归档」。
- 真实 vs 诚实降级:映射 + 一键归档进真实后端归档/审批闭环 均真实且有测试;未配置后端时诚实失败(未归档),不假归档;归档不批准发布,accepted gate 仍需 reviewer,发布门禁未 READY。
- 下一步最短路径:① 真实部署平台配置 env → 从 Runtime Readiness 归档 → dashboard 审批 accepted → 看 accepted gate / RC 整页结论联动;② 真实设备 + 生产证据;③ 生产 SSE/存储核验。

## 2026-06-29 · 运行环境证据溯源接入发布检查页
- 已完成:纯函数 `lib/admin/runtime-readiness-provenance.mjs`(+ `.d.mts`)从 `listReleaseEvidence()` 选最新 `environment=runtime-readiness` 归档,映射 UI 状态 unconfigured/missing/archived(pending)/accepted/rejected/needs_changes,输出 archiveId/archivedAt/operator/conclusion/ready/blockerCount/warningCount/reviewer/reviewDecision/reviewedAt/reviewNote。`ReleaseCheckGate` 顶部新增「运行环境证据(Runtime Readiness Evidence)」紧凑卡片:展示状态/归档 id/结论/阻塞·警告数/审批人·结果·时间,链接 `/admin/media/config`(生成+归档)与 `/admin/media/dashboard`(审批);仅 provenance,不单独决定门禁;accepted 但 BLOCKED 如实带风险提示;后端未配置诚实降级。
- 已验证:admin typecheck + 84/84(provenance 7 项 + 发布检查卡片 smoke 1)+ build;server 未改(78/78);verify:opening ✓、verify:gate ✓;精准旧产品名残留扫描 0;ReleaseCheckGate/provenance/客户端组件 token 名扫描 0;运行中 admin 预览端到端确认 `/admin/release-check` 卡片(未配置态 + 链接)。
- 真实 vs 诚实降级:provenance 读取 + 状态映射 + 卡片 均真实且有测试;后端未配置时显示「后端未配置,无法读取运行环境归档状态」,不假成功;卡片只说明出处,不让门禁 READY。
- 下一步最短路径:① 真实 env 下走 归档 → 审批 accepted → 卡片显示 accepted + accepted gate/RC 联动;② 真实设备 + 生产证据;③ 生产 SSE/存储核验。

## 2026-06-30 · App 内直播中继可用性文案修复
- 已完成:iOS `RecordView` 的 live center `获取中继地址并填入` 动作先判断登录态;未登录时触发既有登录弹窗并显示「请先登录后获取 Kwils 云中继地址」,后端/API 失败时显示「云中继获取失败:...」,仅未知失败时显示通用不可用文案。
- 已验证:iOS simulator tests 40/40;App build/run 成功;运行中 UI 走查确认首页、录像页模拟器相机降级、直播中心、云中继按钮新文案。
- 真实 vs 诚实降级:App 侧误导文案已修;后端 `/live/ingest` 已存在,但真实直播中继仍需登录用户、真机相机、RTMP/SRS、DVR/OSS 和 admin 可见性验证。发布门禁未 READY。
- 下一步最短路径:用真实 iPhone 登录测试账号跑 `/live/ingest` → RTMP 推流 → SRS hooks → DVR 入库/存储 → App 回放/admin recording 可见;同时记录证据并归档审批。

## 2026-06-30 · live-local Admin Browser Smoke
- 已完成:browser-smoke.mjs 增 `--mode live-local` + `npm run browser-smoke:live-local`。起本地 Node(一次性 tsx、临时 SQLite、测试专用 fake 内部令牌、PUBLIC_RTMP_HOST 不配、不接 OSS/付费),admin 指向它,真实 Chromium 登录后验证 4 个发布页:config 显示「已成功连接 Node 后端」(live)且 Live Relay 诚实 BLOCKED;release-check「不可发布」+ provenance「未归档/missing」且断言无「已接受(accepted)」;dashboard 发布证据区可见。DOM 不泄露 token/header/JWT;fake token 全程 redact 不打印。修了一处 JWT 形状正则误判本地 host(127.0.0.1:8799),改为精确匹配 eyJ 前缀。
- 已验证:browser-smoke(fallback)✓、browser-smoke:live-local ✓;admin typecheck + 86/86 + build;server typecheck + 82/82 + build;verify:opening/gate ✓;旧名残留 0;脚本敏感名扫描 0。
- 真实 vs 诚实降级:live-local 仅证明 admin 连本地 Node;不证明生产 env/OSS/SSE/真机链路。发布门禁未 READY。
- 下一步:生产部署 env 浏览器 smoke(真实 Node + OSS/SSE);CI(`.github/workflows/release-checks.yml`,无 secrets/部署)已跑 guards + server + admin typecheck/test/build + 两种 browser smoke;recordings/ai-jobs/failed-jobs/assets 已覆盖。

## 2026-06-30 · App 内 Capture/直播中继发布前可用性闭环(状态化 + 可测)
- 已完成:iOS 新增明确状态枚举 `LiveRelayState`(unauthenticated/backendUnavailable/relayUnavailable/requestFailed/configured/ready)+ 纯分类器 `liveRelayState(isAuthenticated:ingestObtained:ingestFilled:error:)`(按真实 `APIError` 映射:offline/timeout/serverUnavailable/invalidConfiguration → backendUnavailable;rejected 含"中继/relay" → relayUnavailable;其他 → requestFailed;unauthorized → unauthenticated)+ `liveRelayStateMessage` 诚实文案;旧 `liveRelayUnavailableMessage` 改为薄封装(既有测试保持绿)。`AppStore.fetchLiveIngest()` 改返回 `Result<LiveIngest, APIError>`,`fillRelayIngest()` 据此渲染真实状态。
- server:审计 `/live/ingest` 契约并加一条测试(401 vs 200 鉴权可区分;响应只含本人 `server/streamKey/url/note`,不泄露任何服务端 secret);运行时行为未改(不部署、保留 RTMP host 默认)。
- docs:`docs/ios-release-checklist.md` 增「Live Relay In-App QA Script」(未登录/已登录但未配置/真实生产全链路)。
- 已验证:iOS simulator 42/42(iPhone 17,+2 直播中继状态测试);server typecheck + 79/79(+1 ingest 契约)+ build;verify:opening ✓、verify:gate ✓;旧产品名残留扫描 0。
- 真实 vs 诚实降级:状态分类 + 文案 + ingest 契约 均真实且有测试;真机登录直播链路(SRS/RTMP/DVR/存储/admin 可见)仍未验证,P0 阻塞,发布门禁未 READY。
- 下一步最短路径:按 QA 脚本用真实 iPhone 登录跑通 ingest→推流→SRS→DVR→存储→admin 可见,并把脱敏证据归档审批。

## 2026-06-30 · Live Relay Readiness 接入运行环境预检
- 已完成:server 新增 token-guarded `GET /admin/live/readiness`,只返回非敏感事实:RTMP host 是否显式配置、host-only 显示、是否使用默认 host、ingest/restream/DVR hook 是否挂载、storage 是否配置、overall、blockers/warnings/nextSteps。`PUBLIC_RTMP_HOST` 未显式配置时 BLOCKED,避免 `/live/ingest` 能签发地址被误判为真实 SRS/RTMP 可用。
- admin:新增 `getLiveRelayReadiness()` 并把 `liveRelay` 纳入 `buildRuntimeReadiness`,`/admin/media/config` 顶部新增紧凑 Live Relay Readiness 卡片,展示 host/default-risk/SRS-RTMP/DVR/storage/下一步;运行环境证据包自动包含 `live-relay` 检查。
- 真实 vs 诚实降级:诊断、卡片、证据接入是真实功能;后端未配置时显示未读取/不可用,不假成功。自动诊断只证明配置显式性 + 接口挂载,不证明真实 iPhone RTMP/SRS/DVR/OSS/App 回放链路。
- 下一步最短路径:生产 env 显式配置真实 RTMP host + 对象存储后,用真实 iPhone 完成 ingest→RTMP/SRS→DVR→存储→admin/App 可见,再把证据归档并由 reviewer accepted。

## 2026-07-25 · 下一轮最短路径

1. 在真机增加并采集 Capture 点击到首个预览帧的 signpost，分别记录冷启动与热切换。
2. 用同一视觉系统优化 Replay、Arena、Profile，优先处理首屏层级、列表密度、空态和交互反馈。
3. 真机完成录制、上传、AI 任务、回放可见闭环并归档脱敏证据；未完成前保持发布门禁 BLOCKED。
4. 评估 APNs/后台通知需求，未批准服务和证书配置前继续明确标注为 App 内通知。

## 2026-08-01 · Priority Override: Recording Before Live

1. Edge Gateway：完成鉴权发现、能力协商、开始/停止/状态、重连和文件校验清单契约。
2. 工业相机试点：选定一个设备/驱动，跑通真实录像到 Replay。
3. 大疆试点：先确定具体支持型号、SDK 与授权限制，不假设存在通用 DJI API。
4. 来源追溯：设备 ID、来源类型、传输方式、固件、会话/时码进入 Node/Admin 审计。
5. 现场 QA：覆盖弱网、网关重启、相机断连、低存储、部分文件、重复任务和安全重试。

以上五项通过专业采集发布门禁前，直播继续后置。

## 2026-08-04 · Recording / Replay Next Sprint

1. 在受支持的真机与 Xcode 组合上采集 Today/Replay 点击到详情可交互的冷、热路径 signpost。
2. 用真实大封面与长录像库压测 Replay 列表滚动、详情首帧、编辑和导出入口，修复剩余主线程热点。
3. 完成一条工业相机 Edge Gateway 的鉴权、预览、开始/停止、文件校验与 Replay 交接试点。
4. 把外部设备来源、会话、固件、时间码和文件校验结果贯通 App -> Node -> Admin。
5. 直播继续后置，直到专业录像与 Replay 的硬件 QA 通过。

## 2026-08-04 · Replay Physical Closure Order

1. 用配对 iPhone 录制一条真实本地素材，验证详情首帧、播放、暂停、拖动与返回状态。
2. 对同一素材完成裁剪、导出、文件存在性和系统分享，归档脱敏截图与耗时。
3. 验证横屏、竖屏、方形三个导出预设的方向、比例、音频和时长；不通过则优先修复 video composition。
4. 使用 100 条以上录像和大封面压测列表滚动、搜索、筛选和缓存峰值。
5. 完成以上 Replay 门禁后再进入 Edge Gateway 工业相机试点；直播继续后置。

## 2026-08-04 · Export Acceptance Order

1. 连接并解锁配对 iPhone，安装当前构建，用真实横拍和竖拍素材分别完成播放、裁剪、变速、静音与导出。
2. 检查 16:9、9:16、1:1 成片的方向、画幅、时长、音频、文件扩展名和系统分享。
3. 混合横竖片段、部分无音频、多段变速和取消导出已有自动化回归；下一步用长时工业相机素材补时间码/音频偏移，并补真机取消延迟、残留文件、温升与耗电证据。
4. 用可变帧率、非零轨道起点、损坏时间码和源文件替换场景扩展导出预检与恢复测试。
5. 采集真实球员与羽毛球轨迹后设计 subject-aware reframing；Replay 真机门禁通过后进入 Edge Gateway 试点，直播保持后置。

## 2026-08-04 · Replay 删除与存储验收顺序

1. 在配对 iPhone 创建包含母片、草稿、上传任务和导出文件的真实录像，先取消删除并确认所有状态保持不变。
2. 再确认删除，核对 Replay 列表、重启后的持久化状态、实际磁盘空间回收和残留文件目录。
3. 覆盖上传中、AI 处理中、导出中三个并发删除场景，确认没有迟到任务重新创建本地记录。
4. 仅在后端范围获批后设计云端删除 API，包含鉴权、幂等、对象存储清理、审计、失败补偿和本地/云端状态对账。
5. 完成 Replay 真机播放、导出、分享、取消和删除整体验收后，再进入 Edge Gateway 工业相机试点；直播继续后置。

## 2026-08-04 · 删除后的远端一致性顺序

1. 定义用户级 multipart upload abort 和 cloud AI cancel/reconcile 契约，要求鉴权、幂等、归属校验、审计和安全重试。
2. 删除本地录像时终止与该本地生命周期绑定的活动上传/AI 任务；云端录像删除仍必须是独立授权操作，默认继续保留云端副本。
3. 为客户端取消发生在 initiate、part、complete、AI accepted 各阶段补 Node 契约测试和端到端对账测试。
4. 用真机验证上传中、AI 处理中、导出中删除后的磁盘、网络、重启和 Replay 状态。
5. Replay 生命周期门禁通过后进入 Edge Gateway 录像试点，直播保持后置。

## 2026-08-04 · Replay 当前最短发布路径

1. 安装已通过 98/98 Server、86/86 iOS unit、10/10 Replay UI 的当前 iOS 构建到配对 iPhone。
2. 用真实本地录像依次验证播放、删除取消、确认删除、磁盘空间回收、重启后不回填，并记录脱敏证据。
3. 获得明确部署批准后发布当前 Node 版本，在线验证 authenticated upload abort、AI cancel、审计和事件。
4. 为远端部分失败补用户可见的重试/对账入口，确保弱网下无需重新删除本地录像即可收敛。
5. Replay 物理验收通过后进入 Edge Gateway 工业相机试点；直播继续后置。

## 2026-08-05 · Replay 下一步物理验收

1. 启动已覆盖安装且通过 86/86 unit、11/11 UI、双机型视觉验收的当前版本；手机需保持亮屏解锁。
2. 创建真实录像，分别验证删除取消、确认删除、列表消失、重启不回填和磁盘空间回收。
3. 用真实大封面与长录像记录点击到详情、点击到首帧的冷/热启动耗时，再验证播放、剪辑、导出与分享。
4. 在上传/AI 处理中断网络，确认 Replay 出现收尾提醒、同步中心保留未确认项、联网后只重试剩余任务。
5. 获得明确批准后部署 Node，并在线验证鉴权、幂等、审计、事件和反向代理路由；Replay 门禁通过后再进入 Edge Gateway 工业相机试点，直播继续后置。
