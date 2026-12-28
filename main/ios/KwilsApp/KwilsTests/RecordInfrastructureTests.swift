import Foundation
import XCTest
@testable import Kwils

final class RecordingSessionManagerTests: XCTestCase {
    func testRecoveryMarksStaleSessionInterruptedAndKeepsCompletedSegment() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = RecordingSessionManager(rootURL: root)
        let session = try await manager.createSession(primaryCameraId: "camera-1", cameraIds: ["camera-1"])
        let segmentURL = try await manager.reserveNextSegment(cameraId: "camera-1")
        try Data("valid-segment".utf8).write(to: segmentURL)
        try await manager.completeSegment(at: segmentURL, duration: 12, succeeded: true)
        try await manager.markFinishing()

        let relaunched = RecordingSessionManager(rootURL: root)
        let recovered = try await relaunched.recoverInterruptedSessions()
        let manifest = try await relaunched.loadManifest(sessionID: session.id)

        XCTAssertEqual(recovered.map(\.id), [session.id])
        XCTAssertEqual(manifest.status, .interrupted)
        XCTAssertEqual(manifest.localState, .available)
        XCTAssertEqual(manifest.segments.first?.status, .complete)
        XCTAssertEqual(manifest.segments.first?.cameraId, "camera-1")
        XCTAssertEqual(segmentURL.deletingLastPathComponent().lastPathComponent, "camera-primary")
        XCTAssertTrue(FileManager.default.fileExists(atPath: segmentURL.path))
    }

    func testFailedLastSegmentDoesNotDeleteCompletedEarlierSegment() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = RecordingSessionManager(rootURL: root)
        _ = try await manager.createSession(primaryCameraId: "camera-1", cameraIds: ["camera-1"])
        let first = try await manager.reserveNextSegment(cameraId: "camera-1")
        try Data("first-segment".utf8).write(to: first)
        try await manager.completeSegment(at: first, duration: 10, succeeded: true)
        let second = try await manager.reserveNextSegment(cameraId: "camera-1")
        try await manager.completeSegment(at: second, duration: 1, succeeded: false)

        let activeManifest = await manager.currentSession()
        let manifest = try XCTUnwrap(activeManifest)
        XCTAssertEqual(manifest.segments.map(\.status), [.complete, .failed])
        XCTAssertEqual(manifest.localState, .available)
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.path))
    }

    func testSafelyExportedInterruptedSessionRetainsInterruptedStatus() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = RecordingSessionManager(rootURL: root)
        _ = try await manager.createSession(primaryCameraId: "camera-1", cameraIds: ["camera-1"])
        let segment = try await manager.reserveNextSegment(cameraId: "camera-1")
        try Data("recoverable".utf8).write(to: segment)
        try await manager.completeSegment(at: segment, duration: 4, succeeded: true)
        try await manager.noteInterruption()
        try await manager.markFinishing()
        let export = try await manager.exportURL()
        try Data("playback".utf8).write(to: export)
        let manifest = try await manager.markSaved(playbackURL: export, duration: 4, highlights: [])

        XCTAssertEqual(manifest.status, .interrupted)
        XCTAssertEqual(manifest.localState, .available)
        XCTAssertEqual(manifest.playbackURL, export)
    }

    func testZeroByteExportCannotBeMarkedSaved() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = RecordingSessionManager(rootURL: root)
        _ = try await manager.createSession(primaryCameraId: "camera-1", cameraIds: ["camera-1"])
        let export = try await manager.exportURL()
        _ = FileManager.default.createFile(atPath: export.path, contents: Data())

        do {
            _ = try await manager.markSaved(playbackURL: export, duration: 1, highlights: [])
            XCTFail("A zero-byte export must not be reported as saved")
        } catch RecordingSessionManager.SessionError.invalidPlaybackFile(let url) {
            XCTAssertEqual(url, export)
        }
    }

    func testCreateSessionPersistsSilentAudioMetadataAndVideoProfile() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = RecordingSessionManager(rootURL: root)
        let profile = CaptureVideoProfileMetadata(
            width: 1920,
            height: 1080,
            targetFPS: 60,
            actualFPS: 30,
            fallbackReason: .deviceDoesNotSupport60FPS
        )
        let session = try await manager.createSession(
            primaryCameraId: "camera-1",
            cameraIds: ["camera-1"],
            audioMode: .silent,
            audioDegradationReason: .permissionDenied,
            videoProfile: profile
        )

        let reloaded = RecordingSessionManager(rootURL: root)
        let manifest = try await reloaded.loadManifest(sessionID: session.id)
        XCTAssertEqual(manifest.audioMode, .silent)
        XCTAssertEqual(manifest.effectiveAudioMode, .silent)
        XCTAssertTrue(manifest.isSilentRecording)
        XCTAssertEqual(manifest.audioDegradationReason, .permissionDenied)
        XCTAssertEqual(manifest.videoProfile, profile)
    }

    func testLegacyManifestWithoutAudioOrVideoProfileDefaultsToWithAudio() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let sessionID = UUID()
        let sessionDir = root.appendingPathComponent(sessionID.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: sessionDir, withIntermediateDirectories: true)
        let legacyJSON = """
        {
          "aiState": "notRequested",
          "cameraIds": ["camera-1"],
          "createdAt": "2026-12-06T08:00:00Z",
          "duration": 15,
          "highlights": [],
          "id": "\(sessionID.uuidString)",
          "localState": "available",
          "mode": "record",
          "primaryCameraId": "camera-1",
          "segments": [],
          "sportType": "badminton",
          "status": "saved",
          "uploadState": "notRequested"
        }
        """
        try Data(legacyJSON.utf8).write(to: sessionDir.appendingPathComponent("manifest.json"))

        let manager = RecordingSessionManager(rootURL: root)
        let manifest = try await manager.loadManifest(sessionID: sessionID)
        XCTAssertNil(manifest.audioMode)
        XCTAssertEqual(manifest.effectiveAudioMode, .withAudio)
        XCTAssertFalse(manifest.isSilentRecording)
        XCTAssertNil(manifest.audioDegradationReason)
        XCTAssertNil(manifest.videoProfile)
    }

    private func temporaryRoot() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-record-tests-\(UUID().uuidString)", isDirectory: true)
    }
}

