# Record / Capture Phase 5 interaction audit

Scope: the Record tab as mounted by `AppShell` (`ReferenceCaptureView` → `RecordView` → `RecordViewModel` → `CaptureCoordinator` → `CameraRecorder`). `ProfessionalCaptureView` and `CaptureStudioView` have no call site in the app; they are reported, not counted as Record UI. Source snapshot: Codex outputs copy dated 2026-11-11, audited 2026-12-06 on the new Mac.

Evidence rules: `PASS` needs an executed test or a real-device run. `CODE` means the code path exists and has been read, with no runtime evidence on this machine. `GAP` means the behaviour is missing or wrong. `NOT TESTED` marks device items for the user to run manually.

## 1. Build and test status (new Mac, 2026-12-06)

| Item | Command / evidence | Result |
|---|---|---|
| Main app + tests compile | `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild -project Kwils.xcodeproj -scheme Kwils -destination 'generic/platform=iOS Simulator' -derivedDataPath <tmp> CODE_SIGNING_ALLOWED=NO build-for-testing` | exit 0, `TEST BUILD SUCCEEDED` (after fixing `RecordPhase5CaptureTests.swift:64`, an `await` inside an `XCTUnwrap` autoclosure that Xcode 27.2 rejects) |
| Community snapshot compiles | same command in `kwils-community/ios/KwilsApp` | exit 0 after restoring `Features/CaptureService.swift` (see §2) |
| Test registration | every `.swift` file under `Kwils/`, `KwilsTests/`, `KwilsUITests/` has a `PBXBuildFile` + Sources entry; `CommunityPhase5Tests.swift` was registered by the Community session | PASS |
| Tests executed | iOS Simulator: no simulator runtime installed. "My Mac (Designed for iPad)": rejected, `No profiles for 'com.kwils.app'` (and ad-hoc signing is not allowed for the iOS 27.2 SDK) | BLOCKED, 0 tests executed. Needs either an installed iOS Simulator runtime or a development provisioning profile (`-allowProvisioningUpdates` / Xcode account) |

Note: `KwilsTests` and `KwilsUITests` have no `DEVELOPMENT_TEAM` (project.yml sets it only on the app target). Running tests on a device or on My Mac will also need the team set on the test targets.

## 2. `Features/CaptureService.swift` in the community snapshot

- Main: file present, referenced 4× in `project.pbxproj`, builds.
- Community snapshot: file absent while `project.pbxproj` still references it. Nothing was renamed: `CameraRecorder` / `LocalVideoFiles` are defined nowhere else in the snapshot, yet 7 files use them (`RecordView`, `RecordingReviewSheet`, `ProfessionalCaptureView`, `CaptureSources`, `CaptureStudioView`, `AppStore`, `ReferenceCommunityView`). `CommunityInteractions.md` §build also records it missing from the source repository. Conclusion: the file was dropped from the snapshot, not moved.
- Decision: restore, not remove the reference (removing it would break 7 files). Restored from main; the snapshot's `Core/Capture`, `Core/Device` and `Core/AI` are byte-identical to main, so the main copy is the compatible one. The snapshot now builds.

## 3. Interaction audit

