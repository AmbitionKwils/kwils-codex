# Kwils Tech Debt

Updated: 2026-08-09

## 2026-08-09 Network and Capture Debt

- The visible phone emergency-recording route is removed and no longer initializes the legacy recorder, but the legacy AVFoundation implementation remains compiled for historical/internal compatibility. Delete it only after migration confirms no retained data, tests, or internal tooling depends on those types.
- The production API health endpoint is reachable, but this does not prove authenticated App requests, token refresh, carrier-network behavior, weak-network recovery, or upload resume on a physical iPhone.
- Professional Capture still depends on a simulated/reference gateway for automated UI evidence. A real industrial-camera or approved DJI adapter must prove discovery through Replay handoff before release readiness is claimed.
- The shared mobile session improves bounded recovery, but upload/background transfer policy remains a separate long-running path and still needs interruption/relaunch evidence on a real device.
- Replay's duplicate and per-item persistence amplification is resolved, but `MediaStore.persist` still encodes and atomically writes the complete state on the main actor for ordinary mutations. If production libraries become large, persistence should move behind a serialized repository with incremental storage and measured migration coverage.

## P0 / P1

- Professional Capture now has a real iOS control contract/UI and a local reference Edge Gateway daemon, but the gateway still uses a simulated adapter. Hardware readiness remains blocked on industrial/DJI preview/control/reconnect, storage exhaustion, partial-file recovery, timecode, long-file transfer, and exact Replay playback evidence.
- Gateway preview currently assumes a signed or otherwise short-lived URL because `AVPlayer` is not given the bearer header. The gateway contract must enforce that boundary and reject durable public preview URLs.
- Resolved in source on 2026-08-05: iOS streams the downloaded file through byte-size and SHA-256 verification before Replay ingestion. Physical hardware must still prove that its adapter produces the correct checksum for long recordings.
- Pairing token revocation/rotation, background reconnect, multi-camera synchronization, and gateway-certificate trust policy remain unimplemented.

