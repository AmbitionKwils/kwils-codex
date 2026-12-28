# Kwils Product Vision

Updated: 2026-08-09

## 2026-08-09 Recording Device Direction

- Production Capture is external-device-first: the App discovers available Edge Gateways and lets the operator choose the detected industrial camera, DJI adapter, or venue camera.
- The iPhone emergency-recording product path is removed. Historical phone-originated records remain decodable, but the current recording entry does not initialize or open the iPhone camera.
- Network behavior must fail and recover quickly: safe reads receive one bounded retry, connectivity waits are explicit, and user-facing errors distinguish server timeout from missing configuration.
- Simulator evidence proves routing and state behavior only. Physical hardware, authenticated real-device networking, weak-network recovery, and long-recording transfer still require field evidence.
- Replay entry must remain responsive as a real library grows: legacy App recordings are bridged into the unified media domain in one deduplicated batch and persisted once, rather than rewriting the whole media state per recording.

Kwils is an AI sports video platform starting with badminton and designed to expand into more sports. The product should feel like a serious sports-tech system, not a demo: capture real play, organize replay, generate AI highlights, support training review, run a community arena, connect venues/devices, and give operators a professional admin console.

## 2026-07-03 Product Owner Note

Current priority is release evidence, not more showpiece UI. The strongest product slice is the media operations loop: iOS capture/replay state, Node media/AI job APIs, admin media operations, Field QA evidence, Production Smoke evidence, and Production Chain evidence. External beta should not be claimed until real iPhone field evidence, production browser smoke, and logged-in production-chain evidence are archived and accepted.

## Product Pillars

- Capture: reliable real-device recording, markers, multi-camera readiness, storage awareness, and automatic AI task creation.
- Replay: timeline review, highlight/rally tracks, AI edit entry points, export/share, retry for failed processing, and clear cloud/local states.
- Arena: a sports community with highlights, matches, training posts, venue activity, moderation, and report handling.
- Admin: SaaS-grade operations for users, media, AI jobs, exports, reports, venues, devices, storage, membership, and audit logs.
- AI Platform: court/player/shuttle/rally/highlight pipelines, model training, dataset/annotation management, metrics, model registry, and safe operator tooling.
- AI Operations: provider/model configuration should stay neutral, durable, auditable, and separate from removed experimental assistant shells unless a new product direction is explicitly approved.
- Business: Pro membership, cloud storage expansion, venue cooperation, device binding, coach/training services, and sponsor/event extensibility.

## Quality Bar

- Must be usable on real devices and backed by real services wherever a release claim is made.
- Mock paths are acceptable only when clearly labeled and behind stable service boundaries.
- Admin pages must support loading, empty, error, success, permission, and confirmation states.
- Every high-risk operation needs auditability and a reversible/safe workflow where possible.

## 2026-07-25 iOS Experience Direction

- The iOS first viewport now follows a precision-sports-equipment language: ceramic canvas, graphite hardware surfaces, restrained cyan status accents, compact geometry, and stable dimensions.
- Capture entry must acknowledge the tap immediately and reuse a prepared camera lifecycle; visual polish is not allowed to hide startup latency.
- This pass covers Today and Capture. Replay, Arena, and Profile still need the same consistency review before the whole app can be called enterprise-finished.

## 2026-08-01 Professional Capture Direction

- Production recording is designed around industrial cameras, DJI devices, and fixed venue cameras. The iPhone is the control console, preview, task handoff surface, and emergency fallback camera.
- Venue and industrial cameras should connect through a LAN Edge Gateway; DJI devices use an approved vendor SDK adapter or the gateway when direct control is unavailable.
- Discovery, connection state, recording ownership, source metadata, and failure recovery must stay explicit. A discovered gateway is not record-ready until its driver handshake succeeds.
- Live streaming remains after the reliable recording and Replay loop.

## 2026-08-04 Replay Responsiveness Direction