| Area | Control / trigger | Path | Behaviour | Status |
|---|---|---|---|---|
| Preflight | `kwils.capture.record` while ready | `CaptureCoordinator.startRecording` → `CapturePreflightService.evaluate` | Blocks on camera/mic denied, no active slot, < 500 MB free, unhealthy session, existing active session, thermal critical. Thermal serious = warning banner. | CODE; preflight logic UT (`RecordInfrastructureTests`) |
| Permission request | First entry | `CameraRecorder.prepare` → `requestAccess(.video)` then `.audio` | Camera then microphone prompts. | CODE |
| Permission denied | Either prompt denied | recorder `.denied` → VM `.failed(.permissionDenied)`, `showOpenSettingsAction = true` | Banner + 去设置 button (`openSystemSettings`). | CODE |
| Recover from Settings | Return to app | `willEnterForeground` → `CaptureEngine.activatePreview` → `prepare()` (allowed from `.denied`) | Re-checks permission and configures automatically. The 去设置 flag stays true until the next retry/start (cosmetic). | CODE, NOT TESTED on device |
| Microphone denied | Mic prompt denied | `prepare` + preflight both require audio | **GAP**: no silent-recording fallback. Conflicts with "手机镜头必须始终可直接录像". Product decision needed. |
| Start | `kwils.capture.record` | preflight → `RecordingSessionManager.createSession` → reserve segment → `startRecording` | Arena context validated first (`validateCaptureAccess`). | CODE; simulated lifecycle UI test exists |
| Pause / resume | `kwils.capture.pause` | stop current segment / start next segment | Each pause closes a `.mov` segment; resume opens a new one. | CODE; simulated UT + UI test |
| Stop | `kwils.capture.record` while recording/paused | `stopRecording` → merge segments (Passthrough) → `LocalMediaRepository.saveRecording` | 0-byte output rejected; analysis persistence failure only adds a note. | CODE; simulated UT |
| Segments | — | `RecordingSessionManager` manifests | Failed last segment keeps earlier ones; recovery on next entry marks stale sessions interrupted. | UT |
| Interruption (call, Siri, other camera app, system pressure) | `AVCaptureSessionWasInterrupted`, audio interruption | `safelyEndInterruptedCapture` → `finishInterruptedRecorder` | Ends and saves the current segment, state `INTERRUPTED`, tap to re-prepare. | CODE, NOT TESTED |
| Background / lock | `didEnterBackground` | same as interruption (no `UIBackgroundModes`) | Recording is ended on background by design. | CODE, NOT TESTED |
| Finalize race | system stops the movie output before the user does | `CameraRecorder.stopRecording` + `RecordViewModel.finishInterruptedRecorder` | **Fixed 2026-12-06** (was a P0 candidate): stop now decides by `currentSegmentURL` via `CameraRecorder.stopDisposition`. An in-flight segment is always awaited, because AVFoundation sends exactly one `didFinishRecordingTo` per `startRecording`, even when the OS ended it; `stopRecording()` is only sent if the output is still recording. `finalizeRecording` is guarded against running twice. The interruption path uses `RecordViewModel.interruptedRecorderAction`: recorder `.finalizing`, or `.ready` with a file already delivered, means save in progress instead of failure. | CODE + UT (decision functions, simulated finalize-once), compiled; not executed; device verification D3 still required |
| Storage running out mid-recording | disk fills | only preflight checks free space | **GAP**: no in-recording monitoring, `minFreeDiskSpaceLimit` / `maxRecordedDuration` unset, no specific "存储已满" message. The OS ends the file (`AVErrorRecordingSuccessfullyFinishedKey`), which is saved. |
| Thermal rising mid-recording | thermal notification | summary label only | No action unless the OS interrupts with system pressure (handled as interruption). |
| Leave page while recording | `kwils.capture.close` | `requestExit` | Blocked with banner until saved. Tab switch triggers `shutdown` → safe end. | CODE |
| Camera switch while recording | device selector | `selectSlot` | Refused with banner. | CODE |
| Snapshot | `kwils.capture.snapshot` | `captureSnapshot` | JPEG to app support. | simulated UT |
| AI drawer | `kwils.capture.ai.*` | `PerceptionCoordinator` (feature-flag gated) | AI off/unavailable states are explicit; shuttle model absent → "暂不可用". | UI test (simulated) |

## 4. Vision isolation (Phase 3 AI pipeline rule)

- Already compliant before this change: live pose uses `VisionPoseProvider`, shuttle uses `CoreMLShuttleDetectionProvider` (`Core/AI/PerceptionProviders.swift`), both behind `PerceptionCoordinator`; pose failure yields partial analysis (`PerceptionPipelineTests.testPoseFailureProducesPartialAnalysisWithoutCaptureDependency`). The Phase 3 doc calls the shuttle adapter `CoreMLShuttleProvider`; the existing name is kept to avoid an interface rename.
- Remaining Vision code in `CaptureService.swift` (court rectangle and human-rectangle one-shot assists) now sits behind `CourtRegionProviding` / `PersonRegionProviding` with `VisionCourtRegionProvider` / `VisionPersonRegionProvider` in `Core/AI/PerceptionProviders.swift`. `CaptureService.swift` no longer imports Vision. `CameraRecorder` public API is unchanged; providers are injectable with defaults.
- A provider error logs (`capture` category, no sensitive data) and returns "no assist". Capture state and the recording are untouched.
- Tests added in `RecordPhase5CaptureTests`: failing providers do not change state and a recording still finishes; observation → `CourtStatus` mapping; Vision court provider on a blank frame returns no region. Compiled; not executed (see §1).

## 5. CaptureContext routing

- Arena → `openArenaRoute(.record(context:))` (already). Today → now `open(.record(context:))` instead of calling `openContextualRecord` directly (`AppShell.swift`). Deep links stay limited to post/venue/match/session.
- Resolved by Arena (2026-12-06, user-authorised change in `AppShell.open(.record)`): a Today context with `source == .arena` and a `bookingId` previously could not pass venue validation (default `devicePreference = .automatic`, no `captureAccessReference`, nil token). `open(.record)` now calls `arenaCaptureFlow.prepareVenueCaptureRoute()` and continues via `openArenaRoute` (carrying `pendingAccessToken`); without a route it switches to Arena with a notice and never falls back to phone capture silently. Other contexts still use `openContextualRecord`. This was latent: today's booking card button (准备设备) opens Arena and does not start Record with the booking context.

## 6. Landscape recording on iPhone (Phase 4: FAIL)

Current: Info.plist allows only portrait on iPhone with `UIRequiresFullScreen`. `CameraRecorder` sets `videoRotationAngle` from `UIDevice.current.orientation`, but nothing calls `beginGeneratingDeviceOrientationNotifications`, so the value is likely `.unknown` → 90° (portrait). Holding the phone sideways probably records a portrait file with sideways content. Needs device confirmation (D4).