- App long-running AI work now has one typed presentation model, a persistent cross-page activity entry, filtered Task Center, direct retry/confirmed cancel, related-recording context, explicit asset selection, and deterministic UI coverage. Remaining debt is delivery rather than visibility: foreground SSE stops correctly when suspended, so background completion still needs APNs(or an explicitly limited local notification strategy backed by real background execution guarantees), plus authorized deployed-API and physical-device evidence.
- Capture now has one typed device/save/handoff presentation across both entry surfaces and deterministic simulated-camera UI coverage. The former fake post-save replay-generation animation is removed. Remaining debt is physical: verify real AVFoundation interruption/backgrounding, storage pressure, weak-network upload resume, and the downstream deployed API/Admin chain on a connected iPhone.
- App foreground AI-job delivery now uses a Bearer-authenticated user-isolated SSE stream with bounded reconnect and active-job polling fallback; `NWPathMonitor` replaces the fake network toggle and drives upload policy. Remaining debt is narrower and production-specific: APNs background delivery, real reverse-proxy buffering/reconnect evidence, and shared fan-out for multi-instance Node deployment.
- P0 online Admin auth/deployment drift: live verification on 2026-07-25 confirmed the deployed Admin still exposes and accepts development super-admin fixtures and still renders removed old AI Agent/orb UI. Source now has fail-closed production auth and no old assistant residue, but it is not deployed. Configure the three required auth env values, deploy, and rerun production smoke before treating Admin as externally safe.
- AI Provider is no longer admin-memory-only when Node env is configured. The Gateway now also has persistent SQLite-backed fallback priority plus request-level `fallbackMode`. Remaining debt: production KMS/Secret Manager, key rotation, retry/backoff/circuit breaker, streaming, tool calling, real Provider credentials, prompt/template UX, and production-grade pricing/cost/log accounting.
- `/admin/settings/ai-providers` now makes the Node/mock source plus `local_encrypted` / `kms_pending` / missing-key boundary visible to operators, reducing readiness ambiguity. This is still an interim server-local secret store, not cloud KMS; do not treat it as final production credential management.
- 2026-07-03 Codex audit removed `ios/KwilsApp/Kwils/Features/CaptureService.swift.bak`, which was unreferenced by Xcode but contradicted prior docs/changelog and polluted source scans with stale mock/TODO code. Remaining policy: do not keep shadow source backups inside product directories; they weaken release evidence and make handoffs ambiguous.
- 2026-07-02 closed-loop re-audit (separate pass from the Mavis-cleanup entry below) re-confirmed the items in this section are still accurate: fast checks/residue scans clean, admin↔Node contract audited with no mismatch, and `device-field-qa.sh` re-run live against the real device (`--resume` still working). One evidence-safety gap was found and fixed during the pass: install/launch `devicectl --json-output` files are now persisted only after redaction, and the generated 20260702 run was scrubbed. Claude additionally hardened the exit trap so the raw (unredacted) temp JSON files for install/launch — not just device-detection — are removed even if the script is interrupted mid-run before its inline `rm -f` runs; verified live (build/install/launch still PASS, no `kwils-field-qa-*.json` left in `$TMPDIR` after a normal run, redacted output confirmed `<device-udid-redacted>` in both `04-install.json` and `05-launch.json`). See `.claude/reports/2026-07-02-release-ready-closed-loop-report.md` for the full evidence trail.
- `/Users/kwils/Documents/New project` has no useful committed baseline; `git status` shows the whole project as untracked, which makes safe reviews and deployment diffs harder.
- Production deployment state must be verified from actual server files after each Claude/Codex handoff, not only from assistant summaries.
- Old assistant/Mavis remnants must stay removed. A 2026-07-02 audit found and removed stale `/admin/mavis` and `/api/admin/mavis/*` files that broke admin typecheck by importing deleted `@/lib/mavis/*` modules. Residue scan is now clean; do not reintroduce the old assistant shell unless the user explicitly approves a new product direction.
- Physical iPhone capture/upload QA is the main release blocker; simulator and Node tests do not prove camera, file-provider, backgrounding, or weak-network behavior. A field QA runner (`npm run ios:field-qa`, see [KWILS_FIELD_QA.md](KWILS_FIELD_QA.md)) now automates device detection/build/install/launch and produces a redacted evidence trail. A 2026-07-01 hardening pass redacts physical-device UDIDs and backend-internal-token env-var names from generated evidence and adds `--resume runs/field-qa/<timestamp>` so the same evidence folder can be refreshed after manual files are added. A 2026-07-03 iOS pass aligned Media Workbench -> `现场 QA` with the same 7 evidence ids/paths and redacted export text, but the manual capture/upload/live-relay/admin-visibility screenshots themselves still have to be produced by a human with a real device — this debt item is not closed.
- Production SSE proxy behavior is unverified; the current event bus is single-process and not sufficient for multi-instance deployment.
- The admin QA Evidence Workbench now captures required QA items, archives redacted evidence to the real `media_release_evidence` SQLite table, supports approval/sign-off with an append-only audit trail (`media_release_evidence_reviews`), and blocks RC until an `accepted` archive exists — surfaced in both the media-console preflight and the system 发布检查 page, where the page-level conclusion (`buildReleaseCheckSummary`) is forced to `未通过 · 不可发布` when the gate is missing. RC per-item status/evidence is now real auditable persistence too (`admin_resource_rows` + append-only `release_check_history`, token-guarded routes, editable `ReleaseCheckPanel`). Remaining: the real evidence still has to be produced from device and production checks, and the full save→history→conclusion loop should be exercised against a configured Node env (locally it correctly falls back to demo-seed + honest 503).

## P2

