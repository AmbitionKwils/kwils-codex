# Kwils Release Gate

Updated: 2026-08-09

## 2026-08-09 iOS Recording Gate Update

- PASS (software): production API health responded over HTTPS; Debug and Release App configuration point at the production API base URL.
- PASS (software): 95/95 iOS unit tests passed, including mobile session policy and transient safe-read retry.
- PASS (focused UI): 3/3 Capture XCUITests passed for direct device selection, absence of phone emergency recording, and gateway start/pause/resume.
- PASS (visual): the external-device selector was inspected on the iPhone 17 Pro simulator with no visible clipping or overlap.
- OPEN (release evidence): no signed-in physical-iPhone network smoke, weak-network recovery, or real industrial/DJI/venue-camera recording was executed in this pass. Device install/testing was deferred by the operator.
- PASS (Replay software): deduplicated batch bridging, restart persistence, and exact Today/Replay routing are verified. Full iOS unit coverage is 96/96; focused Replay routing is 2/2. Physical-device large-library timing remains open.

## Current Gate

Internal beta can proceed after physical-device media QA and production health checks are verified. The AI job retry/cancel work, user-isolated App foreground SSE with polling fallback, real network-state upload policy, App resume guard, recording session metadata sync, iOS field-release QA diagnostics, admin health panel, and removed-assistant cleanup are implemented and locally verified.

- 2026-07-25 software verification: Node added Bearer-authenticated `GET /media/events` with server-side current-user filtering, while iOS added foreground stream lifecycle, sync-echo suppression, bounded reconnect, polling fallback, and `NWPathMonitor`-driven connectivity/upload policy. Verified iOS 48/48, Node 95/95, server typecheck/build. This does not prove production reverse-proxy behavior, multi-instance fan-out, APNs background delivery, or physical-device weak-network behavior; those remain release evidence requirements.

External beta still requires physical device QA and production storage verification.

## Required Evidence

- Website protected opening and beta gate checks pass.
- Server typecheck, tests, and build pass.
- Admin typecheck and build pass.
- Admin browser smoke passes for login, runtime config, release-check, and media dashboard fallback without exposing internal token/header markers in the DOM.
- Production/preproduction admin browser smoke is run with explicit runtime env only: `ADMIN_BROWSER_SMOKE_BASE_URL=https://... ADMIN_BROWSER_SMOKE_EMAIL=... ADMIN_BROWSER_SMOKE_PASSWORD=... npm run browser-smoke:production-env`. Missing env must remain BLOCKED; no production credential may be stored in the repo.
- iOS real-device capture smoke is manually verified.
- Production backend health and admin internal-token guard are verified without printing secrets.
- Object storage is configured or release notes clearly mark storage limits.
- `/admin/media/dashboard` QA Evidence Workbench is filled, copied from the redacted evidence text, and archived to the backend (`media_release_evidence`) without secrets, with the archive visible/reviewable in the dashboard history.

## Current Verified Evidence

- Professional Capture software control plane verified on 2026-08-05: iOS implements versioned Edge Gateway discovery/handshake, pairing with Keychain storage, camera and preview selection, record/pause/resume/stop, finalized-manifest polling, streaming size/SHA-256 verification, authenticated download, and exact Replay handoff. The local reference gateway implements the matching Bonjour, auth, signed file, Range, session, and manifest contract. iOS passes 105/105 and the gateway passes 5/5 plus typecheck/build. This remains software evidence: the reference adapter is simulated and no industrial camera, DJI SDK, physical file-integrity result, or hardware reconnect evidence exists yet, so the professional-camera release gate remains open.

