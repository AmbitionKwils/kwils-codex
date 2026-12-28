# Regression Test Report

Date: 2026-06-20

## Commands
- Website: `npm run verify:opening` passed.
- Website: `npm run verify:gate` passed.
- Website: `npm run typecheck` passed.
- Website: `npm run build` passed.
- Admin: `npm run typecheck` passed in `apps/admin`.
- Admin: `npm run build` passed in `apps/admin`.
- iOS: `xcodebuild test -project ios/KwilsApp/Kwils.xcodeproj -scheme Kwils -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath /tmp/kwils-xcode-derived CODE_SIGNING_ALLOWED=NO` passed, 35 tests.
- API: `npm run typecheck` passed in `server`.
- API: `npm test` passed in `server`, 44 tests.
- API: `npm run build` passed in `server`.
- iOS: `xcodebuild -project ios/KwilsApp/Kwils.xcodeproj -scheme Kwils -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/kwils-xcode-derived CODE_SIGNING_ALLOWED=NO build` passed.
- iOS real device: `xcodebuild -project ios/KwilsApp/Kwils.xcodeproj -scheme Kwils -destination 'platform=iOS,id=<device-udid-redacted>' -derivedDataPath /tmp/kwils-xcode-derived-device -allowProvisioningUpdates build` passed on device `Kwils`.
- iOS real device: `xcrun devicectl device install app --device <device-uuid-redacted> .../Kwils.app` installed `com.kwils.app` version `0.1.0` build `1`.
- iOS real device: `xcrun devicectl device process launch --device <device-uuid-redacted> com.kwils.app` launched successfully.
- iOS real device: `xcodebuild test -project ios/KwilsApp/Kwils.xcodeproj -scheme Kwils -destination 'platform=iOS,id=<device-udid-redacted>' -derivedDataPath /tmp/kwils-xcode-derived-device -allowProvisioningUpdates DEVELOPMENT_TEAM=QN4Q3ARGZT CODE_SIGN_STYLE=Automatic test` passed, 35 tests.
- API health probe: `/health` returned `status: ok`, `aiConfigured: true`, `model: deepseek-v4-flash`, `ossConfigured: false`.
- Real AI provider probe: `DeepSeekProvider.generateJSON` returned parseable JSON.

## Done
- Added `MediaStoreTests.testReleasePipelineIngestsRecordingMarkersAndQueuesStandardJobs`.
- Added Admin resource coverage/persistence tests for all RC Admin slugs.
- Existing AppStore tests pass after adapting one stale error case to current `APIError`.

## Mock
- Admin build validates mock resource rows.
- Simulator tests validate non-camera logic only.
- OSS cloud storage remains disabled in the current local env because the required `OSS_*` set is incomplete.

## Beta
- Cloud AI paths not fully executed in tests.
- Physical camera/mic permission UX still needs a human-operated device pass.

## Real API-ready
- Type/build/test commands validate contracts compile.
- Real DeepSeek provider connectivity is verified with a minimal JSON request.
- Admin generic resources persist through SQLite and can proxy backend resources when configured.

## Blocked
- Human-operated physical iPhone camera/mic QA not run end-to-end.
- Manual Admin browser role walkthrough was not run in this pass.
- Production OSS/storage activation and backend deployment target are not configured in this workspace.

## P0
- Human-operated iPhone Capture permission/record/save/replay acceptance.
- Configure production OSS/storage and deployment target, or keep external release strictly beta/local.

## P1
- Add Admin browser smoke when stable test accounts are confirmed.

## P2
- Add e2e smoke coverage.

## Next Version
- Device-farm/manual QA checklist automation.
