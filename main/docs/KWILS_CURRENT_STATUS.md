# Kwils Current Status

Updated: 2026-08-09

## 2026-08-09 iOS Network and Capture Status

- The public API health endpoint is reachable over HTTPS and returned healthy during this pass; App Debug and Release configurations use the production API URL.
- iOS networking now has a configured shared session, bounded request/resource timeouts, connectivity waiting, cache revalidation, six host connections, and one retry for transient failure on safe reads.
- Record now opens the external-device selector directly. The iPhone emergency camera and its delayed transition screen are no longer in the active product route; entering this page no longer constructs `CameraRecorder`, an `AVCaptureSession`, or the local shuttle model.
- Detected gateways are selectable; the existing professional workspace continues through camera readiness and record/pause/resume state.
- Verified: 95 unit tests and 3 focused Capture UI tests. Not verified: signed-in physical-iPhone API behavior, weak-network field recovery, or physical camera adapters.
- Replay no longer bridges the same recording list twice on entry. Real recordings are deduplicated with a set, converted in one batch, and persisted once; demo recordings remain excluded and restart persistence is covered. Current verification is 96/96 unit tests plus 2/2 focused Replay/Today UI routes.

## 2026-08-05 Professional Capture Control

- Real iOS implementation: `_kwils-capture._tcp` discovery now consumes versioned TXT metadata, validates the gateway control URL, and distinguishes unsupported gateways from usable sources.
- Real iOS implementation: the App can handshake with a compatible gateway, pair when required, store the token in Keychain, list cameras, obtain a preview, create and control a recording session, wait for a finalized manifest, download the finished file, persist it locally, and open that exact asset in Replay.
- Real UI implementation: professional sources open a dedicated operator workspace with connection, ready, recording, paused, finalizing, completed, unsupported, and failed states. Phone capture is presented as the emergency fallback.
- Real local gateway implementation: `edge-gateway` advertises over Bonjour, requires versioned requests and optional pairing, stores only token hashes, signs preview/download URLs, serves byte ranges, enforces recording transitions, and returns finalized manifests with SHA-256.
- Real integrity implementation: iOS streams every finalized download through byte-size and SHA-256 verification before saving or exposing it to Replay.
- Automated evidence: seven iOS Edge Gateway tests and the professional capture UI flow pass; the complete iOS suite is 105/105. The gateway passes 5/5 contract tests plus typecheck/build. Ready and recording screenshots were visually inspected on iPhone 17 Pro.
- Simulated boundary: automated gateway behavior exists only in DEBUG when `KWILS_UI_TEST_PRO_CAPTURE=1` and is visibly labeled as simulated. It does not ship as a Release data source.
- Pending physical evidence: an industrial camera or approved DJI adapter, reconnect behavior, hardware-produced checksum, timecode, long-file transfer, and Replay playback must still pass hardware QA. Node/backend and production deployment were unchanged.
- Device delivery: the 105/105-verified build was successfully rebuilt and installed on the paired iPhone. Automatic launch was attempted twice and rejected only because the device was locked; installation itself completed. The local reference gateway is currently healthy and visible through `_kwils-capture._tcp` on the LAN.

## 2026-07-25 Current Verified State

- Enterprise AI task activity loop(Codex only; software scope): long-running and failed video-AI work is now visible outside the task page through a persistent, actionable bottom activity band. One typed `AIJobPresentation` / `AIActivitySummary` source derives truthful state, progress, local/cloud execution, Provider/model, related recording, retry, and cancel behavior. Tapping the activity band opens Replay directly at AI Task Center; failed/waiting-retry work is prioritized, active/completed/all filters are explicit, cancellation requires confirmation, and creating a task now requires selecting the target recording instead of silently using the first asset. Replay remains available for local work without authentication. A DEBUG-only signed-in preview race that could show the credential sheet during startup was removed without changing Release authentication. Verified on iPhone 17 Pro simulator: test build succeeded, 68/68 unit tests and 3/3 Replay/Capture/AI XCUITests pass; old-assistant/old-3D and implicit-first-asset scans are clean. Automatic device install was attempted after verification, but the paired iPhone had a disconnected tunnel and unavailable developer disk image services, so no device install was claimed. Backend, Admin, website, deployment, protected opening, and beta gate were not touched or run in this slice. APNs/background completion delivery and deployed-API/device evidence remain separate work.
- Enterprise Capture lifecycle(Codex only; software scope): camera permission, configuration, readiness, start/pause/resume/finalize, local save, Replay handoff, success, and failure now use one typed `CaptureDeviceState` / `CaptureHandoffState` / `CapturePresentation` source across the main Capture flow and Media Workbench Capture Studio. Shared status UI exposes stable accessibility semantics and exact recovery actions. The old timed local animation that claimed a replay had already been generated was removed; a saved recording now truthfully reports local save and entry into the existing Replay upload/AI queue. A deterministic DEBUG-only camera scenario proves ready -> record -> stop confirmation -> finalize -> save -> queue handoff -> complete. Verified on iPhone 17 simulator: 63/63 unit tests and 2/2 Replay/Capture XCUITests pass. `npm run ios:device-install` now provides a minimal post-verification physical-device build/install/launch command. The paired iPhone was disconnected during this run (`tunnelState=disconnected`, DDI unavailable), so this version was not falsely marked installed on device. Backend, Admin, website, deployment, protected opening, and beta gate were not touched or run in this slice.
- Enterprise Replay pipeline presentation(Codex only; software scope): Replay now uses one typed 14-phase recording state from local-only/auth/network/policy/upload through cloud AI and ready/error outcomes. `MediaStore` is the single presentation source for title, detail, progress, tone, and recovery; Today, Replay library, Profile gallery, Media Workbench, and recording detail render that same state instead of reconstructing strings independently. The shared status panel exposes stable accessibility labels/values and the exact recovery action. A deterministic DEBUG-only UI scenario now proves the real user loop `upload failure -> retry -> progress -> terminal result`, including the honest mock boundary `本地处理已完成` when no cloud `remoteID` exists. Verified on iPhone 17 simulator: 59/59 unit tests and 1/1 XCUITest pass. Backend, Admin, website, deployment, protected opening, and beta gate were not touched or run in this slice.
- Replay in-context pipeline recovery(Codex only; software scope): upload and video-AI failures are no longer dead status strings that force users into engineering task centers. `MediaStore` now derives a typed, per-recording recovery model from the real upload/AI queues, distinguishing login required, network/policy waiting, resumable pause, recoverable upload failure, recoverable AI failure, and non-recoverable failure. The recording library shows the exact failure reason and direct action; video detail shows the same recovery state directly below the hero. Login opens the real authentication flow, resumable/retry actions target the original task IDs, retry/resume writes audit and persists before execution, and batch AI recovery retries only recoverable failed jobs. Verified: full iOS compile and simulator suite 57/57, including login-before-resume, exact upload retry targeting, and recoverable-only AI retry coverage. Backend and website source were unchanged; no website guard or deployment was run.
- Unified Capture release pipeline(Codex only; software scope): a newly saved/imported recording now has one owner and one path: `Recording -> MediaStore -> resumable /media/uploads/* -> remoteVideoID -> cloud AI queue -> Replay state`. The Capture save flow no longer launches the legacy `/videos/upload` and legacy auto-edit path beside the Media pipeline. Pipeline-owned recordings are excluded from legacy background sync, ingestion/job creation/upload start are idempotent, cloud video jobs remain queued until a real `remoteVideoID` exists, and login/network restoration resumes the persisted upload. Upload and AI drivers now use per-task single-flight guards, and a cancelled AI job cannot be overwritten by a late provider result. AppStore mirrors actual upload/AI state back into Replay instead of showing an unrelated optimistic state. Verified: full iOS simulator suite 54/54, including a real multipart request contract that proves initiate/part/complete each execute exactly once, completion hydrates the waiting cloud job, and a newly constructed `MediaStore` resumes the persisted paused upload after login restoration. Boundary: no backend source changed in this slice; physical-iPhone interruption/relaunch and deployed API evidence are still required before production acceptance. No website check was run because website source was not changed.
- User-isolated AI job realtime updates(Codex only; software scope): Node now exposes Bearer-authenticated `GET /media/events` and filters every non-heartbeat event by the authenticated `userId`; the existing Admin stream remains separately token-guarded. The iOS App opens that SSE channel while active, refreshes jobs on relevant admin actions, ignores its own `/media/sync` echo, applies bounded exponential reconnect, and falls back to active-job polling when the stream closes or fails. `NWPathMonitor` now drives real offline/Wi-Fi/cellular/wired state and upload-policy decisions; the old manual online/offline demo toggle is gone. App background/inactive state closes the stream and polling. Verified: iOS 48/48, Node 95/95, server typecheck/build. Boundaries remain explicit: this is foreground realtime, not APNs background delivery; the event bus is process-local and production multi-instance deployment still needs Redis/pub/sub or sticky routing; reverse-proxy buffering still needs online verification. No website check was run because website source was not changed.
- Explicit Capture recording-mode loop(Codex only; software scope): both Capture entry surfaces now require an intentional `比赛` / `训练` / `自由录制` choice backed by one canonical `RecordingCaptureMode` model. The selected mode is frozen when recording starts, persisted on `Recording`, propagated through `MediaStore` session/asset state, serialized to Node `/media/sync`, validated by the server, and rendered with an operator-friendly label in Admin recordings. The setup screen no longer exposes dead quality/storage/AI toggles or fixed `4K/60` claims; it reports the actual device-adaptive/local-first pipeline. Verified: iOS 46/46, Node 93/93, Admin 167/167, server/admin typecheck and production builds. Source-residue scan found no duplicate old mode enums, dead AI-toggle fields, fixed-quality copy, or backup source files. Real-camera and weak-network behavior still require the existing physical-iPhone Field QA; no website check was run because website source was not changed.
- Enterprise AI Provider operations workspace(Codex only; software scope): `/admin/settings/ai-providers` no longer renders every Provider as a full expanded form. It now uses an operator-focused master/detail workspace: the left route list exposes default order, enabled state, credential readiness, model, persisted fallback priority, and the latest connection health; the right editor manages only the selected Provider and shows unsaved changes, server/network save feedback, connection-test feedback, masked-key replacement, capability controls, default-route action, and an inline two-step confirmation before deleting a custom Provider. Existing Node bridge, Gateway, audit, encryption boundary, and API contracts are preserved. Verified within software scope only: Provider source contract 13/13, full Admin 167/167, Node 92/92, both TypeScript checks, and both production builds. Website opening/gate checks were intentionally not run because no website source was changed. Online visual/interaction evidence remains pending the auth-safe Admin deployment below.
- Persistent Provider connection health: every Node-backed connection test now stores structured status, test time, latency, discovered model count, and a redacted result message on the Provider row. The Admin bridge and mock contract carry the same DTO, the route list and selected-provider health panel survive refresh, and changing a Provider Base URL or API Key clears stale health. Blocked states such as missing key or unavailable secret storage are persisted honestly instead of being rendered as a temporary success/failure toast. Verified by RED-to-GREEN server route assertions, Provider source contract 13/13, full Admin 167/167, Node 92/92, TypeScript, and production builds.
- Production Admin authentication hardening(Codex only; Claude paused): live verification against `https://admin.kwils.cn` confirmed the deployed login page publicly exposed the development account picker and accepted the known development super-admin fixture. Local source now fails closed in production: development accounts are server-only and hidden from the production login page, production login requires `ADMIN_LOGIN_EMAIL`, `ADMIN_LOGIN_PASSWORD_HASH`(scrypt), and `ADMIN_JWT_SECRET`, missing configuration returns 503, and production session verification no longer falls back to the public development JWT secret. The Aliyun deploy script now blocks restart when the three required auth variables are missing; the obsolete `MAVIS_STORE_PATH` systemd variable was removed. A stdin-only `npm run auth:hash-password` helper generates the scrypt value without storing plaintext. Verified: focused auth/provider tests 12/12, admin typecheck/build, production-mode page contains no `开发测试账号`, the former development login returns 503, and protected pages redirect to login. **Not deployed yet**: deploying without first setting the three production auth values would intentionally lock out the Admin.
- Online Admin drift: `https://admin.kwils.cn/admin/login` and `https://api.kwils.cn/health` return 200, but `https://api.kwils.cn/ready` returns 404. The deployed Provider page is older than the current source: it shows an empty `0/0` Provider state plus removed old `AI Agent`/glowing-orb UI, while the current source has six honest Provider seeds, the enterprise route workspace, Node/mock source status, Gateway smoke controls, no old assistant residue, and persisted fallback priority. This is a deployment/version drift blocker, not a source UI bug.
- AI Provider fallback priority: Provider rows now persist `fallbackPriority` in SQLite (`fallback_priority`, default 100); lower values are tried first after the default Provider fails. Create/PATCH/seed/DTO/Admin bridge and `/admin/settings/ai-providers` all carry the field. Explicit `providerId` still never falls back, and `fallbackMode: "off"` still disables fallback for the request. Verified: RED test first showed the higher-priority backup was ignored; GREEN server 92/92, Provider source contract 10/10, server/admin typecheck and build.