- Explicit Capture mode loop verified on 2026-07-25: `比赛` / `训练` / `自由录制` are selected intentionally in both iOS Capture entry surfaces, frozen for the active recording, persisted through `Recording` and `MediaStore`, validated by Node `/media/sync`, and shown as readable labels in Admin recordings. Dead setup toggles and fixed `4K/60` claims were removed. Verification: iOS 46/46, Node 93/93, Admin 167/167, server/admin typecheck and production builds. This closes the source/software-mode gap but does not replace physical-iPhone camera, backgrounding, or weak-network evidence.
- Online Admin is currently **not safe for external access**: live verification on 2026-07-25 confirmed the deployed login accepts the development super-admin fixture and the deployed shell still contains removed old AI Agent/orb UI. Source-side fail-closed auth is implemented and locally verified, but not deployed because production auth values must be configured first. This is a P0 gate blocker.
- AI Provider fallback priority is persisted and verified in source(server 92/92; Provider contract 10/10), but the deployed Provider page is stale and does not show the current Node/mock status, Gateway smoke panel, or fallback-priority field.
- Admin AI Provider Gateway chat completion route + Admin proxy + UI smoke panel added on 2026-07-09 and extended with persisted fallback priority on 2026-07-25 (`.claude/reports/2026-07-09-ai-provider-gateway-report.md`). Lower `fallbackPriority` values are tried first after a default Provider failure; request-level `fallbackMode` can still disable fallback and explicit Provider requests remain pinned. Verified latest: server 92/92, Provider source contract 10/10, server/admin typecheck and build. Gate unchanged: this does not replace production auth deployment, physical-device Field QA, production browser smoke, Production Chain accepted evidence, or production KMS/Secret Manager.
- Admin AI Provider local encrypted Secret Store added on 2026-07-09 (`.claude/reports/2026-07-09-ai-provider-local-secret-store-report.md`): Node AI Provider routes can now store API keys as server-side local AES-GCM encrypted refs when `KWILS_AI_PROVIDER_SECRET_KEY` is configured, return only masked key metadata, and run a redacted OpenAI-compatible `/models` connection test from the server. Without that env key, Provider connection tests remain honestly blocked (`missing_api_key` / `kms_not_connected`). Verified: server 87/87, server typecheck/build, admin 159/159, admin typecheck/build, root `verify:opening`/`verify:gate`, and sensitive scan. Gate unchanged: this improves AI Provider operability but does not replace physical-device Field QA, production browser smoke, Production Chain accepted evidence, or production KMS/Secret Manager.
- Codex release-hygiene audit on 2026-07-03: removed stale `ios/KwilsApp/Kwils/Features/CaptureService.swift.bak` after confirming `Kwils.xcodeproj` references only `CaptureService.swift`. This closes a documentation/source-state contradiction and prevents stale backup code from polluting release scans. Verified fresh: `npm run verify:opening`, `npm run verify:gate`, root `npm run typecheck`, root `npm run build`, `cd apps/admin && npm test` (152/152), `cd apps/admin && npm run typecheck`, `cd apps/admin && npm run build`, `cd server && npm test` (82/82), `cd server && npm run typecheck`, `cd server && npm run build`, iOS `xcodebuild test` (45/45), and old assistant/old 3D source residue scan. Gate unchanged: NOT READY until real Field QA, production-env smoke, and Production Chain evidence are accepted.
- iOS Field QA Guided Evidence Wizard added on 2026-07-03 (`.claude/reports/2026-07-03-ios-field-qa-guided-evidence-wizard-report.md`): Media Workbench -> `现场 QA` now renders a 7-item evidence guide aligned with `device-field-qa.sh` and the admin release-cockpit definitions, and copies a redacted `Field QA Evidence Guide` for `evidence/field-release-qa-summary.txt`. The six screenshot items remain `BLOCKED` until files exist; the App never turns missing screenshots into PASS/READY. Verified: focused iOS tests 3/3. Gate unchanged: NOT READY until the real iPhone evidence folder is completed, archived, and accepted.
- Production Chain `SUMMARY.json` Import Hardening added on 2026-07-03 (`.claude/reports/2026-07-03-production-chain-summary-json-import-report.md`): `/admin/media/dashboard` now accepts generated `SUMMARY.json` in addition to `SUMMARY.md` for Production Chain Evidence. The parser only counts rows with `status: "PASS"` and non-empty evidence, keeps `MANUAL` / `BLOCKED` / missing evidence / malformed JSON as missing, enforces `environment=production-chain`, and redacts stream-key/signed-token shapes before display/archive. Verified: focused parser/UI tests 36/36, admin 152/152, typecheck, build, fallback/live-local browser smokes, protected opening/gate checks, and product-code removed-assistant/old-3D residue scan. Gate unchanged: NOT READY until a real logged-in iPhone production-chain run supplies all 8 evidence files, the summary is archived, and a reviewer accepts it.
- Production Chain Operator UI + Reviewer Handoff polish added on 2026-07-03 (`.claude/reports/2026-07-03-production-chain-operator-ui-report.md`): `/admin/media/dashboard` now shows the exact create/resume runner commands (`npm run production-chain:qa -- --operator "<operator-name>"` and `npm run production-chain:qa -- --resume runs/production-chain/<timestamp> --operator "<operator-name>"`), copy buttons that only copy placeholder strings, and the 8 required evidence file names from the shared Production Chain definitions. The panel explicitly states that summaries with `MANUAL` or `BLOCKED` items must be archived only as `BLOCKED`. The Release Reviewer Pack now includes the same runner commands and `docs/KWILS_PRODUCTION_CHAIN_QA.md` runbook in Markdown/JSON next actions. Verified: focused admin tests 38/38, admin 149/149, typecheck, build, fallback/live-local browser smokes, protected opening/gate checks, and product-code removed-assistant/old-3D residue scan. Gate unchanged: NOT READY until real evidence is supplied and accepted.
- Production Chain Real Runner added on 2026-07-03 (`.claude/reports/2026-07-02-production-chain-real-runner-report.md`): root command `npm run production-chain:qa -- --operator "<name>"` now creates `runs/production-chain/<timestamp>/SUMMARY.md` and `SUMMARY.json`, and `--resume <runDir>` regenerates them after operators add evidence files. It uses the exact 8 Production Chain ids expected by the admin parser, writes only redacted summaries, classifies items as PASS/MANUAL/BLOCKED, and keeps incomplete runs BLOCKED so they cannot become READY. Verified example: `runs/production-chain/2026-07-03T00-16-19-419Z/` (PASS=0, MANUAL=8, BLOCKED=0). Gate unchanged: NOT READY until a real logged-in iPhone run supplies all 8 evidence files, the summary is archived in `/admin/media/dashboard`, and a reviewer accepts it.
- Production Chain Evidence Wizard added on 2026-07-02 (`.claude/reports/2026-07-02-production-chain-evidence-wizard-report.md`): `/admin/media/dashboard` can now intake, validate, redact, and archive the 8 required production-chain proof items under fixed `environment=production-chain`, and `/admin/release-check` + the Release Reviewer Pack now surface that provenance. Missing or unrecognized chain evidence cannot be marked READY/READY_WITH_WARNINGS; accepted-but-BLOCKED remains a standing risk. Verified: focused tests 14/14, admin 143/143, typecheck, build, fallback/live-local browser smokes, production-env missing-config BLOCKED evidence, and protected opening/beta-gate guards. Gate unchanged: NOT READY, because no real logged-in iPhone production chain run has been supplied and accepted.
- Release Reviewer Evidence Pack added on 2026-07-02 (`.claude/reports/2026-07-02-release-reviewer-pack-report.md`): `/admin/release-check` can now export a redacted handoff pack (copy/download Markdown + download JSON) built by a pure, deterministic builder (`release-reviewer-pack.mjs`, 8 tests). Conclusion folds conservatively — any of {Field QA not fully accepted, Production Smoke not accepted-PASS, accepted gate missing, source-control warning} forces NOT_READY, and an accepted-but-BLOCKED Production Smoke archive remains a standing blocker (accepted ≠ production verified). The pack contains the 7-item Field QA table, both provenances, goal-progress percentages, ordered next human actions, a placeholders-only production-smoke command, and an explicit "evidence handoff, not release approval" disclaimer; the whole Markdown passes through `redactSecrets` as defense-in-depth. Client panel receives strings only (no env values in props/DOM); browser downloads via Blob, no new backend endpoint. Verified: admin 137/137 + typecheck + build, fallback/live-local smokes (assertions now require the panel + buttons in all three modes), verify:opening/gate, live clipboard-intercept content check (7 QA rows, placeholder command, zero secret shapes). Gate unchanged: NOT READY.
- Production Smoke cockpit tracking added on 2026-07-02 (`.claude/reports/2026-07-02-production-smoke-cockpit-tracking-report.md`): `/admin/release-check` now shows a dedicated "Production Smoke Evidence" provenance card — latest `environment=production-browser-smoke` archive mapped by a pure reducer (`production-smoke-provenance.mjs`, 7 tests) to unconfigured/missing/archived/accepted/rejected/needs_changes with conclusion/ready/blocker/warning counts, archive id, reviewer/decision time, and a persistent risk note when a BLOCKED-conclusion archive gets accepted (accepted ≠ production verified). Strictly separated from the `device-field-qa` and `runtime-readiness` provenances; explicitly not a gate input. Verified: admin 129/129 + typecheck + build, fallback/live-local browser smokes (release-check assertions now require the card in all three modes), verify:opening/gate, live browser walkthrough (honest unconfigured degradation, no token/header values in DOM). Gate unchanged: NOT READY — no real production URL/QA credential has been used, and the 7 Field QA items are still not accepted.
- Production browser-smoke evidence artifact + Admin import added on 2026-07-02: `browser-smoke:production-env` missing-env and non-HTTPS safety exits still return BLOCKED/exit 2, but now also write redacted `runs/admin-browser-smoke/<timestamp>/SUMMARY.md` and `SUMMARY.json` with `environment: production-browser-smoke`. Fallback/live-local evidence explicitly uses non-production environments. `/admin/media/dashboard` can now import `SUMMARY.md` / `SUMMARY.json` into the existing release-evidence archive with fixed `environment: production-browser-smoke`; the parser forces BLOCKED for fallback/live-local, non-PASS, or any summary with failed/blocked pages. Verified: helper tests 4/4, import tests 6/6, media smoke 27/27, admin 122/122, typecheck, build, fallback browser-smoke, and root `verify:opening`/`verify:gate` pass. Release Cockpit production-smoke archive/review tracking is now covered by the dedicated Production Smoke Evidence card above; no real production URL/QA credential was used, so production readiness remains unverified.
- Goal Progress visibility added on 2026-07-02: `/admin/dashboard` shows a total progress card and `/admin/release-check` shows the full progress/action panel, backed by `apps/admin/lib/admin/goal-progress.ts` and [KWILS_GOAL_PROGRESS.md](KWILS_GOAL_PROGRESS.md). Actions now expose owner/evidence/link/command and a safe copy button for placeholder commands. Verified: admin 111/111, typecheck, build, and root `verify:opening`/`verify:gate` pass. This is informational operator guidance only; it does not move the release gate and does not replace accepted evidence or RC row status.
- Release Operator Cockpit added on 2026-07-02 (`.claude/reports/2026-07-02-fable5-production-release-cockpit-report.md`): `/admin/release-check` now aggregates, read-only, everything a release operator needs — overall READY/READY_WITH_WARNINGS/NOT READY (mapped from the existing RC Overall, gate authority unchanged), remaining blockers, per-item status for the 7 real-device Field QA evidence items (missing/manual_pending_review/accepted/rejected/blocked with capture + acceptance guidance per item, derived from the latest `device-field-qa` archive + its review decision), production-smoke runtime-env presence (booleans only, never values), source-control baseline state (fs probe, links FIRST_BASELINE_COMMIT_MANIFEST, never commits), and backend/gate connectivity. Field QA intake is now strict: pasted SUMMARY.md/SUMMARY.json is parsed per item and a pure, unit-tested gate (16 tests) forbids READY/READY_WITH_WARNINGS conclusions while any of the 7 items is missing/unrecognized — only honest BLOCKED archiving is allowed; the archive→review→accepted flow remains the sole release authority. Verified: admin typecheck + 108/108 + build, server typecheck + 82/82 + build, both browser smokes (with new cockpit assertions), verify:opening/gate, live browser walkthrough (cockpit rendering + honest degradation + intake gate behavior), residue/secret scans classified clean. Gate unchanged: NOT READY pending the 7 manual evidence items + production URL/QA credentials.
- Release-closure hardening on 2026-07-02 (`.claude/tasks/2026-07-02-fable5-hardest-release-closure-task.md`, report at `.claude/reports/2026-07-02-fable5-hardest-release-closure-report.md`): the player PiP dead button is resolved via honest disable (`画中画 · 暂未开放`, non-interactive; real-PiP requirements documented — AVPlayerLayer handoff + `AVAudioSession .playback` + `UIBackgroundModes=audio`, device-only verification); demo-simulator upload completions are now visibly distinct from real cloud uploads in both the workbench badge (`演示上传 · 未入云`) and sync center (`已完成 · 演示未入云`), keyed on real `remoteID`; admin recordings shows a `云端视频` column (id prefix / `未入云`) for Field QA cross-verification, asserted by fallback browser smoke; and the accepted-evidence blocker copy + QA checklist + Field QA import panel now enumerate the exact 7 manual evidence items and the full path to acceptance, so NOT READY always names the next human step. Verified: admin typecheck + 92/92 + build + fallback/live-local smokes, server typecheck + 82/82, iOS `xcodebuild test` 42/42 TEST SUCCEEDED, verify:opening/gate, residue scans clean in product code. Gate unchanged: NOT READY pending 7 manual field-evidence items + production URL/QA credentials.
- Closed-loop re-audit on 2026-07-02 (`.claude/tasks/2026-07-02-release-ready-closed-loop-task.md`, report at `.claude/reports/2026-07-02-release-ready-closed-loop-report.md`): re-ran `verify:opening`, `verify:gate`, `apps/admin` typecheck/86 tests/build/both browser smokes, and `server` typecheck/82 tests/build fresh — all pass, matching the entries below. Re-ran both required residue scans (old-name patterns; misleading-relay/demo-copy patterns) across `apps/admin server/src server/tests ios .github` — zero real violations. Audited the admin↔Node contract line by line (routes, `x-admin-token` header, env var names) — no mismatch. Re-verified `browser-smoke:production-env`'s 3 safety gates live (missing URL/credentials/non-HTTPS all exit `2` before any browser launch, no real prod URL was tested). Re-ran `device-field-qa.sh` live against the real paired iPhone: detection/build/install/launch PASS, UDID redaction and `--resume` both confirmed working live. During this pass a real evidence-safety gap was found and fixed: install/launch `devicectl --json-output` were writing raw (unredacted) JSON before Codex's fix routed them through a temp file + redaction step first, and Claude additionally hardened the exit trap to also remove those raw temp files on interruption, not just on normal completion — re-verified live afterward (build/install/launch still PASS, no leftover raw temp JSON, `<device-udid-redacted>` confirmed in both persisted files). No other source fixes were needed. Gate stays NOT READY: still no real production URL/QA credentials and no completed manual field-QA evidence.
- `root`: `npm run typecheck` and `npm run build` passed on 2026-07-01; build re-ran `verify:opening` and `verify:gate` through `prebuild` before generating the static routes.
- `apps/admin`: production-env browser smoke entry added on 2026-07-02 (`npm run browser-smoke:production-env`). Safety preflight was verified: missing URL, missing credentials, and non-HTTPS URL exit `2` as BLOCKED before browser launch. It requires explicit runtime `ADMIN_BROWSER_SMOKE_BASE_URL`/email/password, redacts the password from failure output, forbids demo-data markers in production pages, and reuses the DOM secret/residue checks. No real production URL or credential was supplied in this run, so production admin readiness remains unverified and the release gate stays NOT READY.
- `apps/admin`: stale old-assistant Mavis page/API remnants were deleted on 2026-07-02 after they caused typecheck failures by importing already-removed `@/lib/mavis/*` modules. Verified: typecheck passed, 86/86 tests passed, production build passed, fallback browser smoke passed, live-local browser smoke passed, and admin Mavis residue scan is clean. Route output contains no `/admin/mavis` or `/api/admin/mavis`.
- `server`: typecheck passed, 82/82 tests passed, build passed on 2026-06-30.
- `apps/admin`: 86/86 tests passed, typecheck passed, production build passed on 2026-07-02; route output contains no removed assistant pages or APIs.
- `apps/admin`: browser smoke (fallback + configured/live-local) passed on 2026-07-02 across 8 pages — the 4 release pages plus `/admin/media/recordings`, `/admin/media/ai-jobs`, `/admin/media/failed-jobs`, `/admin/media/assets`. fallback asserts `演示数据(未连后端)`; live-local boots a local Node server (fake token + temp SQLite, no OSS/paid) and asserts the live path (`已成功连接 Node 后端`; media pages `实时数据` + empty-table copy), Live Relay blocked, accepted-evidence gate `missing`, RC Overall `不可发布`, and no token/JWT in DOM. `npm run browser-smoke:install` installs Chromium for CI, and `.github/workflows/release-checks.yml` (GitHub Actions, no secrets/deploy) runs guards + server + admin typecheck/test/build + both browser smokes on PR / push-main / manual dispatch. It proves local Node connectivity + automated checks only — not production env/OSS/SSE/real-device; passing CI is NOT a release-gate READY signal.
- `ios`: full simulator suite passed, 42/42 on 2026-07-01 (iPhone 17; `xcodebuild build` BUILD SUCCEEDED + `test` TEST SUCCEEDED); the app installs + launches (`com.kwils.app`) offline/local and renders honestly (local `本地录像` labeling, honest login/SSO/live-relay/AI/storage/payment copy, no `服务器待上线` user copy, no hardcoded token). This local smoke (`npm run ios:smoke`) now verifies genuine reachability + honesty, not just crash-avoidance: negative scan (no old-name/misleading-relay/secret patterns) + positive scan (honest local/Beta/login-required/offline strings must exist in source) + `xcodebuild build`+`test` + a 5-surface walk (today/replay/record+live-relay-entry/arena/profile) where each surface must both stay alive and emit a DEBUG-only render marker (via `os.Logger` + `simctl spawn log stream`); Profile's marker must show `detail=unauthenticated`. Screenshots remain for human review. Still simulator-only — real iPhone Capture/live/production chain remains unproven (P0). Release gate NOT READY.
- `ios` real-device Field QA runner added on 2026-07-01: `npm run ios:field-qa` (`ios/KwilsApp/scripts/device-field-qa.sh`, see [KWILS_FIELD_QA.md](KWILS_FIELD_QA.md)) detects a paired physical iPhone via `xcrun devicectl` (with a text-only `xctrace` fallback that always ends BLOCKED, since it cannot prove readiness), then builds/installs/launches on-device using only the project's existing Automatic signing (no invented credentials), writing a redacted evidence folder (`runs/field-qa/<timestamp>/SUMMARY.md`, git-ignored). The evidence trail is redacted before persistence, including full device UDIDs and backend-internal-token env-var names; existing generated local runs were scrubbed after audit. The runner supports `--resume runs/field-qa/<timestamp>` so manual screenshots/text can be added once and the same `SUMMARY.md` refreshed; empty files stay BLOCKED and non-empty files only become MANUAL. Verified live against a real paired iPhone across multiple runs — build succeeded every time; install/launch hit real, varying BLOCKED outcomes (untrusted dev-cert on first install, then transient Wi-Fi-tunnel disconnects), which the script surfaced honestly with concrete next human actions rather than hiding. Also verified the no-device path exits BLOCKED and skips build/install/launch, invalid `--resume` exits 2, and valid `--resume` preserves the evidence directory while refreshing the summary. It automates detection/build/install/launch only; camera permission, capture start/stop, live-relay login, upload visibility, and admin visibility remain human-produced evidence (BLOCKED until a non-empty file exists, MANUAL — never auto-PASS — once it does). Release gate remains NOT READY; this closes the "no executable path to real evidence" gap but does not itself constitute accepted field evidence.
- Admin media pages are wired to live Node data first and mock fallback second.
- AI job retry/cancel is wired end to end across Node route, admin API proxy, admin buttons, and audit logs.
- AI job retry/cancel buttons show loading state, success/failure notices, and an inline cancellation confirmation.
- App media workbench and AI task center now refresh `GET /media/jobs`, so admin retry/cancel state is visible in the app.
- App queue resume after `/media/jobs` merge skips non-runnable cloud video jobs without remote video context.
- Admin recordings now display real recording session metadata synced from the App through Node.
- App AI Jobs Center now starts foreground polling only while active jobs exist and stops on page leave.
- App Media Workbench now includes a `现场 QA` gate that reports blocked/warning/ready state and a copyable QA summary for the latest media asset.
- Admin media dashboard has a health panel that distinguishes live backend data, demo fallback, SSE readiness, and failed-job warnings.
- Admin media dashboard has an operable QA Evidence Workbench that remains blocked until all required real-device and production evidence is supplied; it requires non-empty evidence text, redacts internal token/API-key patterns, and labels localStorage as a local draft only.
- Release evidence now persists to a real backend archive: token-guarded `POST/GET /admin/media/release-evidence` + `GET /admin/media/release-evidence/:id`, a login-guarded admin proxy, server-side re-redaction before insert, and a dashboard history list with per-archive redacted detail. Covered by server (65/65) and admin (40/40) tests.
- Release evidence archives can be formally approved/signed off: token-guarded `PATCH /admin/media/release-evidence/:id/review` records reviewer/decision (pending/accepted/rejected/needs_changes)/note/timestamp with required-note-on-rejection validation and server-side re-redaction; the dashboard shows decision badges and an in-detail review form. This makes the archive an auditable accept/reject record — but is plumbing, not field evidence.
- Release approval is now a gate condition with an audit trail: every decision is appended to `media_release_evidence_reviews` (token-guarded `GET .../:id/reviews`), `GET /admin/media/release-evidence-gate` reports whether an `accepted` archive exists, and the preflight reducer adds a `release-evidence-accepted` blocker until it does. The dashboard renders an `accepted evidence required: found/missing` banner + an approval-history timeline. With the backend unconfigured the gate is honestly `missing`. Covered by server (70/70) and admin (50/50) tests. This enforces process, not field validity — an accepted archive still requires real evidence inside it.
- The system 发布检查 (`/admin/release-check`) page now shows the same `发布证据已审批通过(accepted)` gate item (`通过 · found(N)` / `阻塞 · missing`) at the top of the RC checklist, via the shared `releaseEvidenceGateItem` helper and server-side `getReleaseEvidenceGate()`. Unconfigured backend → honest blocked; nothing is hardcoded to pass.
- The release-check page-level conclusion is now controlled by the gate: `buildReleaseCheckSummary` folds the accepted-evidence gate + RC rows into one verdict. Gate missing/blocked → whole page `未通过 · 不可发布` with a `发布证据未被 accepted,RC 不可通过` blocker (never "全部通过"); gate found → verdict computed from rows (P0→blocked / P1→warn / else ready) with `acceptedCount`.
- Release Check per-item status/evidence is now real auditable persistence: token-guarded `GET/PATCH /admin/release-check/items[/:id]` + append-only `release_check_history` (`GET .../:id/history`), edited via a login-guarded `ReleaseCheckPanel`. The page conclusion now folds the real backend rows; backend unconfigured → honest demo-seed + 503 on save. Covered by server (78/78) and admin (65/65) tests.
- A Runtime/Env Readiness diagnostic panel at `/admin/media/config` surfaces, for non-technical admins, exactly which release-blocking config is missing (Node base/token, liveness, real release-check items, accepted evidence gate, SSE, OSS/storage) with READY/WARN/BLOCKED + fixes + a placeholder env template. It is diagnostic only — READY there reflects diagnostics, not production configuration, and does not move this release gate.
- Live Relay Readiness is now folded into Runtime Readiness and visible on `/admin/media/config`: it reports explicit RTMP host configuration, default-host risk, mounted ingest/restream/DVR hooks, storage config, and next steps without returning secrets or stream keys. If `PUBLIC_RTMP_HOST` is missing and the server uses the `api.kwils.cn` default, the diagnostic stays blocked because address signing is not proof of live SRS/RTMP availability.
- That panel can now produce a one-click redacted release-preflight evidence package (copy / download .md / .json) for sending to dev/ops/review: conclusion + blockers/warnings/unknowns + next steps + timestamp + entry path + placeholder env template, with defense-in-depth redaction. The artifact is explicitly labeled as not a production release approval; it does not move the gate.
- The Runtime Readiness evidence package can be archived in one click into the existing release-evidence loop (`归档预检证据` → existing `/api/admin/media/release-evidence` proxy; conclusion mapped READY/READY_WITH_WARNINGS/BLOCKED, ready only when READY, blockers/warnings from the snapshot, redacted markdown body). It enters the same archive → review → accepted-gate flow; archiving is honest (explicit `未归档` error when backend unconfigured) and still requires a reviewer `accepted` decision — it does not move the gate.
- The system 发布检查 page now displays Runtime Readiness evidence provenance from the latest `environment=runtime-readiness` archive: unconfigured/missing/pending/accepted/rejected/needs_changes, archive id, conclusion, blocker/warning counts, reviewer/time, plus links to `/admin/media/config` and `/admin/media/dashboard`. This is provenance-only; it does not double-count the gate, and an accepted `BLOCKED` archive remains visibly risky.
- The iOS live-center cloud relay button now gives accurate in-app blocking reasons: unauthenticated users are told to log in, backend/API failures show a failure reason, and only unknown outages show a generic service-unavailable fallback. This fixes a misleading App-side "服务器待上线" impression; it does not by itself prove production relay/storage readiness.
- iOS live relay availability is now an explicit, unit-tested state model (`LiveRelayState`: unauthenticated/backendUnavailable/relayUnavailable/requestFailed/configured/ready) mapped from real `APIError` causes, with `fetchLiveIngest()` returning a `Result` so the UI shows the true cause. The server `/live/ingest` contract is locked by a test (auth-distinguishable 401 vs 200, no server secret leaked). A `docs/ios-release-checklist.md` QA script covers not-logged-in / unconfigured / full production chain. This proves in-app honesty/state correctness — NOT a real device live chain, which stays a P0 blocker.
- Admin browser smoke now proves the critical admin pages render in Chromium in both unconfigured fallback and configured/live-local Node modes, and do not leak internal token/header markers in the DOM. It does not prove production backend behavior, live SSE through the deployed proxy, OSS/storage, or the real release-evidence archive/review data on a deployed env.