final class CaptureStateMachineTests: XCTestCase {
    func testRecordingPauseResumeFinishAndSaveTransitions() throws {
        var machine = CaptureStateMachine()
        try machine.transition(to: .requestingPermission)
        try machine.transition(to: .preparing)
        try machine.transition(to: .ready)
        try machine.transition(to: .recording)
        try machine.transition(to: .paused)
        try machine.transition(to: .recording)
        try machine.transition(to: .finishing)
        try machine.transition(to: .saved)
        XCTAssertEqual(machine.state, .saved)
    }

    func testIdleCannotJumpDirectlyToRecording() {
        var machine = CaptureStateMachine()
        XCTAssertThrowsError(try machine.transition(to: .recording))
        XCTAssertEqual(machine.state, .idle)
    }
}

final class CaptureOrientationControllerTests: XCTestCase {
    func testNormalizesArbitraryAndNonFiniteAnglesToRightAngles() {
        XCTAssertEqual(CaptureOrientationController.normalizedRightAngle(0), 0)
        XCTAssertEqual(CaptureOrientationController.normalizedRightAngle(90), 90)
        XCTAssertEqual(CaptureOrientationController.normalizedRightAngle(180), 180)
        XCTAssertEqual(CaptureOrientationController.normalizedRightAngle(270), 270)
        XCTAssertEqual(CaptureOrientationController.normalizedRightAngle(360), 0)
        XCTAssertEqual(CaptureOrientationController.normalizedRightAngle(-90), 270)
        XCTAssertEqual(CaptureOrientationController.normalizedRightAngle(450), 90)
        XCTAssertEqual(CaptureOrientationController.normalizedRightAngle(359.6), 0)
        XCTAssertEqual(CaptureOrientationController.normalizedRightAngle(.nan), 90)
        XCTAssertEqual(CaptureOrientationController.normalizedRightAngle(.infinity), 90)
    }