## 2026-07-09 Current Verified State

- Admin AI Provider Gateway chat completion route + Admin proxy + UI smoke panel(Codex continuation; Claude paused): Node now has `POST /admin/ai-gateway/chat-completions`, protected by the existing admin token guard. It selects either an explicit Provider or the enabled default Provider, requires a server-side usable secret from the local encrypted Secret Store, and calls an OpenAI-compatible `/chat/completions` endpoint with system/user messages, model, temperature, max tokens, and optional JSON mode. When the request does not explicitly pin a Provider, the Gateway falls back from a failed default Provider call using persisted `fallbackPriority` order(lower value first), and records each attempt as metadata-only `invoke` audit. Request-level `fallbackMode` remains explicit: `"auto"` keeps fallback behavior, while `"off"` disables fallback for that request. Admin also exposes same-origin `POST /api/admin/ai-gateway/chat-completions`, restricted to `super_admin`, using the server-side bridge so the browser never sees internal tokens or Provider keys. Boundary: this is a minimal non-streaming inference gateway; retry/backoff, tool calling, streaming, pricing/cost accounting, production KMS/Secret Manager, and real paid Provider credentials are still pending. Latest verification: server 92/92, server/admin typecheck/build, Provider source contract 10/10.
- Admin AI Provider local encrypted Secret Store(Codex continuation; Claude paused): Node `/admin/ai-providers` can now store Provider API keys in a server-side local AES-GCM encrypted ref when `KWILS_AI_PROVIDER_SECRET_KEY` is configured with a sufficiently long value. Provider responses still return only masked keys and `secretStorage: "local_encrypted"`, never plaintext. `/admin/ai-providers/test` can decrypt that local ref server-side, call the Provider `/models` endpoint with `Authorization: Bearer ...`, return model ids/latency/status, and write a redacted audit row. If the env key is absent, behavior remains honest (`missing_api_key` / `kms_not_connected`, `secretStorage: "missing"` / `"kms_pending"`). `/admin/settings/ai-providers` now shows a `本地加密 Secret Store` state distinct from KMS pending. Boundary: this is an interim local server-side encrypted store, not cloud KMS/Secret Manager, and no real paid Provider credential was used in verification. Verified: RED test first failed on `kms_pending`, then server tests PASS(87/87), server typecheck/build PASS, admin provider source tests PASS(159/159), admin typecheck/build PASS, protected `verify:opening`/`verify:gate` PASS, and focused sensitive scan found only fake test fixtures/redaction assertions.
- Admin AI Provider Node bridge(Codex after Claude pause): `/api/admin/ai-providers`, `/api/admin/ai-providers/[id]`, `/api/admin/ai-providers/test`, and `/api/admin/ai-providers/audit` now prefer the Node `/admin/ai-providers` SQLite-backed API through a server-side bridge (`apps/admin/lib/ai-providers-remote.ts`) and only fall back to the old in-memory mock when Node env is missing or unreachable. The bridge uses `KWILS_API_BASE_URL` / `KWILS_NODE_API_BASE` plus `KWILS_ADMIN_INTERNAL_TOKEN` server-side, disables cache, maps Node DTOs into the existing admin UI shape, never returns plaintext API keys, and marks responses with `source: "node"` or `source: "mock-memory"` for honest diagnosis. This is real admin-to-Node persistence plumbing for provider metadata/audit visibility; cloud KMS/Secret Manager storage, advanced fallback policy, and production cost accounting remain pending. Verified: admin provider source tests 158/158, admin typecheck/build, server tests 86/86, protected `verify:opening` and `verify:gate`, plus focused sensitive-string scan with no new plaintext key/token exposure.
- Admin AI Provider source visibility(Codex continuation): `/admin/settings/ai-providers` now surfaces the Provider list source and audit source directly in the UI (`Node 后端`, `mock-memory`, or `unknown`) instead of hiding whether the page is reading real Node metadata or local fallback. It also shows a compact secret-storage boundary: rows can distinguish `本地加密 Secret Store`, `仅元数据持久化 · KMS 待接入`, and missing keys. This is a UI/ops clarity improvement; production cloud KMS is still separate work. Verified: admin source tests 159/159 after RED failure, admin typecheck/build, protected `verify:opening` and `verify:gate`, plus focused sensitive scan with no frontend internal-token/header exposure.

## 2026-07-03 Current Verified State

