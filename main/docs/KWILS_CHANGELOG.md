# Kwils Changelog

## 2026-08-09

- Replaced the iPhone emergency-recording entry with direct professional-device discovery and selection.
- Removed the fixed delayed Capture transition and unreachable phone-recording action from the active UI; the external-device selector no longer constructs the legacy camera recorder or loads its local shuttle model.
- Kept historical phone-recording source decoding compatible without presenting it as a current recording option.
- Added a tuned shared `URLSession` policy and one bounded retry for transient idempotent-read failures.
- Corrected generic service and timeout error copy so configuration/network failures are not misreported as AI-only or local-network permission issues.
- Added unit coverage for network policy/retry and focused UI coverage for the external-device Capture workflow.
- Verification: production API health HTTPS probe, iOS 95/95 unit tests, Capture 3/3 focused XCUITests, and iPhone 17 Pro simulator visual inspection. Physical-device testing was deferred.
- Optimized Replay entry by removing duplicate bridge execution and replacing repeated linear lookup plus per-recording whole-state persistence with set-based batch deduplication and a single persistence write.
- Added bridge coverage for duplicate input, demo exclusion, metadata preservation, repeated invocation, and reload persistence. Verification after this increment: iOS units 96/96 and focused Replay/Today UI routes 2/2.

## 2026-08-05

- Added the professional Edge Gateway control plane to iOS:
  - Versioned Bonjour TXT discovery and compatibility checks.
  - Typed handshake, pairing, camera inventory, signed preview, recording lifecycle, finalized manifest, authenticated download, and Replay handoff.
  - Keychain-backed pairing credentials and same-origin bearer protection.
- Added the professional capture operator workspace with explicit ready, recording, paused, finalizing, completed, unsupported, and recovery states.
- Added five Edge Gateway contract tests and a clearly labeled DEBUG-only professional-capture UI scenario.
- Added the cross-platform local `edge-gateway` reference service with Bonjour, pairing, hashed token storage, signed URLs, Range video serving, strict session transitions, and finalized SHA-256 manifests.
- Added streaming byte-size and SHA-256 verification on the iOS download path before Replay ingestion.
- Verified the full iOS simulator suite at 105/105, the gateway at 5/5 plus typecheck/build, and visually checked ready/recording screenshots on iPhone 17 Pro.
- No Node/backend deployment, paid service, industrial-camera integration, or DJI SDK integration was performed. Physical hardware acceptance remains open.
- Rebuilt and installed the verified app on the paired iPhone. iOS refused automatic launch while the phone was locked; the installation completed successfully. The local reference gateway was registered as a current-user service and verified healthy plus visible over Bonjour.

## 2026-07-25

- Closed the in-app long-running AI task visibility and recovery loop:
  - Added typed AI job presentation and global activity-summary models for truthful progress, errors, execution location, Provider/model, related recording, retry, and cancellation.
  - Added a persistent activity band across non-Capture tabs; it opens Replay directly at AI Task Center and prioritizes failed/waiting-retry work.
  - Rebuilt AI Task Center with active/attention/completed/all filters, status metrics, progress, related-recording navigation, explicit retry, and confirmed cancellation.
  - Fixed task creation so the user selects the target recording; the previous silent `assets.first` behavior is gone.
  - Removed the Replay authentication gate for local-first media work. Stabilized DEBUG signed-in previews against transient pre-bootstrap authentication prompts without changing Release behavior.
  - Added five unit regressions plus a deterministic XCUITest covering home activity -> attention queue -> failure reason/retry -> active 62% progress/related recording.
  - Verified test build, 68/68 unit tests, 3/3 combined Replay/Capture/AI XCUITests, and clean old-assistant/old-3D plus implicit-first-asset scans. Automatic device install then stopped honestly because the paired iPhone tunnel was disconnected and developer disk image services were unavailable. No website or backend checks were run because those surfaces were unchanged.
- Unified Capture into one enterprise lifecycle and truthful Replay handoff:
  - Added typed device, handoff, and presentation states for permission, configuration, readiness, start/pause/resume/finalize, save, queue handoff, success, and failure.
  - Main Capture and Media Workbench Capture Studio now use the same status presentation, recovery actions, and accessibility semantics.
  - Removed the timed local “正在生成/回放已生成” animation. Capture now reports only what happened: the local mother video was saved and upload/AI work entered the existing Replay queue.
  - Added a deterministic DEBUG-only simulated-camera scenario and XCUITest covering ready -> record -> stop confirmation -> finalize -> save -> queue handoff -> complete. Fixed a parent accessibility identifier that masked the bottom primary action.
  - Added `npm run ios:device-install` for minimal post-verification device detection, signed Debug build, overwrite install, and launch without logging device identifiers.
  - Verified 63/63 unit tests, 2/2 combined Replay/Capture XCUITests, test build, and stale/fake-copy scan. The paired physical iPhone was disconnected during install (`tunnelState=disconnected`, DDI unavailable), so device installation remains pending and is not reported as successful.
- Unified Replay into one enterprise pipeline presentation:
  - Added a typed 14-phase recording state covering local/auth/network/policy/upload/cloud-AI/ready/error outcomes, with title, detail, progress, tone, and recovery derived once by `MediaStore`.
  - Today, Replay library, Profile gallery, Media Workbench, and recording detail now consume the same presentation instead of rebuilding status strings independently.
  - Added shared progress/recovery UI with stable accessibility identifiers and values.
  - Added a deterministic DEBUG-only XCUITest scenario that verifies upload failure -> retry -> visible progress -> honest terminal result and disappearance of the retry action.
  - Verified on an iPhone 17 simulator: 59/59 unit tests and 1/1 XCUITest. Backend, Admin, website, deployment, protected opening, and beta gate were unchanged.
- Added enterprise Replay recovery at the point of failure:
  - Added a typed `RecordingPipelineRecovery` contract and one `MediaStore` decision path for login, network-policy wait, resumable upload, upload retry, and recoverable AI retry.
  - Recording-library rows and video detail now show the real queue error and the correct direct recovery action; users no longer need to discover the upload or AI task center first.
  - Retry/resume now writes an audit row and persists the task transition before execution. Multi-job AI recovery excludes non-recoverable jobs.
  - Added three focused recovery regressions and verified the full iOS build/test suite: 57/57. Backend, website, and deployed environments were unchanged.
- Unified the Capture release path into one durable media pipeline:
  - Recording/import save now creates a Media-pipeline-owned recording and starts only `MediaStore.startReleasePipeline`; the competing legacy upload and legacy auto-edit launches were removed from Capture.
  - Pipeline-owned recordings are excluded from `AppStore.syncPendingRecordings`, while old recordings remain backward compatible with the legacy uploader.
  - The Media pipeline now idempotently ingests the recording, creates one upload task and one standard job set, waits for multipart upload completion before cloud video AI, hydrates jobs with the returned `remoteVideoID`, and mirrors actual upload/AI state into Replay.
  - Added upload and AI single-flight guards for concurrent login/network/retry wakeups. Cancelled AI work now ignores late provider completion instead of reverting to success.
  - Added multipart integration coverage proving initiate, part, and complete each run exactly once and that upload completion unlocks the queued cloud job.
  - Added restart recovery coverage: a new `MediaStore` loads a persisted paused upload, resumes it after login restoration, and hydrates the original queued cloud job without duplicate multipart requests.
  - Verified the complete iOS simulator suite: 54/54. Backend and website source were unchanged; physical-iPhone interruption/relaunch and deployed API evidence remain pending.
- Added a Bearer-authenticated, per-user `/media/events` SSE stream for App AI-job changes while preserving the separate admin-token stream.
- Added iOS foreground SSE consumption with relevant-event refresh, sync-echo suppression, bounded exponential reconnect, and active-job polling fallback.
- Replaced the Media Workbench demo network switch with `NWPathMonitor`; upload policy now evaluates the real Wi-Fi/cellular connection.
- Bound realtime work to `scenePhase`, stopping stream and polling when the App leaves the foreground.
- Verified iOS 48/48, Node 95/95, server typecheck/build. Production proxy behavior, multi-instance fan-out, APNs background completion alerts, and physical-device network evidence remain open.

- Completed the explicit Capture recording-mode loop:
  - Added one canonical `RecordingCaptureMode` contract for `比赛`, `训练`, and `自由录制`, with protocol-compatible raw values for existing record/highlight/training/match/live data.
  - Both Capture entry surfaces now select a mode before recording; the active mode is frozen for the session, persisted on the recording, propagated through `MediaStore`, serialized to Node `/media/sync`, validated server-side, and displayed as a readable Admin recording label.
  - Removed dead setup controls that implied configurable quality, storage destination, or AI switches without changing runtime behavior. Capture now states the real device-adaptive quality and local-first processing strategy instead of claiming fixed `4K/60`.
  - Added iOS persistence/pipeline and media-sync payload coverage plus server invalid-mode coverage. Verified iOS 46/46, Node 93/93, Admin 167/167, server/admin typecheck and production builds. No website guard was run because website source was untouched; physical-iPhone camera/weak-network QA remains open.
- Rebuilt AI Provider settings as an enterprise operations workspace:
  - Replaced the repeated full-form list with a route-aware master/detail layout. Operators can scan default/fallback order, enabled state, credential readiness, active model, priority, and latest connection health from the left rail, then edit one selected Provider in the right workspace.
  - Added unsaved-change visibility, explicit save/key/network feedback, resilient connection-test failure copy, masked-key replacement, and an inline two-step confirmation with impact/rollback copy before deleting custom Providers.
  - Persisted structured Provider connection health in SQLite: status, test time, latency, discovered model count, and redacted result message now survive refresh through the Node DTO and Admin bridge. Base URL or API Key changes clear stale health before the next test.
  - Preserved the existing Node/SQLite bridge, encrypted-secret boundary, Gateway smoke path, audit log, fallback semantics, and API payloads.
  - Verified in software-only scope: Provider source contract 13/13, Admin 167/167, Node 92/92, both TypeScript checks, and both production builds. No website guard was run because this change does not touch website source. Online UI verification waits for the auth-safe Admin deployment.
- Production Admin auth fail-closed hardening after live verification:
  - Confirmed the deployed Admin still exposed and accepted the development super-admin fixture; this is a live P0 and remains unpatched online until a safe deployment is configured.
  - Development account fixtures are now server-only and hidden from production UI. Production login requires `ADMIN_LOGIN_EMAIL`, scrypt `ADMIN_LOGIN_PASSWORD_HASH`, and `ADMIN_JWT_SECRET`; missing config returns 503 and production JWT verification has no public fallback secret.
  - Added `npm run auth:hash-password`, required-env deployment preflight, and removed obsolete `MAVIS_STORE_PATH` from the Admin systemd unit.
  - Verified focused auth/provider tests 12/12, admin typecheck/build, and production-mode fail-closed behavior. No real credential was created, printed, or committed.
- AI Provider persistent fallback priority:
  - Added SQLite `fallback_priority`, DTO/request/Admin bridge/UI mapping, lower-number-first ordering, and a Gateway regression proving the chosen backup is priority-driven rather than provider-name-driven.
  - Verified server 92/92, Provider source contract 10/10, server/admin typecheck and build.
- Live drift audit:
  - `admin.kwils.cn` login and `api.kwils.cn/health` return 200; `/ready` returns 404.
  - The deployed Provider page is stale(empty 0/0 state and removed old AI Agent/orb UI) compared with current source. Deployment is intentionally blocked until production auth values are configured.

## 2026-07-09

- Admin AI Provider Gateway chat completion route(Codex continuation; Claude paused):
  - Added token-guarded `POST /admin/ai-gateway/chat-completions` on the Node admin API.
  - The route chooses an explicit Provider or the enabled default Provider, requires a server-side decryptable Provider secret, and calls an OpenAI-compatible `/chat/completions` endpoint with system/user messages, selected model, temperature, max tokens, and optional JSON mode.
  - Added basic default-provider fallback: when a request does not pin `providerId` and the default Provider call fails, the Gateway tries the next enabled Provider with a decryptable server-side secret. Each failed/successful attempt writes its own metadata-only `invoke` audit row.
  - Added request-level fallback policy for smoke calls: `fallbackMode: "auto"` preserves default-provider fallback, while `fallbackMode: "off"` disables fallback for that one request so operators can test only the current/default Provider. Explicit `providerId` requests still do not fall back.
  - Successful responses return provider id, model, message content, token usage, and `costEstimateUsd: null`; blocked paths stay explicit (`missing_api_key`, `kms_not_connected`, `provider_disabled`, `no_enabled_default_provider`) instead of falling back to fake AI output.
  - Added metadata-only Provider `invoke` audit rows for success, failure, and blocked execution. API keys are only placed in the outbound Authorization header and are not returned in API responses or audit detail.
  - Added the Admin same-origin proxy `POST /api/admin/ai-gateway/chat-completions` and `sendRemoteAIChatCompletion()` in `apps/admin/lib/ai-providers-remote.ts`. The browser calls only the Next route; the internal admin token is injected only by the server-side bridge. If Node env is not configured, the route returns 503 and does not provide a mock chat fallback.
  - Added a `Gateway 试运行` panel to `/admin/settings/ai-providers`: admins can choose auto/default fallback, one enabled Provider, or `只测当前 Provider`, send one prompt through the same-origin Gateway route, and see loading/result/error state plus provider/model/token metadata. The UI explicitly says there is no mock AI reply fallback, refreshes audit after the call, and never sends API keys from the browser.
  - Boundary: this is a minimal non-streaming inference gateway with a one-shot UI smoke entry and request-level fallback switch. Persistent Provider priority was added on 2026-07-25; retry/backoff, streaming, tool calling, pricing/cost accounting, cloud KMS/Secret Manager, and real paid Provider credentials remain future work.
  - Latest verification after fallback priority: server 92/92, Provider source contract 10/10, server/admin typecheck and build.