## Current Risks

- Real weak-network resumable upload behavior needs iPhone validation.
- Production deployment claims must be verified against actual server files and health checks after each handoff.
- Production SSE must be checked through the deployed reverse proxy; current bus is single-process and needs shared pub/sub for multi-instance deployment.
- Old assistant routes, UI entry points, and the old 3D command-center shell have been removed from the admin build.
- QA Evidence Workbench and its backend archive exist, but the actual evidence still must be produced from real iPhone and production checks before external beta claims; the gate does NOT flip to READY on archive plumbing alone.
- The archive loop activates in production only after `KWILS_API_BASE_URL` + `KWILS_ADMIN_INTERNAL_TOKEN` are configured server-side; an approval/sign-off step on top of the archive is not built yet.
- Cloud relay still needs a logged-in real user + production RTMP/SRS + storage verification; simulator validation cannot prove camera publishing or DVR-to-storage ingestion.
- Configured/live admin browser smoke now exists for a local Node backend (`browser-smoke:live-local`); a production-env browser smoke (real deployed Node + OSS/storage + SSE through the real proxy) remains to be run after production-safe env is available.
- Production-env browser smoke command now exists and is safety-gated, but it has not been run against a real deployed admin URL with authorized QA credentials.

---
## 2026-06-30 Gate Note · Admin Browser Smoke

