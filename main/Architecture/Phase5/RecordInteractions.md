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
| Preflight | `kwils.capture.record` while ready | `CaptureCoordinator.startRecording` → `CapturePreflightService.evaluate` | Blocks on camera denied, no active slot, < 500 MB free, unhealthy session, existing active session, thermal critical. Microphone denied / audio input unavailable produces `.silentRecording(reason)` warning (non-blocking). Thermal serious = warning banner. | CODE + UT (`RecordInfrastructureTests`, `RecordPhase5CaptureTests`), not executed on Linux host |
| Permission request | First entry | `CameraRecorder.prepare` → `requestAccess(.video)` then `.audio` | Camera then microphone prompts; camera denial blocks, microphone denial continues into video-only silent capture. | CODE |
| Permission denied | Camera denied | recorder `.denied` → VM `.failed(.permissionDenied)`, `showOpenSettingsAction = true` | Banner + 打开设置 button (`openSystemSettings`). | CODE |
| Recover from Settings | Return to app | `willEnterForeground` → `CaptureEngine.activatePreview` → `prepare()` (from `.denied`) or live mic auth diff reconfigure (`CaptureAudioStatus.shouldReconfigureForAuthorizationChange`) | Re-checks camera/mic permission and attaches or detaches audio input automatically when idle. | CODE + UT (policy), NOT TESTED on device |
| Microphone denied / unavailable | Mic prompt denied or no audio input | `CameraRecorder.prepare` + `configure` + `CapturePreflightService.evaluate` + `RecordView` + `RecordingSessionManager` + `LocalMediaRepository` | **Implemented 2026-12-29 (M1 Batch 2)**: allows video-only silent recording (no audio input, `automaticallyConfiguresApplicationAudioSession = false`, silent-safe `mergeSegments` + ignores unrelated `AVAudioSession` interruptions in silent mode). Explicitly labeled everywhere: persistent top-bar `无声` badge (`kwils.capture.audio.silent`), settings row + system settings link, ready/start/save banners, saved clip title/tags/notes (`… · 无声`, `无声` tag), and `RecordingSessionManifest` (`audioMode`, `audioDegradationReason`). With-audio path unchanged. | CODE + UT (`CaptureSilentAudioPolicyTests`, `PreflightServiceTests`, `RecordPhase5CaptureTests`), not compiled/executed on Linux host; device verification D5 still required |
| Default 1080p60 & 30fps fallback | Camera configure / lens switch | `CaptureVideoFormatSelector.select` → `CameraRecorder.applyVideoFormatSelectionOnSessionQueue` → `RecordView` / `RecordingSessionManifest` | **Implemented 2026-12-29 (M1 Batch 2)**: targets 1920×1080 @ 60 FPS via `.inputPriority` + `activeFormat` + clamped `activeVideoMin/MaxFrameDuration` (with NTSC 59.94/29.97 tolerance, preferring 8-bit SDR unbinned stabilized formats); falls back safely to 1080p30 / closest resolution / `.hd1920x1080` preset without crashing, logs & persists `videoProfile` (`targetFPS`, `actualFPS`, `fallbackReason`), and surfaces fallback pill + settings reason in UI. | CODE + UT (`CaptureVideoFormatSelectorTests`, `RecordingSessionManagerTests`, `RecordPhase5CaptureTests`), not compiled/executed on Linux host; device verification D1/D2 still required |
| Start | `kwils.capture.record` | preflight → `RecordingSessionManager.createSession` → reserve segment → `startRecording` | Arena context validated first (`validateCaptureAccess`). | CODE; simulated lifecycle UI test exists |
| Pause / resume | `kwils.capture.pause` | stop current segment / start next segment | Each pause closes a `.mov` segment; resume opens a new one. | CODE; simulated UT + UI test |
| Stop | `kwils.capture.record` while recording/paused | `stopRecording` → merge segments (Passthrough) → `LocalMediaRepository.saveRecording` | 0-byte output rejected; analysis persistence failure only adds a note. | CODE; simulated UT |
| Segments | — | `RecordingSessionManager` manifests | Failed last segment keeps earlier ones; recovery on next entry marks stale sessions interrupted. | UT |
| Interruption (call, Siri, other camera app, system pressure) | `AVCaptureSessionWasInterrupted`, audio interruption | `safelyEndInterruptedCapture` → `finishInterruptedRecorder` | Ends and saves the current segment, state `INTERRUPTED`, tap to re-prepare. | CODE, NOT TESTED |
| Background / lock | `didEnterBackground` | same as interruption (no `UIBackgroundModes`) | Recording is ended on background by design. | CODE, NOT TESTED |
| Finalize race | system stops the movie output before the user does | `CameraRecorder.stopRecording` + `RecordViewModel.finishInterruptedRecorder` | **Fixed 2026-12-06** (was a P0 candidate): stop now decides by `currentSegmentURL` via `CameraRecorder.stopDisposition`. An in-flight segment is always awaited, because AVFoundation sends exactly one `didFinishRecordingTo` per `startRecording`, even when the OS ended it; `stopRecording()` is only sent if the output is still recording. `finalizeRecording` is guarded against running twice. The interruption path uses `RecordViewModel.interruptedRecorderAction`: recorder `.finalizing`, or `.ready` with a file already delivered, means save in progress instead of failure. | CODE + UT (decision functions, simulated finalize-once), compiled; not executed; device verification D3 still required |
| Landscape orientation (Scheme B) | hold iPhone landscape while UI stays portrait | `AVCaptureDevice.RotationCoordinator` → `CaptureOrientationController` → `CameraRecorder` / `RecordView` | **Implemented 2026-12-28 (M1 P0)**: replaced dead `UIDevice.current.orientation` lookup with iOS 17 `AVCaptureDevice.RotationCoordinator` KVO (`videoRotationAngleForHorizonLevelPreview` / `Capture`), session-scoped capture angle lock across pause/resume segments (`CaptureOrientationController`), unrotated `AVCaptureVideoDataOutput` + single-pass orientation for AI/snapshots, portrait-locked UI icon rotation, and orientation status pill (`横屏` / `竖屏` / `已锁定`). | CODE + UT (`CaptureOrientationControllerTests`, `RecordPhase5CaptureTests`), not compiled/executed on Linux host; device verification D4 still required |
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