- Admin AI Provider local encrypted Secret Store(Codex continuation; Claude paused):
  - Added an optional server-side local encrypted secret path for Node AI Provider API keys. When `KWILS_AI_PROVIDER_SECRET_KEY` is configured with a sufficiently long value, `/admin/ai-providers` stores API keys as `local-encrypted:<iv>:<tag>:<ciphertext>` using AES-256-GCM and returns only `secretStorage: "local_encrypted"` plus a masked key.
  - Kept the prior honest blocked path when no encryption key exists: Provider rows stay `missing` or `kms_pending`, and connection tests return `missing_api_key` / `kms_not_connected` instead of pretending success.
  - Updated `/admin/ai-providers/test` so locally encrypted keys can be decrypted only on the Node server and used for a real OpenAI-compatible `/models` connectivity probe. Results include status, latency, and model ids; failures are redacted and do not echo provider response bodies.
  - Added redacted audit logging for connection-test success/failure and updated `/admin/settings/ai-providers` to show `本地加密 Secret Store` separately from KMS pending.
  - Added `KWILS_AI_PROVIDER_SECRET_KEY` to `server/.env.example` as a placeholder only. No real key or paid provider credential was added.
  - Boundary: this is an interim local encrypted Secret Store, not production KMS/Secret Manager. Advanced fallback policy, rotation policy, cost accounting, and cloud secret management remain future work.
  - 验证:新后端测试先 RED(`secretStorage` 仍为 `kms_pending`),实现后 `cd server && npm test -- admin.routes.test.ts` PASS(87/87); `cd server && npm run typecheck` PASS; `cd server && npm run build` PASS; `cd apps/admin && npm test -- lib/admin/ai-provider-config-source.test.mjs` PASS(159/159); `cd apps/admin && npm run typecheck` PASS; `cd apps/admin && npm run build` PASS; root `verify:opening`/`verify:gate` PASS; sensitive scan only matched fake test fixtures/redaction assertions.

- Admin AI Provider source visibility(Codex continuation):
  - `/admin/settings/ai-providers` now reads and stores the `source` fields returned by the Provider list and audit APIs, then renders three compact status cards: Provider 数据源, 密钥状态, and 审计来源.
  - The page now distinguishes `Node 后端` from `mock-memory` fallback so an operator can immediately see whether Provider settings are backed by Node/SQLite or only local process memory.
  - Provider rows with `secretStorage === "kms_pending"` now show `仅元数据持久化 · KMS 待接入`; the header also shows how many configured keys still need KMS/Secret Manager before live provider calls can be trusted.
  - Added a RED→GREEN source regression test so this status visibility cannot silently disappear.
  - 验证:`cd apps/admin && npm test -- lib/admin/ai-provider-config-source.test.mjs` PASS(159/159); `cd apps/admin && npm run typecheck` PASS; `cd apps/admin && npm run build` PASS; root `verify:opening`/`verify:gate` PASS; focused scan found no frontend internal-token/header exposure.

- Admin AI Provider Node bridge(Codex after Claude pause; Claude still paused by user instruction):
  - Added `apps/admin/lib/ai-providers-remote.ts`, a server-only bridge from Next API routes to the Node `/admin/ai-providers` persistence API. It supports `KWILS_API_BASE_URL`, `KWILS_NODE_API_BASE`, and `KWILS_ADMIN_INTERNAL_TOKEN`, sends `x-admin-token` only server-side, uses `cache: "no-store"`, maps Node provider/audit DTOs to the existing admin UI types, and never introduces plaintext key fields.
  - Updated `/api/admin/ai-providers`, `/api/admin/ai-providers/[id]`, `/api/admin/ai-providers/test`, and `/api/admin/ai-providers/audit` to prefer Node when configured and to fall back explicitly to `source: "mock-memory"` when Node env is missing or unreachable. Explicit Node HTTP errors are returned as `source: "node"` instead of silently pretending mock success.
  - Extended AI Provider source regression coverage so routes must import the Node bridge, include node/mock source labeling, and avoid token/key leakage.
  - Boundary: Provider metadata/audit now has real Node/SQLite plumbing from admin, but API keys are still metadata-only until KMS/Secret Manager is connected; live provider calls remain intentionally honest (`missing_api_key` / `kms_not_connected`) rather than fake success.
  - 验证:`cd apps/admin && npm test -- lib/admin/ai-provider-config-source.test.mjs` PASS(158/158); `cd apps/admin && npm run typecheck` PASS; `cd apps/admin && npm run build` PASS; `cd server && npm test` PASS(86/86); root `verify:opening`/`verify:gate` PASS; focused sensitive scan found no new plaintext key/token exposure.

## 2026-07-03

- AI Provider audit trail(Codex after Claude pause):
  - Added metadata-only Provider audit rows to `apps/admin/lib/ai-providers.ts`: create/update/API-key-update/delete/test-connection events record actor, action, provider id/name, changed field names, result, and detail.
  - Added super-admin-only `GET /api/admin/ai-providers/audit` and rendered a `Provider 操作日志` card on `/admin/settings/ai-providers`.
  - API Key values are never written to audit rows; key updates log only the `apiKey` field name and a redacted detail string.
  - This is in-memory mock-stage traceability, not durable production audit storage.
  - 验证:focused source test PASS, admin tests/typecheck/build PASS, root `verify:opening`/`verify:gate` PASS.

- AI Provider key-honesty hardening(Codex after Claude pause):
  - Removed fake seeded `DEMO_*_API_KEY` values from built-in cloud providers in `apps/admin/lib/ai-providers.ts`. DeepSeek, 通义千问, 腾讯混元, 硅基流动, and OpenAI now start with empty keys and display `未配置 Key` until an admin explicitly enters a key.
  - Updated `/admin/settings/ai-providers` copy from an over-strong "安全配置" framing to an honest mock boundary: API keys are submitted only on save, the current store is local/mock, and production requires DB + KMS/Secrets Manager.
  - Added a source-level regression test so demo keys cannot be reintroduced silently.
  - This does not connect real provider APIs, store real keys durably, or deploy a production secrets system.
  - 验证:focused source test PASS, admin tests/typecheck/build PASS, root `verify:opening`/`verify:gate` PASS.

- Codex release-hygiene audit after Claude pause:
  - 删除 `ios/KwilsApp/Kwils/Features/CaptureService.swift.bak`。该文件未被 Xcode project 引用,但与此前 changelog/docs 中"已删除 stray backup"的结论矛盾,且残留旧 TODO/mock 注释,会污染发布审计和后续交接。
  - 没有改动受保护开场动画、beta gate、旧助手/旧 3D 删除状态、backend 生产部署或任何密钥配置。
  - 验证: `npm run verify:opening` PASS, `npm run verify:gate` PASS, root typecheck/build PASS, admin 152/152 + typecheck/build PASS, server 82/82 + typecheck/build PASS, iOS simulator 45/45 PASS,旧助手/旧 3D 源码残留扫描 0 命中。发布门禁仍 NOT READY:真实 iPhone Field QA、production-env browser smoke、Production Chain accepted evidence 仍未完成。

- iOS Field QA Guided Evidence Wizard(Codex takeover after Claude stayed idle):
  - `ios/KwilsApp/Kwils/Media/MediaDomain.swift` 新增 `FieldQAEvidenceGuide`:定义与 `device-field-qa.sh` / admin release cockpit 对齐的 7 项证据 id、文件路径、操作员动作、验收口径和导出文本。导出文本会脱敏 Bearer/API-key/token/signedUrl/secret/password 形态,且不输出 `PASS`。
  - `MediaStore.fieldQAEvidenceGuide()` 将现有 `FieldReleaseQADiagnostics` 转成证据向导。App 可辅助判断已有素材/上传信号,但六张截图项仍保持 `BLOCKED`,不会因为 App 内部状态自动变成 READY/PASS;只有 `field-release-qa-summary` 是 App 可导出的 `MANUAL` 文本项。
  - Media Workbench -> `现场 QA` 保留原诊断卡,新增「7 项现场证据向导」和逐项证据卡,复制按钮现在复制 redacted evidence guide,用于保存到 `evidence/field-release-qa-summary.txt`。
  - 验证:先观察到 `FieldQAEvidenceGuide` / `fieldQAEvidenceGuide()` 缺失的 RED 失败,实现后聚焦 iOS 测试 3/3 PASS。发布门禁仍 NOT READY:这只是 App 内操作员向导和安全导出,不是实际真机截图证据。

- Production Chain `SUMMARY.json` Import Hardening(Codex takeover after Claude did not report):
  - `apps/admin/lib/media/production-chain-evidence.mjs` now accepts generated `SUMMARY.json` as a first-class Production Chain evidence input, before falling back to the existing text/Markdown parser.
  - The JSON path is strict: it requires `environment=production-chain`, only counts rows with `status: "PASS"` and non-empty `evidence`, keeps `MANUAL` / `BLOCKED` / malformed JSON missing, and reuses the existing defensive redaction for stream-key and signed-token shapes.
  - `ProductionChainEvidencePanel` copy now tells operators they can paste `SUMMARY.md` or `SUMMARY.json`; media smoke coverage asserts the UI text. Release gate remains NOT READY because this is import hardening, not real iPhone production-chain evidence.
  - 验证:先观察到 JSON 支持测试 RED,实现后 `cd apps/admin && node --test lib/media/production-chain-evidence.test.mjs lib/media/media-pages-smoke.test.mjs` 36/36 PASS;随后 `npm test` 152/152、typecheck、build、fallback/live-local browser smoke、`verify:opening`/`verify:gate`、产品代码旧助手/旧 3D 残留扫描均通过。第一次并行跑 typecheck/build 时出现 `.next/types` 竞态,build 完成后串行重跑 typecheck 通过。

- Production Chain Operator UI + Reviewer Handoff polish(Codex takeover after Claude stayed idle):
  - `/admin/media/dashboard` 的 `Production Chain Evidence` 面板新增 `Runner command` 区:直接显示并可复制 `npm run production-chain:qa -- --operator "<operator-name>"` 和 `npm run production-chain:qa -- --resume runs/production-chain/<timestamp> --operator "<operator-name>"`。复制按钮只复制静态占位符命令,不读取 env、不接触密钥。
  - 同一面板现在从 `PRODUCTION_CHAIN_REQUIRED_ITEMS` 渲染 8 个 required evidence file 名称,并明确提示:只要 summary 中仍有 `MANUAL` 或 `BLOCKED`,就只能按 `BLOCKED` 归档,不能当作 READY。
  - `Release Reviewer Pack` 的 Markdown、JSON、nextActions 现在包含 Production Chain runner create/resume 命令和 `docs/KWILS_PRODUCTION_CHAIN_QA.md` runbook,但免责声明和发布门禁权威不变。
  - 验证:先补 RED 测试后实现;`cd apps/admin && node --test lib/media/media-pages-smoke.test.mjs lib/admin/release-reviewer-pack.test.mjs` 38/38 PASS;随后 `npm test` 149/149、typecheck、build、fallback/live-local browser smoke、`verify:opening`/`verify:gate`、产品代码旧助手/旧 3D 残留扫描均通过。发布门禁仍 NOT READY:这只是 operator guidance/handoff,不是生产链路通过证据。

- Production Chain Real Runner(Codex takeover after Claude stayed idle):
  - 新增 `apps/admin/lib/media/production-chain-runner.mjs` + 4 条单测:创建/恢复 `runs/production-chain/<timestamp>/` 证据目录,生成 `SUMMARY.md` / `SUMMARY.json`,覆盖 8 个生产链路证据 id,并按 `PASS` / `MANUAL` / `BLOCKED` 分类。缺文件或空文件保持 `MANUAL`;以 `BLOCKED:` 开头的证据保持 `BLOCKED`;只有 8 项全部 PASS 时 summary 才会 `READY`。
  - 新增 root 命令 `npm run production-chain:qa -- --operator "<name>"` 和 `--resume <runDir>`。CLI 只写本地脱敏摘要,不部署 backend、不连接付费服务、不创建密钥。
  - 脱敏增强:生成摘要前清理 token/Bearer/API-key-like 字符串、RTMP stream key、signed URL query 参数、password/secret/device id 等形态。`SUMMARY.md` 的 Admin Import Evidence 区只输出 PASS 项,因此未完成的 summary 粘贴进 `/admin/media/dashboard` 不会被误判为 8 项齐全。
  - 新增 [KWILS_PRODUCTION_CHAIN_QA.md](KWILS_PRODUCTION_CHAIN_QA.md) 作为非工程操作员 runbook,并更新 RELEASE_GATE / CURRENT_STATUS / NEXT_SPRINT_PLAN。
  - 验证:先观察到 runner 模块缺失导致 RED(`ERR_MODULE_NOT_FOUND`),实现后 `cd apps/admin && node --test lib/media/production-chain-runner.test.mjs` 4/4 PASS;`npm run production-chain:qa -- --operator Codex-QA` 生成 `runs/production-chain/2026-07-03T00-16-19-419Z/` 且结论 BLOCKED(PASS=0, MANUAL=8)。发布门禁仍 NOT READY:还需要真实登录 iPhone 生产链路 8 项证据 + reviewer accepted。

## 2026-07-02