- Gate remains NOT READY. Admin now has repeatable Chromium smoke coverage for `/admin/login`, `/admin/media/config`, `/admin/release-check`, and `/admin/media/dashboard` under honest unconfigured-backend fallback.
- The smoke caught and fixed a DOM exposure of the full internal-token env var name in fallback copy. Current rendered pages are checked for old assistant/old-3D markers and internal token/header/API-key-looking strings.
- Beta blockers unchanged: real iPhone capture/upload/AI evidence, production env configuration, production SSE/storage verification, and full logged-in live relay chain.

---
## 2026-06-30 Gate Note · iOS Live Relay App-Copy Fix

- Gate remains NOT READY. The App no longer mislabels unauthenticated live relay access as "服务器待上线"; it now routes the user to login and shows truthful failure reasons.
- Verified in simulator with 42/42 iOS tests and runtime UI walkthrough, but release still requires real iPhone capture/live-relay QA, production RTMP/SRS, OSS/storage verification, and production SSE checks.

---
## 2026-06-30 Gate Note · Live Relay Readiness Diagnostic

- Gate remains NOT READY. `/admin/media/config` now shows Live Relay Readiness and the runtime evidence package includes the `live-relay` check.
- The diagnostic only proves config explicitness and route mounting. It explicitly blocks the default `PUBLIC_RTMP_HOST=api.kwils.cn` fallback because `/live/ingest` returning a signed URL does not prove SRS/RTMP/DVR/storage is usable.
- Required release evidence is unchanged: a real logged-in iPhone must prove ingest → RTMP/SRS → DVR hook → storage/admin/App replay.

