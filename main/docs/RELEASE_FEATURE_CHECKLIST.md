# Release Feature Checklist

Date: 2026-06-20

## Done
- Website protected checks and build pass.
- Admin typecheck/build pass.
- iOS simulator tests pass.
- Capture saved recording now appears in unified media/replay state.
- Live markers are preserved as replay timeline markers.
- Standard release AI jobs are auto-enqueued.
- Admin modules cover media, AI, community, venue, membership, storage, system, and release checks.
- Admin resource rows persist through the Express/SQLite backend and can be proxied by the Admin app.
- iOS physical-device build, install, launch, and XCTest pass.
- DeepSeek provider connectivity passes a minimal JSON probe.

## Mock
- Admin seed rows.
- Local AI candidate output when no real cloud input exists.

## Beta
- Cloud replay generation.
- Rally segmentation.
- Multi-angle reconstruction.
- Player detail.

## Real API-ready
- Media sync, upload, replay, AI job, and Admin resource visibility contracts are staged through existing API paths.

## Blocked
- Real payment is excluded from this RC.
- Production OSS/storage activation.
- Physical-device human camera/mic signoff.
- Production backend deployment target/secrets.

## P0
- Human-operated device QA for Capture permissions, recording, pause/resume, marker, save, replay open.
- Production backend env/secrets/storage review, or explicitly keep this RC internal beta.

## P1
- Manual Admin role walkthrough.
- Real upload + cloud AI retry flow with production storage enabled.

## P2
- Mini program release surface pass.

## Next Version
- Paid membership.
- Hardware control.
- Model accuracy claims.
