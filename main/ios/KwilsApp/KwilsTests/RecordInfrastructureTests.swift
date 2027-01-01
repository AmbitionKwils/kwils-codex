import AVFoundation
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

    func testRecoverySalvagesPlayableWritingSegmentAndUpdatesChecksumAndDuration() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = RecordingSessionManager(rootURL: root)
        let session = try await manager.createSession(primaryCameraId: "camera-1", cameraIds: ["camera-1"])
        let segmentURL = try await manager.reserveNextSegment(cameraId: "camera-1")
        try Data("fragmented-mov-bytes".utf8).write(to: segmentURL)

        let relaunched = RecordingSessionManager(
            rootURL: root,
            segmentValidator: { _ in RecordingSegmentValidation(isPlayable: true, duration: 18.5) }
        )
        let recovered = try await relaunched.recoverInterruptedSessions()
        let manifest = try await relaunched.loadManifest(sessionID: session.id)
        let pending = try await relaunched.pendingInterruptedSessions()

        XCTAssertEqual(recovered.map(\.id), [session.id])
        XCTAssertEqual(manifest.status, .interrupted)
        XCTAssertEqual(manifest.localState, .available)
        XCTAssertEqual(manifest.duration, 18.5, accuracy: 0.001)
        XCTAssertEqual(manifest.segments.first?.status, .complete)
        XCTAssertGreaterThan(manifest.segments.first?.fileSize ?? 0, 0)
        XCTAssertNotNil(manifest.segments.first?.checksum)
        XCTAssertEqual(pending.map(\.id), [session.id])
    }

    func testRecoveryMarksUnplayableAndEmptyWritingSegmentsFailedWhileKeepingEarlierComplete() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = RecordingSessionManager(rootURL: root)
        let session = try await manager.createSession(primaryCameraId: "camera-1", cameraIds: ["camera-1"])

        let first = try await manager.reserveNextSegment(cameraId: "camera-1")
        try Data("first-complete".utf8).write(to: first)
        try await manager.completeSegment(at: first, duration: 15, succeeded: true)

        let corrupt = try await manager.reserveNextSegment(cameraId: "camera-1")
        try Data("truncated-header".utf8).write(to: corrupt)

        let empty = try await manager.reserveNextSegment(cameraId: "camera-1")
        try Data().write(to: empty)

        let relaunched = RecordingSessionManager(
            rootURL: root,
            segmentValidator: { _ in .unplayable }
        )
        let recovered = try await relaunched.recoverInterruptedSessions()
        let manifest = try await relaunched.loadManifest(sessionID: session.id)

        XCTAssertEqual(recovered.map(\.id), [session.id])
        XCTAssertEqual(manifest.status, .interrupted)
        XCTAssertEqual(manifest.localState, .available)
        XCTAssertEqual(manifest.segments.map(\.status), [.complete, .failed, .failed])
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: empty.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: corrupt.path))
    }

    func testRecoveryMarksSessionFailedWhenOnlyWritingSegmentIsEmpty() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = RecordingSessionManager(rootURL: root)
        let session = try await manager.createSession(primaryCameraId: "camera-1", cameraIds: ["camera-1"])
        let empty = try await manager.reserveNextSegment(cameraId: "camera-1")
        try Data().write(to: empty)

        let relaunched = RecordingSessionManager(
            rootURL: root,
            segmentValidator: { _ in .unplayable }
        )
        let recovered = try await relaunched.recoverInterruptedSessions()
        let manifest = try await relaunched.loadManifest(sessionID: session.id)
        let pending = try await relaunched.pendingInterruptedSessions()

        XCTAssertEqual(recovered.map(\.id), [session.id])
        XCTAssertEqual(manifest.status, .interrupted)
        XCTAssertEqual(manifest.localState, .failed)
        XCTAssertEqual(pending.map(\.id), [session.id])

        let blocked = try await relaunched.recoveryCandidate(for: session.id)
        XCTAssertEqual(blocked.notice.actions, [.discard])
        XCTAssertEqual(blocked.notice.reviewCount, 1)
        XCTAssertTrue(blocked.segmentURLs.isEmpty)

        try await relaunched.discardRecovery(sessionID: session.id)
        let nextLaunch = RecordingSessionManager(rootURL: root)
        let afterDiscard = try await nextLaunch.pendingInterruptedSessions()
        XCTAssertTrue(afterDiscard.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: empty.path))
    }

    func testActiveOrAbsentSessionHasNoPendingRecovery() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = RecordingSessionManager(rootURL: root)
        let empty = try await manager.pendingInterruptedSessions()
        XCTAssertTrue(empty.isEmpty)

        _ = try await manager.createSession(primaryCameraId: "camera-1", cameraIds: ["camera-1"])
        try await manager.noteInterruption()
        let pendingWhileActive = try await manager.pendingInterruptedSessions()
        XCTAssertTrue(pendingWhileActive.isEmpty)
    }

    func testMarkRecoveredPlaybackIsIdempotentAndClearsPendingRecovery() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = RecordingSessionManager(rootURL: root)
        let session = try await manager.createSession(primaryCameraId: "camera-1", cameraIds: ["camera-1"])
        let segment = try await manager.reserveNextSegment(cameraId: "camera-1")
        try Data("recoverable".utf8).write(to: segment)
        try await manager.completeSegment(at: segment, duration: 12, succeeded: true)

        let relaunched = RecordingSessionManager(rootURL: root)
        _ = try await relaunched.recoverInterruptedSessions()
        let beforePending = try await relaunched.pendingInterruptedSessions()
        XCTAssertEqual(beforePending.map(\.id), [session.id])

        let export = await relaunched.exportURL(for: session.id)
        try Data("exported-playback".utf8).write(to: export)
        let updated = try await relaunched.markRecoveredPlayback(
            sessionID: session.id,
            playbackURL: export,
            duration: 12
        )
        let afterPending = try await relaunched.pendingInterruptedSessions()

        XCTAssertEqual(updated.status, .interrupted)
        XCTAssertEqual(updated.localState, .available)
        XCTAssertEqual(updated.playbackURL, export)
        XCTAssertTrue(afterPending.isEmpty)
    }

    func testLoadAnalysisReadsPersistedScoreCheckpoint() async throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = RecordingSessionManager(rootURL: root)
        let session = try await manager.createSession(primaryCameraId: "camera-1", cameraIds: ["camera-1"])
        let analysis = SessionAnalysis(
            sessionId: session.id,
            analysisVersion: "1.0",
            modelVersions: [:],
            status: .partial,
            startedAt: Date(),
            completedAt: nil,
            summary: SessionAnalysisSummary(rallyCount: nil, highlightCount: 0, scoreline: "11-8", notes: []),
            events: [],
            highlights: [],
            playerMetrics: [],
            quality: AnalysisQuality(
                analyzedDuration: SessionTimelineTimestamp(seconds: 60),
                coverage: nil,
                calibrationConfidence: nil,
                warnings: []
            )
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        _ = try await manager.writeAnalysisData(try encoder.encode(analysis), sessionID: session.id)

        let loaded = await manager.loadAnalysis(sessionID: session.id)
        XCTAssertEqual(loaded?.summary.scoreline, "11-8")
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

    func testUnknownCapacityWarnsWithoutClaimingDiskIsFull() {
        var input = snapshot()
        input.availableStorageBytes = nil
        let result = CapturePreflightService().evaluate(input)
        XCTAssertTrue(result.canStart)
        XCTAssertTrue(result.warnings.contains(.storageUnknown))
        XCTAssertTrue(result.startBannerMessage()?.contains("未知") == true)
        input.availableStorageBytes = 0
        XCTAssertTrue(CapturePreflightService().evaluate(input).blockingIssues.contains(.storageLow))
    }

    func testLowStorageBetween500MBAnd1000MBWarnsWithoutBlockingStart() {
        let storageBytes: Int64 = 750 * 1024 * 1024
        let result = CapturePreflightService().evaluate(snapshot(availableStorageBytes: storageBytes))
        XCTAssertTrue(result.canStart)
        XCTAssertEqual(result.warnings, [.lowStorage(availableBytes: storageBytes)])
        XCTAssertEqual(result.lowStorageBytes, storageBytes)
        let banner = result.startBannerMessage()
        XCTAssertTrue(banner?.contains("750MB") == true)
        XCTAssertTrue(banner?.contains("200MB") == true)
    }

    func testThermalCriticalAndLowStorageBlockStartWithSpecificChineseMessages() {
        let storageBytes: Int64 = 120 * 1024 * 1024
        let storageResult = CapturePreflightService().evaluate(snapshot(availableStorageBytes: storageBytes))
        XCTAssertFalse(storageResult.canStart)
        XCTAssertEqual(storageResult.blockingIssues, [.storageLow])
        let storageMessage = storageResult.blockingMessage(availableStorageBytes: storageBytes)
        XCTAssertTrue(storageMessage?.contains("120MB") == true)
        XCTAssertTrue(storageMessage?.contains("500MB") == true)

        let thermalResult = CapturePreflightService().evaluate(snapshot(thermalState: .critical))
        XCTAssertFalse(thermalResult.canStart)
        XCTAssertEqual(thermalResult.blockingIssues, [.thermalWarning])
        XCTAssertEqual(thermalResult.blockingMessage(), CaptureError.thermalWarning.localizedDescription)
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

final class CaptureResiliencePolicyTests: XCTestCase {
    func testRecordingEstimateUsesSegmentRateAndProtectsFinalizationReserve() {
        let policy = CaptureStoragePolicy.default
        let reserve = policy.inRecordingCriticalBytes
        let rate = CaptureStoragePolicy.measuredBitRate(bytes: 10_000_000, seconds: 5)
        XCTAssertEqual(rate, 16_000_000)
        XCTAssertNil(CaptureStoragePolicy.measuredBitRate(bytes: 0, seconds: 5))
        XCTAssertNil(CaptureStoragePolicy.measuredBitRate(bytes: 500, seconds: .nan))
        XCTAssertEqual(policy.remainingSeconds(availableBytes: reserve, bitsPerSecond: rate), 0)
        XCTAssertEqual(policy.remainingSeconds(availableBytes: reserve + 119_999_999, bitsPerSecond: rate), 59)
        XCTAssertEqual(policy.remainingSeconds(availableBytes: reserve + 120_000_000, bitsPerSecond: rate), 60)
        XCTAssertEqual(policy.remainingSeconds(availableBytes: reserve + 120_000_000, bitsPerSecond: 32_000_000), 30)
        XCTAssertNil(policy.remainingSeconds(availableBytes: reserve, bitsPerSecond: 0))
        XCTAssertNil(policy.remainingSeconds(availableBytes: reserve, bitsPerSecond: .infinity))
        XCTAssertNil(policy.remainingSeconds(availableBytes: reserve, bitsPerSecond: nil))
    }

    func testMissingStorageSampleDoesNotStopOrHideRealCriticalSample() {
        let policy = CaptureStoragePolicy.default
        let unknown = policy.evaluateInRecording(availableBytes: nil, previousLevel: .healthy)
        XCTAssertEqual(unknown.level, .unknown)
        XCTAssertEqual(unknown.action, .none)
        XCTAssertNil(policy.remainingSeconds(availableBytes: nil, bitsPerSecond: 8_000_000))
        XCTAssertEqual(policy.summary(availableBytes: nil, bitsPerSecond: nil, isRecording: true), "可用存储未知")
        let threshold = policy.inRecordingCriticalBytes
        XCTAssertEqual(policy.level(for: threshold, isRecording: true), .warning)
        let critical = policy.evaluateInRecording(availableBytes: threshold - 1, previousLevel: unknown.level)
        guard case .safeStop = critical.action else { return XCTFail("Expected safe stop") }
        XCTAssertEqual(policy.level(for: policy.preflightBlockBytes - 1, isRecording: false), .critical)
        XCTAssertEqual(policy.level(for: policy.preflightBlockBytes, isRecording: false), .warning)
    }

    func testStoragePolicyThresholdsAndTransitionsAvoidRepeatedBanners() {
        let policy = CaptureStoragePolicy.default
        let mb: Int64 = 1024 * 1024

        // Idle thresholds (500MB block / 1000MB warn)
        XCTAssertEqual(policy.level(for: 499 * mb, isRecording: false), .critical)
        XCTAssertEqual(policy.level(for: 500 * mb, isRecording: false), .warning)
        XCTAssertEqual(policy.level(for: 999 * mb, isRecording: false), .warning)
        XCTAssertEqual(policy.level(for: 1000 * mb, isRecording: false), .healthy)

        // In-recording thresholds (200MB critical / 1024MB warn)
        XCTAssertEqual(policy.level(for: 199 * mb, isRecording: true), .critical)
        XCTAssertEqual(policy.level(for: 200 * mb, isRecording: true), .warning)
        XCTAssertEqual(policy.level(for: 1023 * mb, isRecording: true), .warning)
        XCTAssertEqual(policy.level(for: 1024 * mb, isRecording: true), .healthy)

        // State progression during recording
        let healthy = policy.evaluateInRecording(availableBytes: 2048 * mb, previousLevel: .healthy)
        XCTAssertEqual(healthy.level, .healthy)
        XCTAssertEqual(healthy.action, .none)

        let firstWarn = policy.evaluateInRecording(availableBytes: 800 * mb, previousLevel: .healthy)
        XCTAssertEqual(firstWarn.level, .warning)
        if case .warn(let bytes, let message) = firstWarn.action {
            XCTAssertEqual(bytes, 800 * mb)
            XCTAssertTrue(message.contains("800MB"))
            XCTAssertTrue(message.contains("200MB"))
        } else {
            XCTFail("Expected warning action when crossing below 1GB")
        }

        let repeatedWarn = policy.evaluateInRecording(availableBytes: 650 * mb, previousLevel: .warning)
        XCTAssertEqual(repeatedWarn.level, .warning)
        XCTAssertEqual(repeatedWarn.action, .none)

        let firstCritical = policy.evaluateInRecording(availableBytes: 180 * mb, previousLevel: .warning)
        XCTAssertEqual(firstCritical.level, .critical)
        if case .safeStop(let bytes, let message) = firstCritical.action {
            XCTAssertEqual(bytes, 180 * mb)
            XCTAssertTrue(message.contains("180MB"))
        } else {
            XCTFail("Expected safeStop when crossing below 200MB")
        }

        let repeatedCritical = policy.evaluateInRecording(availableBytes: 150 * mb, previousLevel: .critical)
        XCTAssertEqual(repeatedCritical.level, .critical)
        XCTAssertEqual(repeatedCritical.action, .none)

        // Negative bytes clamped safely
        let negative = policy.evaluateInRecording(availableBytes: -42, previousLevel: .healthy)
        XCTAssertEqual(negative.level, .critical)
        if case .safeStop(let bytes, _) = negative.action {
            XCTAssertEqual(bytes, 0)
        } else {
            XCTFail("Negative available bytes should clamp to 0 and safeStop")
        }

        // Sampling interval and formatting
        XCTAssertFalse(policy.shouldSampleStorage(elapsedSeconds: 0))
        XCTAssertFalse(policy.shouldSampleStorage(elapsedSeconds: 4))
        XCTAssertTrue(policy.shouldSampleStorage(elapsedSeconds: 5))
        XCTAssertTrue(policy.shouldSampleStorage(elapsedSeconds: 60))
        XCTAssertEqual(CaptureStoragePolicy.formatStorage(0), "0MB")
        XCTAssertEqual(CaptureStoragePolicy.formatStorage(200 * mb), "200MB")
        XCTAssertEqual(CaptureStoragePolicy.formatStorage(1024 * mb), "1.0GB")
        XCTAssertEqual(CaptureStoragePolicy.formatStorage(2560 * mb), "2.5GB")
    }

    func testThermalProtectionPolicyStepsDownOnSeriousSafeStopsOnCriticalAndRestoresOnlyWhenIdle() {
        let policy = CaptureThermalProtectionPolicy.default

        let stepDown = policy.evaluate(
            thermalState: .serious,
            isCaptureActive: true,
            currentActualFPS: 60,
            preferredFPS: 60,
            isThermalDegraded: false,
            hasWarnedSeriousInSession: false
        )
        if case .degradeFrameRate(let fps, let message) = stepDown {
            XCTAssertEqual(fps, 30)
            XCTAssertTrue(message.contains("30"))
        } else {
            XCTFail("Expected 60 -> 30fps step-down on serious thermal pressure")
        }

        // Once degraded in-session, repeated serious notifications should not spam.
        XCTAssertEqual(
            policy.evaluate(
                thermalState: .serious,
                isCaptureActive: true,
                currentActualFPS: 30,
                preferredFPS: 60,
                isThermalDegraded: true,
                hasWarnedSeriousInSession: true
            ),
            .none
        )

        // Already running 30fps before thermal rose: warn once without changing FPS.
        let warnOnly = policy.evaluate(
            thermalState: .serious,
            isCaptureActive: true,
            currentActualFPS: 30,
            preferredFPS: 60,
            isThermalDegraded: false,
            hasWarnedSeriousInSession: false
        )
        if case .notifySeriousWithoutFPSChange(let message) = warnOnly {
            XCTAssertTrue(message.contains("30"))
        } else {
            XCTFail("Expected warning without FPS mutation when already at 30fps")
        }

        // Never step back up to 60fps mid-recording even if thermal drops to nominal.
        XCTAssertEqual(
            policy.evaluate(
                thermalState: .nominal,
                isCaptureActive: true,
                currentActualFPS: 30,
                preferredFPS: 60,
                isThermalDegraded: true,
                hasWarnedSeriousInSession: true
            ),
            .none
        )

        // Critical while recording triggers safe-stop; idle critical is handled by preflight.
        if case .safeStop(let message) = policy.evaluate(
            thermalState: .critical,
            isCaptureActive: true,
            currentActualFPS: 30,
            preferredFPS: 60,
            isThermalDegraded: true,
            hasWarnedSeriousInSession: true
        ) {
            XCTAssertTrue(message.contains("温度过高"))
        } else {
            XCTFail("Expected safeStop on critical thermal state during recording")
        }
        XCTAssertEqual(
            policy.evaluate(
                thermalState: .critical,
                isCaptureActive: false,
                currentActualFPS: 30,
                preferredFPS: 60,
                isThermalDegraded: true,
                hasWarnedSeriousInSession: false
            ),
            .none
        )

        // Cooling down while idle restores 60fps.
        if case .restoreFrameRate(let fps, let message) = policy.evaluate(
            thermalState: .fair,
            isCaptureActive: false,
            currentActualFPS: 30,
            preferredFPS: 60,
            isThermalDegraded: true,
            hasWarnedSeriousInSession: false
        ) {
            XCTAssertEqual(fps, 60)
            XCTAssertTrue(message.contains("60"))
        } else {
            XCTFail("Expected restoreFrameRate when cooling to fair while idle")
        }
    }

    func testInterruptionRecoveryMachineDefersRecoveryUntilSaveCompletes() {
        var machine = CaptureInterruptionRecoveryMachine()
        let healthyStorage = CapturePreflightService.minimumFreeSpaceBytes * 4

        let beginDecision = machine.handleInterruptionBegan(
            reason: .audioSessionInterrupted,
            isCaptureActive: true,
            currentState: .recording
        )
        if case .endActiveCapture(let error, let stopReason, _) = beginDecision {
            XCTAssertEqual(error, .sessionInterrupted)
            XCTAssertEqual(stopReason, .interruption)
        } else {
            XCTFail("Expected endActiveCapture when interrupted while recording")
        }

        // Interruption ends while merge/save is still in flight.
        let deferred = machine.handleRecoverySignal(
            isForegroundReturn: false,
            currentState: .interrupted,
            awaitingSave: true,
            thermalState: .nominal,
            availableStorageBytes: healthyStorage
        )
        XCTAssertEqual(deferred, .deferRecoveryUntilSaveCompletes)
        XCTAssertTrue(machine.pendingRecoveryAfterSave)

        // Once save finishes, machine automatically recovers preview.
        let afterSave = machine.handleAutoStopSaveCompleted(
            thermalState: .nominal,
            availableStorageBytes: healthyStorage
        )
        XCTAssertEqual(afterSave, .restartPreviewSession(bannerMessage: nil))
    }

    func testInterruptionRecoveryMachineBlocksAutoRecoveryWhileThermalCriticalOrStorageLow() {
        var thermalMachine = CaptureInterruptionRecoveryMachine()
        thermalMachine.noteProtectionAutoStop(.thermalCritical)
        let stillHot = thermalMachine.handleRecoverySignal(
            isForegroundReturn: true,
            currentState: .interrupted,
            awaitingSave: false,
            thermalState: .critical,
            availableStorageBytes: CapturePreflightService.minimumFreeSpaceBytes * 4
        )
        if case .updateBannerOnly(let message) = stillHot {
            XCTAssertTrue(message.contains("温度仍过高"))
        } else {
            XCTFail("Must not auto-recover while thermal is still critical")
        }

        var storageMachine = CaptureInterruptionRecoveryMachine()
        storageMachine.noteProtectionAutoStop(.storageLow)
        let stillLow = storageMachine.handleRecoverySignal(
            isForegroundReturn: true,
            currentState: .interrupted,
            awaitingSave: false,
            thermalState: .nominal,
            availableStorageBytes: 150 * 1024 * 1024
        )
        if case .updateBannerOnly(let message) = stillLow {
            XCTAssertTrue(message.contains("500MB"))
        } else {
            XCTFail("Must not auto-recover while storage is still below 500MB")
        }

        let freed = storageMachine.handleRecoverySignal(
            isForegroundReturn: true,
            currentState: .interrupted,
            awaitingSave: false,
            thermalState: .nominal,
            availableStorageBytes: 2 * 1024 * 1024 * 1024
        )
        if case .restartPreviewSession = freed {
            // Expected recovery once storage is freed.
        } else {
            XCTFail("Expected preview recovery once storage exceeds 500MB")
        }
    }

    func testInterruptionRecoveryMachineBoundsIdleRuntimeErrorRetriesAndHandlesMediaReset() {
        var machine = CaptureInterruptionRecoveryMachine(maxConsecutiveRuntimeRecoveryAttempts: 2)

        let first = machine.handleRuntimeError(
            message: "临时错误",
            isMediaServicesReset: false,
            isCaptureActive: false,
            currentState: .ready
        )
        if case .restartPreviewSession = first {} else {
            XCTFail("First idle runtime error should attempt preview restart")
        }

        let second = machine.handleRuntimeError(
            message: "临时错误",
            isMediaServicesReset: false,
            isCaptureActive: false,
            currentState: .ready
        )
        if case .reconfigureCamera = second {} else {
            XCTFail("Second idle runtime error should reconfigure camera")
        }

        let third = machine.handleRuntimeError(
            message: "临时错误",
            isMediaServicesReset: false,
            isCaptureActive: false,
            currentState: .ready
        )
        if case .showUnrecoverableFailure(let error, let message) = third {
            XCTAssertEqual(error, .configurationFailed)
            XCTAssertTrue(message.contains("重新准备"))
        } else {
            XCTFail("Third consecutive idle runtime error should surface honest failure")
        }

        machine.noteCameraReady()
        XCTAssertEqual(machine.consecutiveRuntimeRecoveryAttempts, 0)

        // Media services reset during active capture ends capture and requires reconfigure after save.
        let resetDuringRec = machine.handleRuntimeError(
            message: "",
            isMediaServicesReset: true,
            isCaptureActive: true,
            currentState: .recording
        )
        if case .endActiveCapture(_, let reason, _) = resetDuringRec {
            XCTAssertEqual(reason, .mediaServicesReset)
        } else {
            XCTFail("Media services reset during capture must safely end capture")
        }
        let postResetSave = machine.handleAutoStopSaveCompleted(
            thermalState: .nominal,
            availableStorageBytes: CapturePreflightService.minimumFreeSpaceBytes * 4
        )
        XCTAssertEqual(postResetSave, .reconfigureCamera(bannerMessage: nil))
    }

    func testInterruptionReasonMappingAndRuntimeErrorClassification() {
        XCTAssertEqual(
            CaptureInterruptionHandler.interruptionReason(from: AVCaptureSession.InterruptionReason.audioDeviceInUseByAnotherClient.rawValue),
            .audioInUseByAnotherClient
        )
        XCTAssertEqual(
            CaptureInterruptionHandler.interruptionReason(from: AVCaptureSession.InterruptionReason.videoDeviceInUseByAnotherClient.rawValue),
            .videoInUseByAnotherClient
        )
        XCTAssertEqual(
            CaptureInterruptionHandler.interruptionReason(from: AVCaptureSession.InterruptionReason.videoDeviceNotAvailableInBackground.rawValue),
            .backgrounded
        )
        XCTAssertEqual(
            CaptureInterruptionHandler.interruptionReason(from: AVCaptureSession.InterruptionReason.videoDeviceNotAvailableWithMultipleForegroundApps.rawValue),
            .multipleForegroundApps
        )
        XCTAssertEqual(
            CaptureInterruptionHandler.interruptionReason(from: AVCaptureSession.InterruptionReason.videoDeviceNotAvailableDueToSystemPressure.rawValue),
            .systemPressure
        )
        XCTAssertEqual(CaptureInterruptionHandler.interruptionReason(from: 9999), .unknown)

        XCTAssertEqual(
            CaptureInterruptionHandler.classifyRuntimeErrorCode(.mediaServicesWereReset, localizedDescription: nil),
            .mediaServicesReset
        )
        XCTAssertEqual(
            CaptureInterruptionHandler.classifyRuntimeErrorCode(.sessionNotRunning, localizedDescription: "会话未运行"),
            .runtimeError(message: "会话未运行")
        )
    }

    func testProgressCheckpointAutoStopAndRecoveredRecordingMetadata() {
        let scoredProgress = CaptureStatusBannerBuilder.progressCheckpointLabel(
            elapsedSeconds: 1125,
            gameTitle: "第 2 局",
            hasActiveScore: true
        )
        XCTAssertEqual(scoredProgress, "第 2 局 18:45")
        let storageSaved = CaptureStatusBannerBuilder.autoStoppedSavedMessage(
            reason: .storageLow,
            progressLabel: scoredProgress,
            isSilent: false,
            analysisPersistenceMessage: nil
        )
        XCTAssertEqual(storageSaved, "可用存储即将耗尽，录像已安全保存到 第 2 局 18:45，可立即回放。")

        let hourProgress = CaptureStatusBannerBuilder.progressCheckpointLabel(
            elapsedSeconds: 3665,
            gameTitle: "第 1 局",
            hasActiveScore: false
        )
        XCTAssertEqual(hourProgress, "1:01:05")
        let thermalSaved = CaptureStatusBannerBuilder.autoStoppedSavedMessage(
            reason: .thermalCritical,
            progressLabel: hourProgress,
            isSilent: true,
            analysisPersistenceMessage: nil
        )
        XCTAssertEqual(thermalSaved, "设备温度过高，无声录像已安全保存到 1:01:05，请待降温后再继续录制。")

        let recoveredSilentMeta = CaptureRecordingMetadataBuilder.build(
            recordingNumber: 2,
            audioStatus: .silent(.permissionDenied),
            markerDescriptions: [],
            isRecovered: true
        )
        XCTAssertEqual(recoveredSilentMeta.tags, ["本地", "本机录像", "无声", "中断恢复"])
        XCTAssertTrue(recoveredSilentMeta.reviewNotes.contains("异常中断恢复"))
    }
}