---
## 2026-06-29 Gate Note · Runtime Readiness Provenance On Release Check

- Gate remains NOT READY. `/admin/release-check` now shows whether Runtime Readiness evidence has been generated, archived, reviewed, accepted, rejected, or is unavailable because the backend is unconfigured.
- The provenance card links operators to `/admin/media/config` for generation/archive and `/admin/media/dashboard` for review. It is intentionally informational and does not make the release pass.
- Beta blockers unchanged: real iPhone capture/upload/AI QA, production env configuration, and production SSE/storage verification.

---
## 2026-06-29 Gate Note · Runtime Readiness Evidence Provenance On Release-Check

- Gate remains NOT READY. `/admin/release-check` now shows where the latest Runtime Readiness evidence came from and its review status (unconfigured/missing/archived/accepted/rejected/needs_changes), linking to generate/archive and review surfaces.
- This is provenance/traceability only — it does NOT add a new gate source or let the gate go READY; the accepted-evidence gate + RC rows remain authoritative, and an accepted-but-BLOCKED archive stays visibly risky.
- Beta blockers unchanged: real iPhone capture/upload/AI QA, production env configuration, and production SSE/storage verification.

---
## 2026-06-29 Gate Note · Runtime Readiness Evidence Into Archive Loop

- Gate remains NOT READY. Runtime Readiness evidence can now be archived directly into the release-evidence archive/review/accepted-gate loop via the existing same-origin proxy. Conclusion maps READY/READY_WITH_WARNINGS/BLOCKED; `ready` only when READY.
- Archiving is not approval: it still requires a reviewer `accepted` decision, and with no backend env it honestly errors (`未归档`) instead of faking success.
- Beta blockers unchanged: real iPhone capture/upload/AI QA, production env configuration, and production SSE/storage verification.

