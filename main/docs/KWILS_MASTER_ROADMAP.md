# Kwils Master Roadmap

Updated: 2026-08-09

## 2026-08-09 Core Media Milestone

- Completed in software: Record opens directly into external-device discovery and selection; the phone emergency-camera entry and its fixed transition delay are removed.
- Completed in software: mobile API sessions now use bounded timeouts, connectivity waiting, cache revalidation, and one retry for safe reads after transient connection loss.
- Next evidence milestone: signed-in physical-device API smoke, weak-network reconnect/resume, and one real industrial/DJI/venue adapter recording through exact Replay handoff.
- Live streaming remains sequenced after recording reliability and Replay acceptance.
- Completed in software: Replay now performs one O(n) deduplicated bridge and one persistence write per incoming batch; the duplicate page-entry bridge was removed.

## Phase 1: Runnable Product

- Keep website, iOS app, server, and admin builds green.
- Preserve protected opening and beta gate checks.
- Ensure app core routes and admin routes are reachable without white screens.

## Phase 2: Core Media Loop

- Capture -> save -> Replay -> AI queue -> edit/export -> upload -> admin visibility.
- Resumable upload must survive interruption and validate file integrity.
- Replay should expose failed-task retry and clear processing state.
- Current release-critical path: prove the existing media loop on a real iPhone and in production-like admin/server conditions before adding another large surface.

## Phase 3: Admin Operations

- Replace read-only admin media views with operational actions.
- Done: real AI job retry/cancel from admin, admin health panel, recordings metadata, SSE admin banner, and foreground App job polling.
- Next: physical-device QA plus production health/SSE verification.

## Phase 4: AI Training Platform

- Dataset import, annotation task creation, training job creation, metrics, model versions, and model reports.
- Use mock runners only behind real job schemas until training infrastructure is connected.

## Phase 5: Product Polish

- Reduce template-like surfaces, improve dense admin tables, empty states, failure messages, and mobile-device flows.
- Remove stale branding or features that the user explicitly no longer wants surfaced.

## Phase 6: Commercial Readiness

- Pro membership, cloud storage accounting, venue cooperation views, device binding, and cost/report dashboards.
- Payment remains out of current RC until explicitly reintroduced.

## Phase 7: Production AI and Deployment

- Production object storage.
- Real provider failover.
- Model evaluation reports and release gates.
- Physical iPhone smoke testing plus weak-network upload testing.

## 2026-07-03 Roadmap Gate

Phase 1 automation is mostly green, but the product is not an external-beta release until Phase 2/3 evidence is real. The next roadmap milestone is "Evidence-backed Internal Beta": one real iPhone Field QA archive accepted, one production-env admin browser smoke archive accepted, and one Production Chain archive accepted. Until those three exist, later AI-training and commercial features remain roadmap work rather than release proof.

## 2026-07-25 iOS Product Surface Milestone

- Completed: persistent Capture recorder ownership, immediate entry feedback, retained preview configuration, and the first enterprise visual pass for Today/Capture.
- Next: measure tap-to-first-preview-frame on a physical iPhone, then extend the same visual system and interaction latency budget to Replay, Arena, and Profile.
- Release status remains unchanged: simulator automation and a device install do not replace accepted field Capture/upload evidence.

## 2026-08-01 Professional Capture Milestone

- Completed: capture-source kinds, transports, capabilities, a pluggable driver lifecycle, AVFoundation as the mobile fallback driver, and real Bonjour discovery for `_kwils-capture._tcp` gateways.
- Completed: professional devices now precede the phone fallback in Capture; Live is absent from the primary setup; `professional_camera` is reserved as a stable recording source.
- Next: implement and hardware-test the Kwils Edge Gateway adapter, then add the approved DJI SDK adapter for selected devices.
- Gate: industrial/DJI recording is not real until preview, start/stop, reconnect, file integrity, timecode, and Replay handoff pass physical-hardware QA.

## 2026-08-04 Replay Entry Milestone

- Completed: removed synchronous cover file I/O and JPEG decoding from SwiftUI rendering; covers now downsample off the main thread and reuse a bounded memory cache.
- Completed: Today opens the selected recording directly in Replay detail, while the library grid gives immediate progress feedback and prevents duplicate taps.
- Verified: 72/72 unit tests and the four focused recording/Replay UI flows pass on the simulator.
- Next: record physical-device tap-to-detail timings and continue the enterprise visual pass across Replay detail and editing surfaces.

## 2026-08-04 Replay Library Milestone

- Completed: replaced the engineering-style media dashboard with a Replay library built around a featured asset, status metrics, filters, search, asset rows, and secondary processing tools.
- Completed: asset detail now routes its visual hero into the real player, reports source/export state, forwards exporter progress, and exposes a real system share sheet only when an exported file exists.
- Verified: 72/72 unit tests and all 9 Replay/Capture UI scenarios pass on the simulator; first-viewport visual inspection shows no blank canvas, overlap, or clipped copy.
- Next: validate playback/edit/export/share with a real local recording on the paired iPhone and verify portrait/square export transforms before release claims.