- AI Provider audit trail(Codex after Claude pause): sensitive Provider operations now write metadata-only audit rows in the current in-memory provider service. Create/update/API-key-update/delete/test-connection events record actor, action, provider id/name, changed field names, result, and detail, but never API Key values. A super-admin-only `/api/admin/ai-providers/audit` route exposes recent rows, and `/admin/settings/ai-providers` renders a `Provider 操作日志` card. This is real mock-stage traceability, not durable production audit storage. Verified with focused source regression tests plus admin test/typecheck/build and protected opening/gate checks.
- AI Provider key-honesty hardening(Codex after Claude pause): `/admin/settings/ai-providers` no longer seeds DeepSeek, 通义千问, 腾讯混元, 硅基流动, or OpenAI with fake `DEMO_*_API_KEY` values. Built-in cloud providers now start as `未配置 Key` until an admin enters a key; the page copy explicitly says the current storage is in-memory/mock and production needs DB + KMS/Secrets Manager. This fixes a real configuration-honesty problem, but it does not connect real provider APIs or durable encrypted storage. Verified with a focused source regression test plus admin test/typecheck/build and protected opening/gate checks.
- Codex release-hygiene audit after Claude pause: Claude automation is stopped by user instruction, so this pass used Codex only. Current source-state audit found a stale, unreferenced backup source file at `ios/KwilsApp/Kwils/Features/CaptureService.swift.bak` even though previous docs/changelog already claimed the stray backup was removed. The file was not referenced by `Kwils.xcodeproj`, but it polluted release scans with old TODO/mock implementation notes and could mislead future handoffs, so it was deleted. Verified after deletion: protected opening/gate checks pass, admin tests 152/152 pass, server tests 82/82 pass, admin/server/root typechecks pass, root/admin/server builds pass, iOS simulator tests 45/45 pass, and old assistant/old 3D residue scan remains clean. Release gate remains NOT READY because real iPhone Field QA, production-env browser smoke, and Production Chain accepted evidence are still missing.
- iOS Field QA Guided Evidence Wizard(Codex takeover after Claude did not start work): Media Workbench -> `现场 QA` now has a script-aligned 7-item Field QA evidence guide in addition to the existing diagnostic cards. It uses the exact `device-field-qa.sh` / release-cockpit ids and evidence paths (`camera-permission`, `capture-start`, `capture-stop`, `live-relay-ingest`, `upload-visible`, `admin-visible`, `field-release-qa-summary`), copies a redacted evidence guide for `evidence/field-release-qa-summary.txt`, and intentionally keeps the six screenshot items `BLOCKED` until a human supplies files. Verified: focused iOS tests 3/3 passed after RED failure. Gate unchanged: this is operator guidance and safe export text, not real device evidence.
- Production Chain `SUMMARY.json` Import Hardening(Codex takeover after Claude did not report): `/admin/media/dashboard` now accepts generated `SUMMARY.json` as well as `SUMMARY.md` in the `Production Chain Evidence` panel. The pure parser only counts `PASS` rows with non-empty evidence, treats `MANUAL` / `BLOCKED` / missing evidence / malformed JSON as missing, requires `environment=production-chain`, and redacts stream-key/signed-token shapes before the evidence can be displayed or archived. The panel copy now tells operators to paste `SUMMARY.md` or `SUMMARY.json`. Verified: RED→GREEN focused parser/UI tests 36/36, admin 152/152, typecheck, build, fallback browser smoke, live-local browser smoke, protected opening/gate checks, and product-code removed-assistant/old-3D residue scan. This is import hardening and operator UX; it is not production-chain evidence and does not move the release gate.
- Production Chain Operator UI + Reviewer Handoff polish(Codex takeover; Claude idle, no report): `/admin/media/dashboard` now exposes the Production Chain runner directly inside the `Production Chain Evidence` panel. Operators can copy the exact placeholder create/resume commands, see the 8 required evidence file names from the shared definitions, and are warned that any `MANUAL` or `BLOCKED` item means the archive must stay `BLOCKED`. The Release Reviewer Pack now carries the same `production-chain:qa` create/resume commands and [KWILS_PRODUCTION_CHAIN_QA.md](KWILS_PRODUCTION_CHAIN_QA.md) runbook in Markdown/JSON next actions. Verified RED→GREEN focused tests 38/38, then admin 149/149, typecheck, build, fallback browser smoke, live-local browser smoke, protected opening/gate checks, and product-code removed-assistant/old-3D residue scan all passed. This is operator guidance and handoff polish only; it is not production-chain evidence and does not move the release gate.
- Production Chain Real Runner(Codex takeover after Claude stayed idle): root command `npm run production-chain:qa -- --operator "<name>"` now gives a non-engineer a single guided entry to create `runs/production-chain/<timestamp>/SUMMARY.md` and `SUMMARY.json`, then `--resume <runDir>` after adding evidence files. It uses the same 8 ids as the admin Production Chain parser, classifies each item as `PASS` / `MANUAL` / `BLOCKED`, redacts stream keys, signed URL query values, bearer/API-key-like tokens, passwords/secrets, and full device identifiers before writing the generated summaries. Incomplete runs only include PASS items in the admin import block, so pasting an unfinished `SUMMARY.md` cannot make `/admin/media/dashboard` READY by accident. Verified example run: `runs/production-chain/2026-07-03T00-16-19-419Z/` with PASS=0, MANUAL=8, BLOCKED=0. This is real operator tooling and summary generation; it is not a real production-chain pass. Gate remains NOT READY until a logged-in iPhone run supplies all 8 evidence files and a reviewer accepts the archived evidence.

## 2026-07-02 Current Verified State