- Goal Progress is now visible in admin and guarded by tests, but its percentages are intentionally manually maintained in `apps/admin/lib/admin/goal-progress.ts` and [KWILS_GOAL_PROGRESS.md](KWILS_GOAL_PROGRESS.md). The doc/source consistency smoke prevents obvious drift, but the numbers still require an operator update whenever real evidence changes. Do not treat this informational progress panel as a release gate; `ReleaseCheckGate`/accepted evidence/RC rows remain authoritative.
- The Release Operator Cockpit (`/admin/release-check`) is read-only aggregation by design: it maps existing gate/RC state and the latest `device-field-qa` archive, and probes source-control via fs only (no git exec, no commit). Its per-item Field QA statuses inherit the archive-level review decision (an accepted archive marks all its present items accepted) — per-item independent review would require schema changes to `media_release_evidence` and is intentionally not built until a real reviewer workflow demands it.
- Player PiP is honestly parked, not shipped: the former dead `Button { }` in `KwilsPlayerView.swift` is now a non-interactive `画中画 · 暂未开放` pill (2026-07-02). Real PiP needs three things together — `AVPictureInPictureController` fed by the existing `PlayerSurface` `AVPlayerLayer`, a global `AVAudioSession .playback` switch (must be regression-tested against the Capture audio chain), and `UIBackgroundModes=audio` in both Info plists (App Review posture change) — and can only be behaviorally verified on a real device (Simulator has no PiP). Do not re-add a tappable PiP control until all three land and a human verifies on device.
- The in-app demo upload simulator (`ChunkedUploadService` in `MediaPipeline.swift`, used only for assets without a local file) still exists by design for demo flows; its completions are now visibly labeled `演示上传 · 未入云`/`已完成 · 演示未入云` (keyed on `remoteID`), so it can no longer masquerade as a real cloud upload. Replace it with the real chunked path (or remove demo assets) when demo seeding is retired.
- AI job retry/cancel now has real backend/admin operations and operator-facing UX. Admin Browser Smoke now covers 8 admin pages (release pages + `recordings`/`ai-jobs`/`failed-jobs`/`assets`) in both fallback and configured/live-local Node modes, and a safety-gated `browser-smoke:production-env` command now exists. Remaining gap: run it against a real deployed admin URL with authorized QA credentials and verify Node/OSS/SSE/live-relay behavior through the real proxy.
- App AI job status pullback and foreground polling are implemented, but true background push for long-running job updates is not yet wired.
- App queue resume after `/media/jobs` merge is guarded against non-runnable cloud video jobs, but server-originated mobile push is still not available.
- Provider/model/config pages have a real admin-to-Node bridge and persistent fallback priority. Production KMS/Secrets Manager, streaming/tool-calling orchestration, retry/backoff/circuit breaker, cost logs, prompt/template UX, and append-only production audit semantics still need deeper implementation.

## Device Validation

- iOS now has 68/68 unit coverage plus 3/3 deterministic Replay/Capture/AI XCUITests on iPhone 17 Pro simulator. The scenarios drive upload failure recovery, Capture save/handoff, and cross-page AI activity/task recovery through the actual UI. `npm run ios:device-install` provides a lightweight verified-version build/install/launch path; the latest attempt detected a paired, Developer-Mode-enabled phone but its tunnel was disconnected and developer disk image services were unavailable, so installation did not run. Physical installation status must be recorded from each run rather than inferred from pairing. Simulator automation still does not prove real camera, backgrounding, weak-network, live relay, or deployed storage/Admin behavior.

- Real camera capture, foreground/background upload behavior, and weak-network resume need hands-on iPhone testing.
- Resumable upload has automated backend coverage but still needs a real network interruption test from the app.

## 2026-06-29 Audit Notes

