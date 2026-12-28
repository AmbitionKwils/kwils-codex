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

    private func snapshot(
        cameraAuthorized: Bool = true,
        availableStorageBytes: Int64 = CapturePreflightService.minimumFreeSpaceBytes * 2,
        remoteRequired: Bool = false,
        remoteReady: Bool = true
    ) -> CapturePreflightSnapshot {
        CapturePreflightSnapshot(
            cameraAuthorized: cameraAuthorized,
            microphoneAuthorized: true,
            sourceReady: true,
            availableStorageBytes: availableStorageBytes,
            sessionHealthy: true,
            hasActiveSession: false,
            thermalState: .nominal,
            remoteRequired: remoteRequired,
            remoteReady: remoteReady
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
