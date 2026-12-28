# Kwils Engineering Backlog

Updated: 2026-08-09

## Done 2026-08-09

- Removed the visible iPhone emergency-recording flow and routed Record directly to detected professional-device selection.
- Removed the fixed Capture entry transition and delayed camera-opening screen.
- Tuned the shared iOS API session for mobile recovery and added a single bounded retry for idempotent reads.
- Verified the production API health endpoint over HTTPS, 95/95 iOS unit tests, and 3/3 focused Capture XCUITests covering device selection and gateway record/pause/resume.
- Removed duplicate Replay bridging and replaced per-recording whole-state writes with a deduplicated batch plus one persistence write. Added restart/idempotency coverage; the complete iOS unit suite now passes 96/96 and Replay/Today route regressions pass 2/2.

## P0 2026-08-09

- Run signed-in App networking smoke on a physical iPhone: authentication, profile, recording list, upload initiation, offline-to-online recovery, and expired-session handling. This was explicitly deferred by the operator on 2026-08-09.
- Measure Record tap-to-device-selector latency and weak-network recovery on the physical iPhone; simulator timing is not a release metric.
- Benchmark Replay entry with a production-sized physical-device library; the algorithmic and persistence amplification is fixed, but simulator route tests are not a device frame-time measurement.

## P0

- 2026-07-09 Codex AI Provider Node bridge: admin Provider routes now prefer the Node SQLite-backed `/admin/ai-providers` API and fall back honestly to mock only when Node env is absent/unreachable. Remaining debt: KMS/Secret Manager key storage, real provider connection tests, and live model invocation are still not connected.
- 2026-07-03 Codex audit: removed the stale unreferenced `ios/KwilsApp/Kwils/Features/CaptureService.swift.bak` backup file. Prior changelog/docs already claimed this backup had been removed, but current-state inspection found it present again. It polluted scans with old TODO/mock implementation notes. Xcode project references only `CaptureService.swift`; iOS 45/45 simulator tests passed after deletion. Keep backup/source-shadow files out of product directories.
- 2026-07-03 Codex AI Provider audit trail: added metadata-only in-memory audit rows and a super-admin-only audit route/UI card for provider create/update/key-update/delete/test operations. Remaining debt: audit storage is process memory only, not durable append-only DB/KMS-backed production audit.
- 2026-07-03 Codex AI Provider honesty hardening: removed fake `DEMO_*` API keys from built-in AI Provider seeds and made `/admin/settings/ai-providers` state the mock-storage boundary. Cloud providers now show `未配置 Key` until an admin enters a key. Remaining debt: provider state is still in-memory/mock, not durable DB + KMS.
- 2026-07-02 closed-loop re-audit confirmed this P0 list is still accurate (no contract mismatch, no residue, no misleading copy found) and, with Codex, found + fixed one real evidence-safety gap in `device-field-qa.sh` (install/launch JSON was persisted before redaction; now redacted, with the exit-cleanup trap hardened to also cover interrupted runs) — see [KWILS_TECH_DEBT.md](KWILS_TECH_DEBT.md). The field-QA and production-env-smoke items below are still open pending real device evidence and a real deployed admin URL/credential. No other new P0s were found.
- Preserve multipart strict validation in `server/src/routes/media-uploads.routes.ts` and `server/tests/media-uploads.routes.test.ts`.
- Preserve App remote AI job merge guards in `ios/KwilsApp/Kwils/Media/MediaStore.swift`: do not run non-local cloud video jobs after `/media/jobs` pullback unless a remote video context exists.
- Establish a useful git baseline for `/Users/kwils/Documents/New project`; current full-tree untracked status makes review fragile.
- Execute physical-device Capture/Upload/AI-job QA on iPhone and record evidence in release docs. Run `npm run ios:field-qa` (see [KWILS_FIELD_QA.md](KWILS_FIELD_QA.md)) to automate device detection/build/install/launch and get the exact evidence-file checklist, then place the 7 manual evidence items into that run folder and refresh it with `npm run ios:field-qa -- --resume runs/field-qa/<timestamp>` before archiving the resulting `SUMMARY.md`.
- Verify deployed admin/server env and health without printing secrets.
- Fill the new admin QA Evidence Workbench with real iPhone and production checks, then archive the redacted output before external beta claims. (Archive-to-backend now exists and is tested; still needs real field evidence + production env configured.)
- Validate live relay end to end on a logged-in real iPhone: fetch `/live/ingest`, publish RTMP to SRS, verify restream hooks, DVR callback, storage/quota handling, and App/admin visibility.