    func testLandscapeSessionLockKeepsCaptureAngleFrozenAcrossPauseResumeAndUnlocksAfter() {
        var controller = CaptureOrientationController(liveCaptureAngle: 90, previewAngle: 90, isFrontCamera: false)
        XCTAssertEqual(controller.orientationStatusLabel, "竖屏")
        XCTAssertFalse(controller.isLandscapeCapture)

        let landscapeUpdate = controller.updateLiveCaptureAngle(0)
        XCTAssertTrue(landscapeUpdate.shouldApplyToCaptureOutput)
        XCTAssertEqual(landscapeUpdate.effectiveCaptureAngle, 0)
        XCTAssertTrue(controller.isLandscapeCapture)
        XCTAssertEqual(controller.orientationStatusLabel, "横屏")
        XCTAssertEqual(controller.controlRotationDegrees, 90)
        XCTAssertEqual(controller.previewRelativeRotationAngle, 90)

        let lockedAngle = controller.lockForRecordingSession()
        XCTAssertEqual(lockedAngle, 0)
        XCTAssertTrue(controller.isCaptureAngleLocked)
        XCTAssertEqual(controller.orientationStatusLabel, "横屏 · 已锁定")

        // Rotating the device mid-recording or while paused must not mutate the capture output angle.
        let midRecordingUpdate = controller.updateLiveCaptureAngle(90)
        XCTAssertFalse(midRecordingUpdate.shouldApplyToCaptureOutput)
        XCTAssertEqual(midRecordingUpdate.effectiveCaptureAngle, 0)
        XCTAssertEqual(controller.effectiveCaptureAngle, 0)
        XCTAssertEqual(controller.previewRelativeRotationAngle, 90)
        XCTAssertEqual(controller.controlRotationDegrees, 0)
        XCTAssertEqual(controller.lockForRecordingSession(), 0)

        // After the session finishes, unlocking catches up to the latest live orientation.
        let unlockUpdate = controller.unlockAfterRecordingSession()
        XCTAssertFalse(controller.isCaptureAngleLocked)
        XCTAssertTrue(unlockUpdate.shouldApplyToCaptureOutput)
        XCTAssertEqual(unlockUpdate.effectiveCaptureAngle, 90)
        XCTAssertEqual(controller.effectiveCaptureAngle, 90)
        XCTAssertEqual(controller.orientationStatusLabel, "竖屏")
    }

    func testUnlockWithoutOrientationDriftAvoidsRedundantOutputUpdate() {
        var controller = CaptureOrientationController(liveCaptureAngle: 180, previewAngle: 90, isFrontCamera: false)
        XCTAssertEqual(controller.lockForRecordingSession(), 180)
        let unlock = controller.unlockAfterRecordingSession()
        XCTAssertFalse(unlock.shouldApplyToCaptureOutput)
        XCTAssertEqual(unlock.effectiveCaptureAngle, 180)
    }

    func testBackFrontAndRotatedPreviewRelativeAnglesMatchSchemeB() {
        // Back camera, portrait-locked UI (preview = 90)
        let backLandscapeLeft = CaptureOrientationController(liveCaptureAngle: 0, previewAngle: 90, isFrontCamera: false)
        XCTAssertEqual(backLandscapeLeft.controlRotationDegrees, 90)
        XCTAssertEqual(backLandscapeLeft.previewRelativeRotationAngle, 90)

        let backLandscapeRight = CaptureOrientationController(liveCaptureAngle: 180, previewAngle: 90, isFrontCamera: false)
        XCTAssertEqual(backLandscapeRight.controlRotationDegrees, -90)
        XCTAssertEqual(backLandscapeRight.previewRelativeRotationAngle, 270)

        let backUpsideDown = CaptureOrientationController(liveCaptureAngle: 270, previewAngle: 90, isFrontCamera: false)
        XCTAssertEqual(backUpsideDown.controlRotationDegrees, 180)
        XCTAssertEqual(backUpsideDown.previewRelativeRotationAngle, 180)

        // Front camera, portrait-locked UI (preview = 90): landscapeLeft capture is 180, landscapeRight is 0
        let frontLandscapeLeft = CaptureOrientationController(liveCaptureAngle: 180, previewAngle: 90, isFrontCamera: true)
        XCTAssertEqual(frontLandscapeLeft.controlRotationDegrees, 90)
        XCTAssertEqual(frontLandscapeLeft.previewRelativeRotationAngle, 90)

        let frontLandscapeRight = CaptureOrientationController(liveCaptureAngle: 0, previewAngle: 90, isFrontCamera: true)
        XCTAssertEqual(frontLandscapeRight.controlRotationDegrees, -90)
        XCTAssertEqual(frontLandscapeRight.previewRelativeRotationAngle, 270)

        // Rotatable UI (e.g. iPad landscapeLeft where preview matches capture): zero extra UI/overlay rotation
        let rotatedUI = CaptureOrientationController(liveCaptureAngle: 0, previewAngle: 0, isFrontCamera: false)
        XCTAssertEqual(rotatedUI.controlRotationDegrees, 0)
        XCTAssertEqual(rotatedUI.previewRelativeRotationAngle, 0)
    }

