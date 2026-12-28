# Kwils RC Project Audit

Date: 2026-06-20

## Scope
- Release surface: iOS App + Admin + API.
- Website: build safety only, with protected opening animation and private beta gate checks.
- Mini program: audited/documented only, not the core RC surface.

## Done
- Website root TypeScript scope narrowed so root typecheck/build validates the website app instead of sweeping Admin generated types.
- `npm run verify:opening`, `npm run verify:gate`, `npm run typecheck`, and `npm run build` pass for the website.
- iOS Capture save now bridges saved recordings into `MediaStore`.
- iOS saved live markers become replay timeline markers.
- iOS release pipeline queues `qualityScore`, `courtDetect`, `highlightLocal`, `rallySegment`, and `reelGenerate`.
- Replay detail now exposes one-tap AI queue, AI progress, retry/cancel visibility, highlight/rally timelines, player detail beta labels, template selection, draft save, and export/share action.
- Admin nav/resources now cover recordings, highlights, Arena posts, matches, reports, AI jobs, datasets, training jobs, models, venues, devices, membership, storage, system settings, and release checks.
- Admin resource actions now require confirmation and show success/failure feedback.
- Admin resource rows for every RC slug are backed by Express routes and SQLite persistence, with seeded fallback rows only when live data is absent.
- iOS real-device build, install, launch, and XCTest pass on device `Kwils`.
- Real DeepSeek provider connectivity is verified with a minimal JSON request.

## Mock
- Admin tables use seeded in-memory data when no backend URL is configured.
- Some iOS AI jobs can remain local/mock or queued without uploaded cloud video.
- AI training status is staged and not claimed as production accuracy.

## Beta
- Cloud AI provider tasks.
- Multi-angle reconstruction.
- Player detail identity binding.
- Membership/storage operational views.

## Real API-ready
- Website protected opening/gate checks.
- Admin generic resource route can read/write backend resources via `KWILS_API_BASE_URL`.
- iOS media sync can push asset/job state to `/media/sync`.
- Existing server auth/upload/storage/community/vision/replay routes remain available.
- DeepSeek text AI is configured and reachable from the local backend.

## Blocked
- Real payment provider is excluded from this RC by request.
- OSS cloud storage is not active in the current local env.
- Human-operated physical iPhone camera/microphone QA.
- Production backend deployment target/secrets approval.
- Production AI accuracy claims until dataset/model validation is complete.

## Priority
- P0: run human-operated physical iPhone Capture permissions/record/save/replay smoke before external release.
- P0: configure production OSS/storage and backend deployment target, or keep the release internal beta.
- P1: validate uploaded-video cloud AI job against production storage.
- P1: manual Admin role walkthrough with development-only accounts.
- P2: mini program RC pass.

## Next Version
- Real payment/membership billing.
- Production AI training metrics and model card publication.
- Hardware/multi-angle device QA.