## 6. Landscape recording on iPhone (Phase 4: FAIL → M1 P0 Scheme B implemented 2026-12-28, pending macOS build & D4 device verification)

Previous gap: Info.plist allows only portrait on iPhone with `UIRequiresFullScreen`. `CameraRecorder` previously read `UIDevice.current.orientation` without `beginGeneratingDeviceOrientationNotifications()`, never used `AVCaptureDevice.RotationCoordinator`, mutated `AVCaptureVideoDataOutput` connection rotation (causing double-rotation with `PerceptionFrameEncoder`), and did not lock capture orientation across pause/resume segments.

Approved decision (`KWILS_MASTER_DIRECTIVE.md` §5.2 & §9 #2): **Option B** (keep iPhone UI portrait-locked, drive capture/preview rotation via iOS 17 `AVCaptureDevice.RotationCoordinator`, rotate icons only, lock capture angle across recording segments).

Implemented in this pass (`feat/record-m1-hardening`, 2026-12-28, Record-only files, no `Info.plist`/`AppShell`/`project.pbxproj` change):

- `Core/Capture/CaptureDomain.swift` (`CaptureOrientationController`): pure `Sendable` state machine normalizing arbitrary/non-finite angles to `{0, 90, 180, 270}`, locking `effectiveCaptureAngle` across an entire recording session (including pause/resume so `mergeSegments` sees one consistent `preferredTransform`), unlocking on finish/cancel/failure to sync latest live angle, computing portrait-locked icon rotation (`controlRotationDegrees`) and preview-to-capture overlay orientation (`previewRelativeRotationAngle`) for back, front, and rotatable iPad layouts.
- `Features/CaptureService.swift` (`CameraRecorder`, `CameraPreview`): attaches `AVCaptureVideoPreviewLayer`, creates `AVCaptureDevice.RotationCoordinator(device:previewLayer:)` per active device with KVO on `videoRotationAngleForHorizonLevelPreview` and `videoRotationAngleForHorizonLevelCapture`, keeps `AVCaptureVideoDataOutput` at native `0°`/unmirrored (eliminating per-frame pixel-rotation overhead and double-rotation in `PerceptionFrameEncoder`), applies orientation once in `captureSnapshot()` / `captureCalibrationFrame()`, and locks/unlocks capture rotation around recording lifecycle.
- `Features/RecordView.swift` (`CaptureEngine`, `RecordViewModel`, `RecordView`): wires preview layer callback, passes `previewOverlayOrientation` to `CourtCalibrationOverlay` / `PlayerTrackingOverlay` / `PoseOverlayRenderer`, displays orientation pill (`竖屏`/`横屏`/`已锁定`) in top bar and settings sheet, and rotates compact control icons via `.rotationEffect`.
- Tests added in `KwilsTests/RecordInfrastructureTests.swift` (`CaptureOrientationControllerTests`) and `KwilsTests/RecordPhase5CaptureTests.swift` (`testSimulatedRecorderLocksLandscapeOrientationAcrossPauseResumeAndUnlocksAfterSave`).

Verification status: **CODE + UT (NOT EXECUTED)**. Developed on Linux host without Xcode/`swiftc`; static lexical/scope/honesty/forbidden-pattern checks passed on Linux, while `xcodebuild test` (macOS) and physical iPhone D4 validation remain required before marking `PASS`.

### M1 Record hardening gap matrix (audited 2026-12-28 against Master Directive §5.2 & §3.2)

| Capability | Status | Evidence / remaining gap |
|---|---|---|
| 横屏方向（方案 B） | 部分有 → **本次 M1 P0 代码已落地（待编译与 D4 真机验收）** | `Info-*.plist:59-64` 锁竖屏；本次已落地 `CaptureDomain.swift:138-288` (`CaptureOrientationController`)、`CaptureService.swift:480-571,1149-1346` (`RotationCoordinator` + 会话锁 + 预览/AI/快照方向一致)、`RecordView.swift:1373-1461,1501-1556,2119-2165,2272-2346` (图标旋转 + 叠加层方向 + 状态显示) 及单测；缺 macOS 编译/单测执行与真机 D4 验证 |
| 存储不足保护 | 部分有（**GAP**） | 仅有录前 500MB 预检（`CapturePreflightService.swift:35,43`）与系统停录兜底（`CaptureService.swift:1487-1499`）；缺录中周期监测、低存储预警、`minFreeDiskSpaceLimit`、以及安全停录提示“已保存到第 x 局 xx:xx” |
| 温度降级 / 安全停止 | 部分有（**GAP**） | 录前 `critical` 阻塞/`serious` 提示（`CapturePreflightService.swift:46-47`）、AI 推理降载（`FrameInferenceScheduler.swift:198-204`）、系统压力被动中断（`CaptureInterruptionHandler.swift:106-107`）；`RecordView.swift:1251-1297` 监听温度仅改文案，缺录中 `serious` 降帧率与 `critical` 主动安全停录 |
| 来电 / 锁屏 / 被杀恢复 | 部分有（**GAP**） | 中断监听（`CaptureInterruptionHandler.swift:26-95`）、finalize 竞态防重（`CaptureService.swift:165-177,623-641,1067-1096`；`RecordView.swift:1145-1222`）、manifest 异常标记（`RecordingSessionManager.swift:91-114`）；但被杀恢复未清理/抢救 `.writing` 分段也未自动合并入库供回放，且 D3/D7 未真机测 |
| 架机位引导 | 部分有（**GAP**） | 手动 4 点标定与透视变换已有（`CourtCalibration.swift:3-341`、`RecordView.swift:769-825,2332-2490`），`detectCourtOnce()`/`CourtBoxOverlay` 未接入 `RecordView`；缺实时引导框与距离/高度文案、自动吸附、标定后绿色场地线（现为半透明白线）、标定后才开 AI 的门禁 |
| 羽毛球录像参数 & 无声录制 | 部分有 → **本次 M1 第二批已落地无声录像标注 + 默认 1080p60/30 回退（待 macOS 编译与真机 D1/D2/D5 验收）** | 本次已落地 `CaptureDomain.swift` (`CaptureAudioStatus`, `CaptureRecordingMetadataBuilder`, `CaptureVideoFormatSelector`, `CaptureVideoProfileMetadata`, `CaptureStatusBannerBuilder`)、`CapturePreflightService.swift`（麦克风未授权/不可用降级为 `.silentRecording` 警告而非阻断）、`CaptureInterruptionHandler.swift`（无声模式忽略无关音频会话中断）、`CaptureService.swift`（无音频输入配置、1080p60 选型与 30fps/预设安全回退、无声分段合并优化）、`RecordingSessionManager.swift`（持久化 `audioMode`/`audioDegradationReason`/`videoProfile` 并向后兼容旧 manifest）、`RecordView.swift`（顶栏常驻 `无声` 标牌、回退提示、设置页说明与权限入口、成片标题/标签/备注标注）及单测；剩余未做：4K30/1080p120/240 慢动作切换、高快门与 50/60Hz 抗频闪、曝光锁接入 UI、比赛/训练模式切换 |

## 7. Device verification checklist (all NOT TESTED)

Run on a physical iPhone, Debug-Staging or Release build, AI flags as stated. Record evidence under `runs/field-qa/<date>/` (`scripts/device-field-qa.sh` creates the folder).

| ID | Scenario | Steps | Pass criteria | Result |
|---|---|---|---|---|
| D1 | 30 min continuous recording | Full battery, ≥ 10 GB free, AI off. Start, record 30 min, stop. Repeat with 60 min. | File saved; duration within ±1 s of on-screen timer; plays start→end with audio in sync; no "合并失败"; app not killed; thermal never `critical`; note battery drop and file size | NOT TESTED |
| D2 | AI-on dropped frames | Profile with Instruments (Animation Hitches + os_signpost + Thermal State). 10 min AI off, then 10 min with pose + court enabled, same scene. Compare movie frame count (`ffprobe -count_frames` or AVAsset frame count) against duration × configured FPS | AI-on recording loses 0 frames versus AI-off baseline; `FrameInferenceMetrics` shows inference frames dropped, never capture frames; any AI-caused capture drop = P0 | NOT TESTED |
| D3 | Interruptions | During recording: incoming call; lock screen; swipe to home; open Camera app via Control Center | Each ends in `INTERRUPTED` with the pre-interruption footage saved and playable; no double save, no "合并失败"; re-entry prepares camera again | NOT TESTED |
| D4 | Orientation | Record 10 s held portrait, 10 s held landscape-left, landscape-right | Saved files display upright in the replay player and Photos | NOT TESTED |
| D5 | Permissions | Fresh install: deny camera; then allow camera, deny mic (record & save silent clip); then allow mic in Settings and return | Camera denied shows clear banner + 打开设置; camera allowed + mic denied allows silent recording with persistent `无声` badge and clip/session metadata labeled `无声` (0 audio tracks); enabling mic in Settings restores with-audio capture without restarting the app | NOT TESTED |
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

1. Verify the finalize-race fix on device (D3), the Scheme B landscape orientation fix on device (D4: portrait, landscape-left, landscape-right, plus pause/resume merge), and the silent-recording + 1080p60 default / 30fps fallback changes on device (D1, D2, D5).
2. ~~Microphone-denied policy & default 1080p60~~ — decided in `KWILS_MASTER_DIRECTIVE.md` §9 #1 & §3.2 and implemented on `feat/record-silent-1080p60` (2026-12-29); pending macOS `xcodebuild test` and physical iPhone D1/D2/D5 validation.
3. ~~Landscape option~~ — Option B approved (`KWILS_MASTER_DIRECTIVE.md` §9 #2) and implemented on `feat/record-m1-hardening` (2026-12-28); pending macOS `xcodebuild test` and physical iPhone D4 validation.
4. Where professional devices / multi-camera live in the Record tab (Master Directive §5.2 #7 specifies bottom camera switcher strip).
5. Install an iOS Simulator runtime or provide a development provisioning profile on Mac so `xcodebuild test` can run (M0 gate).