## P1

- Harden the local reference Edge Gateway for production hardware: persist sessions safely across restart, add pairing-token revocation/rotation, provision TLS certificates, and retain the existing signed preview/download boundary. Keep it local-device software; do not deploy it as a cloud backend without approval.
- Run physical industrial-camera acceptance for preview, start/pause/resume/stop, reconnect, storage exhaustion, partial-file recovery, checksum verification, timecode drift, long-file transfer, and exact Replay handoff.
- Add a DJI adapter only after the target device family, approved SDK, license, firmware matrix, and distribution constraints are selected.

- Run the Admin Browser Smoke production entry (`cd apps/admin && ADMIN_BROWSER_SMOKE_BASE_URL=https://... ADMIN_BROWSER_SMOKE_EMAIL=... ADMIN_BROWSER_SMOKE_PASSWORD=... npm run browser-smoke:production-env`) against a real deployed admin URL. The command now exists and is safety-gated; the remaining work is supplying authorized runtime env and archiving the redacted result.
- Validate weak-network resumable upload on a real iPhone.
- Extend the completed foreground user SSE path with production multi-instance fan-out (Redis/pub/sub or sticky routing), reverse-proxy evidence, and APNs background completion/failure notifications.
- Run the Release Check single-item save → audit-history → page-conclusion loop end-to-end with a configured Node env (currently verified against honest demo-seed + 503 fallback locally), and produce real field/production evidence to feed it.

## Done 2026-07-25

- Added Bearer-authenticated, per-user AI-job SSE for iOS with server-side `userId` filtering, bounded reconnect, polling fallback, scene lifecycle ownership, and sync-echo suppression.
- Replaced the fake Media Workbench network toggle with `NWPathMonitor`; real connection type now drives upload policy.
- Verified iOS 48/48, Node 95/95, server typecheck/build.
- Added explicit `比赛` / `训练` / `自由录制` selection to both iOS Capture entry surfaces and propagated the typed mode through recording persistence, MediaStore, Node sync validation, and Admin labels.
- Removed dead Capture setup toggles and fixed-quality claims that did not control the runtime pipeline.
- Verified iOS 46/46, Node 93/93, Admin 167/167, server/admin typecheck and production builds.

## Done 2026-08-05

- Added the authenticated iOS Edge Gateway client, versioned snake-case contract models, same-origin bearer policy, and Keychain-backed pairing credentials.
- Added professional capture discovery, handshake, pairing, camera/preview selection, recording lifecycle, finalized-manifest polling, authenticated file download, and Replay ingestion.
- Added an enterprise professional capture workspace and a clearly labeled DEBUG-only simulator path; Release builds do not receive simulated gateways.
- Added the cross-platform local `edge-gateway` reference service with Bonjour/mDNS advertisement, pairing, hashed token storage, signed preview/file URLs, Range video delivery, strict recording transitions, finalized manifests, and SHA-256 metadata.
- Added streaming file-size and SHA-256 verification before iOS admits a professional recording into Replay.
- Verified the full iOS simulator suite at 105/105, the gateway contract at 5/5 plus typecheck/build, and visually inspected ready/recording states on iPhone 17 Pro.

## P2

- Consider a real XCUITest target if deeper on-device interaction assertions (taps, text field state) are ever needed; the current `KWILS_TAB`-driven navigation + render-marker + screenshot smoke is intentionally simpler and does not tap/type. The 5 `.accessibilityIdentifier("kwils.surface.*")` markers already added to `AppShell.swift` would let a future XCUITest target query these surfaces directly instead of parsing log-stream output.