| Option | What changes | Cost / risk |
|---|---|---|
| A. Rotate the whole UI | Add landscape to iPhone Info.plist; force other tabs back to portrait via `supportedInterfaceOrientations` / `requestGeometryUpdate`; Record lays out in landscape | Touches protected App entry/shell and every screen's orientation; large layout pass of `RecordView` |
| **B. Portrait UI, rotating controls + RotationCoordinator (recommended)** | Keep UI locked to portrait like the system Camera app. Use `AVCaptureDevice.RotationCoordinator` (iOS 17) for `videoRotationAngleForHorizonLevelCapture` on the movie/data outputs and `…Preview` for the preview layer. Rotate only icons/labels. Lock the angle when a segment starts (a movie file cannot change orientation mid-file) | Record-only change; no Info.plist/shell change; Vision/perception orientation already reads `connection.videoRotationAngle` |

Reference (design only, Apple sample code license, no code copied): Apple AVCam sample's use of `AVCaptureDevice.RotationCoordinator`. Not implemented in this pass; requires device validation.

## 7. Device verification checklist (all NOT TESTED)

Run on a physical iPhone, Debug-Staging or Release build, AI flags as stated. Record evidence under `runs/field-qa/<date>/` (`scripts/device-field-qa.sh` creates the folder).

| ID | Scenario | Steps | Pass criteria | Result |
|---|---|---|---|---|
| D1 | 30 min continuous recording | Full battery, ≥ 10 GB free, AI off. Start, record 30 min, stop. Repeat with 60 min. | File saved; duration within ±1 s of on-screen timer; plays start→end with audio in sync; no "合并失败"; app not killed; thermal never `critical`; note battery drop and file size | NOT TESTED |
| D2 | AI-on dropped frames | Profile with Instruments (Animation Hitches + os_signpost + Thermal State). 10 min AI off, then 10 min with pose + court enabled, same scene. Compare movie frame count (`ffprobe -count_frames` or AVAsset frame count) against duration × configured FPS | AI-on recording loses 0 frames versus AI-off baseline; `FrameInferenceMetrics` shows inference frames dropped, never capture frames; any AI-caused capture drop = P0 | NOT TESTED |
| D3 | Interruptions | During recording: incoming call; lock screen; swipe to home; open Camera app via Control Center | Each ends in `INTERRUPTED` with the pre-interruption footage saved and playable; no double save, no "合并失败"; re-entry prepares camera again | NOT TESTED |
| D4 | Orientation | Record 10 s held portrait, 10 s held landscape-left, landscape-right | Saved files display upright in the replay player and Photos | NOT TESTED |
| D5 | Permissions | Fresh install: deny camera; then allow camera, deny mic; then fix in Settings | Clear banner + 去设置; after returning from Settings the camera prepares without restarting the app | NOT TESTED |
| D6 | Low storage | Fill device to < 500 MB free and try to start; then start with ~1 GB free and record until full | Start blocked with storage message; when disk fills mid-recording, footage up to that point is saved | NOT TESTED |
| D7 | Kill and recover | Force-quit during recording, relaunch, open Record | Banner reports recovered session; completed segments remain playable | NOT TESTED |
| D8 | Edge hardware handshake | On the same LAN as real Kwils Edge hardware: discover via Bonjour `_kwils._tcp`, pair, list cameras, start/stop a session, download manifest | Order discovered → protocol negotiated → capabilities → authenticated → ready; capabilities match the device; download passes size + SHA-256; clock offset/jitter recorded | NOT TESTED (no hardware) |

## 8. Edge: simulator-testable vs hardware-only

| Capability | Testable against simulators now | Requires real hardware |
|---|---|---|
| Bonjour descriptor parsing, control URL required | Yes (`EdgeGatewayTests`) | Actual mDNS discovery on venue LAN, local-network permission prompt |
| Pairing, token storage in Keychain, bearer auth | Yes (stubbed transport, `edge-gateway` TS service) | Real pairing-code flow, token expiry/rotation on device firmware |
| Protocol version / capability negotiation, auth ordering | Yes (`KwilsEdgeSimulator`, `Phase4ContractTests`) | Capabilities advertised by real firmware |
| Command retry idempotency, health state machine | Yes (simulator) | Real network loss, gateway reboot, power loss |
| Clock sync algorithm (offset, jitter, drift) | Yes, with synthetic latency | Measured offset/jitter on real network and camera clocks; multi-camera sync budget |
| Manifest finalize, size + SHA-256 verification | Yes | Large real files, partial downloads, storage on the gateway |
| Preview stream | No (mock throws "自动化环境不加载视频流") | Real preview URLs and latency |
| Record-tab UI for professional devices | No: `ProfessionalCaptureView` is not mounted | Needs a product decision on where it lives in Record, then device testing |

## 9. Open items for the user

1. Verify the finalize-race fix on device (D3).
2. Microphone-denied policy: allow silent recording or keep blocking.
3. Landscape: approve option B.
4. Where professional devices / multi-camera live in the Record tab.
5. Install an iOS Simulator runtime or provide a development provisioning profile so tests can run.