- Production Chain Evidence Wizard(Codex takeover after Claude stalled/timed out):
  - 新增 `apps/admin/lib/media/production-chain-evidence.mjs`(+ `.d.mts` + 5 tests):定义并解析 8 项真实生产链路证据(`real-user-login`、`live-ingest-issued`、`rtmp-srs-ingest`、`restream-or-playback`、`dvr-storage-object`、`admin-recording-visible`、`sse-freshness`、`operator-summary`)；缺任何一项时 `READY` / `READY_WITH_WARNINGS` 被挡下，只允许 `BLOCKED` 诚实留痕；归档 payload 固定 `environment=production-chain` 并防御性脱敏 RTMP stream key、signed URL query、token/header 形态。
  - `/admin/media/dashboard` 新增 `ProductionChainEvidencePanel`:操作员可粘贴真实链路 SUMMARY/日志摘要，面板逐项识别、显示缺项、阻止不完整证据伪装 READY，并通过既有 `/api/admin/media/release-evidence` 代理归档到 release-evidence 审批流；客户端无内部 token/header。
  - `/admin/release-check` 新增「Production Chain Evidence」溯源卡，并把 Production Chain 纳入 `Release Reviewer Pack` 保守结论:未 accepted 或 accepted-BLOCKED 都让交接包保持 `NOT_READY`，正文和 JSON 都显示风险；这不改变权威门禁，只把真实链路证据从口头要求变成可归档、可追踪、可审阅的发布输入。
  - browser-smoke fallback/live-local/production-env 断言现在要求 release-check 和 media dashboard 出现 Production Chain 入口；production-env 缺真实 URL/账号/密码时仍按预期 exit 2 BLOCKED 并写脱敏 evidence。
  - 验证:focused tests 14/14、admin tests 143/143、admin typecheck、admin build、fallback browser-smoke、live-local browser-smoke、production-env missing-env BLOCKED、root `verify:opening`/`verify:gate` 全部通过；旧助手/旧 3D 精准扫描无命中；新增客户端/纯逻辑窄扫描无真实密钥泄漏。发布门禁仍 NOT READY:还没有真实登录 iPhone → `/live/ingest` → RTMP/SRS → playback/DVR/storage → admin/SSE 的生产链路 accepted 证据。

- Release Reviewer Evidence Pack(发布审阅证据包;交接工具,不是审批):
  - 新增纯构建器 `apps/admin/lib/admin/release-reviewer-pack.mjs`(+`.d.mts`):输入只接受已脱敏的展示状态(RC overall/阻塞、目标进度百分比、Field QA 7 项状态、Runtime Readiness 与 Production Smoke 溯源、源码基线、accepted 门禁),输出确定性的 Markdown + 结构化 JSON 交接包。结论保守折叠:Field QA 未全 accepted / Production Smoke 未 accepted-PASS / 门禁 missing / 源码基线告警,任何一项 → NOT_READY;**Production Smoke「BLOCKED 被 accepted」永远保留为阻塞(accepted≠生产验证通过)**;生产 smoke 命令只含占位符(`https://<已授权后台域名>`/`<QA账号>`/`<QA密码>`);正文明示"证据交接,不是发布批准";整包 Markdown 再过一遍 `redactSecrets` 双保险。8 条单测(全阻塞排序、缺生产 smoke 仍 NOT_READY、BLOCKED-accepted 风险、READY 仅在全部就绪+有基线、7 项表格、JSON 结构、占位符命令、确定性)。
  - `/admin/release-check` cockpit 下方新增「Release Reviewer Pack」客户端面板(`ReleaseReviewerPackPanel.tsx`):结论徽章、阻塞数、前 3 条按序动作、生成时间、复制 Markdown / 下载 Markdown / 下载 JSON(浏览器 Blob,无新后端端点);服务端在 `ReleaseCockpitPanel` 内复用同一次取数构建,客户端只收字符串,无任何 env 值/凭据进 props/DOM。
  - browser-smoke 三种模式的 release-check 断言加入 `Release Reviewer Pack`/`复制 Markdown`/`下载 JSON`;fallback + live-local 实跑 PASS。
  - 浏览器实测:面板渲染 10 项断言全过;拦截剪贴板实测「复制 Markdown」产物——标题/免责声明/NOT_READY 结论/7 行 Field QA 表格/占位符命令/按序动作齐全,无 env 值、无 token 形态;复制成功反馈正常。
  - 验证:admin typecheck + 137/137(129+8)+ build;双 browser smoke PASS;verify:opening/gate PASS;新/改文件聚焦扫描零命中。门禁不变:NOT READY。

- Production Smoke cockpit tracking(Claude;接续下条 Codex 的证据生成/导入层,补齐追踪闭环):
  - 新增纯归约 `apps/admin/lib/admin/production-smoke-provenance.mjs`(+`.d.mts`):从归档行里只取 `environment=production-browser-smoke` 的最新一条,映射 unconfigured/missing/archived(pending)/accepted/rejected/needs_changes,保留结论、ready、阻塞/警告计数、归档 id、审批人/时间;**最新归档结论为 BLOCKED 且被 accepted 时输出持续可见的 riskNote(accepted≠生产验证通过)**。7 条专项单测(含"其它 environment 不参与""较新 pending 覆盖较旧 accepted")。
  - `/admin/release-check` 发布操作台的「生产后台 Browser Smoke」区内新增「Production Smoke Evidence」溯源卡:状态徽章、归档 id 前缀、结论/计数/归档人、审批状态、风险提示、`/admin/media/dashboard` 导入/审批入口链接;与 Field QA(device-field-qa)/Runtime Readiness(runtime-readiness)溯源严格分环境;明示"不单独决定发布门禁"。
  - browser-smoke 三种模式的 release-check 断言加入 `Production Smoke Evidence`;fallback + live-local 实跑 PASS(fallback 同时确认 Codex 新增的 runs/admin-browser-smoke 证据文件真实生成)。
  - 浏览器实测(dev + 登录夹具):卡片渲染、后端未配置时诚实降级、与相邻两个溯源区并列、DOM 无 token/header 值,8 项断言全过。
  - 验证:admin typecheck + 129/129(122+7)+ build;fallback/live-local browser smoke PASS;verify:opening/gate PASS;修改文件聚焦扫描仅命中 smoke 自身的负向断言模式列表(良性)。门禁不变:NOT READY(真实生产 env 未提供、7 项真机证据未 accepted)。

- Production browser-smoke evidence baseline + Admin import(Codex progress;release-check cockpit 追踪已由上条补齐):
  - `apps/admin/scripts/browser-smoke.mjs` 现在在 PASS / FAIL / BLOCKED 路径都会写入脱敏证据目录 `runs/admin-browser-smoke/<timestamp>/SUMMARY.md` 与 `SUMMARY.json`。缺 `ADMIN_BROWSER_SMOKE_*` 或非 HTTPS 的 `production-env` 安全退出仍为 exit 2,但会留下 BLOCKED summary 方便后续归档说明。
  - 新增 `apps/admin/lib/media/admin-browser-smoke-evidence.mjs` + 4 条单测,锁定:production-env 使用 `environment: production-browser-smoke`;fallback/live-local 不伪装 production evidence;密码/Bearer/sk/x-admin-token/JWT 形态写入前脱敏;SUMMARY 文件真实落盘。
  - `/admin/media/dashboard` 新增 `ProductionSmokeEvidenceImportPanel`:可粘贴 `SUMMARY.md` / `SUMMARY.json`,通过纯函数 `production-smoke-evidence-import.mjs` 解析并归档到既有 release evidence 代理,固定 `environment=production-browser-smoke`;非 production-env、非 PASS、含 BLOCKED/FAIL 页面、fallback/live-local summary 一律只能 BLOCKED 留痕,不能伪装 READY。
  - 拆出 `smoke-evidence-redaction.mjs`,避免客户端导入面板间接引入 `node:fs`/`node:path` 的 Node-only evidence writer;Turbopack production build 已验证通过。
  - 验证:先观察到缺 helper / 缺 import module / dashboard 未挂载 / Node-only import build fail 等 RED 失败,实现后新增单测 4/4 + 6/6,media smoke 27/27,admin 122/122、typecheck、build、fallback browser-smoke、root verify:opening/gate 全过。发布门禁不变:NOT READY。剩余:Release Cockpit production-smoke archive/review 状态追踪和真实 production-env 运行。

- Goal Progress + release-action command cockpit(总目标进度可见;信息面板,不改变发布门禁):
  - 新增共享进度源 `apps/admin/lib/admin/goal-progress.ts` 和文档 [docs/KWILS_GOAL_PROGRESS.md](KWILS_GOAL_PROGRESS.md),把当前大目标拆成 Internal Beta / External Beta / Commercial Release 三个里程碑,并按 iOS、Admin、AI/media、Release/DevOps、Commercial/growth、Data/model training 六个支柱给出明确百分比、阻塞原因和下一步动作。
  - `/admin/dashboard` 第一屏新增 `GoalProgressCard`:管理员一进后台即可看到总目标进度、当前 `NOT READY` 门禁说明和前三个最高优先级动作入口。
  - `/admin/release-check` 新增 `GoalProgressPanel`:展示完整里程碑、支柱进度、`NOT READY` 风险条和 P0-P4 动作清单;每个动作都有 owner、evidence、entry link 和可复制命令。
  - 新增 `ActionCommandCopy.tsx`:只复制传入的静态命令字符串,不读取 `process.env`,不接触任何 token/secret;生产 smoke 命令只保留占位值。
  - 新增/更新 admin smoke 覆盖:仪表盘入口、发布检查页完整面板、文档与共享数据源百分比一致、命令复制组件不含 token/env 读取。验证: `cd apps/admin && npm test` 111/111 PASS, `npm run typecheck` PASS, `npm run build` PASS, root `verify:opening`/`verify:gate` PASS。发布门禁保持 `NOT READY`。

- Release Operator Cockpit + strict Field QA intake(发布操作员一屏闭环;无部署、无 commit、无密钥):
  - `/admin/release-check` 新增只读「发布操作台(Release Operator Cockpit)」(`ReleaseCockpitPanel.tsx`):READY/READY_WITH_WARNINGS/NOT READY 大标签(映射既有 RC Overall,不重算门禁)、剩余阻塞清单、**7 项真机 Field QA 证据逐项状态卡**(missing / manual_pending_review / accepted / rejected / blocked,每项带"拍什么/存哪里/怎样算合格/为何还阻塞")、生产 smoke 就绪度(仅 env 存在性布尔,绝不进值;命令自身缺 env 时浏览器启动前退出已另行验证)、源码基线状态(fs 探测 `.git`/HEAD/refs,不执行 git、不代为 commit;链接 FIRST_BASELINE_COMMIT_MANIFEST)、后端连通性 + accepted 门禁。后端未配置/无归档时逐区诚实降级。
  - 新纯逻辑层 `apps/admin/lib/media/release-cockpit.mjs`(+ `.d.mts`):7 项证据的唯一权威定义(id 与 `device-field-qa.sh` 的 `SUMMARY.json.manualChecklist` 一一对应)、`parseFieldQAEvidenceItems`(SUMMARY.md/`SUMMARY.json` 双格式解析)、`buildFieldQAItemStatuses`(最新 device-field-qa 归档 + 审批状态 → 每项状态)、`evaluateFieldQAConclusion`(**缺任何一项或粘贴内容不可识别时,READY / READY_WITH_WARNINGS 一律被挡,只允许诚实 BLOCKED 归档**)、生产 smoke/源码基线归约。16 条专项单测全绿。
  - 「Field QA 证据导入」面板升级为严格进件:粘贴即逐项核对(已放/缺失/未识别 chips,x/7 计数),READY 族结论在缺项时按钮禁用并给出缺哪几项;7 项说明改为引用权威定义(含合格标准)。不改变既有归档→审批→accepted 流程,绝不自动 accepted。
  - browser-smoke 三种模式的 `/admin/release-check` 断言加入「发布操作台」「7 项真机 Field QA 证据」;fallback + live-local 实跑 PASS。真机脚本审计后未改动(SUMMARY.json id 已与规范一致,脱敏/resume 已在先前轮次验证),`bash -n` PASS。
  - 浏览器实测(本地 dev + 登录夹具):cockpit 全区渲染与诚实降级 12 项断言全过;粘贴不完整 SUMMARY 选 READY → 实时核对 2/7 + 原因 + 按钮禁用;切 BLOCKED → 可归档。无 console error,DOM 无 token/JWT。
  - 验证:admin typecheck + 108/108(92+16)+ build;server typecheck + 82/82 + build;verify:opening/gate PASS;两项残留/密钥扫描分类后零真实违规。发布门禁不变:NOT READY(7 项真机证据 + 生产 env 仍待人工提供)。