- Upgrade admin tables with consistent pagination, filters, action confirmations, and toast feedback.
- Unify media status enums between iOS, server, and admin.
- Add operator-facing storage and AI cost summaries.
- Improve docs for deployment, environment variables, and handoff between Claude/Codex.

## Done 2026-06-21

- Admin AI job retry/cancel UX: loading state, disabled state, success/failure notice, cancellation confirmation, error copy, and unit tests.
- App AI job pullback resume guard: backend queued state is preserved when a cloud video job lacks runnable remote context.

## Done 2026-06-28

- Removed remaining old assistant routes/components/API/library files from admin.
- Confirmed neutral AI Provider settings remain as the supported model-provider entry.
- Re-verified server/admin/iOS with 56/56, 37/37, and 39/39 passing respectively.
- Added/verified iOS foreground job polling behavior in AI Jobs Center.
- Added admin media production preflight checks, expanded release smoke coverage, and fixed the audit page empty state.
- Added admin QA Evidence Workbench with secret redaction, local draft handling, copy fallback, and regression coverage.
- Added Release Evidence Archive: real `media_release_evidence` SQLite persistence behind an admin-token-guarded Node route + admin same-origin proxy, with server-side re-redaction.
- Added Release Evidence review loop: dashboard `最近归档记录` history list + per-archive detail (`GET /admin/media/release-evidence/:id`, login-guarded admin by-id proxy, `remote.getReleaseEvidence`), showing redacted evidence text + blockers/warnings summary.
- Added Release Evidence approval/sign-off workflow: `media_release_evidence` review columns + token-guarded `PATCH /admin/media/release-evidence/:id/review` (reviewer/decision/note/timestamp, required-note-on-rejection, server-side re-redaction) + login-guarded admin proxy + in-panel review controls and decision badges.
- Wired approval into the release gate + added an audit trail: append-only `media_release_evidence_reviews` table, token-guarded `GET .../:id/reviews` + `GET /admin/media/release-evidence-gate`, preflight `release-evidence-accepted` blocker until an `accepted` archive exists, dashboard gate banner + approval-history timeline.
- Surfaced the accepted-evidence gate on the system 发布检查 page via a shared `releaseEvidenceGateItem` helper + server component `ReleaseCheckGate.tsx` (reuses `getReleaseEvidenceGate()`, token server-side only, honest blocked when unconfigured).
- Compressed the release-check page-level conclusion with the gate: `buildReleaseCheckSummary` folds gate + RC rows into one verdict (gate missing → whole page `未通过 · 不可发布`, never "全部通过"; gate found → verdict from rows + `acceptedCount`); rendered as a top-of-page 发布结论 card without brute-forcing row statuses.
- Moved Release Check per-item state to real auditable persistence: token-guarded `GET/PATCH /admin/release-check/items[/:id]` + append-only `release_check_history` (`GET .../:id/history`), editable `ReleaseCheckPanel` with per-item save + audit timeline (login-guarded proxies, token server-side only, honest demo-seed + 503 when unconfigured); page conclusion folds the real rows.
- Added a Runtime/Env Readiness diagnostic + release-preflight panel at `/admin/media/config`: token-guarded `GET /admin/runtime/health` (non-sensitive booleans only), shared `buildRuntimeReadiness` reducer (config/liveness/items-source/history/accepted-gate/SSE/OSS → READY/WARN/BLOCKED + fixes + placeholder env template), reusing existing gates.
- Added a one-click redacted release-preflight evidence package (`buildRuntimeReadinessEvidence` → JSON snapshot + Markdown; copy / download .md/.json via `RuntimeEvidenceActions`) with defense-in-depth redaction (no token value, var name, or header name reaches the artifact) and an explicit not-a-release-approval disclaimer.
- Connected the Runtime Readiness evidence package into the existing release-evidence archive loop: `buildRuntimeReadinessArchivePayload` (conclusion map + snapshot blockers/warnings + redacted markdown) + a `归档预检证据` action that POSTs through the existing `/api/admin/media/release-evidence` proxy into archive → review → accepted-gate. Honest `未归档` on unconfigured/failed; no token in client.
- Surfaced Runtime Readiness evidence provenance on `/admin/release-check`: pure `buildRuntimeReadinessProvenance` over `listReleaseEvidence()` (latest `runtime-readiness` archive → unconfigured/missing/archived/accepted/rejected/needs_changes + id/conclusion/counts/reviewer/decision/time) + a provenance card in `ReleaseCheckGate` linking to config/dashboard. Provenance-only (no extra gate source, accepted-but-BLOCKED stays risky), honest when unconfigured, no token in client. Server 78/78, admin 84/84, builds green; verify:opening/gate ✓; residue + client-token scans empty. Remaining: with real env, run archive → accepted and confirm the provenance card flips to accepted alongside the gate.
- Surfaced Runtime Readiness evidence provenance on `/admin/release-check`: `buildRuntimeReadinessProvenance` selects the latest `environment=runtime-readiness` archive and shows missing/unconfigured/pending/accepted/rejected/needs_changes status, archive id, conclusion, counts, reviewer/time, and links to `/admin/media/config` + `/admin/media/dashboard`. It is provenance-only and does not double-count the release gate. Admin tests now cover 84/84; server remains 78/78.
- Added Live Relay Readiness to the release-preflight path: token-guarded `GET /admin/live/readiness` (non-sensitive facts only; host-only display; default host risk; mounted live routes; storage configured; READY/WARN/BLOCKED) plus `getLiveRelayReadiness()` and `buildRuntimeReadiness(..., liveRelay)`. `/admin/media/config` now shows a compact Live Relay card and the evidence package includes a `live-relay` check. Remaining: prove the full live chain on a real logged-in iPhone with deployed RTMP/SRS/DVR/storage.
- Fixed iOS live relay App copy/flow: `获取中继地址并填入` now distinguishes unauthenticated use from backend/API failure instead of always saying "服务器待上线"; added regression coverage and re-ran the App in the iPhone 17 simulator. iOS tests now cover 40/40. Remaining: real logged-in device live relay + SRS/RTMP/storage validation.
- Hardened iOS Capture/Live-Relay availability into an explicit, unit-tested state model (`LiveRelayState` + pure `liveRelayState` classifier over real `APIError`; `fetchLiveIngest()` returns `Result`); locked the server `/live/ingest` contract with a no-secret-leak + auth-distinguishable test; added a live-relay in-app QA script to `docs/ios-release-checklist.md`. iOS 42/42, server 79/79, builds + opening/gate guards green; residue scan empty. Remaining (still P0): prove the real logged-in iPhone live chain (ingest → RTMP/SRS → DVR → storage → admin visibility).
- Added Admin Browser Smoke: `apps/admin/scripts/browser-smoke.mjs` + `npm run browser-smoke` starts local Next, logs in with the development admin fixture, verifies `/admin/login`, `/admin/media/config`, `/admin/release-check`, and `/admin/media/dashboard`, and asserts honest unconfigured-backend fallback plus no old assistant/old-3D or internal token/header markers in rendered DOM. Admin typecheck/test/build + browser smoke + opening/gate guards pass. Now also has a configured/live-local mode (`npm run browser-smoke:live-local`: local Node + fake token + temp SQLite) proving the live-backend path with honest blocked Live Relay / missing accepted gate. Wired into GitHub Actions CI (`.github/workflows/release-checks.yml`, no secrets/deploy: guards + server + admin typecheck/test/build + both browser smokes on PR/push-main/dispatch). Remaining: production-deployed env browser path.