- Production Chain Evidence Wizard(Codex, after Claude appeared stalled): `/admin/media/dashboard` now has a dedicated Production Chain Evidence intake for the 8 real chain items required before external beta — real user login, `/live/ingest`, RTMP/SRS ingest, playback/restream, DVR/storage object, admin recording visibility, SSE freshness, and operator summary. The pure parser/evaluator blocks READY/READY_WITH_WARNINGS while any item is missing; only BLOCKED can be archived for incomplete evidence. Archives use `environment=production-chain`, are defensively redacted, and flow through the existing release-evidence archive/review loop. `/admin/release-check` now shows Production Chain provenance, and the Release Reviewer Pack stays NOT_READY when the chain evidence is missing or accepted-but-BLOCKED. Verified fresh: focused tests 14/14, admin 143/143, typecheck, build, fallback/live-local browser smoke, production-env missing-config BLOCKED evidence, and protected `verify:opening`/`verify:gate`. This is real gate plumbing and UI, not proof that the production chain has passed; that still needs a logged-in real-device production run and reviewer accepted evidence.
- Release Reviewer Evidence Pack(Claude,同日):`/admin/release-check` 现在能一键导出脱敏的发布状态交接包(Markdown 复制/下载 + JSON 下载)——含门禁结论(保守折叠:Field QA 未全 accepted / Production Smoke 未 accepted-PASS / 门禁 missing / 基线告警任何一项都 NOT_READY)、阻塞与按序人工动作、目标进度、7 项 Field QA 表格、双溯源、占位符生产 smoke 命令、免责声明("证据交接,不是发布批准")。纯构建器 8 条单测;admin 137/137、typecheck、build、双 browser smoke(断言含新面板)、verify:opening/gate 全绿;浏览器实测复制产物内容完整且零密钥形态。发布门禁仍 NOT READY,权威未变。
- Production Smoke cockpit tracking(Claude,接续下条 Codex 工作):`/admin/release-check` 发布操作台现在有独立的「Production Smoke Evidence」溯源卡——最新 `environment=production-browser-smoke` 归档的状态(unconfigured/missing/archived/accepted/rejected/needs_changes)、结论/计数/归档人/审批人、以及 BLOCKED-被-accepted 时持续显示的风险提示;与 Field QA、Runtime Readiness 溯源严格分环境,不参与门禁计算。纯归约 7 条单测;admin 129/129、typecheck、build、双 browser smoke(断言含新卡)、verify:opening/gate 全绿;浏览器实测渲染/降级/无泄漏 8 项断言全过。发布门禁仍 NOT READY(生产 env、7 项真机证据两项人工输入未变)。
- Production browser-smoke evidence baseline + Admin import (Codex progress): `browser-smoke:production-env` 的安全退出现在不再只是 console BLOCKED,还会写入 `runs/admin-browser-smoke/<timestamp>/SUMMARY.md` / `SUMMARY.json`。缺 URL/凭据、非 HTTPS、真实失败和 PASS 都走同一个脱敏 evidence builder;production-env 固定 `environment: production-browser-smoke`,fallback/live-local 使用非 production environment 防止假证据。`/admin/media/dashboard` 现在可粘贴 `SUMMARY.md` / `SUMMARY.json` 并归档到既有 release-evidence 代理;解析器会拒绝把 fallback/live-local、非 PASS、含失败页面的 summary 标成 READY,只能 BLOCKED 留痕。客户端导入链已拆离 `node:fs`/`node:path`。新增 helper/import 单测和 media smoke 断言;admin 122/122、typecheck、build、fallback browser smoke、root verify:opening/gate 均通过。Production Smoke 的 release cockpit 归档/审批追踪已由上条闭环补齐;真实 production URL/QA credential 仍未提供,所以发布门禁仍 NOT READY。
- Goal Progress visibility (Codex,同日):后台现在能直接显示项目总目标进度。`/admin/dashboard` 第一屏有总目标进度卡,`/admin/release-check` 有完整进度面板;两者共用 `apps/admin/lib/admin/goal-progress.ts`,并与 [KWILS_GOAL_PROGRESS.md](KWILS_GOAL_PROGRESS.md) 保持一致。当前口径:Internal Beta 75%, External Beta 55%, Commercial Release 35%;支柱进度为 iOS app 68%, Admin 78%, AI/media 52%, Release/DevOps 58%, Commercial/growth 28%, Data/model training 30%。面板列出 P0-P4 下一步动作,包含 owner、evidence、入口和可复制命令;复制按钮只复制静态占位命令,不读取 env、不触碰 token。验证:admin 111/111、typecheck、build、root verify:opening/gate 全绿。它是项目进度和操作入口,不是发布批准来源;发布门禁仍 `NOT READY`。
- Release Operator Cockpit(Claude/Fable 5,同日更晚): `/admin/release-check` 现在有一屏只读「发布操作台」——READY/READY_WITH_WARNINGS/NOT READY、剩余阻塞、7 项真机证据逐项状态(missing/manual_pending_review/accepted/rejected/blocked,每项带拍摄指引与合格标准)、生产 smoke 就绪度(仅 env 存在性,无值)、源码基线(fs 探测,不代为 commit)、后端连通性。配套把「Field QA 证据导入」升级为严格进件:粘贴即逐项核对,缺任何一项时 READY/READY_WITH_WARNINGS 被纯函数闸门挡下(16 条单测),只能诚实归档 BLOCKED;归档→审批→accepted 流程与权威性不变。admin 108/108、server 82/82、双 browser smoke(含 cockpit 断言)、verify:opening/gate 全绿;浏览器实测 cockpit 渲染/降级与进件闸门行为全部符合预期。发布门禁仍 NOT READY,但"差什么、去哪补、怎样算合格"已经一屏可读。
- Release-closure hardening (Claude/Fable 5, later same day): the last known dead button is gone — the player PiP control is now an honestly-disabled `画中画 · 暂未开放` pill instead of a tappable no-op (`KwilsPlayerView.swift`; real PiP requirements documented in code + TECH_DEBT; Simulator cannot verify PiP so honest-disable was chosen over unverifiable half-PiP). Demo-simulator upload completions can no longer masquerade as cloud uploads: the workbench badge is three-state keyed on `remoteID` (`已上传`/`演示上传 · 未入云`/`待上传`) and sync-center completions without a cloud id show `已完成 · 演示未入云`. Admin recordings gained a `云端视频` column (id prefix or honest `未入云`) so the Field QA "上传可见/后台可见" checkpoints can cross-verify the App's `remoteVideoId` against admin. The release gate now enumerates its own missing input instead of a bare NOT READY: blocker copy + QA checklist in `media-preflight.mjs` name the exact path (`npm run ios:field-qa` → 7 具名人工证据 → Field QA 证据导入 → reviewer accepted), and the import panel lists the 7 items in a collapsible guide asserted by all three browser-smoke modes. Verified this round: admin typecheck + 92/92 + build + fallback/live-local smokes, server typecheck + 82/82, iOS 42/42 TEST SUCCEEDED, verify:opening/gate, bash -n, residue scans clean in product code. Release gate remains NOT READY — same two human inputs outstanding (7 field-evidence items; production URL/QA credentials).
- Closed-loop audit (Claude, same day, after Codex's Mavis cleanup + production-env smoke work above): re-ran the full fast-check suite fresh (`verify:opening`, `verify:gate`, `apps/admin` typecheck/86 tests/build, both browser smokes; `server` typecheck/82 tests/build) — all pass — plus the two source-residue scans (`Mavis|mavis|AskMavis|...|Command Center` and `云中继暂不可用|服务器待上线|演示数据(未连后端)`) across `apps/admin server/src server/tests ios .github`; zero actual violations (all misleading-copy-pattern matches are negative-test assertions banning that copy, honesty comments, or the correct honest fallback label used exactly where the backend is genuinely unconfigured). Audited the admin↔Node contract (`apps/admin/lib/media/remote.ts` vs `server/src/routes/admin.routes.ts` + `media-sync.routes.ts`): every route path, header (`x-admin-token`), and env var name (`KWILS_API_BASE_URL`/`KWILS_NODE_API_BASE`/`KWILS_ADMIN_INTERNAL_TOKEN`) matches exactly; no contract mismatch found. Also re-verified `browser-smoke:production-env`'s three safety gates live (missing URL / missing credentials / non-HTTPS URL all exit `2` BLOCKED before any browser launch) and re-ran `ios/KwilsApp/scripts/device-field-qa.sh` live against the real paired iPhone: device detection, build, install, and launch all PASS; UDID redaction (`01-device-detection.json` fully redacted, `SUMMARY.md` shows masked `00008150…401C` form) and the `--resume` flow (adding an evidence file flips that checklist item from BLOCKED to MANUAL without losing the timestamped folder; invalid `--resume` path exits `2`) both confirmed working. Codex then found and fixed a Field QA evidence-safety gap: `devicectl --json-output` for install/launch was writing raw JSON directly to `04-install.json`/`05-launch.json`, bypassing the redactor; the script now writes those JSON files through temporary raw files and persists only redacted copies, the existing generated run was scrubbed, and the redaction scan is clean. Claude then hardened the exit trap on top of that fix so the raw temp JSON files for install/launch (not just device-detection) are removed even if the script is interrupted before its inline `rm -f` runs; re-verified live afterward with build/install/launch all still PASS and no leftover raw temp files. Release gate remains NOT READY: no real production URL/QA credentials were supplied, and the 7 manual field-QA evidence items are still incomplete.
- Old assistant workspace/API/library surfaces have been fully removed from the admin source tree. A 2026-07-02 audit found stale `/admin/mavis` and `/api/admin/mavis/*` files that referenced already-removed `@/lib/mavis/*` modules and broke admin typecheck; those residual page/component/API files were deleted without restoring old assistant code. Removed workspace routes, API routes, library modules, Ask entry points, and assistant-settings pages are no longer present.
- Neutral AI Provider settings remain at `/admin/settings/ai-providers`; this is the correct future model/API configuration surface and is intentionally independent from the removed assistant shell. Built-in cloud providers no longer ship with fake demo API keys, and sensitive operations now have metadata-only mock audit logs; provider state and audit history are still in-memory/mock until a real DB/KMS-backed service is connected.
- Admin media operations are the current strongest product slice: dashboard health panel, live/mock source labeling, AI job retry/cancel, failed-job operations, recordings metadata, SSE live banner, media event proxy, provider/config/model/media pages, and audit surfaces all build.
- Admin media dashboard now includes an operable QA Evidence Workbench generated from production preflight plus required manual QA evidence. It keeps a local browser draft, requires PASS plus non-empty evidence text, redacts secret patterns before copy, and blocks release claims until real iPhone, weak-network, production Node, SSE proxy, storage/quota, and iOS Field QA evidence are filled.
- Release evidence now has a real backend archive loop (not browser-only): `POST/GET /admin/media/release-evidence` and `GET /admin/media/release-evidence/:id` persist/read redacted evidence in a `media_release_evidence` SQLite table behind the admin internal token; the server re-redacts before insert. The dashboard panel archives to the backend and shows a `最近归档记录` list with per-archive detail (redacted evidence text + blockers/warnings summary). It runs through a login-guarded same-origin admin proxy; when the backend is unconfigured the panel honestly reports local-draft-only / no history.
- Release evidence archives can now be formally approved/signed off: `media_release_evidence` carries `reviewer`/`review_decision` (pending/accepted/rejected/needs_changes)/`review_note`/`reviewed_at`; token-guarded `PATCH /admin/media/release-evidence/:id/review` enforces reviewer-required and note-required-on-rejection rules and re-redacts inputs. The dashboard detail view has reviewer/decision/note controls and the list shows a review-decision badge — making the archive an auditable accept/reject record before any beta claim.
- Release approval is now wired into the gate with a full audit trail: every review is appended to `media_release_evidence_reviews` (token-guarded `GET .../:id/reviews`), and `GET /admin/media/release-evidence-gate` exposes whether an `accepted` archive exists. The preflight reducer adds a `release-evidence-accepted` blocker until that is true, so RC stays blocked without a formally accepted archive. The dashboard shows an `accepted evidence required: found/missing` banner and a per-archive approval-history timeline; with the backend unconfigured the gate is honestly `missing`.
- The system 发布检查 (`/admin/release-check`) page now also shows the `发布证据已审批通过(accepted)` gate item (`通过 · found(N)` / `阻塞 · missing`) via a shared pure helper (`releaseEvidenceGateItem`) and server-side `getReleaseEvidenceGate()`, so the RC checklist itself reflects approval state consistently with the media console. Unconfigured backend → honest blocked.
- The release-check page now leads with a page-level **发布结论(RC Overall)** card (`buildReleaseCheckSummary` folds the gate + RC rows): when the accepted-evidence gate is missing/blocked the whole page reads `未通过 · 不可发布` with an explicit `发布证据未被 accepted,RC 不可通过` blocker — it never shows "全部通过" while blocked. When the gate is found it computes the verdict from RC rows (P0→blocked, P1→warn, else ready) and shows `acceptedCount`. Individual rows keep their own statuses, so single-item pass is distinguished from page-level gate block.
- The Runtime Readiness evidence package can now be archived in one click into the existing release-evidence loop: a `归档预检证据` action (with an editable `归档操作人`) maps the redacted evidence via `buildRuntimeReadinessArchivePayload` (environment `runtime-readiness`; READY→READY / WARN→READY_WITH_WARNINGS / BLOCKED→BLOCKED; ready only when READY; blockers/warnings from the snapshot) and POSTs the redacted markdown through the existing same-origin `/api/admin/media/release-evidence` proxy. Success shows the archive id and reminds it still needs reviewer accepted; unconfigured/failed backend shows an explicit `未归档:…` error (no fake success). No token enters the client.
- The `/admin/release-check` page now shows a compact "运行环境证据(Runtime Readiness Evidence)" provenance card: a pure `buildRuntimeReadinessProvenance` reads `listReleaseEvidence()`, picks the latest `environment === "runtime-readiness"` archive, and maps it to `unconfigured` / `missing` / `archived` (pending) / `accepted` / `rejected` / `needs_changes`, showing archive id, conclusion, ready, blocker/warning counts, and reviewer/decision/time, with links to `/admin/media/config` (generate+archive) and `/admin/media/dashboard` (review). It is provenance only — it does not move the release gate (the accepted-evidence gate + RC rows stay the sole sources); an `accepted` archive whose conclusion is `BLOCKED` is shown honestly with a risk note; backend unconfigured shows "后端未配置,无法读取运行环境归档状态". No token in the client.
- Live Relay Readiness is now part of Runtime Readiness: `GET /admin/live/readiness` exposes only non-sensitive production-readiness facts for cloud relay (explicit RTMP host vs default host risk, host-only display, live route mounting, storage configured, `READY/WARN/BLOCKED`, blockers/warnings/next steps). `/admin/media/config` shows a compact Live Relay card and the existing evidence package now includes the `live-relay` check. If `PUBLIC_RTMP_HOST` is missing and the server falls back to `api.kwils.cn`, the diagnostic is blocked because `/live/ingest` signing an address is not proof of real SRS/RTMP availability. This is still not a real iPhone/SRS/DVR/OSS chain pass.
- Admin now has a real browser smoke command: `cd apps/admin && npm run browser-smoke`. It starts a local Next dev server, logs in with the local development admin fixture, and verifies `/admin/login`, `/admin/media/config`, `/admin/release-check`, and `/admin/media/dashboard` in Chromium. The smoke asserts no white-screen/500 markers, no removed assistant/old-3D markers, no internal token/header/API-key-looking DOM exposure, and honest blocked/unconfigured fallback when the Node backend is not configured. This is browser-rendered fallback coverage, not a production-live backend proof.
- The browser smoke now also has a configured/live-local mode (`npm run browser-smoke:live-local`) and covers 8 pages in both modes — the 4 release pages plus `/admin/media/recordings`, `/admin/media/ai-jobs`, `/admin/media/failed-jobs`, `/admin/media/assets`. live-local boots a local Node server (one-shot `tsx`, temp SQLite, fake test-only token, no OSS/paid) and verifies the admin reads the live backend (`已成功连接 Node 后端`; media pages show `实时数据` + empty-table copy, not fake rows), while Live Relay stays blocked, accepted-evidence gate `missing`, RC Overall `不可发布`, provenance `未归档` — no fake accepted, no token in DOM. A decoupled `npm run browser-smoke:install` installs the Chromium binary for CI, and a GitHub Actions workflow (`.github/workflows/release-checks.yml`, no secrets/deploy) now runs all of this — guards + server + admin typecheck/test/build + both browser smokes — on PR / push-main / manual dispatch (Node 22). It proves only local Node connectivity, not production env/OSS/SSE/real-device chain.
- The browser smoke now has a production/preproduction entry (`cd apps/admin && npm run browser-smoke:production-env`) that only runs against an explicitly supplied `https://` `ADMIN_BROWSER_SMOKE_BASE_URL` plus runtime `ADMIN_BROWSER_SMOKE_EMAIL`/`ADMIN_BROWSER_SMOKE_PASSWORD`. It does not start local services, read repo secrets, deploy backend, or connect paid services by itself. Missing URL/credentials or non-HTTPS URL exits `2` as BLOCKED before browser launch. With real env supplied, it checks login, runtime config, release-check, media dashboard, and the four media list pages for live labels/no demo markers/no DOM secret leakage. Current state: entry exists and safety paths are verified; no production URL/credential was used, so production-live readiness remains unproven.
- The Runtime Readiness panel can now generate a one-click redacted release-preflight evidence package: an Evidence Actions area (复制证据文本 / 下载 .md / 下载 .json) renders a Markdown + JSON snapshot built by the pure `buildRuntimeReadinessEvidence` (conclusion, blockers/warnings/unknowns, next steps, generatedAt ISO, source `/admin/media/config`, placeholder env template). Every output string is re-redacted (defense-in-depth) so no token/API key leaks; READY emits no env template; the client component only receives already-redacted strings and downloads in-browser. It is explicitly labeled as redacted preflight evidence, not a production release approval.
- A Runtime/Env Readiness diagnostic + release-preflight panel now sits at the top of `/admin/media/config` (媒体控制台 → 配置). It shows, in plain language, whether Node API Base + internal token are configured (token only as configured/missing — never the value, host shown without query), Admin→Node liveness, whether release-check items are backend vs mock, audit-history readability, the release-evidence accepted gate, SSE availability, and OSS/storage config — with an overall READY/WARN/BLOCKED, next-step fixes, and a copyable env template using a `<same-internal-token-as-node>` placeholder. Backed by a token-guarded `GET /admin/runtime/health` (non-sensitive booleans only) and the shared `buildRuntimeReadiness` reducer; READY here means diagnostics pass, not that production is configured.
- Release Check per-item state is now real auditable persistence (not seed/in-memory): `PATCH /admin/release-check/items/:id` writes status/owner/evidence/notes + `updated_by`/`updated_at` to SQLite (`admin_resource_rows`) and appends an append-only row to `release_check_history`; `GET .../items` and `GET .../items/:id/history` read them back, all token-guarded. The `/admin/release-check` page now uses an editable `ReleaseCheckPanel` (per-item save + audit-history timeline, login-guarded same-origin proxies, token never in browser); saving refreshes the page-level conclusion. Backend unconfigured → honest demo-seed + 503 on save (no fake persistence).
- iOS AI job pullback is now foreground-aware: `MediaStore.beginJobStatusUpdates()` refreshes immediately, starts polling only while active jobs exist, and `AIJobsCenterView` stops polling on disappear.
- iOS now has a real field-release QA diagnostic surface in the Media Workbench. It checks the latest recording asset for capture presence, upload/remote video ID, network state, local AI health, and cloud AI completion; it outputs blocked/warning/ready status plus a copyable QA summary.
- iOS live-center cloud relay UX is now honest in-app: `获取中继地址并填入` no longer says "服务器待上线" for every failure. It now prompts login when unauthenticated, passes through backend/API failure copy when available, and keeps a generic service-unavailable fallback only when no better reason exists. Runtime UI walkthrough confirmed the corrected unauthenticated message in the App.
- iOS live-relay availability is now an explicit, unit-tested state model (`LiveRelayState`: unauthenticated/backendUnavailable/relayUnavailable/requestFailed/configured/ready). `fetchLiveIngest()` returns a `Result<LiveIngest, APIError>` so `fillRelayIngest()` shows the true cause: login prompt when unauthenticated, concrete reason on failure, and `✅ ready` only on real success — no state renders the misleading “服务器待上线”. Server `/live/ingest` distinguishes auth (401 vs 200) and leaks no server secret (test-locked). A QA script in `docs/ios-release-checklist.md` covers not-logged-in / unconfigured / full production chain.
- Release blocker remains physical-device validation: real iPhone capture, weak-network resumable upload, production server health, production live relay (RTMP/SRS/DVR/storage), and production SSE buffering have not been proven on the live stack.
- A real-device Field QA runner now exists to make that blocker executable/auditable: `npm run ios:field-qa` (`ios/KwilsApp/scripts/device-field-qa.sh`, see [KWILS_FIELD_QA.md](KWILS_FIELD_QA.md)) detects a paired physical iPhone (devicectl, with an xctrace text-only fallback), builds/installs/launches it with the project's existing signing (no invented credentials), and writes a redacted, git-ignored evidence folder (`runs/field-qa/<timestamp>/SUMMARY.md`). A follow-up hardening pass redacts physical-device UDIDs in generated evidence and avoids full backend-internal-token env-var names in environment summaries; existing local generated runs were also scrubbed. It now supports `--resume runs/field-qa/<timestamp>` so operators can add manual screenshots/text into the original evidence folder and refresh the same summary; empty files remain BLOCKED and non-empty files only become MANUAL. It automates detection/build/install/launch honestly (verified live against a real paired device, hitting genuine first-install-trust and Wi-Fi-tunnel-flakiness errors that it correctly surfaces rather than hides) but still requires human-produced evidence for camera permission, capture start/stop, live-relay login, upload visibility, and admin visibility — those stay BLOCKED/MANUAL, never auto-PASS. Feeds into the existing release-evidence archive with `environment: device-field-qa`; does not move the gate by itself.

## Current Product State

- Media backend is now a real Node data source for admin media dashboard, assets, AI jobs, exports, recordings, audit, and failed jobs through `/admin/media/*`.
- Admin media pages prefer live Node data via `KWILS_API_BASE_URL` or `KWILS_NODE_API_BASE` plus `KWILS_ADMIN_INTERNAL_TOKEN`; when unavailable, pages fall back to mock data instead of breaking.
- Resumable upload backend exists at `/media/uploads/initiate`, `/media/uploads/:id`, `/media/uploads/:id/part/:index`, `/media/uploads/:id/complete`, and `/media/uploads/:id/abort`.
- Resumable upload now strictly validates declared file size, part count, part index, and part byte length before completion.
- AI job retry/cancel is now a real operational path: Node exposes `PATCH /admin/media/ai-jobs/:id`, admin proxies it through `/api/admin/media/ai-jobs/:id`, and both the AI jobs and failed jobs pages call the live operation instead of pretending success.
- AI job operations are guarded by the admin internal token, reject invalid state transitions, and write media audit entries for retry/cancel actions.
- Admin AI job retry/cancel actions now have operator-grade UX: loading states, lucide icons, inline success/error notices, user-facing server/network error copy, and a conservative cancellation confirmation.
- The iOS app now pulls current-user media AI job state from `GET /media/jobs`, merges admin retry/cancel changes back into `MediaStore`, and refreshes from the media workbench plus AI jobs center.
- After merging remote AI job state, the App resumes only executable queued work: it hydrates asset execution context when possible and skips cloud video jobs that do not yet have a remote video id, so a backend retry cannot corrupt a pulled queued state into a local unsupported retry loop.
- App media sync now sends AI job `updatedAt`; the backend refuses stale App sync rows so an old failed local state cannot overwrite a newer admin retry/cancel operation.
- Recording session metadata is now synced end to end: iOS sends real resolution, frame rate, session state, camera slots, active slot, capture mode, and failure reason; Node persists those fields; admin recordings display the real values instead of a hardcoded `1080p` row.
- Capture mode is now an explicit user decision rather than inferred metadata: `比赛` / `训练` / `自由录制` share one typed contract across iOS, Node, and Admin, and cannot be changed mid-recording.

## Latest Verified Commands

- `xcodebuild test-without-building -project Kwils.xcodeproj -scheme Kwils -only-testing:KwilsTests -destination 'platform=iOS Simulator,id=6A590C3C-17AD-4C16-B591-61ECB9596240'`: passed on 2026-07-25 after enterprise Replay presentation, 59/59 tests.
- `xcodebuild test-without-building -project Kwils.xcodeproj -scheme Kwils -only-testing:KwilsUITests/KwilsReplayUITests -destination 'platform=iOS Simulator,id=6A590C3C-17AD-4C16-B591-61ECB9596240'`: passed on 2026-07-25, 1/1 XCUITest covering failure -> retry -> progress -> terminal result.
- `xcodebuild test-without-building -project Kwils.xcodeproj -scheme Kwils -destination 'platform=iOS Simulator,id=6A590C3C-17AD-4C16-B591-61ECB9596240' -derivedDataPath /tmp/kwils-xcode-capture-mode CODE_SIGNING_ALLOWED=NO`: passed on 2026-07-25, 46/46 tests.
- `cd server && npm test && npm run typecheck && npm run build`: passed on 2026-07-25 after capture-mode request validation, 93/93 tests.
- `cd apps/admin && npm test && npm run typecheck && npm run build`: passed on 2026-07-25 after capture-mode operator labels, 167/167 tests.
- `cd server && npm test -- admin.routes.test.ts`: passed on 2026-07-09 after Admin AI Provider Gateway fallbackMode policy, 91/91 tests.
- `cd server && npm run typecheck`: passed on 2026-07-09 after Admin AI Provider Gateway fallbackMode policy.
- `cd server && npm run build`: passed on 2026-07-09 after Admin AI Provider Gateway fallbackMode policy.
- `cd apps/admin && npm test -- lib/admin/ai-provider-config-source.test.mjs`: passed on 2026-07-09 after Admin AI Gateway same-origin proxy, Provider page `Gateway 试运行` panel, and fallback policy select, 161/161 tests.
- `cd apps/admin && npm run typecheck`: passed on 2026-07-09 after Admin AI Gateway fallback policy select.
- `cd apps/admin && npm run build`: passed on 2026-07-09 after Admin AI Gateway fallback policy select; route output includes `/api/admin/ai-gateway/chat-completions`.
- `npm run verify:opening`: passed on 2026-07-09 after Admin AI Provider Gateway fallbackMode policy.
- `npm run verify:gate`: passed on 2026-07-09 after Admin AI Provider Gateway fallbackMode policy.
- `cd apps/admin && node --test lib/media/production-chain-evidence.test.mjs lib/media/media-pages-smoke.test.mjs`: passed on 2026-07-03 after Production Chain SUMMARY.json import hardening, 36/36 tests.
- `cd apps/admin && npm test`: passed on 2026-07-03 after Production Chain SUMMARY.json import hardening, 152/152 tests.
- `cd apps/admin && npm run typecheck`: passed on 2026-07-03 after Production Chain SUMMARY.json import hardening. Note: one earlier parallel run with `next build` hit a `.next/types` race; the serial rerun passed.
- `cd apps/admin && npm run build`: passed on 2026-07-03 after Production Chain SUMMARY.json import hardening.
- `cd apps/admin && npm run browser-smoke`: passed on 2026-07-03 after Production Chain SUMMARY.json import hardening; evidence `runs/admin-browser-smoke/20260703T021601Z/SUMMARY.md`.
- `cd apps/admin && npm run browser-smoke:live-local`: passed on 2026-07-03 after Production Chain SUMMARY.json import hardening; evidence `runs/admin-browser-smoke/20260703T021727Z/SUMMARY.md`.
- `npm run verify:opening && npm run verify:gate`: passed on 2026-07-03 after Production Chain SUMMARY.json import hardening.
- `cd apps/admin && node --test lib/media/production-chain-runner.test.mjs`: passed on 2026-07-03, 4/4 tests.
- `cd apps/admin && node --test lib/media/media-pages-smoke.test.mjs lib/admin/release-reviewer-pack.test.mjs`: passed on 2026-07-03 after Production Chain operator UI handoff polish, 38/38 tests.
- `cd apps/admin && npm test`: passed on 2026-07-03 after Production Chain operator UI handoff polish, 149/149 tests.
- `cd apps/admin && npm run typecheck`: passed on 2026-07-03 after Production Chain operator UI handoff polish.
- `cd apps/admin && npm run build`: passed on 2026-07-03 after Production Chain operator UI handoff polish.
- `cd apps/admin && npm run browser-smoke`: passed on 2026-07-03 after Production Chain operator UI handoff polish; evidence `runs/admin-browser-smoke/20260703T011954Z/SUMMARY.md`.
- `cd apps/admin && npm run browser-smoke:live-local`: passed on 2026-07-03 after Production Chain operator UI handoff polish; evidence `runs/admin-browser-smoke/20260703T012621Z/SUMMARY.md`.
- `npm run verify:opening && npm run verify:gate`: passed on 2026-07-03 after Production Chain operator UI handoff polish.
- `npm run production-chain:qa -- --operator Codex-QA`: passed on 2026-07-03; generated `runs/production-chain/2026-07-03T00-16-19-419Z/` as an honest BLOCKED example.
- `cd apps/admin && node --test lib/media/production-chain-evidence.test.mjs lib/admin/release-reviewer-pack.test.mjs`: passed on 2026-07-02 after Production Chain Evidence Wizard, 14/14 tests.
- `cd apps/admin && npm test`: passed on 2026-07-02 after Production Chain Evidence Wizard, 143/143 tests.
- `cd apps/admin && npm run typecheck`: passed on 2026-07-02 after Production Chain Evidence Wizard.
- `cd apps/admin && npm run build`: passed on 2026-07-02 after Production Chain Evidence Wizard.
- `cd apps/admin && npm run browser-smoke`: passed on 2026-07-02 after Production Chain Evidence Wizard; generated fallback evidence under `runs/admin-browser-smoke`.
- `cd apps/admin && npm run browser-smoke:live-local`: passed on 2026-07-02 after Production Chain Evidence Wizard.
- `cd apps/admin && env -u ADMIN_BROWSER_SMOKE_BASE_URL -u ADMIN_BROWSER_SMOKE_EMAIL -u ADMIN_BROWSER_SMOKE_PASSWORD npm run browser-smoke:production-env`: expected BLOCKED exit 2 on 2026-07-02, wrote production-env missing-config evidence and did not pretend production passed.
- `npm run verify:opening && npm run verify:gate`: passed on 2026-07-02 after Production Chain Evidence Wizard.
- `cd apps/admin && npm test`: passed on 2026-07-02 after Production Smoke cockpit tracking, 129/129 tests.
- `cd apps/admin && npm run typecheck`: passed on 2026-07-02 after Production Smoke cockpit tracking.
- `cd apps/admin && npm run build`: passed on 2026-07-02 after Production Smoke cockpit tracking.
- `cd apps/admin && npm run browser-smoke`: passed on 2026-07-02 after Production Smoke cockpit tracking; generated fallback evidence under `runs/admin-browser-smoke`.
- `cd apps/admin && npm run browser-smoke:live-local`: passed on 2026-07-02 after Production Smoke cockpit tracking.
- `npm run verify:opening && npm run verify:gate`: passed on 2026-07-02 after Production Smoke cockpit tracking.
- `cd apps/admin && npm test`: passed on 2026-07-02 after Goal Progress visibility, 111/111 tests.
- `cd apps/admin && npm run typecheck`: passed on 2026-07-02 after Goal Progress visibility.
- `cd apps/admin && npm run build`: passed on 2026-07-02 after Goal Progress visibility.
- `npm run verify:opening && npm run verify:gate`: passed on 2026-07-02 after Goal Progress visibility.
- `npm run typecheck`: passed on 2026-07-01.
- `npm run build`: passed on 2026-07-01 (includes `verify:opening` + `verify:gate` prebuild; Next.js static routes `/`, `/_not-found`, `/preview` built successfully).
- `cd apps/admin && npm run browser-smoke:production-env`: safety preflight verified on 2026-07-02. Missing URL, missing credentials, and non-HTTPS URL all exit `2` with BLOCKED messages before opening a browser. A real production/preproduction URL was not supplied, so the live production path is still unverified.
- `npm run ios:field-qa -- --resume runs/field-qa/<timestamp>`: resume path verified on 2026-07-01 with a generated test run, then the test evidence folder was removed. Result: invalid resume path exits 2, valid resume keeps the same evidence folder, non-empty manual evidence becomes MANUAL, empty evidence remains BLOCKED, and the summary prints the exact resume command.
- `cd server && npm run typecheck`: passed on 2026-06-30.
- `cd server && npm test`: passed on 2026-06-30, 82/82 tests.
- `cd server && npm run build`: passed on 2026-06-30.
- `cd apps/admin && npm test`: passed on 2026-07-02, 86/86 tests.
- `cd apps/admin && npm run typecheck`: passed on 2026-07-02 after deleting stale old-assistant/Mavis page/API remnants.
- `cd apps/admin && npm run build`: passed on 2026-07-02; route output contains no removed assistant pages or APIs.
- `cd apps/admin && npm run browser-smoke`: passed on 2026-07-02; Chromium covered `/admin/login`, `/admin/media/config`, `/admin/release-check`, `/admin/media/dashboard`, and the four media list pages under honest unconfigured-backend fallback.
- `cd apps/admin && npm run browser-smoke:live-local`: passed on 2026-07-02; Chromium covered the same pages against a local Node server (fake token + temp SQLite), confirming the live-backend path (`已成功连接 Node 后端`) with Live Relay still blocked and no fake accepted.
- `xcodebuild test -project ios/KwilsApp/Kwils.xcodeproj -scheme Kwils -destination 'platform=iOS Simulator,name=iPhone 17'` / XcodeBuildMCP equivalent: passed on 2026-07-01, 42/42 tests (build BUILD SUCCEEDED; incl. explicit live-relay state classification + honest copy). The app was also installed + launched on the iPhone 17 simulator (offline/local mode, `KWILS_API_BASE_URL` unset): Home renders honestly with `本地录像` labeling, no login wall, no fake cloud/production claim; login/SSO/AI/storage/payment copy all honest; no hardcoded token (masked `apiKeyRef` only). Local-only Node: set `KWILS_API_BASE_URL` in the Xcode DEBUG scheme to `http://127.0.0.1:8787` (no secrets); otherwise offline/local. This smoke (`npm run ios:smoke` → `ios/KwilsApp/scripts/local-smoke.sh`) now does genuine render + honesty verification, not just crash-checking: a negative static scan (old-assistant/old-3D/misleading-relay-copy/client-secret patterns must be absent) plus a positive static scan (honest local/Beta/login-required/offline strings must be present in source — Capture simulator-camera message, live-relay unauthenticated/backend-unavailable copy, AI `Beta` labeling, default profile `未登录球友`), then `xcodebuild build`+`test`, then a walk through 5 core surfaces (今日/首页, 回放, 录像/直播中继入口, 球场, 我的/账号) using the DEBUG-only `KWILS_TAB` hook. Each surface is checked for process-alive (`kill -0`) and a DEBUG-only `os.Logger` render marker (`AppShell.smokeMark`, gated behind `KWILS_SMOKE=1`, captured via `simctl spawn log stream`) proving it actually mounted — Profile additionally requires `detail=unauthenticated`, proving the honest login-required state rather than a fake logged-in one. A screenshot per surface remains for human review. Narrowly-scoped `.accessibilityIdentifier` markers were added at the same 5 points as forward-compatible test infrastructure (not yet consumed, since no XCUITest target exists).
- iOS simulator App runtime walkthrough passed on 2026-06-30: homepage loaded, recording tab showed correct simulator camera fallback, live center opened, and the cloud relay action showed the corrected unauthenticated message.
- Removed assistant/old 3D/old brand-name residue scan across admin, server, docs, and iOS returned no matches for the removed product names and route/component identifiers.

## Release Risk

- Real phone/camera recording and weak-network resumable upload still need physical device validation.
- Production SSE behavior must be checked behind the real reverse proxy/CDN; the current implementation is a single-process event bus and may need Redis/pub-sub or sticky routing for multiple app instances.
- Admin browser smoke now covers 8 admin pages in both unconfigured-backend fallback and configured/live-local Node modes (release pages plus recordings, AI jobs, failed jobs, and assets). Remaining browser coverage gap is a production env path (real Node deploy + OSS/storage + SSE through the real proxy), plus the real-device Capture/live chain.
- Old assistant surfaces/routes and the old 3D command-center shell have been removed from the admin app.
- Field QA can now be opened from iOS Media Workbench -> `现场 QA`; it is a real on-device diagnostic, not a backend deployment or paid-service integration.
- The admin QA Evidence Workbench now has real backend persistence, an approval/sign-off workflow, an append-only review audit trail, and a gate that blocks RC until an `accepted` archive exists — surfaced in both the media console preflight and the system 发布检查 page — all via token-guarded routes and login-guarded admin proxies (verified by server/admin tests). Still outstanding before beta: real iPhone field QA evidence, production env configuration (`KWILS_API_BASE_URL`/`KWILS_ADMIN_INTERNAL_TOKEN`), and production SSE/storage verification.

---
## 2026-06-28 · Cleanup Verification + Foreground Job Polling

- Codex verified and removed the remaining old assistant source files/directories that contradicted prior reports.
- Admin build cache was cleared after route deletion; fresh `apps/admin` test/typecheck/build passed.
- Claude added iOS `JobStatusRefreshCoordinator` behavior; Codex re-ran full simulator tests and confirmed that stage passing, before the later field-release QA suite reached 39/39.
- Release docs now treat neutral AI Provider settings as retained infrastructure and the removed assistant shell as out of scope unless the user explicitly reintroduces a new, differently named assistant product.

---
## 2026-06-21 · AI Job 运维闭环收口
- Claude 完成后端 `/media/jobs` 与 App AI 任务中心/媒体工作台拉回链路,并去掉并行开发中重复的路由/数据库方法。
- Codex 补齐 admin retry/cancel 交互:真实请求、loading、成功/失败提示、取消确认、错误码中文化和单元测试。
- 修复 App 合并后台 retry 后的执行保护:只恢复有可执行上下文的 queued/waitingRetry 任务;缺少 `remoteVideoID` 的云端视频任务保持后台拉回状态,不被本地 unsupported 错误覆盖。
- 验证:server typecheck/test/build 通过(50/50);admin test/typecheck/build 通过(4/4);iOS 全量测试通过(37/37);旧助手/旧 3D 指挥中心扫描无残留。
- 仍 mock/预留:`/media/jobs` 仍是页面进入/下拉拉取,尚未接 SSE/WebSocket 近实时推送。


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
- 新增 App 侧 `GET /media/jobs` 当前用户 AI job 拉取接口;未登录 401,只能读取自己的 job。
- `media/sync` 的 AI job payload 增加 `updatedAt`,后端按 `updated_at` 做新旧保护,避免 App 离线旧状态覆盖后台 retry/cancel 后的新状态。
- iOS `MediaStore.refreshRemoteAIJobs()` 合并远端状态,支持 SQLite 0/1 布尔兼容,并在媒体工作台和 AI 任务中心自动刷新/下拉刷新。
- 新增后端和 iOS 回归测试覆盖:后台 retry 后 App 拉回 queued/retry_count/error 清空;后台 cancel 后 App 拉回 cancelled。
- 验证:该阶段 server typecheck/test/build 通过(48/48);admin typecheck/build 通过;iOS 全量测试通过(36/36);旧助手/旧 3D 指挥中心扫描无残留。
- 当时下一步真实 recording session metadata 已完成;当前下一步是 admin AI job UX polish。

---
## 2026-06-20 · 真实录制会话元数据闭环
- iOS `RecordingSession` / `RecordingAsset` 增加并同步真实录制元数据:`resolution`、`frameRate`、`sessionState`、`cameraSlotIds`、`activeSlotId`、`captureMode`、`failureReason`。
- `MediaStore.finalizeAsset()` 作为关键资产落盘动作会强制执行一次 `/media/sync`,避免前一次 session 创建同步被 5 秒节流吞掉。
- Node `media_assets` schema 和迁移增加上述字段,`POST /media/sync` 校验并持久化它们。
- Admin recordings 不再硬编码 `1080p`,现在展示真实规格、机位、模式、会话状态和失败原因。
- 验证:server typecheck/test/build 通过(49/49);admin typecheck/build 通过;iOS 全量测试通过(37/37);旧助手/旧 3D 指挥中心扫描无残留。
- 后续已完成:后台 AI job retry/cancel UX polish 与 admin 核心 fallback browser smoke 均已收口;当前剩余是 configured/live Node 路径和真实设备/生产链路证据。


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
## 2026-06-28 · 发布证据模板 + admin 34/34
**真实功能**
- 新增 `media-release-evidence.mjs`:把生产预检结果 + 必填人工 QA 项生成结构化 release evidence,包含 ready/conclusion/blockers/warnings/copyText。
- 必填人工证据覆盖:iPhone 真机采集上传 AI 后台可见、弱网续传、生产 Node 健康与 token 守卫、生产 SSE 反代、对象存储/配额、iOS `现场 QA` 摘要。
- 模板会脱敏 `KWILS_ADMIN_INTERNAL_TOKEN`、`x-admin-token`、Bearer token 和常见 API key,避免把密钥写进发布记录。
- `/admin/media/dashboard` 的生产预检面板新增只读发布证据模板,未填真机/生产证据时明确显示待补阻塞项。

**验证**:admin 34/34 + typecheck + build 通过;本轮未改 server/iOS。

**仍需人工完成**:真实 iPhone QA、生产 Node env、SSE 反代、存储/配额和现场 QA 摘要填写后,才能把证据模板结论从 BLOCKED 推到 READY。

---
## 2026-06-28 · 可操作 QA Evidence Workbench + admin 37/37
**真实功能**
- 新增 `MediaReleaseEvidencePanel.tsx` 客户端工作台:每条发布证据可设置 pending/pass/warn/fail、填写证据和责任人,草稿仅保存在当前浏览器 `localStorage`。
- `/admin/media/dashboard` 现在在生产预检下方显示可操作证据工作台,而不是只读模板。
- 生成器要求必填项必须 PASS 且有非空证据文本才可能 READY;只点 PASS 不填写证据仍为 BLOCKED。
- 复制证据走脱敏后的 `copyText`;浏览器拒绝 Clipboard API 时退回选区复制,再失败则提示手动复制。

**mock / 预留**
- 本轮没有接后端归档、真实生产 DB 或对象存储;localStorage 只是本机草稿。
- 真机 iPhone QA、生产 Node、SSE 反代、存储配额证据仍未真实执行。

**验证**:admin 37/37 + typecheck + build 通过;本轮未改 server/iOS。

---
## 2026-07-09 · AI Provider Node 持久化与安全审计
**真实功能**
- Node/SQLite 新增 `ai_providers` 与 `ai_provider_audit_logs`,AI Provider 不再只能停留在 admin 进程内 mock 元数据。
- 新增受 `x-admin-token` 保护的 Admin API:`GET/POST/PATCH/DELETE /admin/ai-providers`、`GET /admin/ai-providers/audit`、`POST /admin/ai-providers/test`。
- 内置 Provider seed 覆盖 DeepSeek、OpenAI、Claude、通义千问、OpenRouter、Ollama;默认不写任何演示 API Key。
- 自定义 Provider 可创建/更新/删除;内置 Provider 不允许删除,只能禁用或改配置。
- API Key 只产生脱敏展示和 `kms-pending:<providerId>` 非敏感引用,不返回、不审计、不落库明文。
- Provider 创建、更新、key 更新、删除/阻止删除均写入 metadata-only audit log。

**mock / 预留**
- 真实可用密钥仓库尚未接入:当前是 `kms-pending` 引用,不是可用于线上推理的密钥。
- `/admin/ai-providers/test` 会诚实返回 `kms_not_connected` 或 `missing_api_key`,不会假装连通真实供应商。
- admin 前端页面仍需下一轮切到 Node Provider API;当前后端能力已具备。

**验证**
- TDD 红灯:新增 Provider 后端测试最初因 `/admin/ai-providers` 不存在而 404 失败。
- 绿灯:server `npm test` 通过 86/86。
- server `npm run typecheck` 通过。
- server `npm run build` 通过。

**仍需完成**
- 把 `apps/admin` AI Provider 页面从 mock service 切到 Node API,保留缺 env 时的明确 mock 标识。
- 接入 KMS/Secret Manager 后再允许真实 Provider 连接测试和推理调用。

## 2026-07-25 · iOS Today / Capture 企业级体验迭代

**真实功能**
- `CameraRecorder` 由 `AppShell` 常驻持有，Capture 页面复用同一实例与已配置会话。
- 点击录像入口会先显示即时过渡反馈，再激活预览；离开 Capture 时仅暂停预览，不销毁昂贵配置。
- Today 与 Capture 已改为陶瓷白、石墨设备面、克制状态色的统一视觉语言。
- 媒体通知中心支持前台事件、持久化、未读状态与结果路由。

**诚实边界**
- 通知目前是 App 内通知，不代表 APNs 或后台推送已经完成。
- 自动化场景中的录像和任务数据是显式 DEBUG 场景；真实拍摄仍由 AVFoundation 执行。
- 本轮只完成 Today/Capture 首批视觉升级，不能据此声称全 App 已完成企业级统一。

## 2026-08-01 · 录像优先与专业采集架构

- 已完成：统一采集源类型、传输方式、能力与驱动生命周期；`CameraRecorder` 作为 iPhone 应急驱动。
- 已完成：使用 `Network.framework` 真实扫描 `_kwils-capture._tcp`，只展示局域网实际发现的 Kwils Edge Gateway。
- 已完成：专业采集设备置于录像首屏，手机明确标为应急机位/应急录制，首屏直播入口已移除。
- 已完成：录像中安全退出、切后台自动暂停、母片保存、处理队列交接和直接进入 Replay。
- 已验证：plist lint、build-for-testing、单元测试、保存/关闭/后台中断三条关键录像 UI 流程通过。
- 未完成：工业相机、大疆 SDK、Edge Gateway 控制和文件传输尚未接真实硬件，不能宣称外设录像已上线。

## 2026-08-03 · 真机安装状态

- 修复 `install-device.sh` 对新版 `devicectl` 无线调试设备的过时 DDI 过滤；已配对、开发者模式开启的物理 iPhone 可被正确选中。
- 本次 Kwils Debug 包已成功构建并安装到已配对 iPhone。
- 用户已在 iPhone 完成开发者 App 信任；随后 `devicectl` 已成功启动 Kwils，并确认 App 进程持续运行。
- 真机 UI Test Runner 已完成自动签名和安装，但在 iOS 27 Beta + Xcode 26.2 组合下 XCTest IDE 通道启动后断开；这是测试基础设施兼容性问题，不是 Kwils App 崩溃证据。
- 当前结论仅为“真机安装与启动通过”。真实 Capture -> 保存 -> Replay 的人工交互与硬件录像证据仍未完成，发布门禁保持 BLOCKED。

## 2026-08-04 · Replay 点击卡顿修复与直达路由

- 已完成：录像封面不再在 SwiftUI 渲染阶段同步读文件和解码大图，改为 ImageIO 后台降采样、主线程发布结果、受限内存缓存和稳定占位图。
- 已完成：今日页点击录像后直接打开所选 Replay 详情；资料库点击即时显示打开反馈并阻止重复点击。
- 已验证：iOS 单元测试 72/72；指定录像直达、录像入口、录制安全保存交接、上传失败恢复共 4/4 UI 流程通过；模拟器视觉检查无空白封面、重叠或文字溢出。
- 已交付：包含上述修复的最新 Debug 版本已覆盖安装并成功启动到配对 iPhone。
- 仍需真实验证：当前 iOS 27 Beta 与 Xcode 26.2 的真机 XCTest 通道不兼容，真机点击耗时和 Capture -> 保存 -> Replay 手工证据仍待归档。

## 2026-08-04 · Replay 产品化闭环

- 已完成：回放首屏从“媒体工作台”改为用户录像资料库，包含最近回放、状态指标、分类筛选、搜索、录像列表和次级处理入口。
- 已完成：素材详情使用真实封面并直达 AVPlayer；剪辑导出区展示真实任务状态、阶段进度、失败原因和缺少源文件提示。
- 已完成：仅当导出文件真实存在时显示系统分享入口，避免无效“分享”按钮。
- 已验证：iOS 单元测试 72/72，Replay/Capture 完整 UI 流程 9/9；首屏视觉检查未发现空白、遮挡或文字溢出。
- 尚未验收：真实本地录像的真机播放、剪辑、导出文件和分享；竖屏/方形导出的旋转裁切；真机延迟指标。
- 本次产品化版本尚未覆盖安装到真机：安装时设备保持已配对和开发者模式，但 USB 未连接且无线开发通道不可达；重新连接并解锁后可直接运行 `npm run ios:device-install`。

## 2026-08-04 · 社交画幅真实导出基础

- 已完成：时间线每个片段读取真实方向变换，归一化后按 16:9、9:16、1:1 目标画幅居中裁切并生成 `AVVideoComposition`。
- 已修复：无音频素材因空音轨导致 `AVFoundationErrorDomain -11838`；静音工业相机素材现在可以正常导出。
- 已完成：写入阶段连续进度、100% 前停止轮询、MP4/MOV 扩展名一致和可诊断错误码。
- 已验证：真实 AVFoundation 测试产物分别为 1080x1080 与 1080x1920；iOS 单元测试 76/76，Replay 相关 UI 2/2。
- 诚实边界：当前竖屏为稳定居中裁切，不是 AI 球员/羽毛球主体跟随；真实 iPhone 素材、音频、编辑和分享仍待人工验收。

## 2026-08-04 · Replay 导出可取消闭环

- 已完成：Replay 列表与详情中的进行中导出都可取消，取消请求从 UI 进入 `MediaStore` 并传递到活动的 `AVAssetExportSession`。
- 已完成：取消后保持明确 `cancelled` 状态，停止后续成功回写，清理迟到或部分导出文件，并写入审计记录与实时事件。
- 已验证：取消专项测试、真实社交画幅编码测试、横屏无声 + 竖屏有声 + 2x/0.5x 变速混合导出通过；产物为正确 1080x1080、时长正确且保留音轨。完整 iOS 单元测试 78/78，Replay 相关 UI 2/2，build-for-testing 零警告。
- 诚实边界：真机取消延迟、部分文件清理、温升、耗电和后台切换仍需物理 iPhone 验收；本轮未触碰后端、Admin、网站、直播或部署。

## 2026-08-04 · Replay 成片规格与裁剪完整性

- 已修复：导出页不再允许“画面比例”和“导出预设”互相矛盾；成片预设成为编码尺寸、画幅显示和任务记录的唯一真相源。
- 已修复：历史草稿中残留的冲突画幅会在创建导出任务时按预设归一化，不会继续向用户展示错误规格。
- 已完成：编码前校验有限数值、正向区间、有效速度和真实源录像时长；越界裁剪返回可恢复的重新裁剪提示，不再退化成模糊 AVFoundation 错误。
- 已验证：3/3 新增规格/越界专项测试、完整 iOS 单元测试 81/81、Replay 关键 UI 路由 2/2、build-for-testing 零警告。
- 诚实边界：真实 iPhone 长素材、损坏时间码、可变帧率和工业相机文件仍需物理素材验收；后端、Admin、网站、直播和部署未改动。

## 2026-08-04 · Replay 本机删除安全闭环

- 已完成：录像详情新增明确的本机删除入口，删除前展示母片大小以及草稿、AI 任务、上传任务和导出任务影响范围；取消后数据保持不变。
- 已完成：确认后清理源文件、衍生文件、导出文件和对应的本地时间线、AI、上传、导出记录，并同时移除 App 录像状态，避免重启后幽灵回填。
- 已完成：本机删除写入审计记录与实时事件；若存在云端副本，确认文案明确说明云端不会被删除。
- 已修复：Capture 中 CoreVideo 分析和 AVFoundation 回调的并发 Sendable 警告，未改变相机运行行为。
- 已验证：真实临时文件删除专项测试通过，完整 iOS 单元测试 82/82，Replay UI 测试 10/10，build-for-testing 零警告。
- 诚实边界：本轮没有调用远端删除 API；真机磁盘空间回收、运行中任务删除和重启持久化仍需物理 iPhone 验收。

## 2026-08-04 · Replay 删除并发一致性

- 已完成：AI、上传和导出执行统一由 `MediaStore` 持有可取消 Task，删除录像时先取消活动执行，再删除文件与状态。
- 已完成：上传初始化、分片、完成和 AI 结果回写在每个异步边界后重新检查取消状态与录像存在性。
- 已完成：远端 AI 状态刷新会忽略本机已经不存在的关联录像，避免云端迟到完成状态重新制造孤立任务。
- 已验证：删除竞态专项 3/3、完整 iOS 单元测试 84/84、Replay UI 10/10、build-for-testing 零警告。
- 诚实边界：客户端取消不能证明服务器已经停止一个先前接受的上传或 AI 作业；服务端用户级 abort/reconcile API 仍未实现。

## 2026-08-04 · Replay 远端任务终止闭环

- 已完成：Node 新增用户鉴权、归属校验和幂等的 multipart upload abort 与 cloud AI cancel；完成/失败/取消状态互不覆盖，迟到回调不能复活取消任务。
- 已完成：终止操作写入审计和媒体事件；重复取消返回已取消，已完成任务拒绝取消，非所有者不泄露任务存在性。
- 已完成：iOS 云端 AI 请求使用本地 job ID，删除录像时同时请求终止活动上传和云端 AI，云端录像副本继续保留。
- 已完成：网络部分失败不会伪装成功，审计会记录上传与 AI 各自确认数量和失败对象。
- 已验证：Server typecheck、build、98/98 tests；iOS 86/86 unit tests、Replay UI 10/10、Swift 编译告警 0。
- 诚实边界：本轮未部署 Node；线上服务器尚未验证新接口。真机磁盘回收、重启持久化和真实进行中任务删除仍待人工验收。

## 2026-08-05 · Replay 远端收尾恢复闭环

- 已完成：远端上传/AI 终止的未确认项不再只写审计，而是保存为结构化恢复任务，重启后仍可继续。
- 已完成：每次服务器确认后立即移除对应待办；重试只发送剩余项，不重复已经成功的上传终止。
- 已完成：Replay 仅在异常时显示紧凑提醒，同步中心展示任务状态、确认进度、尝试次数、云端录像保留边界和重试入口。
- 已验证：部分失败、持久化、重启恢复、选择性重试、最终完成专项通过；完整 iOS unit 86/86、Replay/Capture UI 11/11、Swift 编译告警 0。
- 诚实边界：真机弱网、重启、磁盘回收证据仍待人工采集；Node 新接口仍未部署到生产。
- 真机交付：当前签名版本已覆盖安装；设备锁屏拒绝自动启动。新增 `npm run ios:device-launch` 可在解锁后仅重试启动，不重复构建或安装。

## 2026-08-05 · Replay 进入性能与窄屏验收

- 已完成：Replay 根列表、录像详情改为可见区域懒加载，避免进入详情前同步构建整页时间线和操作区。
- 已完成：列表封面按 240px 解码，详情封面保留 640px；缓存键包含目标尺寸，低清缩略图不会污染详情大图。
- 已验证：iPhone 17 Pro 与 iPhone 16e 视觉检查无文字截断、控件重叠或安全区问题；完整 iOS unit 86/86、Replay/Capture UI 11/11。
- 诚实边界：模拟器验证证明路径与回归稳定，但真实大文件的点击到首帧耗时仍需在解锁真机上采集。