    func testCameraResetUpdatesCameraPositionAndLiveAnglesWhenUnlocked() {
        var controller = CaptureOrientationController(liveCaptureAngle: 0, previewAngle: 90, isFrontCamera: false)
        controller.resetForCamera(liveCaptureAngle: 180, previewAngle: 90, isFrontCamera: true)
        XCTAssertTrue(controller.isFrontCamera)
        XCTAssertEqual(controller.effectiveCaptureAngle, 180)
        XCTAssertEqual(controller.controlRotationDegrees, 90)
    }
}

final class PreflightServiceTests: XCTestCase {
    func testPermissionAndStorageAreBlockingIssues() {
        let result = CapturePreflightService().evaluate(snapshot(cameraAuthorized: false, availableStorageBytes: 100))
        XCTAssertFalse(result.canStart)
        XCTAssertTrue(result.blockingIssues.contains(.permissionDenied))
        XCTAssertTrue(result.blockingIssues.contains(.storageLow))
    }

    func testDisconnectedRemoteCameraWarnsButDoesNotBlockLocalPrimary() {
        let result = CapturePreflightService().evaluate(snapshot(remoteRequired: true, remoteReady: false))
        XCTAssertTrue(result.canStart)
        XCTAssertEqual(result.warnings, [.remoteDeviceUnavailable])
    }

    func testDeniedMicrophoneWarnsSilentRecordingWithoutBlockingStart() {
        let result = CapturePreflightService().evaluate(
            snapshot(microphoneAuthorized: false, audioInputAvailable: false)
        )
        XCTAssertTrue(result.canStart)
        XCTAssertTrue(result.blockingIssues.isEmpty)
        XCTAssertEqual(result.warnings, [.silentRecording(.permissionDenied)])
        XCTAssertTrue(result.isSilentRecording)
        XCTAssertEqual(result.silentRecordingReason, .permissionDenied)
        let banner = result.startBannerMessage(audioStatus: .silent(.permissionDenied))
        XCTAssertEqual(banner, "麦克风未授权，当前为无声录像（无音频轨）。")
    }

    func testUnavailableAudioInputWarnsSilentRecordingWithoutBlockingStart() {
        let result = CapturePreflightService().evaluate(
            snapshot(microphoneAuthorized: true, audioInputAvailable: false)
        )
        XCTAssertTrue(result.canStart)
        XCTAssertEqual(result.warnings, [.silentRecording(.deviceUnavailable)])
        XCTAssertEqual(
            result.startBannerMessage(audioStatus: .silent(.inputConfigurationFailed)),
            "麦克风通道暂不可用，当前为无声录像（无音频轨）。"
        )
    }

    func testSilentRecordingAndSeriousThermalCombineStartBannerWithoutBlocking() {
        let result = CapturePreflightService().evaluate(
            snapshot(microphoneAuthorized: false, thermalState: .serious, audioInputAvailable: false)
        )
        XCTAssertTrue(result.canStart)
        XCTAssertTrue(result.warnings.contains(.silentRecording(.permissionDenied)))
        XCTAssertTrue(result.warnings.contains(.thermalPressure))
        XCTAssertEqual(
            result.startBannerMessage(audioStatus: .silent(.permissionDenied)),
            "当前为无声录像，且设备温度偏高；请留意系统温度。"
        )
    }

    func testCameraDeniedStillBlocksEvenWhenMicrophoneAlsoDenied() {
        let result = CapturePreflightService().evaluate(
            snapshot(cameraAuthorized: false, microphoneAuthorized: false, audioInputAvailable: false)
        )
        XCTAssertFalse(result.canStart)
        XCTAssertEqual(result.blockingIssues, [.permissionDenied])
        XCTAssertTrue(result.isSilentRecording)
    }