## Done 2026-07-02

- Added safety-gated admin production/preproduction browser smoke mode: `cd apps/admin && ADMIN_BROWSER_SMOKE_BASE_URL=https://... ADMIN_BROWSER_SMOKE_EMAIL=... ADMIN_BROWSER_SMOKE_PASSWORD=... npm run browser-smoke:production-env`. It does not start local services, requires explicit runtime env, blocks non-HTTPS URLs, redacts the supplied password from failure output, and checks deployed admin pages for live labels/no demo markers/no DOM secret leakage. Safety preflight paths verified; real production env still needs authorized credentials.
- Removed stale old-assistant/Mavis admin remnants (`/admin/mavis`, `/api/admin/mavis/*`, Ask button/workspace components) that referenced deleted `@/lib/mavis/*` modules and broke admin typecheck. Verified admin typecheck, tests, build, fallback smoke, live-local smoke, and residue scan.

## Top 20 Current Release Issues

1. No physical iPhone evidence for full Capture -> upload -> AI job -> admin visibility.
2. Weak-network resumable upload is covered in backend tests but not proven on device.
3. Production SSE buffering/reconnect behavior is unverified behind the real proxy/CDN.
4. SSE bus is single-process and needs Redis/pub-sub or sticky routing for multi-instance deployment.
5. Production-deployed-env browser smoke command exists and is safety-gated; it still needs a real deployed admin URL plus authorized QA credentials to prove Node/OSS/SSE/live-relay behavior through the real proxy.
6. Git baseline is unusable because the active project appears largely untracked.
7. Production backend health and admin token configuration need a repeatable check.
8. Object storage production behavior and quota limits need live verification.
9. App lacks true background push for AI job completion/failure.
10. Admin media pages outside AI jobs/failed jobs do not yet consume live SSE updates.
11. Provider settings are in-memory/mock and not durable.
12. Training/dataset/model workflows are not production-backed.
13. Real model metrics/report generation remains mocked or pre-production.
14. Payment/membership monetization remains mostly planning-level.
15. Device/venue operations need real hardware/state integration.
16. Operator runbook now exists as an admin QA Evidence Workbench; it still needs real field evidence and official backend/archive workflow.
17. Admin table UX still needs consistent pagination/filtering/detail drawers across all modules.
18. Production logging/alerting for media failures is not yet sufficient for unattended operation.
19. Claude/Codex handoff can still drift; each handoff needs source-state verification before claims. Claude remains paused until the user explicitly reauthorizes it.