- Local automated state is strong: server 82/82, admin 86/86, iOS 42/42.
- iOS live-center relay copy is now truthful for unauthenticated users and API failures, but the true relay path is still unproven on device: a logged-in real iPhone must fetch `/live/ingest`, publish RTMP, trigger SRS callbacks, and confirm DVR/storage/admin visibility.
- iOS live-relay availability is now an explicit, unit-tested `LiveRelayState` model mapped from real `APIError` causes, and the server `/live/ingest` contract is test-locked (auth-distinguishable, no secret leak). This proves in-app state honesty only — it does not change that the server always returns a host even when relay isn't actually deployed (`PUBLIC_RTMP_HOST` defaults to `api.kwils.cn`), so "relay configured vs reachable" can only be truly confirmed by a real device/SRS walkthrough. Distinguishing relay-unconfigured at the API level (vs the current default host) is a possible future server signal, intentionally not changed now to avoid altering production default behavior.
- `/admin/live/readiness` and the `/admin/media/config` Live Relay card now productize the `PUBLIC_RTMP_HOST` default-host risk instead of hiding it in prose: the diagnostic blocks when the default host is used and keeps secrets/stream keys out of responses. This still cannot prove SRS process health, RTMP publishability, DVR hook delivery, object-storage persistence, or App replay; those remain production/field validation debt.
- `/admin/release-check` now shows Runtime Readiness evidence provenance from the latest `environment=runtime-readiness` archive: unconfigured/missing/pending/accepted/rejected/needs_changes, archive id, conclusion, blocker/warning counts, reviewer/time, and links to the generate/archive and review surfaces. It is intentionally provenance-only; it does not make the release gate pass or hide a BLOCKED archive that was accepted.
- The Runtime Readiness evidence package can now be archived in one click into the existing release-evidence archive/review/accepted-gate loop (`归档预检证据` → existing same-origin proxy). It is honest (explicit `未归档` when backend unconfigured) and does not approve release; the accepted decision still requires a reviewer, and end-to-end (archive → accepted → gate flip) still needs a configured Node env to exercise live.
- `/admin/release-check` now shows Runtime Readiness evidence provenance (latest `runtime-readiness` archive status/reviewer), but it is provenance-only and not yet exercised end-to-end with a real backend (the archive→accepted→provenance-accepted path needs a configured Node env). The provenance card intentionally does not feed the gate, to avoid double-counting the accepted-evidence gate.
- A Runtime/Env Readiness diagnostic panel (`/admin/media/config`) now makes the "why is it still demo data / what to configure" gap explicit and productized (config/liveness/items/accepted-gate/SSE/OSS, with fixes + placeholder env template), and can export a one-click redacted release-preflight evidence package (copy / .md / .json). It is diagnostic/evidence only — it reports config as configured/missing, never holds secrets, and the evidence artifact is not a production release approval; actually configuring production env + secrets remains an unautomated deploy step.
- Documentation verification numbers are kept current with each increment.
- Release Evidence has a full archive → review/sign-off → audit trail → gate loop, the gate forces the 发布检查 page conclusion to blocked when missing, and RC per-item status/evidence now persists with an append-only audit history. Remaining tech-debt: (1) exercise the RC item save→history→conclusion loop against a configured Node env, and (2) real field/production evidence to actually run through the loop.
- The next engineering leverage is not another showpiece UI; it is filling the QA Evidence Workbench with field validation plus production-like deployment verification.
- Admin Browser Smoke covers the core release pages in Chromium in unconfigured fallback (`npm run browser-smoke`), configured/live-local Node (`npm run browser-smoke:live-local`, fake token + temp SQLite), and now has a safety-gated production/preproduction entry (`npm run browser-smoke:production-env`). The production entry still needs real authorized env to prove deployed Node + OSS/storage + SSE through the real proxy.