    private func snapshot(
        cameraAuthorized: Bool = true,
        microphoneAuthorized: Bool = true,
        availableStorageBytes: Int64 = CapturePreflightService.minimumFreeSpaceBytes * 2,
        thermalState: CaptureThermalState = .nominal,
        remoteRequired: Bool = false,
        remoteReady: Bool = true,
        audioInputAvailable: Bool = true
    ) -> CapturePreflightSnapshot {
        CapturePreflightSnapshot(
            cameraAuthorized: cameraAuthorized,
            microphoneAuthorized: microphoneAuthorized,
            sourceReady: true,
            availableStorageBytes: availableStorageBytes,
            sessionHealthy: true,
            hasActiveSession: false,
            thermalState: thermalState,
            remoteRequired: remoteRequired,
            remoteReady: remoteReady,
            audioInputAvailable: audioInputAvailable
        )
    }
}

final class CaptureSilentAudioPolicyTests: XCTestCase {
    func testAudioStatusResolutionCoversAllAuthorizationAndHardwareStates() {
        let withAudio = CaptureAudioStatus.resolve(
            microphoneAuthorized: true,
            hasAudioDevice: true,
            audioInputAttached: true
        )
        XCTAssertEqual(withAudio, .withAudio)
        XCTAssertFalse(withAudio.isSilent)
        XCTAssertNil(withAudio.pillLabel)
        XCTAssertNil(withAudio.bannerHint)

        let denied = CaptureAudioStatus.resolve(
            microphoneAuthorized: false,
            hasAudioDevice: true,
            audioInputAttached: false
        )
        XCTAssertEqual(denied, .silent(.permissionDenied))
        XCTAssertTrue(denied.isSilent)
        XCTAssertEqual(denied.pillLabel, "无声")
        XCTAssertEqual(denied.settingsLabel, "无声（麦克风未授权）")

        let noDevice = CaptureAudioStatus.resolve(
            microphoneAuthorized: true,
            hasAudioDevice: false,
            audioInputAttached: false
        )
        XCTAssertEqual(noDevice, .silent(.deviceUnavailable))
        XCTAssertEqual(noDevice.pillLabel, "无声")

        let configFailed = CaptureAudioStatus.resolve(
            microphoneAuthorized: true,
            hasAudioDevice: true,
            audioInputAttached: false
        )
        XCTAssertEqual(configFailed, .silent(.inputConfigurationFailed))
        XCTAssertEqual(configFailed.pillLabel, "无声")
    }

    func testAuthorizationChangeReconfigurationMatrix() {
        XCTAssertTrue(CaptureAudioStatus.shouldReconfigureForAuthorizationChange(
            currentStatus: .silent(.permissionDenied),
            microphoneAuthorized: true
        ))
        XCTAssertTrue(CaptureAudioStatus.shouldReconfigureForAuthorizationChange(
            currentStatus: .withAudio,
            microphoneAuthorized: false
        ))
        XCTAssertFalse(CaptureAudioStatus.shouldReconfigureForAuthorizationChange(
            currentStatus: .withAudio,
            microphoneAuthorized: true
        ))
        XCTAssertFalse(CaptureAudioStatus.shouldReconfigureForAuthorizationChange(
            currentStatus: .silent(.permissionDenied),
            microphoneAuthorized: false
        ))
        XCTAssertFalse(CaptureAudioStatus.shouldReconfigureForAuthorizationChange(
            currentStatus: .silent(.deviceUnavailable),
            microphoneAuthorized: true
        ))
    }