- Release-closure hardening pass (real-user in-app loop → Node → Admin → release gate; no deploy, no secrets, no old-product restoration):
  - Fixed the last known dead button: the player's PiP control (`ios/KwilsApp/Kwils/Media/KwilsPlayerView.swift`) was `Button { }` — tappable with no behavior on any PiP-capable iPhone. It is now an honestly-disabled, non-interactive `画中画 · 暂未开放` pill with an accessibility label, plus a code comment documenting exactly what real PiP needs (hand the existing `PlayerSurface` `AVPlayerLayer` to `AVPictureInPictureController` + global `AVAudioSession .playback` — which interacts with the Capture audio chain — + `UIBackgroundModes=audio` in both Info plists, all only verifiable on a real device since the Simulator does not support PiP). Chose honest-disable over shipping unverifiable half-PiP.
  - Fixed a real fake-state: assets completed by the demo upload simulator (`ChunkedUploadService` — no network, no cloud id) showed the same `已上传` badge as genuinely uploaded assets. The workbench badge (`MediaWorkbenchView.swift`) is now three-state keyed on `remoteID` (`已上传` / `演示上传 · 未入云` amber / `待上传`), and the sync-center task card (`MediaTaskCentersView.swift`) shows `已完成 · 演示未入云` for simulator completions. iOS suite 42/42 after the change.
  - Admin recordings page now renders a `云端视频` column (id prefix from `remoteVideoId`, or honest `未入云`) so the Field QA "上传可见/后台可见" human checkpoints can cross-verify the App's cloud id against admin; locked by fallback browser-smoke assertions (`云端视频`/`未入云` required on the mock rows).
  - Release gate now says what's actually missing instead of a bare NOT READY: the `release-evidence-accepted` blocker copy in `media-preflight.mjs` (both `buildPreflightReport` and `releaseEvidenceGateItem`) enumerates the concrete next path — `npm run ios:field-qa` → 7 named manual evidence items (相机权限/开始录像/停止保存/中继地址/上传可见/后台可见/现场 QA 摘要) → Field QA 证据导入 → reviewer accepted — and the QA checklist line names all 7 items. The Field QA import panel gained a collapsible `7 项人工证据具体指什么?` list (ids match `SUMMARY.json.manualChecklist`), asserted by all three browser-smoke modes.
  - Verification: `verify:opening`/`verify:gate` PASS; admin typecheck + 92/92 + build + fallback & live-local browser smokes PASS; server typecheck + 82/82 PASS; iOS `xcodebuild test` 42/42 TEST SUCCEEDED; `bash -n` PASS; residue scans clean in product code (matches only in task files/reports/changelog history). Release gate remains NOT READY — the 7 manual field-evidence items are still unfilled; the loop to fill them is now fully signposted end to end.

- Hardened Field QA evidence redaction after a live re-audit found that `devicectl --json-output` for install/launch was bypassing stdout/stderr redaction:
  - `ios/KwilsApp/scripts/device-field-qa.sh` now writes install/launch JSON to temporary raw files and persists only redacted `04-install.json` / `05-launch.json` copies.
  - The generated `runs/field-qa/20260702T100631` evidence JSON files were scrubbed, and the redaction scan for full physical-device UDIDs / obvious token patterns is clean.
  - `docs/KWILS_FIELD_QA.md`, `docs/KWILS_CURRENT_STATUS.md`, and `docs/KWILS_TECH_DEBT.md` were updated so the release evidence trail accurately records this source-level hardening.
  - Boundary unchanged: automated true-device build/install/launch can pass, but release gate remains NOT READY until the manual Capture/live/upload/admin-visibility evidence is produced and accepted.

## 2026-07-01

- Removed stale Mavis admin remnants that were still present after the product decision to remove the old assistant shell:
  - Deleted the orphaned `/admin/mavis` page files, floating Ask button component, Mavis workspace components, and `/api/admin/mavis/*` route handlers under `apps/admin/app`. These files referenced already-removed `@/lib/mavis/*` modules and caused `apps/admin` typecheck to fail.
  - Did not restore any `lib/mavis` code, old assistant UI, old 3D command center, or old Mavis routes. The neutral `/admin/settings/ai-providers` surface remains the supported provider configuration path.
  - Verified after deletion: `apps/admin` typecheck passes, 86/86 tests pass, production build route output no longer includes `/admin/mavis` or `/api/admin/mavis`, fallback browser smoke passes, live-local browser smoke passes, and an admin source residue scan for Mavis/AskMavis is clean.

- Added a production-deployed admin browser smoke entry without connecting any paid services or reading repo secrets:
  - `apps/admin/scripts/browser-smoke.mjs` now supports `--mode production-env` and `apps/admin` exposes `npm run browser-smoke:production-env`. Unlike fallback/live-local, this mode does not start a local Next or Node server; it only visits an explicitly supplied `ADMIN_BROWSER_SMOKE_BASE_URL`.
  - Safety gates: requires `ADMIN_BROWSER_SMOKE_BASE_URL` to be `https://` and requires `ADMIN_BROWSER_SMOKE_EMAIL` + `ADMIN_BROWSER_SMOKE_PASSWORD` at runtime. Missing or unsafe inputs exit `2` with a BLOCKED message before opening a browser. The script redacts the supplied password from failure output and still applies the no-old-assistant/no-secret DOM checks.
  - Production checks cover login, runtime config, release-check, media dashboard, and the four media list pages. They require live backend labels where appropriate and forbid the demo-data marker (`演示数据(未连后端)`). This creates a repeatable production/preproduction smoke path, but it does not make the release gate READY; real iPhone Field QA, accepted evidence, storage/SSE/live-relay validation still decide release.
  - Verified local safety paths: syntax check passed; missing URL, missing credentials, and non-HTTPS URL all exit with the expected BLOCKED status. No production URL or real credential was used.

- Added a real-device Field QA evidence runner to make the "real iPhone Capture → upload/live/SRS/DVR/storage/admin" release blocker executable and auditable instead of an unstructured manual task (no backend deploy, no paid/cloud services, no secrets):
  - New `ios/KwilsApp/scripts/device-field-qa.sh` (`npm run ios:field-qa`): detects a paired physical iPhone via `xcrun devicectl list devices --json-output` (hard-gated on `pairingState=paired` + `developerModeStatus=enabled`; `ddiServicesAvailable=false` is a warning only), with an `xcrun xctrace list devices` fallback when devicectl produces no output (text-only, so that path always ends BLOCKED and skips build/install/launch — it cannot prove readiness, only presence). When a device is ready, it builds Debug for that device destination, installs, and launches (`xcrun devicectl device install app` / `device process launch --terminate-existing`) using only the project's existing Automatic signing + `DEVELOPMENT_TEAM` (no invented credentials); `-allowProvisioningUpdates` reuses the already-authenticated Xcode account rather than adding new auth. Every command's output is redacted (`sed -E`, Bearer/`sk-`/`user:pass@host` patterns) before landing in the evidence folder.
  - Hardened the evidence trail after follow-up audit: persisted Field QA artifacts now redact physical-device UDIDs (including devicectl JSON and xcodebuild/devicectl logs) and avoid printing full backend-internal-token env-var names; existing local runs under `runs/field-qa` were mechanically scrubbed as generated evidence.
  - Added `--resume runs/field-qa/<timestamp>` so human operators can add screenshots/text into the original evidence folder and refresh the same `SUMMARY.md` instead of accidentally creating a new empty timestamped run. Empty evidence files remain BLOCKED; non-empty evidence only upgrades manual checklist rows to MANUAL, never automated PASS.
  - Records an environment summary (Xcode/macOS version, signing style/team, optional `FIELD_QA_API_BASE_URL` classified offline/local/LAN/production-looking) with no secret values, and a manual checklist for the 6 things a script cannot verify (camera permission, capture start/stop, live-relay login, upload visibility, admin visibility) plus the existing in-app `现场 QA` copyable summary. Each checklist item is `BLOCKED` (no evidence file) or `MANUAL` (file present, still needs human confirmation) — never an automated `PASS`.
  - Every run writes a fresh `runs/field-qa/<timestamp>/SUMMARY.md` (folder is git-ignored) with an overall BLOCKED/automated-PASS banner, exact failure reasons (including a specific fix for the common "developer certificate not trusted" first-install error), and next human actions; footer explains archiving into the existing `/admin/media/dashboard` release-evidence loop with `environment: device-field-qa`.
  - Verified live against a real paired iPhone (iPhone Air, iOS 27.0 Beta) across multiple runs: build succeeded each time; install/launch hit real, varying failures (untrusted cert on first run, then transient Wi-Fi-tunnel "device disconnected"/"failed to install" errors) — genuine hardware/network flakiness that the script correctly surfaces rather than papering over. Also verified the explicit no-device path (`--device <bogus-udid>`) cleanly reports BLOCKED and skips build/install/launch (a real bug — the script previously fell through to a doomed build with an invalid destination instead of skipping — was found and fixed during this verification).
  - Documented in new [docs/KWILS_FIELD_QA.md](KWILS_FIELD_QA.md). Boundary: this proves detection/build/install/launch automation and an honest evidence trail; it does NOT prove capture/upload/live-relay/admin-visibility — those remain manual, human-produced evidence. Release gate stays NOT READY.