---
## 2026-06-21 · AI Job 运维收口后的留存债
- 已完成:admin retry/cancel loading、成功/失败提示、取消确认、错误码文案和单元测试。
- 已完成:App 合并后台 retry/cancel 后,只恢复有可执行上下文的 queued/waitingRetry 任务。
- 留存技术债:AI job 状态仍依赖页面进入/下拉刷新拉取;需要 SSE/WebSocket 才能做到真正近实时。
- 留存技术债:admin 8 个关键页面已有 fallback 与 configured/live-local 两种 Chromium browser smoke,并已接入 GitHub Actions(`.github/workflows/release-checks.yml`,无 secrets/部署,含 `browser-smoke:install`);仍缺生产部署 env 浏览器路径(真实 Node + OSS/SSE)。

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
- 已完成:后端通过 AI job `updatedAt` 防止旧 App sync 覆盖后台新状态。
- 留存技术债:长任务实时推送仍未接 SSE/WebSocket;当前是进入页面/下拉刷新拉取。

---
## 2026-06-20 · 真实录制会话元数据闭环
- 已完成:后台录像不再从固定 `1080p` 派生规格;App/Node/Admin 已同步真实录制元数据。
- 留存技术债:采集模式需要显式 UI 选择;当前 Capture 默认写入 `"training"`。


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
## 2026-06-28 · Release Evidence Debt Update
- Completed:admin now has a structured QA Evidence Workbench with local draft, secret redaction, copy fallback, and stricter readiness logic.
- Remaining debt:browser E2E, backend evidence archive, and the actual production/iPhone evidence are still missing; the workbench only prevents vague readiness claims.

---
## 2026-07-25 · iOS Experience Debt

- No automated physical-device benchmark yet exists for Capture tap-to-first-preview-frame; simulator UI coverage verifies routing, not camera hardware latency.
- Camera slot discovery still begins on activation after the immediate UI acknowledgement; physical measurements should determine whether further background warmup is worth the power cost.
- Media notifications are foreground/persisted in-app notifications only. APNs, background delivery, and production notification credentials remain unimplemented.
- Replay, Arena, and Profile have not yet received the Today/Capture enterprise visual consistency pass.

---
## 2026-08-01 · Professional Capture Debt

- Resolved in iOS source on 2026-08-05: Bonjour discovery now leads into authenticated handshake, optional pairing, preview, recording control, finalized-manifest polling, file transfer, and Replay handoff.
- No industrial camera or DJI SDK is integrated. Exact models, licenses, firmware compatibility, and distribution restrictions must be selected first.
- External source provenance is not yet persisted through Node/Admin; only `professional_camera` is reserved.
- Existing CoreVideo/AVFoundation callbacks still emit Swift concurrency Sendable warnings.
- Hardware reconnect, timecode drift, storage exhaustion, partial-file recovery, and multi-camera synchronization remain release blockers.
- Live streaming is intentionally deferred until recording and Replay pass hardware QA.

## 2026-08-03 · Device Signing State

- The paired iPhone now trusts the development profile, contains the current Debug build, and launches Kwils successfully.
- Physical XCUITest is currently blocked by the iOS 27 Beta / Xcode 26.2 XCTest IDE-channel disconnect. Re-run after installing a matching Xcode beta or moving the QA device to a supported iOS/Xcode pair.
- Manual physical Capture -> save -> Replay evidence is still required; successful installation and launch do not satisfy that release gate.

## 2026-08-04 · Replay Performance Debt

- Resolved: synchronous local cover file reads and full JPEG decoding no longer occur in `RecordingCover.body`.
- Resolved: Today no longer loses the selected recording by routing only to the generic Replay library.
- Remaining: cache eviction behavior and scrolling need profiling with a real large library; remote cover fetching still depends on the existing media/network layer.
- Remaining: no accepted physical-device tap-to-detail benchmark exists because the current iOS/Xcode pair cannot maintain the XCTest IDE channel.

## 2026-08-04 · Replay Export Debt

- Resolved: the Replay root no longer presents Field QA and engineering queues as the primary user experience.
- Resolved: asset detail no longer shows a dead black preview; it routes into the real player and only offers sharing for an existing export file.
- Resolved: export progress follows `AVAssetExportSession.progress`, and active exports can be cancelled through Replay controls.
- Remaining: portrait and square presets have not passed transform/crop QA with real media and must not be called production-ready.
- Remaining: playback, editing, export output, and the share sheet have not been manually accepted on a physical iPhone using a real local recording.