---
## 2026-06-28 Gate Note · Runtime/Env Readiness Diagnostic Entry

- Gate remains NOT READY. Added a productized runtime-readiness/preflight panel at `/admin/media/config` so admins can see why data is still demo and what to configure. It reports config as configured/missing only (no secret values, no real OSS connection) and is BLOCKED locally with no env.
- This improves operability/visibility; READY in the panel = diagnostics pass, which is explicitly NOT the same as production configured or releasable.
- Beta blockers unchanged: real iPhone capture/upload/AI QA, production env configuration, and production SSE/storage verification.

---
## 2026-06-28 Gate Note · Release-Check Items Now Real & Auditable

- Gate remains NOT READY. RC per-item state is now persisted to SQLite with an append-only audit history (`release_check_history`) and edited through token-guarded routes + login-guarded proxies; the page conclusion folds the real rows. With no backend env, items fall back to a clearly-labeled demo seed and saves fail honestly (503) — no fake persistence.
- This makes single RC items a real evidence source; it does not by itself satisfy field-evidence requirements.
- Beta blockers unchanged: real iPhone capture/upload/AI QA, production env configuration, and production SSE/storage verification.

---
## 2026-06-28 Gate Note · Release-Check Page Conclusion Compressed By Gate

- Gate remains NOT READY. The system 发布检查 page now produces a page-level verdict (`buildReleaseCheckSummary`) that the accepted-evidence gate can force to `未通过 · 不可发布`; with no accepted archive (and in local/unconfigured environments) the whole page is blocked and explicitly states 发布证据未被 accepted — it cannot read "全部通过".
- Per-row statuses are preserved so reviewers can still see which individual checks pass; the page conclusion is the authoritative release decision.
- Beta blockers unchanged: real iPhone capture/upload/AI QA, production env configuration, and production SSE/storage verification.

---
## 2026-06-28 Gate Note · Accepted-Evidence Gate On Release-Check Page

- Gate remains NOT READY. The system 发布检查 page now displays the `release-evidence-accepted` gate item consistently with the media console; with no accepted archive (and in local/unconfigured environments) it shows `阻塞 · missing`, never auto-pass.
- This is a visibility/consistency improvement for RC sign-off; it does not by itself satisfy any field-evidence requirement.
- Beta blockers unchanged: real iPhone capture/upload/AI QA, production env configuration, and production SSE/storage verification.

---
## 2026-06-28 Gate Note · Approval Wired Into Gate + Audit Trail

- Gate remains NOT READY. The release gate now requires a formally `accepted` release-evidence archive (preflight `release-evidence-accepted` blocker) and keeps an append-only review audit trail. With no accepted archive — and in local/unconfigured environments — the gate is correctly `missing`/blocked, never auto-READY.
- This enforces the approval *process* before a beta claim; it does not by itself satisfy any field-evidence requirement.
- Beta blockers unchanged: real iPhone capture/upload/AI QA, production env configuration, and production SSE/storage verification.

---
## 2026-06-28 Gate Note · Release Evidence Approval Workflow

- Gate remains NOT READY. Added an approval/sign-off workflow on top of the archive (reviewer + accept/reject/needs_changes decision + note + timestamp, token/login guarded, audited). This makes a release decision formal and traceable but does not by itself satisfy any field-evidence requirement.
- Beta blockers unchanged: real iPhone capture/upload/AI QA, production env configuration, and production SSE/storage verification.

---
## 2026-06-28 Gate Note · Release Evidence Archive Loop

- Gate remains NOT READY. Added real backend persistence/list/detail for release evidence with server-side re-redaction and token/login guards; this makes evidence reviewable and traceable but is not itself field evidence.
- Beta blockers unchanged: real iPhone capture/upload/AI QA, production env configuration, and production SSE/storage verification.

---
## 2026-06-21 Gate Note

- Fresh gate verification passed across `server`, `apps/admin`, and `ios`.
- Remaining beta blocker is hands-on iPhone capture/upload validation plus production server health verification after deployment.
- Real-time job push is still not a release gate; current behavior is safe pull-based refresh through page entry and pull-to-refresh.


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
- 后台 retry/cancel 后,App 可通过 `/media/jobs` 拉回当前用户 job 的最新状态。
- 后端按 AI job `updatedAt` 阻止旧 App sync 覆盖后台更新。
- 验证:该阶段 server typecheck/test/build 通过(48/48);admin typecheck/build 通过;iOS 全量测试通过(36/36)。

---
## 2026-06-20 · 真实录制会话元数据闭环
- App `/media/sync` → Node `media_assets` → Admin recordings 已打通真实录制规格、帧率、机位、采集模式、会话状态和失败原因。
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
## 媒体 / 上传 / 采集 发布 QA 清单(2026-06-21)