    func testRecordingMetadataBuilderLabelsSilentClipsAndPreservesWithAudioDefaults() {
        let withAudioPlain = CaptureRecordingMetadataBuilder.build(
            recordingNumber: 3,
            audioStatus: .withAudio,
            markerDescriptions: []
        )
        XCTAssertNil(withAudioPlain.title)
        XCTAssertEqual(withAudioPlain.tags, ["本地", "本机录像"])
        XCTAssertEqual(withAudioPlain.reviewNotes, "")

        let withAudioMarkers = CaptureRecordingMetadataBuilder.build(
            recordingNumber: 3,
            audioStatus: .withAudio,
            markerDescriptions: ["精彩标记 0:12"]
        )
        XCTAssertNil(withAudioMarkers.title)
        XCTAssertEqual(withAudioMarkers.tags, ["本地", "本机录像", "1 个标记"])
        XCTAssertEqual(withAudioMarkers.reviewNotes, "录制标记：精彩标记 0:12")

        let silentPlain = CaptureRecordingMetadataBuilder.build(
            recordingNumber: 4,
            audioStatus: .silent(.permissionDenied),
            markerDescriptions: []
        )
        XCTAssertEqual(silentPlain.title, "Kwils 本地录像 4 · 无声")
        XCTAssertEqual(silentPlain.tags, ["本地", "本机录像", "无声"])
        XCTAssertEqual(silentPlain.reviewNotes, "无声录像（未开启麦克风权限）")

        let silentWithMarkers = CaptureRecordingMetadataBuilder.build(
            recordingNumber: 5,
            audioStatus: .silent(.deviceUnavailable),
            markerDescriptions: ["杀球 1:05", "好球 2:10"]
        )
        XCTAssertEqual(silentWithMarkers.title, "Kwils 本地录像 5 · 无声")
        XCTAssertEqual(silentWithMarkers.tags, ["本地", "本机录像", "无声", "2 个标记"])
        XCTAssertEqual(
            silentWithMarkers.reviewNotes,
            "无声录像（麦克风设备不可用）；录制标记：杀球 1:05、好球 2:10"
        )
    }

    func testStatusBannerBuilderFormatsReadyAndSavedNoticesClearly() {
        XCTAssertNil(CaptureStatusBannerBuilder.readyNotice(
            audioStatus: .withAudio,
            videoFallbackReason: nil
        ))
        XCTAssertEqual(
            CaptureStatusBannerBuilder.readyNotice(
                audioStatus: .silent(.permissionDenied),
                videoFallbackReason: nil
            ),
            "麦克风未授权，已切换为无声录像；可在设置中随时开启。"
        )
        XCTAssertEqual(
            CaptureStatusBannerBuilder.readyNotice(
                audioStatus: .withAudio,
                videoFallbackReason: .deviceDoesNotSupport60FPS
            ),
            "当前镜头不支持 1080p60，已自动回退至 1080p30。"
        )
        let combined = CaptureStatusBannerBuilder.readyNotice(
            audioStatus: .silent(.permissionDenied),
            videoFallbackReason: .deviceDoesNotSupport60FPS
        )
        XCTAssertEqual(
            combined,
            "麦克风未授权，已切换为无声录像；可在设置中随时开启；当前镜头不支持 1080p60，已自动回退至 1080p30。"
        )

        XCTAssertEqual(
            CaptureStatusBannerBuilder.savedMessage(wasInterrupted: false, isSilent: false, analysisPersistenceMessage: nil),
            "录像已保存，可立即回放。"
        )
        XCTAssertEqual(
            CaptureStatusBannerBuilder.savedMessage(wasInterrupted: false, isSilent: true, analysisPersistenceMessage: nil),
            "无声录像已保存，可立即回放。"
        )
        XCTAssertEqual(
            CaptureStatusBannerBuilder.savedMessage(wasInterrupted: true, isSilent: true, analysisPersistenceMessage: "AI 失败不影响录像。"),
            "中断前的无声录像已安全保存，可立即回放。AI 失败不影响录像。"
        )
    }

    func testAudioSessionInterruptionIsIgnoredInSilentModeOnly() {
        XCTAssertTrue(CaptureInterruptionHandler.shouldHandleAudioSessionInterruption(audioMode: .withAudio))
        XCTAssertFalse(CaptureInterruptionHandler.shouldHandleAudioSessionInterruption(audioMode: .silent))
    }
}

final class CaptureVideoFormatSelectorTests: XCTestCase {
    func testDefaultTargetIs1080p60With30FPSFallback() {
        let target = CaptureVideoTargetProfile.badmintonDefault1080p60
        XCTAssertEqual(target.width, 1920)
        XCTAssertEqual(target.height, 1080)
        XCTAssertEqual(target.preferredFPS, 60)
        XCTAssertEqual(target.fallbackFPS, 30)
    }