## 2026-07-03 Top 20 Release Issues Revalidated

1. Real iPhone Field QA archive is not accepted.
2. Production-env admin browser smoke has not run with a real deployed URL and authorized QA login.
3. Logged-in Production Chain archive is not accepted.
4. Weak-network resumable upload is not device-proven.
5. Production SSE through the real reverse proxy/CDN is unverified.
6. SSE bus is still single-process.
7. Object storage and quota behavior need live production verification.
8. Git baseline is still unusable because the repo is effectively all untracked.
9. Admin provider settings now bridge to Node/SQLite metadata when configured; fake seeded API keys are removed. KMS-backed secret storage, real provider connection tests, and live model invocation are not implemented.
10. Training/dataset/model workflows are not production-backed.
11. Real model metrics/report generation remains mocked or pre-production.
12. Payment/membership monetization remains planning-level.
13. Device/venue operations need real hardware integration.
14. Admin tables still need consistent pagination/filtering/detail drawers across all modules.
15. Production logging/alerting is not enough for unattended media operations.
16. App lacks background push for AI job completion/failure.
17. Admin media pages outside AI jobs/failed jobs do not consume live SSE updates.
18. Field QA requires human screenshots/text; automation only guides and validates evidence packaging.
19. Claude is paused by user instruction until balance is restored; Codex must not dispatch Claude tasks in the meantime.

## P3

- Add formal model card and model evaluation report flow.
- Add venue/device maintenance workflows and notification pipeline.
- Add membership growth analytics and campaign tooling.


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
## 2026-06-28 · 发布证据模板
**Done**
- Added `apps/admin/lib/media/media-release-evidence.mjs` and tests to derive release blockers from production preflight plus required manual QA evidence.
- Added a copyable release-evidence template to `/admin/media/dashboard`.
- Admin tests increased to 34/34 and still pass typecheck/build.

**Remaining**
- Real iPhone/production evidence must be filled by QA/ops; the template intentionally stays blocked until then.