### 自动化(已接入,每次发布前必跑)
- [ ] `cd server && npm run typecheck && npm test && npm run build` — 含分片严格校验(BAD_PART_SIZE/BAD_TOTAL_PARTS/BAD_UPLOAD_SIZE/expectedPartLength)、/media/jobs、retry/cancel PATCH、SSE 事件总线。
- [ ] `cd apps/admin && npm test && npm run typecheck && npm run build` — 含 remote-map / 实时 reducer / 健康面板 / 媒体页 smoke(无旧助手·旧 3D 残留、recordings 不硬编码 1080p)。
- [ ] `xcodebuild test -project ios/KwilsApp/Kwils.xcodeproj -scheme Kwils -destination 'platform=iOS Simulator,name=iPhone 17'` — 含 MediaStore 同步元数据、retry/cancel 合并、JobStatusRefreshCoordinator 决策、现场发布 QA 诊断。
- [ ] 旧助手/旧品牌/旧 3D 入口残留扫描为空(中性词「旧 3D 指挥中心」除外)。

### 真机手动 QA(iPhone)
- [ ] 用 `npm run ios:field-qa`(见 [KWILS_FIELD_QA.md](KWILS_FIELD_QA.md))跑设备检测 + 构建/安装/启动自动化,并按输出的 `evidence/` 清单补齐 7 项人工证据(相机权限、开始/停止录像、直播中继登录、上传可见、admin 可见、现场 QA 摘要),再把 `SUMMARY.md` 归档进发布证据面板(`environment: device-field-qa`)。
- [ ] Capture Studio:多机位预检 → 录制 → 停止 → 资产入库;弱网下分片上传断点续传可恢复。
- [ ] 上传:Wi-Fi/蜂窝策略切换、暂停/续传、失败重试、配额超限明确提示(不假装成功)。
- [ ] AI 任务:本地任务离线可跑;云端任务需先上传;失败可重试。
- [ ] 现场 QA:媒体工作台打开「现场 QA」,确认未上传时阻断、云端 AI 未完成时警告、完成后可复制 ready 摘要。
- [ ] 后台 retry/cancel 后,App 进 AI 任务中心/下拉 → 状态同步;有活跃任务时自动轮询更新(JobStatusRefreshCoordinator)。

### 后台 QA(admin,需配 KWILS_API_BASE_URL + KWILS_ADMIN_INTERNAL_TOKEN)
- [ ] /admin/media/dashboard 健康面板:真实/演示、实时就绪、失败任务告警准确。
- [ ] /admin/media/ai-jobs、/failed-jobs:retry/cancel 真实回写 + loading/成功/失败/取消确认;实时横幅「N 条新状态更新·点击刷新」。
- [ ] 未配 env 时:LiveBadge「演示数据」+ 横幅「未连接实时事件流」,绝不假装真实/实时。
- [ ] recordings 显示真实分辨率/会话态(非固定 1080p)。

### 阻塞项 / 风险
- [ ] SSE 单实例内存广播:多副本部署需共享总线(Redis pub/sub),否则跨实例不可达。
- [ ] 生产环境确认 SSE 不被 CDN/反代缓冲(no-transform / X-Accel-Buffering: no)。
- [ ] 真实 token/密钥仅在部署平台配置,不入仓库。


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
## 2026-06-28 · Release Evidence Template

- Added a structured, copyable release-evidence template to `/admin/media/dashboard` under the production preflight panel.
- Required manual evidence: real iPhone capture/upload/AI/admin visibility, weak-network resumable upload, production Node health + token guard, production SSE proxy, storage/quota behavior, and iOS `现场 QA` summary.
- The template is intentionally `BLOCKED` until every required manual evidence item is marked pass; this prevents local automation from being mistaken for production readiness.
- Secret safety: template generation redacts internal token, `x-admin-token`, Bearer token, and common API-key patterns.
- Verification: `apps/admin` now passes 34/34 tests, typecheck, and production build.

---
## 2026-06-28 · Operable QA Evidence Workbench

- Upgraded `/admin/media/dashboard` from a read-only release-evidence template to an interactive QA Evidence Workbench.
- The workbench lets operators set each required item to pending/pass/warn/fail, enter evidence and optional owner, persist a local draft in browser `localStorage`, and copy redacted evidence text.
- Gate rule tightened: required items need both `PASS` and non-empty evidence text; status-only PASS does not make the release ready.
- Clipboard fallback is explicit: if browser copy is unavailable, the UI tells operators to manually copy the already-redacted text.
- Verification: `apps/admin` now passes 37/37 tests, typecheck, and production build.

---
## 2026-07-25 · iOS Capture Entry Gate

- Build-for-testing passes for the current iOS target.
- Unit coverage passes 70/70, including persisted in-app media notification behavior.
- The complete focused UI suite passes 5/5, including direct Capture entry, recording handoff, notification routing, AI activity, and upload recovery.
- The app can be built and installed on a connected development iPhone, but external-beta readiness is still blocked until real recording, upload, AI processing, and replay evidence is captured and accepted.

---
## 2026-08-01 · Professional Capture Gate

- [x] iOS app and tests compile with the unified capture-source model and Bonjour gateway discovery.
- [x] Unit coverage verifies industrial/venue/DJI integration policy and the stable professional recording source.
- [x] Focused UI coverage verifies save-to-Replay handoff, safe close, and interruption pause.
- [x] Capture distinguishes professional devices from the phone emergency fallback and omits the primary Live entry.
- [ ] A real Edge Gateway completes authenticated discovery and driver handshake.
- [ ] Physical industrial and DJI devices pass preview/start/stop/reconnect/file-integrity/Replay QA.
- [ ] External source identity is visible in Node/Admin audit records.

Status: **BLOCKED for professional hardware capture**. Discovery and driver boundaries are real; external-device recording is not yet implemented.

### 2026-08-03 Device Install Note

- [x] Signed Debug build produced and installed on the paired development iPhone.
- [x] Provisioning profile includes the target device and is within its validity period.
- [x] iPhone developer-app trust is confirmed and the installed build launches; the running process was verified through `devicectl`.
- [ ] Physical-device XCUITest automation is stable on the installed iOS/Xcode pair. The current iOS 27 Beta device drops the XCTest IDE channel when driven by Xcode 26.2.
- [ ] Physical Capture -> save -> Replay evidence is archived.

### 2026-08-04 Replay Responsiveness Gate

- [x] Recording covers perform no synchronous disk read or full-size decode during SwiftUI body evaluation.
- [x] Large cover images are downsampled off the main thread and covered by a unit regression.
- [x] Today opens the selected asset directly; focused UI automation verifies the exact recording title in Replay detail.
- [x] Recording entry, safe save/handoff, upload recovery, and direct Today routing pass 4/4 focused UI tests.
- [x] iOS unit suite passes 72/72.
- [ ] Physical-device tap-to-detail latency and real large-library scrolling are measured and archived.