    func testSelectsStandardSDRUnbinned1080p60Over30FPSAndSlowMoAndHDR() {
        let candidates = [
            makeCandidate(index: 0, width: 1920, height: 1080, maxFPS: 30),
            makeCandidate(index: 1, width: 1920, height: 1080, maxFPS: 60, isStandardSDR8Bit: false),
            makeCandidate(index: 2, width: 1920, height: 1080, maxFPS: 60, isBinned: true),
            makeCandidate(index: 3, width: 1920, height: 1080, maxFPS: 240, fieldOfView: 72),
            makeCandidate(index: 4, width: 1920, height: 1080, maxFPS: 60, fieldOfView: 62),
            makeCandidate(index: 5, width: 1920, height: 1080, maxFPS: 60, fieldOfView: 71),
        ]

        let selection = CaptureVideoFormatSelector.select(from: candidates)
        XCTAssertEqual(selection.candidateIndex, 5)
        XCTAssertEqual(selection.width, 1920)
        XCTAssertEqual(selection.height, 1080)
        XCTAssertEqual(selection.targetFPS, 60)
        XCTAssertEqual(selection.selectedFPS, 60)
        XCTAssertNil(selection.fallbackReason)
        XCTAssertFalse(selection.didFallback)
    }

    func testAcceptsNTSC59Point94And29Point97FrameRatesWithoutFalseFallback() {
        let ntsc60 = [makeCandidate(index: 0, width: 1920, height: 1080, maxFPS: 59.94)]
        let selection60 = CaptureVideoFormatSelector.select(from: ntsc60)
        XCTAssertEqual(selection60.candidateIndex, 0)
        XCTAssertEqual(selection60.selectedFPS, 60)
        XCTAssertNil(selection60.fallbackReason)

        let ntsc30 = [makeCandidate(index: 0, width: 1920, height: 1080, maxFPS: 29.97)]
        let selection30 = CaptureVideoFormatSelector.select(from: ntsc30)
        XCTAssertEqual(selection30.candidateIndex, 0)
        XCTAssertEqual(selection30.selectedFPS, 30)
        XCTAssertEqual(selection30.fallbackReason, .deviceDoesNotSupport60FPS)

        let pal50 = CaptureFrameRateRange(minFrameRate: 1, maxFrameRate: 50)
        XCTAssertFalse(pal50.supports(fps: 60))
        XCTAssertTrue(pal50.supports(fps: 30))
    }

    func testFallsBackTo1080p30WithExplicitReasonWhenDeviceDoesNotSupport60FPS() {
        let candidates = [
            makeCandidate(index: 0, width: 1280, height: 720, maxFPS: 60),
            makeCandidate(index: 1, width: 1920, height: 1080, maxFPS: 30, isBinned: true),
            makeCandidate(index: 2, width: 1920, height: 1080, maxFPS: 30, isBinned: false),
        ]

        let selection = CaptureVideoFormatSelector.select(from: candidates)
        XCTAssertEqual(selection.candidateIndex, 2)
        XCTAssertEqual(selection.width, 1920)
        XCTAssertEqual(selection.height, 1080)
        XCTAssertEqual(selection.targetFPS, 60)
        XCTAssertEqual(selection.selectedFPS, 30)
        XCTAssertEqual(selection.fallbackReason, .deviceDoesNotSupport60FPS)
        XCTAssertTrue(selection.didFallback)
    }

    func testFallsBackToClosestResolutionWhen1080pUnavailable() {
        let candidates60 = [
            makeCandidate(index: 0, width: 1280, height: 720, maxFPS: 60),
            makeCandidate(index: 1, width: 3840, height: 2160, maxFPS: 60),
        ]
        let selection60 = CaptureVideoFormatSelector.select(from: candidates60)
        XCTAssertEqual(selection60.candidateIndex, 0)
        XCTAssertEqual(selection60.width, 1280)
        XCTAssertEqual(selection60.height, 720)
        XCTAssertEqual(selection60.selectedFPS, 60)
        XCTAssertEqual(selection60.fallbackReason, .resolutionUnavailable)

        let candidates30 = [
            makeCandidate(index: 0, width: 1280, height: 720, maxFPS: 30),
        ]
        let selection30 = CaptureVideoFormatSelector.select(from: candidates30)
        XCTAssertEqual(selection30.candidateIndex, 0)
        XCTAssertEqual(selection30.selectedFPS, 30)
        XCTAssertEqual(selection30.fallbackReason, .resolutionAndFrameRateUnavailable)
    }