---
## 2026-06-28 · QA Evidence Workbench
**Done**
- Added operable local QA evidence capture in `/admin/media/dashboard` with status/evidence/owner controls, localStorage draft, redacted copy text, and copy fallback.
- Tightened readiness logic so PASS without evidence text is still blocked.
- Admin tests increased to 37/37 and still pass typecheck/build.

**Remaining**
- Persisting/approving evidence in a real backend workflow is still not built.

---
## 2026-07-25 · Capture Entry and First-Viewport Quality

**Done**
- Hoisted `CameraRecorder` to `AppShell` so Capture reuses one recorder and AV session instead of constructing it after every tab selection.
- Added immediate Capture entry feedback and explicit preview activation/suspension lifecycle.
- Reworked Today and Capture into a restrained precision-sports visual system with stable 8px surfaces and clearer hierarchy.
- Added Capture entry UI coverage and retained the existing lifecycle regression scenario.

**Remaining**
- Add physical-device signposts for tap-to-first-preview-frame and archive representative cold/warm measurements.
- Apply the same design and latency pass to Replay, Arena, and Profile.

---
## 2026-08-01 · Professional Capture Backlog

**Completed**
- Unified capture-source model, driver lifecycle, real LAN gateway discovery, and honest discovered/not-ready states.
- Mobile camera is an explicit fallback; primary Live entry is removed from Capture setup.
- Safe close, interruption pause, local save, processing handoff, and direct Replay routing have focused UI coverage.

**P0 next**
- Build the authenticated Edge Gateway connect/preview/start/stop/status/file-manifest contract.
- Validate one industrial camera and one selected DJI device with reconnect, checksum, duration, audio, and Replay evidence.
- Persist exact external source/device/session metadata through App -> Node -> Admin.

Live remains deferred until this recording milestone passes hardware QA.

---
## 2026-08-04 · Replay Entry Performance

**Completed**
- Replaced synchronous `Data(contentsOf:)` plus full JPEG decode in `RecordingCover` rendering with asynchronous ImageIO thumbnail decoding.
- Added bounded in-memory cover caching and a stable immediate placeholder.
- Added selected-recording routing from Today and immediate opening feedback in the Replay library.
- Added unit coverage for image downsampling and a deterministic UI test for exact-asset routing.
- Follow-up on 2026-08-05: Replay library/detail now render lazily, list covers decode at 240px, and cache identity preserves separate list/detail quality tiers. Verified 86/86 unit and 11/11 Replay/Capture UI tests plus iPhone 17 Pro/16e visual checks.

**P0 next**
- Capture tap-to-detail signposts on a supported physical iPhone/Xcode pair.
- Profile Replay detail/edit/export rendering and interaction profiling with real large covers and long recordings.

---
## 2026-08-04 · Replay Library Product Closure

**Completed**
- Replaced the root engineering dashboard with a searchable, filterable Replay library and a featured latest recording.
- Connected asset detail to the real AVPlayer route and made missing-source, export progress, failure, completion, and share availability explicit.
- Added stable accessibility identifiers for duplicate featured/list presentations of the same asset.
- Verified 72 unit tests and all 9 Replay/Capture UI flows with zero failures.

**P0 next**
- Run a real local recording through playback, trim/edit, export, file existence, and the iOS share sheet on the paired iPhone.
- Verify or implement correct transforms/cropping for portrait and square export presets.
- Poll `AVAssetExportSession.progress` during the writing phase so progress is continuous rather than phase-level.

---
## 2026-08-04 · Social Export Foundation

**Completed**
- Added deterministic render profiles and per-clip preferred-transform normalization for all export presets.
- Added real centered aspect-fill compositions for 9:16 and 1:1, verified from encoded output track dimensions.
- Removed empty audio tracks so silent professional-camera footage exports successfully.
- Added writing-stage progress polling, monotonic 100% completion, correct output extension fallback, and diagnostic AVFoundation error codes.
- Added end-to-end export cancellation from Replay controls to the encoder, including cancelled state, partial-output cleanup, audit, realtime event, and regression coverage.
- Added real encoded-output coverage for a mixed landscape-silent/portrait-audio timeline with independent 2x and 0.5x clip speeds.
- Removed independent aspect/preset selection from the export sheet; presets now own canonical aspect ratios across UI, saved drafts, and export tasks.
- Added source-duration, finite-range, and speed preflight validation with recoverable trim guidance before AVFoundation execution.