- Replay entry must acknowledge the selected recording immediately and open that exact asset, without an intermediate library refresh or list detour.
- Recording covers must never perform file reads or image decoding during SwiftUI body evaluation. Local and remote covers use an asynchronous, downsampled, bounded cache with a stable sport placeholder.
- Simulator automation proves routing and state integrity; physical-device tap-to-detail measurements remain required before claiming a device latency target.

## 2026-08-04 Replay Product Surface Direction

- Replay is a user library, not an engineering dashboard. The first viewport prioritizes the latest match, filters, searchable assets, truthful processing state, and a direct path into playback.
- Playback, edit, export, retry, and sharing must expose the real underlying state. Missing local source files and missing export outputs are blocking conditions, not silent no-ops.
- Operational QA, AI queues, and synchronization remain available as secondary tools without competing with the primary replay workflow.

## 2026-08-04 Social Export Foundation

- Every export preset must describe a real encoded artifact, not a label. Source orientation is normalized per clip and 16:9, 9:16, and 1:1 outputs use deterministic aspect-fill geometry.
- Silent industrial-camera footage is a valid source and must not fail because an empty audio track was added to the composition.
- Mixed-orientation timelines must preserve their ordered duration and usable audio while applying per-clip transforms and speed changes.
- Export preset is the single source of truth for encoded dimensions and aspect ratio; the UI must never allow a label that contradicts the generated artifact.
- Invalid or out-of-bounds clip ranges must fail before encoding with a recovery action that points the user back to trimming.
- Export is a controllable operation: cancellation must stop the active encoder, preserve an explicit cancelled state, remove partial output, and remain visible in audit and realtime event history.
- Center crop is the reliable baseline. Subject-aware player/shuttle framing remains a separate AI capability and must not be implied by the basic social presets.

## 2026-08-04 Replay Deletion Safety

- Deleting a recording is an explicit local-data operation, never an invisible swipe side effect. Replay must disclose the source file, drafts, AI work, uploads, and exports that will be removed before confirmation.
- Local and cloud lifecycles are separate. A local deletion must not imply that a remote copy was deleted; the confirmation copy and audit record must state that boundary.
- Confirmed local deletion removes the user-visible asset and its local dependent records together so a deleted recording cannot reappear as a ghost item after persistence reload.
- Deletion owns active-work cancellation: upload, AI, and export executors must stop accepting progress or completion after their recording is removed, and remote refresh must not recreate orphaned local work.

## 2026-08-04 Replay Remote Task Termination

- Local deletion and cloud-video deletion remain separate operations. Removing a Replay item preserves an existing cloud recording copy.
- Deleting an item with accepted work must request owner-authorized termination for active multipart uploads and cloud AI jobs, while local cleanup remains deterministic even if the network request fails.
- Remote termination is idempotent, auditable, and terminal-state aware. A cancelled job cannot be revived by a late completion callback.
- Partial failure is a first-class result: the client records exactly which remote requests were confirmed instead of presenting an unverified success state.

## 2026-08-05 Replay Remote Recovery

- A network failure after local deletion must create a durable recovery task, not a transient toast or an audit entry that users cannot act on.
- Recovery retries only the upload or AI work still awaiting server confirmation; previously confirmed operations are never restarted.
- Replay shows a compact attention signal only when recovery is needed, while the synchronization center owns detailed progress, retry, and cloud-copy-preservation messaging.

## 2026-08-05 Edge Gateway Control Direction

- The iPhone is the authenticated operator console for professional capture. Bonjour discovery is only an entry signal; readiness requires a compatible protocol handshake, pairing when required, a selected camera, and a usable preview.
- Pairing credentials stay in the device Keychain. Preview URLs must be short-lived or signed, and bearer credentials must never be advertised through Bonjour or forwarded across origins.
- A professional recording enters Replay only after the Edge Gateway returns a finalized manifest and the App completes the authenticated file download.
- Simulator automation may prove the software state machine and UI, but it must remain visibly simulated. Industrial-camera or DJI readiness requires physical preview, control, reconnect, file-integrity, timecode, and Replay-handoff evidence.