    func testEmptyOrInvalidCandidatesFallBackToPresetWithoutCrashing() {
        let emptySelection = CaptureVideoFormatSelector.select(from: [])
        XCTAssertNil(emptySelection.candidateIndex)
        XCTAssertEqual(emptySelection.selectedFPS, 30)
        XCTAssertEqual(emptySelection.fallbackReason, .presetFallback)

        let invalidRangeCandidate = CaptureVideoFormatCandidate(
            index: 0,
            width: 1920,
            height: 1080,
            frameRateRanges: [
                CaptureFrameRateRange(minFrameRate: .nan, maxFrameRate: 60),
                CaptureFrameRateRange(minFrameRate: 30, maxFrameRate: 15),
                CaptureFrameRateRange(minFrameRate: 1, maxFrameRate: 15),
            ],
            isStandardSDR8Bit: true,
            isBinned: false,
            supportsAutoStabilization: true,
            fieldOfView: 68,
            maxZoomFactor: 5
        )
        let invalidSelection = CaptureVideoFormatSelector.select(from: [invalidRangeCandidate])
        XCTAssertNil(invalidSelection.candidateIndex)
        XCTAssertEqual(invalidSelection.selectedFPS, 30)
        XCTAssertEqual(invalidSelection.fallbackReason, .presetFallback)
    }

    func testVideoProfileMetadataFormatsSummaryAndCompactPillLabel() {
        let profile60 = CaptureVideoProfileMetadata(
            width: 1920,
            height: 1080,
            targetFPS: 60,
            actualFPS: 60,
            fallbackReason: nil
        )
        XCTAssertEqual(profile60.formatSummary, "1920x1080 · 60 FPS")
        XCTAssertEqual(profile60.compactPillLabel, "1080P / 60FPS")
        XCTAssertFalse(profile60.didFallback)

        let profile30 = CaptureVideoProfileMetadata(
            width: 1920,
            height: 1080,
            targetFPS: 60,
            actualFPS: 30,
            fallbackReason: .deviceDoesNotSupport60FPS
        )
        XCTAssertEqual(profile30.formatSummary, "1920x1080 · 30 FPS")
        XCTAssertEqual(profile30.compactPillLabel, "1080P / 30FPS")
        XCTAssertTrue(profile30.didFallback)
    }

    private func makeCandidate(
        index: Int,
        width: Int32,
        height: Int32,
        minFPS: Double = 1,
        maxFPS: Double,
        isStandardSDR8Bit: Bool = true,
        isBinned: Bool = false,
        supportsAutoStabilization: Bool = true,
        fieldOfView: Float = 68,
        maxZoomFactor: Double = 5
    ) -> CaptureVideoFormatCandidate {
        CaptureVideoFormatCandidate(
            index: index,
            width: width,
            height: height,
            frameRateRanges: [CaptureFrameRateRange(minFrameRate: minFPS, maxFrameRate: maxFPS)],
            isStandardSDR8Bit: isStandardSDR8Bit,
            isBinned: isBinned,
            supportsAutoStabilization: supportsAutoStabilization,
            fieldOfView: fieldOfView,
            maxZoomFactor: maxZoomFactor
        )
    }
}

@MainActor
final class DeviceStateTests: XCTestCase {
    func testMockProviderReturnsExplicitMockSourceWithoutClaimingReadyHardware() async {
        let source = CameraSource(
            id: "mock-1",
            name: "Test Camera",
            type: .mock,
            role: .auxiliary,
            connectionState: .disconnected
        )
        let values = await MockCameraSourceProvider(values: [source]).availableSources()
        XCTAssertEqual(values, [source])
        XCTAssertEqual(values.first?.type, .mock)
        XCTAssertEqual(values.first?.connectionState, .disconnected)
    }

    func testRemoteCommandsCoverRequiredControlSurface() {
        let commands: Set<RemoteDeviceCommandName> = [
            .ping, .getStatus, .startRecording, .stopRecording, .setQuality, .markHighlight, .calibrate, .syncClock,
        ]
        XCTAssertEqual(commands.count, 8)
    }

    func testBonjourContractUsesProductionServiceType() {
        XCTAssertEqual(DeviceDiscoveryService.serviceType, "_kwils._tcp")
        XCTAssertEqual(CaptureSourceDiscovery.serviceType, DeviceDiscoveryService.serviceType)
    }

    func testRemotePreviewMockIsExplicit() {
        let preview = MockRemoteVideoPreview(previewURL: nil)
        XCTAssertTrue(preview.isMock)
        XCTAssertNil(preview.previewURL)
    }
}