**P0 next**
- Run real iPhone footage through trim, speed, mute, 16:9, 9:16, 1:1, file validation, and the system share sheet.
- Extend mixed-timeline coverage to longer industrial-camera source files and damaged/offset audio tracks.
- Validate cancellation timing, partial-file cleanup, battery, and thermal behavior on a physical iPhone.
- Build subject-aware vertical reframing only after real court/player/shuttle signals are available; current output is honest center crop.

---
## 2026-08-04 · Replay Local Deletion Closure

**Completed**
- Added a confirmed local-delete action in Replay detail with exact impact counts and explicit cloud-copy preservation.
- Added `MediaStore` lifecycle cleanup for source, derived, and export files plus timelines, AI jobs, upload tasks, and export tasks.
- Updated both media persistence and app recording state so deleted assets do not rehydrate as ghost recordings.
- Added deletion audit/realtime events and regression coverage for confirmation, cancellation, file cleanup, and list removal.
- Removed the remaining CoreVideo/AVFoundation closure Sendable warnings without changing capture behavior.

**P0 next**
- On a physical iPhone, verify recovered storage, in-flight task behavior, relaunch persistence, and Replay list consistency after deletion.
- Specify remote-delete authorization, confirmation, idempotency, object-storage cleanup, and reconciliation before implementing cloud deletion. Current local delete intentionally leaves remote data untouched.

**Completed concurrency follow-up**
- Replaced AI/upload active-ID markers with owned cancellable Task handles and cancel them during asset deletion.
- Added cancellation and existence guards after upload/AI suspension points, including a remote-refresh orphan filter.
- Added race regressions proving delayed upload/AI callbacks and remote completed jobs cannot recreate deleted local work.

**Remaining server lifecycle debt**
- Add authenticated user-level abort/reconcile APIs for multipart uploads and accepted cloud AI jobs. Client task cancellation cannot guarantee that a server which already accepted work stopped processing it.

---
## 2026-08-04 · Replay Remote Task Termination Closure

**Completed**
- Added owner-authorized, idempotent multipart upload abort with explicit already-aborted and already-completed behavior.
- Added owner-authorized cloud AI cancellation, in-process abort propagation, terminal-state database guards, audit records, and media events.
- Correlated iOS cloud jobs with Node job IDs and connected Replay deletion to both remote termination endpoints.
- Preserved cloud recording copies and recorded exact confirmed/failed termination counts in iOS audit history.
- Added Server contract/race coverage and iOS URL-protocol coverage for complete success and partial remote failure.

**P0 next**
- Deploy the reviewed Node version only after approval, then run authenticated production smoke tests for upload abort and AI cancel.
- On the paired iPhone, validate delete cancellation, confirmed deletion, network failure, relaunch persistence, and storage recovery with a real recording.
- Add a retry/reconciliation surface for a recorded remote partial failure before treating intermittent-network cleanup as fully operator-recoverable.

---
## 2026-08-05 · Replay Remote Reconciliation Closure

**Completed**
- Added a structured Codable recovery task instead of parsing audit text.
- Persisted remaining upload/AI operations, confirmed counts, attempts, state, and recovery guidance across app relaunch.
- Added retry execution that only submits remaining identifiers to the idempotent server endpoints.
- Added an exception-only Replay banner and detailed synchronization-center recovery cards.
- Added deterministic unit coverage for partial failure, persistence, relaunch, selective retry, and terminal success plus a full UI route to the visible retry control.

**P0 next**
- Physical iPhone acceptance with a real recording, forced network interruption, relaunch, retry, and measured disk-space recovery.
- Production Node deployment and authenticated endpoint smoke remain approval-gated.