## 2026-08-04 Social Export Milestone

- Completed: per-clip source orientation normalization, target-size aspect-fill instructions, 30/60 fps profiles, and custom 9:16/1:1 video compositions.
- Completed: silent-source export, correct MP4/MOV extension selection, continuous writing progress, monotonic completion, and AVFoundation error diagnostics.
- Completed: cancellation now propagates from Replay UI through `MediaStore` to the active `AVAssetExportSession`, preserves cancelled state, removes late output, and records audit plus realtime events.
- Completed: export specifications now derive one canonical aspect ratio from the selected preset, including stale-draft normalization and preflight rejection for invalid or out-of-bounds trim ranges.
- Verified: synthetic footage passes real `AVAssetExportSession` square/portrait exports plus a mixed landscape-silent/portrait-audio timeline with 2x/0.5x speed; iOS unit coverage passes 81/81 and the two affected Replay UI routes pass 2/2.
- Next: physical iPhone QA with real camera footage, audio, edits, and system sharing; then add AI subject-aware vertical reframing as a separate pipeline.

## 2026-08-04 Replay Local Lifecycle Milestone

- Completed: Replay asset detail now provides an impact-aware destructive confirmation for local recording removal.
- Completed: source, derived, and export files plus local drafts, AI jobs, upload tasks, and export tasks are removed from the same media lifecycle; App and Media stores are both updated to prevent ghost rehydration.
- Completed: local deletion emits audit and realtime events, while an existing cloud copy is explicitly preserved.
- Verified: iOS unit coverage passes 82/82, the complete Replay UI suite passes 10/10, and build-for-testing is warning-free.
- Next: verify file-space recovery on a physical iPhone and design a separately authorized remote-delete/reconciliation contract before any cloud deletion is exposed.

## 2026-08-04 Replay Task-Lifecycle Milestone

- Completed: AI, upload, and export work now use cancellable execution handles owned by `MediaStore`; deleting an asset cancels every related active executor before state and files are removed.
- Completed: upload and AI completion paths re-check cancellation and asset existence after asynchronous boundaries, and remote job refresh ignores jobs whose local asset no longer exists.
- Verified: three deletion-race regressions pass, the complete iOS unit suite passes 84/84, Replay UI passes 10/10, and build-for-testing is warning-free.
- Next: add a user-authorized server abort/reconciliation contract for uploads and cloud AI jobs that may already have been accepted remotely.

## 2026-08-04 Replay Remote-Termination Milestone

- Completed in source: authenticated owner-only multipart abort and cloud AI cancel APIs with idempotency, terminal-state protection, audit records, and media events.
- Completed in iOS: cloud AI request IDs now match local job IDs; Replay deletion requests remote upload/AI termination, preserves cloud video, and records confirmed or partial-failure outcomes.
- Verified: Server typecheck, production build, and 98/98 tests pass; iOS unit tests pass 86/86; Replay UI passes 10/10; Swift compiler warnings are zero.
- Deployment boundary: the Node changes were not deployed in this iteration, so production remote termination remains pending server rollout and authenticated online smoke testing.
- Next: install the verified iOS build, manually validate Replay deletion on the paired iPhone, then deploy the reviewed Node version only after explicit approval.

## 2026-08-05 Replay Reconciliation Milestone

- Completed: remote termination outcomes are stored as structured, restart-safe recovery tasks with pending upload IDs, pending AI job IDs, confirmed counts, attempts, and user-facing state.
- Completed: retries send only unconfirmed operations; a successful upload abort is not repeated when a later AI cancellation needs recovery.
- Completed: Replay shows an exception-only recovery banner and the synchronization center provides progress, cloud-copy boundaries, and a retry action.
- Verified: iOS unit tests pass 86/86, Replay/Capture UI tests pass 11/11, and Swift compiler warnings are zero.
- Next: install and launch the build on the paired iPhone, then perform physical weak-network/relaunch/storage-recovery acceptance.

## 2026-08-05 Professional Capture Control Milestone

- Completed in iOS source: Bonjour TXT contract parsing, protocol/version handshake, optional pairing, Keychain token storage, camera and preview selection, recording create/start/pause/resume/stop, finalized-manifest polling, authenticated download, and exact Replay handoff.
- Completed in product UI: a professional capture workspace with explicit connection, readiness, recording, finalization, completion, unsupported, and recovery states. The phone remains the clearly labeled emergency fallback recorder.
- Verified: the full iOS simulator suite passes 105/105, including seven Edge Gateway client/integrity tests and a deterministic DEBUG-only professional-capture UI flow. The local reference gateway passes 5/5 HTTP lifecycle tests plus typecheck/build. Ready and recording screenshots were visually checked on iPhone 17 Pro with no blank canvas, overlap, or clipped copy.
- Boundary: the local reference gateway uses a simulated camera adapter; no industrial camera or DJI SDK was connected. Production readiness still requires a hardware adapter and physical acceptance; no Node/backend deployment was performed.
