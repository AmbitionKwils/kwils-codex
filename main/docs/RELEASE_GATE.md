# Release Gate

Date: 2026-06-20

## Conclusion
修复指定 P0 后可发布

## Done
- Website protected opening/gate checks pass.
- Website typecheck/build pass.
- Admin typecheck/build pass.
- iOS tests pass.
- API typecheck, 44 tests, and build pass.
- iOS generic simulator build passes.
- iOS real-device build, install, launch, and XCTest pass on device `Kwils`.
- iOS Capture -> Replay media pipeline implemented.
- Admin RC visibility expanded across real Express resource routes, SQLite persistence, and Admin proxy routes.
- Minimal real DeepSeek provider probe passes.

## Mock
- Admin seeded data remains fallback only when backend/resource data is empty or unavailable.
- Local/mock AI stages remain available for offline and no-upload paths.

## Beta
- Cloud AI.
- Multi-angle.
- Player detail.
- Membership/storage operations without production operator data.

## Real API-ready
- Media sync/admin resources/server routes are wired for authenticated state visibility.
- DeepSeek text AI is configured and reachable from the local backend.
- Existing upload, storage, community, replay, and AI job contracts build and pass tests.

## Blocked
- Real payment is explicitly excluded from this RC scope.
- OSS cloud storage is not active in the current local env (`ossConfigured: false`).
- Formal AI model accuracy validation is not complete.
- Human-operated physical camera/mic acceptance is not complete.
- Production backend deployment target/secrets are not confirmed in this workspace.

## Required P0 Before External Release
- Human-operated physical iPhone Capture smoke: login, permission grant/deny, record, pause/resume, marker, finish, save, Replay open.
- Configure production OSS/storage and backend deployment target, or keep release strictly internal beta.

## P1
- Manual Admin browser role walkthrough.
- Cloud AI uploaded-video job with production storage enabled.

## P2
- Mini program RC.

## Next Version
- Real payment/billing, hardware capture, and formal AI model evaluation.