## 2026-08-04 · Social Export Debt Update

- Resolved: writing progress now follows `AVAssetExportSession.progress` and cannot emit a value below 100% after completion.
- Resolved: portrait and square presets now produce real 1080x1920 and 1080x1080 encoded artifacts in the simulator integration test.
- Resolved: silent input no longer leaves an invalid empty audio track; fallback container extensions now match the actual file type.
- Resolved: cancelling an export interrupts the active encoder, preserves cancelled state, removes late output, and records audit plus realtime events.
- Resolved: a mixed landscape-silent/portrait-audio timeline with 2x/0.5x speeds produces a correctly sized, timed, audible encoded artifact in automated integration coverage.
- Resolved: export preset now owns the canonical aspect ratio across the editor, stale drafts, tasks, and encoded output; contradictory UI combinations are removed.
- Resolved: invalid speed and trim ranges outside the real source duration are rejected before encoding with recoverable guidance.
- Remaining: variable-frame-rate input, non-zero track starts, long industrial-camera timelines, damaged/offset audio, and physical-device output/share/cancellation QA need acceptance evidence.
- Remaining: 9:16 is deterministic center crop. AI player/shuttle-aware reframing, confidence handling, and manual reframing controls are not implemented.

## 2026-08-04 · Replay Deletion Debt Update

- Resolved: Replay local deletion now requires explicit confirmation and exposes the full local impact before execution.
- Resolved: source, derived, and export files plus local timelines, AI jobs, uploads, and exports are removed together; App and Media stores cannot rehydrate a ghost asset.
- Resolved: deletion produces audit/realtime records, and the remaining Capture closure Sendable warnings are removed.
- Remaining: cloud/object-storage deletion is not implemented and must remain separate from local deletion until an authorized, idempotent, audited backend contract exists.
- Remaining: physical iPhone evidence is needed for disk-space recovery, relaunch persistence, active upload/AI/export deletion, and late-callback reconciliation.

## 2026-08-04 · Replay Deletion Concurrency Debt Update

- Resolved: active AI/upload/export execution is owned and cancelled as part of local asset deletion.
- Resolved: late local progress/completion callbacks and remote AI refresh cannot recreate deleted local work.
- Remaining: cancelling a client Task cannot guarantee termination after a multipart upload or cloud AI job has already been accepted by the server.
- Remaining: Node needs authenticated user-level abort/reconcile endpoints plus object-storage/job cleanup evidence before remote deletion can be called complete.

## 2026-08-04 · Replay Remote Termination Debt Update

- Resolved in source: multipart upload and cloud AI work now have authenticated owner-only, idempotent termination APIs with audit/event evidence.
- Resolved in source: AI cancellation propagates into active execution and terminal database writes cannot revive cancelled jobs.
- Resolved in source: iOS requests remote termination during local deletion and records partial network failure honestly while preserving cloud video.
- Remaining: the Node version is not deployed, so production API behavior and reverse-proxy routing are unverified.
- Remaining: remote partial failure is auditable but has no dedicated user-facing retry/reconciliation control yet.
- Remaining: physical iPhone storage recovery, relaunch persistence, weak-network deletion, and real in-flight upload/AI cancellation need accepted evidence.

## 2026-08-05 · Replay Reconciliation Debt Update

- Resolved: partial remote termination is a structured persisted task rather than an audit-only dead end.
- Resolved: retry is selective and does not repeat server-confirmed upload/AI operations.
- Resolved: users can discover and retry recovery work from Replay and the synchronization center without exposing cloud-video deletion.
- Remaining: automatic backoff/background retry is intentionally not claimed; current recovery is visible and user-triggered.
- Remaining: production deployment and physical iPhone weak-network/relaunch/storage evidence are still required.