Status remains **BLOCKED for external beta evidence** until the physical recording/Replay loop is manually accepted.

### 2026-08-04 Replay Library and Export Gate

- [x] Replay first viewport is a user-facing library with a featured asset, filters, search, truthful status, and no primary Field QA dashboard.
- [x] Asset detail opens the real player route instead of a dead preview surface.
- [x] Export state and progress are surfaced; system sharing is available only for an existing completed export file.
- [x] Missing local source and missing export output produce explicit blocking guidance.
- [x] iOS unit suite passes 72/72 and the complete Replay/Capture UI suite passes 9/9.
- [ ] A real iPhone local recording completes playback, edit, export, file validation, and share-sheet QA.
- [ ] Portrait and square exports pass visual transform/crop QA.

Status: **INTERNAL BUILD VERIFIED, PHYSICAL MEDIA EXPORT NOT YET ACCEPTED**.

### 2026-08-04 Social Export Gate

- [x] Export profiles map to explicit render sizes and frame rates.
- [x] Preferred source transforms are normalized for each timeline clip.
- [x] 1:1 and 9:16 use real video compositions and encoded artifacts report 1080x1080 and 1080x1920.
- [x] Silent video exports without an invalid empty audio track.
- [x] Export progress is monotonic and completes at 100%; MP4/MOV extensions match the actual container.
- [x] Replay exposes cancellation for active exports and propagates it to the active encoder.
- [x] Cancelled exports retain a cancelled state, remove late output, and emit audit plus realtime events.
- [x] A mixed landscape-silent/portrait-audio timeline with 2x/0.5x speed produces a correctly sized, timed, audible encoded artifact.
- [x] Export UI exposes one coherent specification; every preset maps to one canonical aspect ratio and stale drafts are normalized when queued.
- [x] Invalid, non-finite, zero-length, and out-of-source trim ranges are rejected before encoding with recoverable guidance.
- [x] iOS unit suite passes 81/81 and the two affected Replay UI routes pass 2/2; build-for-testing is warning-free.
- [ ] Real iPhone footage passes playback, edit, audio, all export ratios, output inspection, and share-sheet QA.
- [ ] Physical-device cancellation, partial-file cleanup, battery use, and thermal behavior are measured and archived.
- [ ] AI subject-aware vertical framing is implemented and evaluated; the current 9:16 output is center crop.

Status: **SIMULATOR EXPORT FOUNDATION PASSED, PHYSICAL MEDIA ACCEPTANCE PENDING**.

### 2026-08-04 Replay Local Deletion Gate

- [x] Destructive deletion is unavailable without a confirmation dialog.
- [x] Confirmation discloses local file size and dependent drafts, AI jobs, upload tasks, and export tasks.
- [x] Cancel leaves the asset intact; confirm removes the local record and returns to the Replay library.
- [x] Source, derived, and export files plus dependent local media records are cleaned and covered by a real-file unit test.
- [x] App recording state and MediaStore state are both removed, preventing ghost rehydration.
- [x] Audit and realtime events record the local deletion.
- [x] iOS unit suite passes 82/82, Replay UI suite passes 10/10, and build-for-testing is warning-free.
- [ ] Physical iPhone storage recovery, relaunch persistence, and active-task deletion behavior are accepted.
- [ ] Remote deletion is implemented behind a separately authorized and audited API. The current action intentionally preserves cloud copies.

Status: **LOCAL DELETION AUTOMATION PASSED, PHYSICAL STORAGE AND REMOTE LIFECYCLE PENDING**.

### 2026-08-04 Replay Deletion Race Gate

- [x] Deletion cancels owned AI, upload, and export execution tasks before removing state.
- [x] Upload initiation, part completion, upload completion, AI completion, and progress callbacks cannot write back after local asset removal.
- [x] Remote AI refresh cannot recreate a job linked to an absent local asset.
- [x] Three race regressions pass; iOS unit suite passes 84/84, Replay UI passes 10/10, and build-for-testing is warning-free.
- [ ] Server-side multipart upload and cloud AI abort/reconciliation are available for work already accepted remotely.

Status: **LOCAL TASK LIFECYCLE PASSED, REMOTE ABORT CONTRACT PENDING**.

### 2026-08-04 Replay Remote Termination Gate

- [x] Multipart upload abort is authenticated, owner-scoped, idempotent, audited, and rejects abort-after-complete.
- [x] Cloud AI cancel is authenticated, owner-scoped, idempotent, aborts active execution, and cannot be overwritten by late completion/failure.
- [x] Replay deletion correlates local/cloud job IDs and requests termination for active remote uploads and AI jobs.
- [x] Cloud recording copies remain preserved and are stated separately from task termination.
- [x] iOS records confirmed and partial-failure outcomes without claiming unverified remote success.
- [x] Server verification passes typecheck, build, and 98/98 tests; iOS passes 86/86 units and 10/10 Replay UI tests with zero Swift compiler warnings.
- [ ] The new Node version is approved and deployed to the production server.
- [ ] Authenticated production smoke proves upload abort, AI cancel, audit/event visibility, and retry behavior.
- [ ] A physical iPhone proves storage recovery, relaunch persistence, and deletion during real in-flight work.

Status: **SOURCE AND AUTOMATION PASSED, PRODUCTION DEPLOYMENT AND PHYSICAL ACCEPTANCE PENDING**.

### 2026-08-05 Replay Remote Reconciliation Gate

- [x] Partial remote termination survives app relaunch as structured state.
- [x] Confirmed upload/AI operations are removed from pending work immediately.
- [x] Retry submits only remaining operations and reaches a terminal completed state when the server confirms them.
- [x] Replay displays recovery only when action is needed; synchronization center exposes progress, attempts, retry, and cloud-copy preservation.
- [x] iOS unit suite passes 86/86 and Replay/Capture UI passes 11/11 with zero Swift compiler warnings.
- [x] Current signed build is installed on the paired iPhone; launch-only retry is available without rebuilding.
- [x] Replay lazy rendering and size-aware cover decoding pass 86/86 unit, 11/11 UI, and iPhone 17 Pro/16e simulator visual checks.
- [ ] The installed build is launched and its device process is confirmed while the iPhone remains unlocked.
- [ ] Physical iPhone weak-network, relaunch, retry, and disk-space evidence is accepted.
- [ ] Production Node deployment and authenticated online smoke are approved and completed.

Status: **CLIENT RECOVERY AUTOMATION PASSED, PHYSICAL AND PRODUCTION ACCEPTANCE PENDING**.