- Strengthened the iOS local product-flow smoke from "crash-check + screenshot" to genuine render + honesty verification (no XCUITest infra, no deploy, no secrets, no cloud):
  - Audited: no XCUITest target exists (only `Kwils` + `KwilsTests`); hand-editing `project.pbxproj` to add one was judged higher-risk than extending the already-working shell smoke, matching the task's own "prefer XCUITest only if already supported" guidance.
  - `ios/KwilsApp/Kwils/Features/AppShell.swift`: added a single DEBUG-only, `KWILS_SMOKE=1`-gated `smokeMark(surface:detail:)` using `os.Logger` (the codebase's existing logging pattern; plain `print()` was tried first and found unreliable to capture from a Simulator-hosted SwiftUI app in this environment — `os.Logger` + `simctl spawn log stream` is the mechanism that actually works deterministically). Called from `.onAppear` at the mount point of each of the 5 tab cases; Profile's call includes `detail=authenticated|unauthenticated`. Added one `.accessibilityIdentifier("kwils.surface.<name>")` per surface alongside it — narrowly scoped, forward-compatible with a future XCUITest, not otherwise consumed today. Also added the previously-missing `case "record": return .record` to the same pre-existing DEBUG-only `KWILS_TAB` switch so Capture is reachable.
  - `ios/KwilsApp/scripts/local-smoke.sh` (still the one `npm run ios:smoke` local command): after the static negative scan (unchanged), added a positive honesty scan — asserts specific honest strings actually exist in source (not just that misleading ones are absent): Capture's simulator camera-unavailable message, live-relay's unauthenticated/backend-unavailable copy, AI's `云端队列 · Beta` labeling, and the default local profile's `未登录球友` nickname. Then, after `xcodebuild test`, the product-flow walk now drives all 5 core surfaces (今日/首页, 回放, 录像/直播中继入口, 球场, 我的/账号) via `SIMCTL_CHILD_KWILS_TAB` + `SIMCTL_CHILD_KWILS_SMOKE=1`, and for each: checks the launched PID is still alive (`kill -0`), greps a background `simctl spawn log stream` capture for that surface's exact marker (Profile additionally requires `detail=unauthenticated`, proving the honest login-required state rather than a fake logged-in one), and screenshots for human review.
  - Verified live on iPhone 17 Simulator: all 5 surfaces reached + render-marker-matched (not just alive); Home/Profile screenshots show the OS camera-permission prompt on a fresh install (expected system behavior, does not affect the marker-based pass/fail), Profile still honestly `未登录球友`/`本地账号`/`0` counts.
  - Verification: `npm run ios:smoke` PASSED end to end (both static scans clean, `TEST SUCCEEDED` 42/42, all 5 surfaces OK); standalone `xcodebuild test` also 42/42; negative-path regression checks confirm the old-name/relay-copy/secret guards and the new positive-honesty guard both still correctly fail on injected bad input; a deliberately introduced surface/name mismatch was caught by the walk itself during development (fixed) — proving the render-marker check is not a no-op; `verify:opening`/`verify:gate` OK; old-name/relay-copy residue scan and client-secret scan clean (script + `AppShell.swift` both self-clean via the split-literal technique).
  - Boundary: this proves each surface is reachable, renders, and shows honest copy in the Simulator — stronger than before, but still simulator-only. It does not prove the real iPhone Capture/live/production chain. No macOS CI runner was added. Release gate stays NOT READY.

- Extended the local iOS smoke from launch-only to a product-flow smoke across core app surfaces (no deploy, no secrets, no cloud):
  - `ios/KwilsApp/scripts/local-smoke.sh` (run via `npm run ios:smoke`) now, after the static honesty/secret scan and `xcodebuild test`, drives the already-built app through 5 core product surfaces using the existing DEBUG-only `KWILS_TAB` hook in `AppShell.swift` (env-var-selected initial tab; compiled out of Release builds, never read there): 今日/首页 (launch), 回放/媒体库 (Replay Library), 录像/直播中继入口 (Capture + Live Relay entry), 球场/社区 (Arena), 我的/账号 (Login + Account state). Added a small `case "record": return .record` to that same DEBUG-only switch so Capture is reachable (it previously only covered arena/replay/profile).
  - The `KWILS_TAB` value is forwarded into the simulator process via the documented `SIMCTL_CHILD_` env-var prefix (`SIMCTL_CHILD_KWILS_TAB=<tab> xcrun simctl launch …`); the simulator itself is discovered deterministically — an already-booted iPhone is reused, otherwise one is booted and the script blocks on `simctl bootstatus -b` (not a guessed sleep) until it is genuinely ready.
  - Each surface is checked for a real crash signal (the launched PID must still respond to `kill -0` after the wait) and screenshotted for human review; screenshots are evidence, not automated pixel/OCR content assertions — copy honesty is asserted at the source level by the existing static scan, which still covers the whole App source tree.
  - Confirmed live on iPhone 17 Simulator: Capture (record tab) now honestly shows `相机不可用` / `模拟器不支持真实相机，请使用真机录制或从相册导入视频` (with the Live-relay entry button visible) instead of crashing or faking a working camera; Profile shows `未登录球友` / `本地账号` with real local counts; Replay/Arena render populated local/sample content without a login wall.
  - Removed the leftover `ios/KwilsApp/Kwils/Features/CaptureService.swift.bak` in a prior pass; this pass only touched `AppShell.swift` (+1 line) and the smoke script.
  - Verified: `npm run ios:smoke` PASSED (static scan clean, `TEST SUCCEEDED` 42/42, all 5 surfaces alive + screenshotted); negative-path checks confirm the no-PID-launch and process-crash detection paths actually trigger (not a no-op), and the copy/secret static guards still catch injected bad strings; `verify:opening`/`verify:gate` ✓; old-name/relay-copy residue scan clean, including the script itself (same split-literal technique as `browser-smoke.mjs`).
  - No macOS CI workflow was added (explicitly out of scope to avoid consuming paid runner minutes) — this remains a local-only script.
  - Boundary: this proves each surface *loads without crashing* and captures evidence for human review; it is still simulator-only and does not prove the real iPhone Capture/live/production chain. Release gate stays NOT READY.

- Made the iOS local smoke repeatable and removed stray source clutter (no deploy, no secrets):
  - New deterministic script `ios/KwilsApp/scripts/local-smoke.sh` (run via `npm run ios:smoke`): static honesty/secret scan of the App source (fails on old-assistant/old-3D residue, the previous misleading relay-copy combination, a bare server-waiting relay string outside comments, and obvious client secret/header/env patterns), then discovers a booted-or-available iPhone simulator and runs `xcodebuild build`+`test` for scheme `Kwils`; when a simulator is booted it also installs/launches/screenshots best-effort (offline/local, `KWILS_API_BASE_URL` unset).
  - Removed leftover `ios/KwilsApp/Kwils/Features/CaptureService.swift.bak` (stale backup, unreferenced in `project.pbxproj`, not compiled; the real `CaptureService.swift` is unchanged).
  - Verified: `npm run ios:smoke` PASSED (static scan clean, build+test 42/42 TEST SUCCEEDED, install/launch/screenshot OK, exit 0); negative-path check confirms the copy/secret guards actually fail on bad input; `verify:opening`/`verify:gate` ✓; old-name/relay residue scan clean.
  - Passing this smoke is NOT release-gate READY — it validates local build/launch/honesty only; the real iPhone Capture/live/production chain is still unverified.

- iOS local product smoke + release-readiness audit (no deploy, no secrets, no production/cloud):
  - Built and tested the iOS app on the iPhone 17 Simulator: `xcodebuild build` → BUILD SUCCEEDED; `xcodebuild test` → TEST SUCCEEDED, 42/42 (AppStoreTests 37 + MediaStoreTests 5). No P0/P1 compile fixes were needed — it builds and launches as-is.
  - Installed + launched `com.kwils.app` on the booted simulator with `KWILS_API_BASE_URL` unset (honest offline/local mode). The Home tab renders correctly and honestly: local recordings are labeled `Kwils 本地录像 1/2`, stats show real local counts, and there is no login wall on Home and no fake cloud-synced/production-ready claim.
  - Verified honest copy across surfaces by source audit + the launch screenshot: login/account gates cloud with `请先登录…看云端视频` and shows `本地账号`; WeChat/Apple SSO say `即将开放，请先用邮箱账号登录`; live-relay uses the explicit `LiveRelayState` messages (no `服务器待上线` user copy — only a fix-comment and a forbidding test assertion contain that string); AI is labeled `云端 … Beta` vs `本地处理`; storage/capture say `本地已保存` / `离线 · 本地保存，联网后续传`; payment path is `商品未配置或离线` (no fake purchase).
  - Security: no hardcoded token/secret in iOS Swift (the only `apiKeyRef` is masked `"***"`/`nil` with a comment that the real key never lands in client plaintext); 0 old-assistant/old-3D residue in `ios`.
  - Local-only setup (documented, no secrets): DEBUG reads `KWILS_API_BASE_URL` from the process environment (set it in the Xcode scheme to `http://127.0.0.1:8787` to point at a local Node), otherwise the app falls back to the bundled placeholder and runs offline/local. Release builds are https-only.
  - Noted P2/P3 clutter: `ios/KwilsApp/Kwils/Features/CaptureService.swift.bak` is a leftover backup, not referenced in `project.pbxproj` and not compiled.
  - Verification: iOS build + 42/42 tests ✓; server untouched (prior 82/82 baseline); `verify:opening`/`verify:gate` ✓; old-assistant/old-3D/old-relay-copy residue scan clean. Real device Capture/live chain + production env still unproven → release gate stays NOT READY.

## 2026-06-30

- Added a GitHub Actions release-checks workflow (no secrets, no deploy):
  - `.github/workflows/release-checks.yml` runs on `pull_request`, `push` to `main`, and `workflow_dispatch`, on Node 22 with `npm ci` (root + server + admin). Steps: `playwright install-deps chromium` + `npm run browser-smoke:install`; `verify:opening`/`verify:gate`; server `typecheck`/`test`/`build`; admin `typecheck`/`test`/`build`; admin `browser-smoke` (fallback) and `browser-smoke:live-local`.
  - It references no `secrets`, performs no deploy (kept separate from the existing Vercel/Aliyun deploy workflows), and the live-local browser smoke runs against a local Node + temp SQLite + fake test-only token — never production env, OSS, SSE, or real cloud. Passing this CI is NOT a release-gate READY signal.
  - Verified: workflow YAML parses (1 job, 11 steps), 0 secrets/deploy references; every command it runs passes locally (admin 86/86 + both browser smokes OK, server 82/82, opening/gate guards OK).

- Expanded the Admin Browser Smoke to the remaining media list pages in both modes, and decoupled the Playwright browser install:
  - `apps/admin`: `scripts/browser-smoke.mjs` now also covers `/admin/media/recordings`, `/admin/media/ai-jobs`, `/admin/media/failed-jobs`, and `/admin/media/assets` (8 pages total). In `fallback` mode each asserts the honest `演示数据(未连后端)` label and forbids `实时数据`; in `live-local` mode each asserts `实时数据` plus the deterministic empty-table copy (e.g. `还没有录像记录`) and forbids the demo label — proving the live path shows real-but-empty data, not fake rows.
  - All added pages keep the same DOM checks (no 500/Next/runtime-error markers, no old-assistant/old-3D, no internal token/header/JWT/`sk-`).
  - Added `npm run browser-smoke:install` (`playwright install chromium`), decoupled from typecheck/test/build, so CI can install the browser binary as a separate step.
  - Verification: `apps/admin` browser-smoke (fallback) ✓ + browser-smoke:live-local ✓ (8 pages each), typecheck ✓, 86/86 tests ✓, build ✓; `server` typecheck + 82/82 + build ✓; `verify:opening`/`verify:gate` ✓; residue + script secret-name scans clean.
  - Boundary: still only local (fallback / live-local) Node; not production env, OSS/storage, SSE through a real proxy, or the real-device chain. Release gate stays NOT READY.

- Added a `live-local` mode to the Admin Browser Smoke (configured/live local Node path, no deploy, no real cloud):
  - `apps/admin`: extended `scripts/browser-smoke.mjs` with `--mode live-local` and a new `npm run browser-smoke:live-local`. It boots a local Node server (one-shot `tsx`, isolated temp SQLite `KWILS_DATA_DIR`, a clearly-fake test-only internal token, `PUBLIC_RTMP_HOST` unset) and points the admin dev server at it (`KWILS_API_BASE_URL` + fake token), then drives real Chromium login + the 4 pages.
  - Live-path assertions: `/admin/media/config` shows Runtime Readiness `已成功连接 Node 后端` (live) while Live Relay Readiness stays honestly blocked (default-host risk, not fake READY); `/admin/release-check` shows RC Overall `不可发布` + Runtime Readiness Evidence provenance `未归档/missing` (no fake accepted — also asserts `已接受(accepted)` is absent with an empty DB); `/admin/media/dashboard` shows the release-evidence surface with backend connected but no accepted archive.
  - Security: the same DOM checks apply (no internal token/header/JWT/`sk-`/old-assistant markers); the fake token is never printed (all server/admin logs are redacted before output) and the script uses no literal internal-token/header names. Fixed a JWT-shape heuristic that false-matched the local host `127.0.0.1:8799` — it now requires the real `eyJ` JWT prefix.
  - The default `npm run browser-smoke` (fallback, backend unset) is unchanged and still passes.
  - Verification: `apps/admin` browser-smoke (fallback) ✓ + browser-smoke:live-local ✓, typecheck ✓, 86/86 tests ✓, build ✓; `server` typecheck + 82/82 + build ✓ (live-local depends on it); `verify:opening`/`verify:gate` ✓; old-assistant/old-3D residue scan + script secret scan clean.
  - Real vs honest-degraded: live-local proves only that admin reads a **local** Node backend over the real remote/proxy path; it does NOT prove production env, OSS/storage, SSE through a real proxy, or the real iPhone Capture/live chain. Release gate stays NOT READY.

- Added a repeatable Admin Browser Smoke for release-critical admin pages:
  - `apps/admin`: new `npm run browser-smoke` command runs `scripts/browser-smoke.mjs`, starts a local Next dev server on an isolated port, logs in with the local development admin fixture, and verifies real browser rendering for `/admin/login`, `/admin/media/config`, `/admin/release-check`, and `/admin/media/dashboard`.
  - Coverage: asserts no obvious 500/white-screen/runtime failure markers; verifies Runtime Readiness, Live Relay Readiness, evidence actions, Release Check RC Overall, Runtime Readiness provenance, and media dashboard release-evidence surfaces; asserts the unconfigured backend path stays honest (`BLOCKED` / unconfigured / missing) instead of fake success.
  - Security: the browser DOM smoke checks that removed assistant/old-3D markers and internal token/header/API-key-looking strings do not appear. It caught and fixed a real DOM leak of the full internal-token env var name in dashboard fallback copy; user-facing copy now says Node API Base + backend internal token instead.
  - Tooling: Playwright is pinned as an admin dev dependency; the command uses a local browser binary and does not touch production, backend deployment, real secrets, paid services, or cloud services.
  - Verification: `apps/admin` browser smoke ✓, typecheck ✓, 86/86 tests ✓, build ✓; root `verify:opening` ✓ and `verify:gate` ✓; old assistant/old-3D residue scan and deliverable token/header scan both clean.

- Added Live Relay Readiness to the Runtime Readiness release-preflight loop:
  - `server`: new token-guarded `GET /admin/live/readiness` returns only non-sensitive readiness facts (`rtmpHostConfiguredExplicitly`, host-only display, default-host risk, mounted live routes, storage configured, `READY/WARN/BLOCKED`, blockers/warnings/next steps). It deliberately does not change `/live/ingest` behavior; if `PUBLIC_RTMP_HOST` is not explicitly configured, the diagnostic is `BLOCKED` because address signing does not prove real SRS/RTMP availability.
  - `apps/admin`: `getLiveRelayReadiness()` and `buildRuntimeReadiness(..., liveRelay)` fold that signal into the existing Runtime Readiness evidence package, and `/admin/media/config` now shows a compact "Live Relay Readiness" card for host/default-risk/SRS-RTMP/DVR/storage status.
  - Verification scope remains honest: this proves config explicitness, route mounting, no-secret output, and admin visibility only. Real logged-in iPhone → RTMP/SRS → DVR → storage/admin/App replay is still a P0 release blocker.

- Hardened the iOS Capture/Live-Relay pre-release availability loop (explicit, testable, traceable states):
  - `ios/KwilsApp`: added an explicit `LiveRelayState` enum (`unauthenticated` / `backendUnavailable` / `relayUnavailable` / `requestFailed` / `configured` / `ready`) + pure `liveRelayState(isAuthenticated:ingestObtained:ingestFilled:error:)` classifier that maps real `APIError` cases honestly (offline/timeout/serverUnavailable/invalidConfiguration → backendUnavailable; rejected-with-relay-message → relayUnavailable; other → requestFailed; unauthorized → unauthenticated) + `liveRelayStateMessage` for non-misleading copy. The legacy `liveRelayUnavailableMessage` is now a thin wrapper over the same source (existing test stays green).
  - `AppStore.fetchLiveIngest()` now returns `Result<LiveIngest, APIError>` so the UI can classify the real failure cause; `RecordView.fillRelayIngest()` switches on it and renders the explicit state message (login prompt when unauthenticated, concrete reason on failure, `✅ ready` only on real success). No state can render the misleading “服务器待上线”.
  - `server`: audited `/live/ingest` contract and added a focused test asserting auth is distinguishable (401 vs 200) and the response carries only the user's own stream credential (`server/streamKey/url/note`) with no server secret leaked. Runtime behavior unchanged (no backend deploy; RTMP-host default preserved).
  - Docs: added a "Live Relay In-App QA Script" to `docs/ios-release-checklist.md` covering not-logged-in / logged-in-but-unconfigured / real-production full chain (login → ingest → publish → SRS on_publish/forward → DVR on_dvr → admin evidence → storage/replay).
  - Verification: iOS simulator tests 42/42 (iPhone 17; +2 relay-state tests); `server` typecheck + 79/79 (+1 ingest contract) + build; `verify:opening` ✓, `verify:gate` ✓; old assistant/old-3D residue scan 0 matches.
  - Real vs honest-degraded: state classification + copy + ingest contract are real and tested; a real logged-in iPhone live chain (SRS/RTMP/DVR/storage) is still NOT verified and remains a P0 release blocker. Release gate stays NOT READY.

- Fixed an App-internal live relay UX bug found during simulator walkthrough:
  - `ios/KwilsApp`: the "获取中继地址并填入" action in the live center no longer collapses every failure into a generic server-offline/cloud-relay-unavailable message.
  - New helper `liveRelayUnavailableMessage(isAuthenticated:fallbackMessage:)` distinguishes unauthenticated use ("请先登录后获取 Kwils 云中继地址"), backend/API failure ("云中继获取失败:..."), and unknown service unavailability ("云中继服务暂不可用,请稍后重试或先用其他方式直播").
  - `fillRelayIngest()` now checks login state before calling the relay API and triggers the existing authentication sheet instead of implying the server is offline.
  - Verification: iOS simulator test suite passed 40/40 on iPhone 17; App build/run passed; runtime UI walkthrough confirmed homepage, recording tab simulator-camera fallback, live center, and the corrected live relay message. `verify:opening` and `verify:gate` also passed; old assistant/old 3D residue scan remained empty.
  - Real vs honest-degraded: the server already exposes `/live/ingest`, but the App still requires a real logged-in user to obtain the relay address, and production storage remains blocked while `OSS_*` is unconfigured. No production secret or deployment was touched.

## 2026-06-29

- Surfaced Runtime Readiness evidence provenance on the release-check page (运行环境诊断 → 一键归档 → reviewer 审批 → 发布检查页可追溯):
  - `apps/admin`: new pure `lib/admin/runtime-readiness-provenance.mjs` (+ `.d.mts`) `buildRuntimeReadinessProvenance({ live, rows })` picks the latest `environment === "runtime-readiness"` archive from `listReleaseEvidence()` and maps it to a UI status — `unconfigured` (backend off / live=false), `missing`, `archived` (pending), `accepted`, `rejected`, `needs_changes` — exposing archiveId/archivedAt/operator/conclusion/ready/blockerCount/warningCount/reviewer/reviewDecision/reviewedAt/reviewNote.
  - `ReleaseCheckGate.tsx` gains a compact "运行环境证据(Runtime Readiness Evidence)" card showing that status, latest archive id, conclusion, blocker/warning counts, and reviewer/decision/time, with links to `/admin/media/config` (generate+archive) and `/admin/media/dashboard` (review). It is provenance-only: it explicitly states it does not by itself move the release gate (the accepted-evidence gate + RC rows remain the sole gate sources, no double counting). An `accepted` archive whose conclusion is `BLOCKED` is shown honestly (accepted + BLOCKED, with a risk note), never hidden.
  - Honesty/security: backend unconfigured → "后端未配置,无法读取运行环境归档状态" (no fake success). `ReleaseCheckGate` and the new helper contain no `KWILS_ADMIN_INTERNAL_TOKEN`/`x-admin-token`.
  - Verification: `apps/admin` typecheck + 84/84 (7 provenance cases: missing/unconfigured/pending/accepted/rejected/needs_changes/latest-wins-ignoring-other-env, + 1 release-check card smoke) + build; `server` unchanged (78/78); `verify:opening` ✓, `verify:gate` ✓; exact old-product-name residue scan 0 matches; deliverable client sources 0 token-name matches; live admin preview confirmed the card on `/admin/release-check` (unconfigured state + links).
  - Real vs honest-degraded: provenance read + status mapping + card are real and tested; with no backend env it honestly reports unconfigured. It is provenance only and does not approve release or move the gate.

- Connected the Runtime Readiness evidence package into the existing release-evidence archive/review/accepted-gate loop (诊断 → 证据 → 归档 → 审批 → accepted gate):
  - `apps/admin`: new pure `buildRuntimeReadinessArchivePayload(evidence, { operator })` in `runtime-readiness-evidence.mjs` (+ `.d.mts`) maps the redacted evidence to the existing archive POST contract — `environment: "runtime-readiness"`, `operator` (default `Runtime Readiness`), conclusion `READY→READY` / `WARN→READY_WITH_WARNINGS` / `BLOCKED→BLOCKED`, `ready` only when READY, `blockers`/`warnings` taken straight from the evidence snapshot (not re-parsed from markdown), `evidenceText` = already-redacted markdown; operator + lines are re-redacted.
  - `RuntimeEvidenceActions.tsx` gains a `归档预检证据` action + a small `归档操作人` input. It POSTs to the existing same-origin `/api/admin/media/release-evidence` proxy (no new token-exposing call). On success it shows the archive id + conclusion and reminds "仍需 reviewer 审批 accepted,归档不等于发布批准"; on unconfigured/failed backend it shows an explicit `未归档:…` error (no fake success). The client component still contains no `KWILS_ADMIN_INTERNAL_TOKEN`/`x-admin-token` and sends no real secret.
  - Verification: `apps/admin` typecheck + 76/76 (4 new mapping cases READY/WARN/BLOCKED + operator/secret-safety, 1 archive smoke) + build; `server` unchanged (78/78); `verify:opening` ✓, `verify:gate` ✓; exact old-product-name residue scan 0 matches; live admin preview confirmed the archive button posts through the existing proxy and shows the honest `未归档` error when the backend is unconfigured.
  - Real vs honest-degraded: the payload mapping and one-click archive into the real backend loop are real and tested; with no backend env it honestly fails (未归档), never fake-archives. Archiving still does not approve release — the accepted gate still requires a reviewer decision, and the release gate stays NOT READY.

## 2026-06-28

- Upgraded Runtime Readiness from "see what's missing" to a one-click redacted release-preflight evidence package (operator closed loop):
  - `apps/admin`: new pure `lib/admin/runtime-readiness-evidence.mjs` (+ `.d.mts`) `buildRuntimeReadinessEvidence(report, { generatedAt })` turns a RuntimeReadiness report into a redacted JSON snapshot + Markdown/text summary with `conclusion` (READY/WARN/BLOCKED), `blockers`/`warnings`/`unknowns`/`nextSteps`, `generatedAt` ISO, `source: /admin/media/config`, and a placeholder env template. Defense-in-depth `redactEvidenceSecrets` re-redacts every output string (token/x-admin-token/bearer/sk-/32+ char tokens) while preserving the `<same-internal-token-as-node>` placeholder; READY emits no env template.
  - New small client component `RuntimeEvidenceActions.tsx` under the `RuntimeReadinessPanel`: 复制证据文本 (clipboard + execCommand fallback), 下载 .md, 下载 .json (in-browser Blob, nothing uploaded), plus an explicit "这是脱敏预检证据,不等于生产发布批准" disclaimer. It only receives server-built, already-redacted strings — no token ever enters the client component.
  - Verification: `apps/admin` typecheck + 71/71 (5 new evidence cases: BLOCKED blockers/nextSteps/placeholder, READY no-env-template, WARN, no-secret-leak even with a poisoned report, redactor placeholder safety; + 1 entry smoke) + build; `server` unchanged (78/78); `npm run verify:opening` ✓, `npm run verify:gate` ✓; exact old-product-name residue scan 0 matches; live admin preview confirmed the evidence section renders with conclusion + placeholder + no real token.
  - Real vs honest-degraded: the evidence builder, redaction, and copy/download are real and tested. It is a redacted preflight evidence artifact for comms only — it does not approve production or configure anything; release gate stays NOT READY.

- Added an admin Runtime/Env Readiness diagnostic + release-preflight entry so non-technical admins can see why the backend is still "演示数据" and what to configure next:
  - Entry: top of `/admin/media/config` (媒体控制台 → 配置), no new navigation system.
  - `server`: minimal token-guarded `GET /admin/runtime/health` returning non-sensitive booleans only — `{ ok, oss: { configured }, storageQuotaBytes }` (derived from `OSS_*`/`STORAGE_QUOTA_BYTES` env; never returns any secret value). Doubles as the Admin→Node liveness probe.
  - `apps/admin`: pure `lib/admin/runtime-readiness.mjs` `buildRuntimeReadiness(...)` (+ `.d.mts`) folds Node base/token configured, liveness, release-check items source, audit-history readability, release-evidence accepted gate, SSE, and OSS/storage into checks + overall (READY/WARN/BLOCKED) + next steps + a copyable env template (token shown as `<same-internal-token-as-node>` placeholder). `remote.ts` `getRuntimeHealth()` (token server-side only; host-only display via `new URL(base).host`, never query/secret). New server component `RuntimeReadinessPanel.tsx` reuses `eventsConfigured` / `getReleaseEvidenceGate` / `getReleaseCheckItems` / `listReleaseCheckItemHistory` — no duplicated state logic.
  - Honesty: token is reported only as configured/missing (never its value); OSS reported configured/missing (no real OSS connection); with no env the panel is BLOCKED and explains each gap + fix. READY here means diagnostics pass, NOT that production is configured or releasable — release gate stays NOT READY.
  - Verification: `server` typecheck + 78/78 (3 new: health returns oss boolean without leaking secrets, oss-missing=false, token guard) + build; `apps/admin` typecheck + 65/65 (7 reducer cases incl. missing/base-only/token-only/unreachable/fully-available/warn + no-token-leak, and 1 entry smoke) + build; exact old-product-name residue scan 0 matches; live admin preview confirmed the panel at `/admin/media/config` shows BLOCKED + per-check fixes + env template placeholder (no real token).
  - Real vs honest-degraded: the diagnostic reducer, health probe, host-only display, and reuse of existing gates are real and tested. It is a diagnostic/preflight entry only — it does not configure or imply any production secret/service.

- Moved Release Check per-item state from seed/in-memory to real, auditable persistence (单项检查 → 证据/状态保存 → 审计历史 → 整页结论):
  - `server`: new append-only `release_check_history` table (SQLite, CREATE IF NOT EXISTS migration) + DB methods `listReleaseCheckItems` / `getReleaseCheckItem` / `patchReleaseCheckItem` (reuses existing `admin_resource_rows` persistence for the latest snapshot, stamps `updated_by`/`updated_at`, and appends one history row per change) / `listReleaseCheckHistory`. New token-guarded routes in `admin.routes.ts`: `GET /admin/release-check/items`, `PATCH /admin/release-check/items/:id` (strict zod: status enum + required `updatedBy`; `evidence`/`notes`/`owner`/`updatedBy` server-side re-redacted), `GET /admin/release-check/items/:id/history` (404 on unknown id).
  - `apps/admin`: `remote.ts` `getReleaseCheckItems` / `updateReleaseCheckItem` / `listReleaseCheckItemHistory` (token server-side only; unconfigured → honest 503). New login-guarded proxies `/api/admin/release-check/items`, `/items/[id]` (PATCH), `/items/[id]/history`. New client component `ReleaseCheckPanel.tsx` replaces the generic resource table on `/admin/release-check`: edit status/owner/evidence/notes per item, save with an `updatedBy` operator field, view per-item append-only audit history, and `router.refresh()` after save so the page-level 发布结论 recomputes. `ReleaseCheckGate` now sources RC rows from the real backend (`getReleaseCheckItems`) and folds them via the single `buildReleaseCheckSummary`.
  - Honesty: with no Node env the items list falls back to local seed labeled `演示种子(后端未配置)` and saves fail with an explicit 503 — never a fake success. Release gate not set READY.
  - Verification: `server` typecheck + 75/75 (5 new: persist+history, ordered history, strict validation 400 + 404, evidence redaction, token guard) + build; `apps/admin` typecheck + 57/57 (release-check persistence smoke) + build; exact old-product-name residue scan 0 matches; live admin preview confirmed editable panel + honest 503 save + per-item history wiring.
  - Real vs local-dev: SQLite item persistence + append-only history + token-guarded routes + login proxies + edit/save UI are real and tested. Still mock/honest-degraded: the in-memory seed fallback when backend is unconfigured. Still outstanding: real iPhone field QA, production env configuration, production SSE/storage verification.

- Made the system 发布检查 (release-check) page-level conclusion actually controlled by the accepted-evidence gate (no longer just a banner):
  - `apps/admin`: new pure helper `lib/admin/release-check-summary.mjs` `buildReleaseCheckSummary({ gate, rows })` (+ `.d.mts`) folds the `releaseEvidenceGateItem` result and the RC rows into one page verdict — when the gate is `missing/blocked` the whole page is `blocked` regardless of row statuses (and never says "全部通过"); when the gate is `found/pass` the verdict is computed from rows (P0 阻塞 → blocked, P1 跟进 → warn, else ready) and shows `acceptedCount`.
  - `ReleaseCheckGate.tsx` became a top-of-page **发布结论(RC Overall)** card: status (`未通过 · 不可发布` / `有 P1 跟进 · 暂不发布` / `RC 通过 · 可进入下一步`) + `可发布/不可发布` chip + blockers (including `发布证据未被 accepted,RC 不可通过`) + the accepted-evidence gate chip (`通过 · found(N)` / `阻塞 · missing`) + counts. It reads RC rows server-side via `listRows("release-check")` and the gate via `getReleaseEvidenceGate()` (token server-side only). Existing rows are NOT brute-forced to fail — a system-level conclusion + gate blocker distinguishes "单项检查通过" from "整页发布门禁未通过".
  - Honesty: with the backend unconfigured the page conclusion is `未通过 · 不可发布` and explains 媒体后端未配置 / 发布证据未被 accepted. Nothing is hardcoded to pass; release gate not set READY.
  - Verification: `apps/admin` typecheck + 56/56 (5 new `buildReleaseCheckSummary` cases incl. missing-overrides-all-pass + found-with-P0/P1 + acceptedCount, and 1 page-conclusion smoke) + build; server untouched (70/70 baseline); old-product-name precise residue scan 0 matches; live admin preview confirmed `/admin/release-check` leads with `未通过 · 不可发布` while the row table still shows per-item statuses.
  - Real vs local-dev: the page conclusion, shared pure helper, server-side row+gate read are real and tested; reflects a real `accepted` archive + real row statuses once the backend is configured. Still outstanding: real iPhone field QA, production env configuration, production SSE/storage verification.

- Surfaced the accepted-evidence gate on the system 发布检查 (release-check) page, consistent with the media console:
  - `apps/admin`: new `media-preflight.mjs` pure helper `releaseEvidenceGateItem({ live, hasAccepted, acceptedCount })` (shared presentation logic; `live:false` and `hasAccepted:false` both → `blocked`, never faked). New server component `app/admin/(panel)/[section]/ReleaseCheckGate.tsx` reuses `getReleaseEvidenceGate()` (token server-side only) and renders the `发布证据已审批通过(accepted)` gate item with `通过 · found(N)` or `阻塞 · missing`. The section page renders it only for `slug === "release-check"`, above the existing RC checklist (minimal change, no resource-page refactor).
  - Honesty: with the backend unconfigured the page shows `阻塞 · missing` and explains 媒体后端未配置 / RC 不可通过 — it does not pretend to pass. Release gate is not set READY anywhere.
  - Verification: `apps/admin` typecheck + 50/50 (4 new `releaseEvidenceGateItem` cases + 1 release-check smoke) + build; server untouched (no rerun needed); old-product-name precise residue scan 0 matches; live admin preview confirmed `/admin/release-check` renders the gate banner with the honest unconfigured/blocked path.
  - Real vs local-dev: the gate item, shared helper, and server-side token-guarded fetch are real and tested; it reflects a real `accepted` archive once the backend is configured. Still outstanding: real iPhone field QA, production env configuration, production SSE/storage verification.

- Wired Release Evidence approval into the release gate and added an audit trail (closes 证据归档 → 审批 → RC 门禁判断):
  - `server`: new `media_release_evidence_reviews` table (append-only audit; every review is recorded, never overwritten) + `listReleaseEvidenceReviews` / `countAcceptedReleaseEvidence`; `reviewReleaseEvidence` now appends a history row alongside the latest-snapshot update. New token-guarded `GET /admin/media/release-evidence/:id/reviews` (404 on unknown id, 401 token guard) and `GET /admin/media/release-evidence-gate` (`{ acceptedCount, hasAccepted }`).
  - Gate logic: `buildPreflightReport` accepts `acceptedEvidence` and adds a `release-evidence-accepted` check that becomes a blocker (`fail`) until an `accepted` archive exists — RC cannot pass on evidence that has not been formally accepted. Backward compatible: callers that omit `acceptedEvidence` are unchanged.
  - `apps/admin`: `remote.ts` `listReleaseEvidenceReviews(id)` + `getReleaseEvidenceGate()` (token server-side only; unconfigured backend → honest not-accepted); new login-guarded proxy `app/api/admin/media/release-evidence/[id]/reviews/route.ts`. Dashboard computes the gate server-side and feeds it into preflight + both panels. `MediaReleaseEvidencePanel` shows an `accepted evidence required: found/missing` gate banner and a per-archive approval-history timeline (decision/reviewer/note/createdAt). When the backend is unconfigured the gate is honestly `missing` (never faked).
  - Verification: `server` typecheck + 70/70 (5 new: history append + ordered reviews, reviews 404, reviews token guard, accepted-gate true/false, gate token guard) + build; `apps/admin` typecheck + 45/45 (3 reducer-gate + 2 smoke) + build; old-product-name precise residue scan 0 matches; live admin preview confirmed the gate banner + preflight blocker + honest 503 reviews path.
  - Real vs local-dev: audit table + reviews route + gate route + gate-aware preflight + login proxies + UI are real and tested. Production activation needs `KWILS_API_BASE_URL` + `KWILS_ADMIN_INTERNAL_TOKEN` server-side. Still outstanding: real iPhone field QA, production env configuration, production SSE/storage verification. Release gate remains NOT READY (it is now correctly blocked until a real accepted archive exists).

- Added a Release Evidence approval / sign-off workflow (archive is now formally accept/reject-able, an auditable step before the beta gate):
  - `server`: extended `media_release_evidence` with `reviewer`, `review_decision` (pending/accepted/rejected/needs_changes), `review_note`, `reviewed_at`, applied via SQLite-safe `ensureColumn` migrations so existing DBs upgrade in place. New token-guarded `PATCH /admin/media/release-evidence/:id/review` with validation (reviewer required; note required for rejected/needs_changes; unknown id 404; bad input 400; token guard 401); reviewer/note are server-side re-redacted.
  - `apps/admin`: `remote.ts` `reviewReleaseEvidence(id, input)` (token injected server-side only); new login-guarded proxy `app/api/admin/media/release-evidence/[id]/review/route.ts`. `MediaReleaseEvidencePanel.tsx` per-archive detail now has reviewer / decision / note controls + submit; the history list shows a review-decision badge; on success it refreshes list + detail. When the backend is unconfigured it honestly errors instead of faking approval.
  - Verification: `server` typecheck + 65/65 (4 new: accepted success, missing-note 400 + invalid input, unknown-id 404, token guard) + build; `apps/admin` typecheck + 40/40 (new review smoke) + build; old-product-name precise residue scan 0 matches; live admin preview confirmed review section + honest 503/400 paths end-to-end.
  - Real vs local-dev: SQLite review fields + token-guarded route + login proxy + UI controls + server-side re-redaction are real and tested. Production activation requires `KWILS_API_BASE_URL` + `KWILS_ADMIN_INTERNAL_TOKEN` configured server-side. Still outstanding: real iPhone field QA, production env configuration, production SSE/storage verification. Release gate remains NOT READY.

- Closed the Release Evidence loop to "release manager can view, review, and trace":
  - `apps/admin`: `MediaReleaseEvidencePanel.tsx` now shows a `最近归档记录(后端)` section — fetches `GET /api/admin/media/release-evidence` on mount, lists the 5 most recent archives (time, operator, environment, conclusion, ready, blocker/warning counts, short id), auto-refreshes after a successful archive, and has explicit loading/empty/error/unconfigured states. When the backend is not configured it honestly shows "后端未配置,暂无历史归档" instead of faking data.
  - Per-archive detail: new `server` `GET /admin/media/release-evidence/:id` (x-admin-token, 404 on unknown id); new admin proxy `app/api/admin/media/release-evidence/[id]/route.ts` (login-guarded, token injected server-side only); `remote.ts` `getReleaseEvidence(id)`. Clicking a row expands the redacted `evidence_text` and a `summary_json` blockers/warnings digest — no token strings in browser source.
  - Verification: `server` typecheck + 61/61 (2 new: GET-by-id success/404, by-id token guard) + build; `apps/admin` typecheck + 39/39 (new history-list + by-id-proxy smoke) + build; old assistant/old-3D residue scan still empty; live admin preview confirmed the history section + honest unconfigured path end-to-end.
  - Real vs local-dev: SQLite archive + list + detail + server-side re-redaction + login proxy + internal-token guard are real and tested. Production activation still requires `KWILS_API_BASE_URL` + `KWILS_ADMIN_INTERNAL_TOKEN` configured server-side. Approval/sign-off workflow is not built yet.

- Added Release Evidence Archive (real backend persistence, replacing browser-only drafts):
  - `server`: new `media_release_evidence` SQLite table + `KwilsDatabase.insertReleaseEvidence/listReleaseEvidence/getReleaseEvidence`; new admin-token-guarded `POST/GET /admin/media/release-evidence` in `media-sync.routes.ts`. Server re-redacts token/API-key patterns (`redactReleaseSecrets`) before insert as defense-in-depth, so secrets are never archived.
  - `apps/admin`: `lib/media/remote.ts` `archiveReleaseEvidence`/`listReleaseEvidence` (token injected server-side only); new same-origin proxy `app/api/admin/media/release-evidence/route.ts` (admin-login guarded). `MediaReleaseEvidencePanel.tsx` gains a `归档到后端` action with success/error notes; when `KWILS_API_BASE_URL`/`KWILS_ADMIN_INTERNAL_TOKEN` are absent it honestly reports local-draft-only instead of faking success.
  - Verification: `server` typecheck + 59/59 (3 new archive tests: persist+list, re-redaction, token guard); `apps/admin` typecheck + 38/38 + build; live admin preview confirmed proxy auth + honest "未配置" path end-to-end.
  - Real vs local-dev: SQLite persistence is real and tested; in production it activates only once the Node API base + internal token are configured server-side. An approval workflow and an in-panel archive history list are not built yet.

- Completed a source-of-truth cleanup pass after Claude handoff:
  - Removed remaining old assistant workspace/API/library files and empty route directories from `apps/admin`.
  - Kept the neutral `/admin/settings/ai-providers` surface as the future model/provider configuration entry.
  - Cleared stale `.next` route cache after deletion and re-ran admin verification.
- Re-verified full local automation:
  - `server`: typecheck, 56/56 tests, build.
  - `apps/admin`: 37/37 tests, typecheck, build.
  - `ios`: simulator tests 39/39 after field-release QA diagnostics.
  - Removed-assistant/old 3D/old brand-name residue scan returned no matches across admin, server, docs, and iOS.
- Confirmed iOS foreground AI job polling:
  - `MediaStore.beginJobStatusUpdates()` refreshes immediately and starts polling only while active jobs exist.
  - AI Jobs Center stops polling on disappear and keeps manual pull-to-refresh.
- Added iOS field-release QA diagnostics:
  - New `FieldReleaseQADiagnostics` model and `MediaStore.fieldReleaseQADiagnostics()` summarize capture, upload, remote video id, network, local AI, and cloud AI readiness.
  - Media Workbench now has a `现场 QA` entry with blocked/warning/ready cards and a copyable QA summary for real-device checks.
  - Added regression coverage for blocked-before-upload, warning-while-cloud-AI-runs, and ready-after-cloud-AI-completes.
- Updated release docs to make physical-device capture/upload QA and production SSE/proxy verification the next release blockers.
- Fresh iOS simulator verification now passes 39/39 tests.
- Added admin release-evidence generation:
  - New `media-release-evidence.mjs` creates structured blockers/warnings/copyText from production preflight plus required manual QA evidence.
  - `/admin/media/dashboard` now shows a copyable evidence template under Preflight, blocked until real iPhone, weak-network, production Node, production SSE, storage/quota, and iOS Field QA evidence is supplied.
  - Evidence generation redacts internal token and API-key patterns before display.
  - Admin verification now passes 37/37 tests after the QA Evidence Workbench hardening.

## 2026-06-21

- Coordinated the Claude handoff for App AI job pullback and kept the single backend implementation:
  - `GET /media/jobs` remains the authenticated current-user AI job source.
  - Duplicate route/database work from parallel implementation was removed before verification.
  - Admin retry/cancel results now reach the App AI jobs center and media workbench.
- Added production-grade admin AI job action UX:
  - Retry/cancel buttons expose loading labels, disabled states, lucide icons, success notices, and user-facing failure messages.
  - Cancellation now requires an inline confirmation explaining that progress stops and audit logging is written.
  - Added `apps/admin` unit coverage for retry/cancel copy, confirmation copy, disabled state, and error mapping.
- Hardened App queue resume after remote job merge:
  - `MediaStore.resumeAIQueue()` hydrates execution context from a local asset when possible.
  - Remote queued cloud-video jobs without a runnable `remoteVideoID` are not blindly executed, preventing pulled backend state from becoming a local unsupported retry loop.
- Fresh verification:
  - `server`: typecheck passed, 50/50 tests passed, build passed.
  - `apps/admin`: 4/4 tests passed, typecheck passed, production build passed.
  - `ios`: full simulator test suite passed, 37/37 tests.
  - Old assistant/old 3D command-center residue scan returned no matches for removed product names and route/component identifiers.

## 2026-06-20

- Added real admin media aggregation for exports with `owner_nickname` joins.
- Verified admin media remote data layer reads Node `/admin/media/*` first and falls back to mock data only when live data is unavailable.
- Added resumable upload endpoints and tests for initiate, part upload, status, complete, abort, auth, ownership, and missing parts.
- Hardened resumable upload integrity:
  - Rejects out-of-range part indexes.
  - Rejects incorrect part byte sizes.
  - Rejects mismatched `totalParts`.
  - Rejects assembled files whose byte length does not match the initiated upload session.
- Added regression coverage for strict multipart validation; server suite now passes 45/45 tests.
- Re-ran admin typecheck and production build after media wiring verification.
- Added real AI job retry/cancel operations:
  - Node `PATCH /admin/media/ai-jobs/:id` supports `retry` and `cancel`.
  - Retry is limited to retryable states and resets the job to queued with `retry_count + 1`.
  - Cancel is limited to active states.
  - Invalid actions, missing jobs, and illegal transitions return explicit errors.
  - Each operation writes a media audit log.
  - Admin media AI jobs and failed jobs pages now call the live operation through `/api/admin/media/ai-jobs/:id`.
- Server suite now passes 47/47 tests after AI job operations.
- Server build, admin typecheck, and admin production build pass after the AI job operation wiring.
- Added App pullback for admin-mutated media AI jobs:
  - Node `GET /media/jobs` returns only the authenticated user's media AI jobs.
  - App `media/sync` now includes AI job `updatedAt`.
  - Backend ignores stale App AI job sync rows, so an old local `failed` state cannot overwrite a newer admin retry/cancel state.
  - iOS `MediaStore.refreshRemoteAIJobs()` merges remote queued/cancelled states and refreshes from media workbench plus AI jobs center.
  - Regression coverage now proves admin retry/cancel state reaches the app.
- At the App AI job pullback stage, the server suite passed 48/48 tests.
- At the media job refresh wiring stage, the iOS full test suite passed 36/36 tests.
- Added real recording session metadata sync:
  - iOS media sync assets now include `resolution`, `frameRate`, `sessionState`, `cameraSlotIds`, `activeSlotId`, `captureMode`, and `failureReason`.
  - Asset finalization forces a media sync so the saved recording cannot be hidden behind the previous session-create throttle window.
  - Node `media_assets` persists the new metadata columns through schema and runtime migrations.
  - Admin recordings render the real specification, camera slots, capture mode, session state, and failure reason instead of hardcoding `1080p`.
- Server suite now passes 49/49 tests after recording metadata sync.
- iOS full test suite passes 37/37 tests after recording metadata sync.

## Coordination Notes

- Claude works in `/Users/kwils/Documents/New project`.
- Codex previously inspected `/Users/kwils/Documents/Codex/claude-work/kwils-admin`, which is not the active Claude workspace for this media work.
- Do not reset or overwrite untracked files in `/Users/kwils/Documents/New project`; this repository currently has an empty git baseline and most project files appear untracked.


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
- 新增 `/media/jobs` 当前用户 AI job 拉取接口。
- `media/sync` 增加 AI job `updatedAt`,并在后端防止旧 App 状态覆盖后台更新。
- iOS 媒体工作台和 AI 任务中心现在会从后端刷新 AI job 状态。
- 验证:该阶段 server typecheck/test/build 通过(48/48);admin typecheck/build 通过;iOS 全量测试通过(36/36)。

---
## 2026-06-20 · 真实录制会话元数据闭环
- iOS 同步真实录制规格、帧率、会话状态、机位、采集模式和失败原因。
- Node `media_assets` 增加并迁移这些字段,`/media/sync` 接收校验后持久化。
- Admin 录像页显示真实规格/机位/模式/状态/失败原因,不再用固定 `1080p` 和上传态派生会话态。
- 修复资产 finalize 被 5 秒同步节流吞掉的问题,关键落盘会强制同步。
- 验证:server typecheck/test/build 通过(49/49);admin typecheck/build 通过;iOS 全量测试通过(37/37)。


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
- 历史状态:当时尚未引入真实浏览器 smoke,以纯 Node smoke 覆盖结构/标识/空态/token 边界/旧名残留;2026-06-30 已补齐 Chromium fallback browser smoke,剩余缺口是 configured/live Node 路径。
- 预检为只读汇总,不自动修复;真实门禁仍需人工确认 QA 清单。

**验证**:server typecheck + 56/56 + build;admin 30/30 + typecheck + build;iOS 未改(保持 39/39);旧名残留扫描源码为空;保留项(multipart 严格校验×4、retry/cancel×2、/media/jobs、SSE)全在。

**命名**:全程统一「旧 3D 指挥中心」中性词,无任何旧产品名残留。

---
## 2026-06-28 · 发布证据模板
**真实功能**
- 新增 `apps/admin/lib/media/media-release-evidence.mjs` 和类型声明/测试,生成结构化 release evidence。
- `/admin/media/dashboard` 的 `MediaPreflightPanel` 显示只读证据模板,把必填人工 QA 缺口直接暴露给运营/QA。
- 脱敏规则覆盖内部 token、`x-admin-token`、Bearer token、常见 API key 和长随机串。

**验证**:admin 34/34 + typecheck + build 通过;未改 server/iOS。

**发布状态**:模板存在不等于生产验收完成;真实 iPhone 和生产环境证据仍是外部 beta 前阻塞项。

---
## 2026-06-28 · QA Evidence Workbench
**真实功能**
- 新增可操作 `MediaReleaseEvidencePanel.tsx`:状态选择、证据输入、责任人、本机 localStorage 草稿、清空草稿、复制证据。
- Dashboard 服务端计算 preflight 后传入工作台;`MediaPreflightPanel` 回归为纯预检展示,避免重复只读模板。
- `buildReleaseEvidence` 收紧为必填项 PASS 且证据文本非空才可能 READY。
- 自动复制失败时提供手动复制提示,所有复制内容仍来自脱敏后的 `copyText`。

**验证**:admin 37/37 + typecheck + build 通过;未改 server/iOS。

**仍未完成**:证据后端归档/官方审批流未接;真实 iPhone 与生产环境检查仍需人工执行。

---
## 2026-07-09 · AI Provider Node 持久化与安全审计
**真实功能**
- server schema 新增 `ai_providers`、`ai_provider_audit_logs`,支持 Provider 元数据和审计日志真实 SQLite 持久化。
- 新增 Admin AI Provider API:
  - `GET /admin/ai-providers`
  - `POST /admin/ai-providers`
  - `PATCH /admin/ai-providers/:id`
  - `DELETE /admin/ai-providers/:id`
  - `GET /admin/ai-providers/audit`
  - `POST /admin/ai-providers/test`
- 默认 Provider seed 不含任何演示密钥;自定义 Provider 的 API Key 只保存脱敏展示和 `kms-pending` 非敏感引用。
- 新增后端测试覆盖 Provider 列表、自定义创建、key 更新、审计、内置删除保护、admin token 鉴权和“测试连接不假装真实连通”。

**验证**
- `cd server && npm test` 通过 86/86。
- `cd server && npm run typecheck` 通过。
- `cd server && npm run build` 通过。

**仍未完成**
- admin 前端 Provider 设置页尚未切到 Node API。
- KMS/Secret Manager 尚未接入,因此 Provider 真实调用和真实连接测试仍保持 blocked/honest 状态。

## 2026-07-25 · iOS Today / Capture

- Capture recorder moved to persistent AppShell ownership and now exposes explicit preview activation/suspension.
- Added an immediate Capture entry transition so tab selection is acknowledged before camera preparation completes.
- Redesigned Today hero, metric instrumentation, Capture status, preview, smart-mode controls, and primary action using the precision-sports visual language.
- Added persisted in-app media notifications, unread state, result routing, and DEBUG UI scenarios.
- Added automatic connected-device build/install/launch script hardening for wired developer-mode iPhones.
- Verification: iOS build-for-testing passed; unit tests passed 70/70; the complete focused UI suite passed 5/5.

## 2026-08-01 · iOS Professional Capture Foundation

- Added canonical capture-source types, transport/capability metadata, and a shared driver lifecycle.
- Made `CameraRecorder` the explicit iPhone fallback driver and reserved `professional_camera` for external-device assets.
- Added real Bonjour discovery for Kwils LAN Edge Gateways and the required Debug/Release local-network declarations.
- Put professional devices first in Capture, renamed the phone path as emergency capture, and removed the primary Live entry.
- Added safe recording exit, interruption pause, save/pipeline progress, and direct Replay handoff.
- Verified plist lint, build-for-testing, unit tests, focused save/close/interruption UI flows, and first-viewport screenshots.

## 2026-08-03 · Device Installer Compatibility

- Updated `install-device.sh` to support current `devicectl` wireless-device reporting, where list output can temporarily report DDI unavailable while the detailed device tunnel is ready.
- Preserved physical-device, paired-state, and Developer Mode safety checks.
- Verified build and install on the paired iPhone. After the user confirmed the development profile on-device, automated launch succeeded and the Kwils process was verified running.
- Generated and installed the signed UI Test Runner with automatic provisioning. The test session could not bootstrap because the iOS 27 Beta device disconnected the XCTest IDE channel from Xcode 26.2; this is recorded as a tooling compatibility blocker, not a product-code failure.
- Release status remains unchanged: physical Capture -> save -> Replay evidence is still required.

## 2026-08-04 · Replay Entry Responsiveness

- Moved local recording-cover loading out of SwiftUI rendering and added asynchronous ImageIO downsampling plus a bounded `NSCache`.
- Today recording cards now route the selected asset directly into Replay detail instead of opening the generic library.
- Replay library cards now acknowledge opening immediately and suppress duplicate taps.
- Added a cover-downsampling unit test and deterministic exact-asset UI regression.
- Verification: 72/72 unit tests and 4/4 focused recording/Replay UI flows pass; current first-viewport screenshot shows a stable nonblank cover and intact layout.
- Delivery: the verified build was installed over the existing app and launched successfully on the paired development iPhone.

## 2026-08-04 · Replay Library and Real Action States

- Rebuilt the Replay root as a user-facing library with a featured recording, compact metrics, segmented filters, search, polished rows, and secondary processing actions.
- Replaced the dead asset-detail preview with a real player route and cover, and consolidated export messaging into a truthful edit/export section.
- Forwarded exporter progress into `MediaStore`; added completed-file sharing with `ShareLink`, retry guidance, and explicit local-source blocking.
- Added stable Replay asset accessibility identifiers and expanded deterministic UI assertions for the root and detail experiences.
- Verification: 72/72 unit tests and 9/9 Replay/Capture UI tests pass on iPhone 17 simulator; first-viewport visual inspection passed.
- Hardened the device installer to reject a paired-but-unreachable iPhone before building and to provide a precise USB/unlock recovery instruction; this current build remains pending physical installation.

## 2026-08-04 · Direction-Safe Social Export

- Added explicit render profiles for 720p, 1080p, 4K, 9:16, and 1:1 exports.
- Added per-clip preferred-transform normalization and centered aspect-fill `AVVideoComposition` instructions.
- Fixed silent-source export by removing an unused audio composition track; this was reproduced as AVFoundation error `-11838` and closed with a real export test.
- Added continuous export-session progress, ordered completion, matching MP4/MOV output extensions, and diagnostic error-domain/code reporting.
- Added three geometry tests and one real AVFoundation integration test covering encoded 1080x1080 and 1080x1920 artifacts.
- Added active-export cancellation controls in Replay root/detail, propagated cancellation to `AVAssetExportSession`, preserved cancelled state, removed late output, and emitted audit plus realtime events.
- Added a mixed-timeline integration test covering landscape silent video, portrait video with audio, 2x/0.5x clip speed, final dimensions, duration, audio presence, and file output.
- Consolidated aspect ratio and encoded dimensions under `ExportPreset.canonicalAspectRatio`; removed contradictory independent aspect selection and normalized stale drafts when export tasks are created.
- Added finite range, positive speed, and source-duration preflight validation with explicit recoverable errors before AVFoundation execution.
- Verification: iOS unit suite passes 81/81; affected Replay UI routes pass 2/2; build-for-testing completes without warnings.

## 2026-08-04 · Safe Replay Local Deletion

- Added an impact-aware local-delete confirmation to Replay asset detail, including local file size and dependent draft/job/upload/export counts.
- Added unified local lifecycle cleanup for source, derived, and export files plus MediaStore dependencies and App recording state.
- Added `media.asset.deleted` realtime signaling and `asset.delete_local` audit records.
- Kept remote copies untouched and stated that boundary in the confirmation UI; no remote-delete API was invoked.
- Added real-file cleanup unit coverage and a full UI confirmation/cancel/removal regression.
- Removed remaining Capture callback Sendable warnings with localized wrappers.
- Verification: iOS unit suite passes 82/82, complete Replay UI suite passes 10/10, and build-for-testing completes without warnings.

## 2026-08-04 · Replay Deletion Race Hardening

- Replaced upload and AI active-ID markers with owned cancellable Task handles, matching the export execution lifecycle.
- Asset deletion now cancels related upload, AI, and export executors before removing local files and records.
- Added cancellation and asset-existence guards after every upload/AI asynchronous boundary.
- Prevented remote AI refresh from recreating orphan jobs for locally absent assets.
- Added delayed callback and remote-completion race regressions.
- Verification: focused race tests pass 3/3, iOS unit suite passes 84/84, Replay UI passes 10/10, and build-for-testing is warning-free.

## 2026-08-04 · Replay Remote Task Termination

- Added idempotent, owner-authorized multipart upload abort and cloud AI cancel APIs.
- Added in-process AI abort signals, terminal-state database guards, audit records, and media status events.
- Correlated iOS cloud AI requests with local job IDs and connected Replay deletion to remote upload/AI termination.
- Kept cloud video copies untouched and added exact confirmed/partial-failure audit outcomes on iOS.
- Updated deletion confirmation copy to disclose remote task termination without implying cloud-video deletion.
- Verification: Server typecheck/build and 98/98 tests pass; iOS unit tests pass 86/86; Replay UI passes 10/10; Swift compiler warnings are zero.
- Deployment: Node changes remain local and were not deployed in this iteration.

## 2026-08-05 · Replay Remote Termination Recovery

- Added persisted remote-termination recovery tasks with remaining upload/AI identifiers, confirmed counts, attempts, state, and recovery guidance.
- Changed retry behavior to submit only operations still awaiting server confirmation.
- Added an exception-only Replay recovery banner and synchronization-center task cards with progress and retry.
- Added a deterministic DEBUG UI scenario and UI route covering the visible recovery action.
- Verification: iOS unit tests pass 86/86; Replay/Capture UI tests pass 11/11; Swift compiler warnings are zero.
- Added `npm run ios:device-launch` so a locked-device launch can be retried without rebuilding or reinstalling the already-delivered app.

## 2026-08-05 · Replay Entry Performance Follow-up

- Changed Replay library and recording detail containers to lazy rendering so off-screen timelines and controls are not created before navigation becomes interactive.
- Added size-aware recording cover decoding: list rows request 240px thumbnails while featured/detail surfaces retain 640px images; cache keys now preserve both quality tiers.
- Re-ran 86/86 iOS unit tests and 11/11 Replay/Capture UI tests, then visually checked the latest build on iPhone 17 Pro and iPhone 16e simulators.
- Physical-device large-file tap-to-first-frame measurement remains pending while the paired iPhone is locked.
