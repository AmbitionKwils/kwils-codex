import AVFoundation
import Combine
import CoreMedia
import XCTest
@testable import Kwils

@MainActor
final class RecordPhase5CaptureTests: XCTestCase {
    func testSimulatedRecorderPauseResumeStopProducesPlayableLocalAsset() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-record-phase5-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let first = root.appendingPathComponent("segment-0001.mov")
        let second = root.appendingPathComponent("segment-0002.mov")
        let output = root.appendingPathComponent("primary.mov")
        let firstFinished = expectation(description: "first recording segment finished")
        let secondFinished = expectation(description: "second recording segment finished")
        let recordingFinished = expectation(description: "merged recording finished")
        var finalURL: URL?

        let recorder = CameraRecorder(mode: .simulatedUITest)
        recorder.onSegmentFinished = { url, succeeded, _ in
            XCTAssertTrue(succeeded)
            if url == first { firstFinished.fulfill() }
            if url == second { secondFinished.fulfill() }
        }
        recorder.onRecordingFinished = { url in
            finalURL = url
            recordingFinished.fulfill()
        }

        recorder.prepare()
        XCTAssertEqual(recorder.state, .ready)
        recorder.startRecording(to: first, exportURL: output)
        XCTAssertEqual(recorder.state, .recording)

        recorder.pauseRecording()
        await fulfillment(of: [firstFinished], timeout: 8)
        XCTAssertEqual(recorder.state, .paused)
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.path))

        recorder.resumeRecording(to: second)
        XCTAssertEqual(recorder.state, .recording)
        recorder.stopRecording()
        await fulfillment(of: [secondFinished, recordingFinished], timeout: 12)

        let savedURL = try XCTUnwrap(finalURL)
        XCTAssertEqual(savedURL, output)
        XCTAssertTrue(FileManager.default.fileExists(atPath: savedURL.path))
        let attributes = try FileManager.default.attributesOfItem(atPath: savedURL.path)
        XCTAssertGreaterThan((attributes[.size] as? NSNumber)?.int64Value ?? 0, 0)

        let asset = AVURLAsset(url: savedURL)
        let duration = try await asset.load(.duration)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertGreaterThan(duration.seconds, 0)
        XCTAssertEqual(videoTracks.count, 1)
    }

    func testSimulatedSnapshotWritesNonEmptyJPEG() async throws {
        let recorder = CameraRecorder(mode: .simulatedUITest)
        recorder.prepare()

        let capturedURL = await recorder.captureSnapshot()
        let snapshotURL = try XCTUnwrap(capturedURL)
        defer { try? FileManager.default.removeItem(at: snapshotURL) }
        let attributes = try FileManager.default.attributesOfItem(atPath: snapshotURL.path)

        XCTAssertEqual(snapshotURL.pathExtension.lowercased(), "jpg")
        XCTAssertGreaterThan((attributes[.size] as? NSNumber)?.int64Value ?? 0, 0)
    }

    func testCourtAndPersonProviderFailuresDoNotAffectCapture() async throws {
        let recorder = CameraRecorder(
            mode: .simulatedUITest,
            courtRegionProvider: FailingCourtRegionProvider(),
            personRegionProvider: FailingPersonRegionProvider()
        )
        recorder.prepare()
        XCTAssertEqual(recorder.state, .ready)

        let frame = try Self.makePixelBuffer()
        let court = await recorder.detectCourt(in: frame)
        let people = await recorder.detectPeople(in: frame)

        XCTAssertNil(court)
        XCTAssertEqual(people.count, 0)
        XCTAssertNil(people.unionBox)
        XCTAssertNil(recorder.courtStatus)
        XCTAssertEqual(recorder.state, .ready)

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-record-ai-isolation-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let finished = expectation(description: "recording still finishes after AI assist failure")
        recorder.onRecordingFinished = { _ in finished.fulfill() }
        recorder.startRecording(
            to: root.appendingPathComponent("segment-0001.mov"),
            exportURL: root.appendingPathComponent("primary.mov")
        )
        XCTAssertEqual(recorder.state, .recording)
        recorder.stopRecording()
        await fulfillment(of: [finished], timeout: 12)
        XCTAssertEqual(recorder.state, .ready)
    }

    func testCourtProviderObservationMapsToCourtStatus() async throws {
        let recorder = CameraRecorder(
            mode: .simulatedUITest,
            courtRegionProvider: FixedCourtRegionProvider(
                observation: CourtRegionObservation(
                    boundingBox: CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4),
                    confidence: 0.8
                )
            )
        )
        let detected = try await Self.detectCourt(with: recorder)
        let result = try XCTUnwrap(detected)
        XCTAssertEqual(result.coverage, 0.16, accuracy: 0.0001)
        XCTAssertEqual(result.confidence, 0.8, accuracy: 0.0001)

        for _ in 0..<20 where recorder.courtStatus == nil { await Task.yield() }
        let status = try XCTUnwrap(recorder.courtStatus)
        XCTAssertTrue(status.detected)
        XCTAssertTrue(status.centered)
    }

    func testVisionCourtProviderOnBlankFrameReturnsNoRegion() throws {
        XCTAssertNil(try VisionCourtRegionProvider().detectCourtRegion(in: Self.makePixelBuffer()))
    }

    func testStopWaitsForInFlightSegmentInsteadOfFinalizingEarly() {
        XCTAssertEqual(CameraRecorder.stopDisposition(hasInFlightSegment: false, simulated: false), .finalizeNow)
        XCTAssertEqual(CameraRecorder.stopDisposition(hasInFlightSegment: false, simulated: true), .finalizeNow)
        XCTAssertEqual(
            CameraRecorder.stopDisposition(hasInFlightSegment: true, simulated: false),
            .stopOutputOrAwaitSegment
        )
        XCTAssertEqual(
            CameraRecorder.stopDisposition(hasInFlightSegment: true, simulated: true),
            .finishSimulatedSegment
        )
    }

    func testInterruptionTreatsFinishedRecorderAsSaveInProgress() {
        typealias VM = RecordViewModel
        XCTAssertEqual(VM.interruptedRecorderAction(for: .recording, recordingDelivered: false), .stop)
        XCTAssertEqual(VM.interruptedRecorderAction(for: .paused, recordingDelivered: false), .stop)
        XCTAssertEqual(VM.interruptedRecorderAction(for: .finalizing, recordingDelivered: false), .awaitSave)
        XCTAssertEqual(VM.interruptedRecorderAction(for: .ready, recordingDelivered: true), .awaitSave)
        XCTAssertEqual(VM.interruptedRecorderAction(for: .ready, recordingDelivered: false), .fail)
        XCTAssertEqual(VM.interruptedRecorderAction(for: .starting, recordingDelivered: false), .wait)
        XCTAssertEqual(VM.interruptedRecorderAction(for: .failed("merge"), recordingDelivered: false), .fail)
    }

    func testSimulatedRecorderFinalizesExactlyOnceWhenStoppedWhilePaused() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-record-finalize-once-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let recorder = CameraRecorder(mode: .simulatedUITest)
        let paused = expectation(description: "segment closed on pause")
        let finished = expectation(description: "recording delivered once")
        finished.assertForOverFulfill = true
        recorder.onSegmentFinished = { _, _, _ in paused.fulfill() }
        recorder.onRecordingFinished = { _ in finished.fulfill() }

        recorder.prepare()
        recorder.startRecording(
            to: root.appendingPathComponent("segment-0001.mov"),
            exportURL: root.appendingPathComponent("primary.mov")
        )
        recorder.pauseRecording()
        await fulfillment(of: [paused], timeout: 8)
        recorder.stopRecording()
        recorder.stopRecording()
        await fulfillment(of: [finished], timeout: 12)
        XCTAssertEqual(recorder.state, .ready)
    }

    func testSimulatedRecorderLocksLandscapeOrientationAcrossPauseResumeAndUnlocksAfterSave() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-record-orientation-lock-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let recorder = CameraRecorder(mode: .simulatedUITest)
        let firstPaused = expectation(description: "first landscape segment paused")
        let finished = expectation(description: "merged landscape recording finished")
        recorder.onSegmentFinished = { url, succeeded, _ in
            XCTAssertTrue(succeeded)
            if url.lastPathComponent == "segment-0001.mov" {
                firstPaused.fulfill()
            }
        }
        recorder.onRecordingFinished = { _ in finished.fulfill() }

        recorder.prepare()
        recorder.applyOrientationSample(captureAngle: 0, previewAngle: 90, isFrontCamera: false)
        XCTAssertEqual(recorder.captureOrientationLabel, "横屏")
        XCTAssertEqual(recorder.controlRotationDegrees, 90)
        XCTAssertEqual(recorder.previewOverlayOrientation, .right)

        recorder.startRecording(
            to: root.appendingPathComponent("segment-0001.mov"),
            exportURL: root.appendingPathComponent("primary.mov")
        )
        XCTAssertTrue(recorder.currentCaptureOrientation.isCaptureAngleLocked)
        XCTAssertEqual(recorder.currentCaptureOrientation.effectiveCaptureAngle, 0)
        XCTAssertEqual(recorder.captureOrientationLabel, "横屏 · 已锁定")

        // Device tilts to portrait during recording: capture angle stays locked at 0° landscape.
        recorder.applyOrientationSample(captureAngle: 90)
        XCTAssertEqual(recorder.currentCaptureOrientation.effectiveCaptureAngle, 0)
        XCTAssertEqual(recorder.captureOrientationLabel, "横屏 · 已锁定")
        XCTAssertEqual(recorder.previewOverlayOrientation, .right)

        recorder.pauseRecording()
        await fulfillment(of: [firstPaused], timeout: 8)

        // Device rotates to landscapeRight while paused: resumed segment still inherits 0° session lock.
        recorder.applyOrientationSample(captureAngle: 180)
        recorder.resumeRecording(to: root.appendingPathComponent("segment-0002.mov"))
        XCTAssertEqual(recorder.currentCaptureOrientation.effectiveCaptureAngle, 0)

        recorder.stopRecording()
        await fulfillment(of: [finished], timeout: 12)

        // After finalization, lock releases and live orientation (180° landscapeRight) becomes active.
        XCTAssertFalse(recorder.currentCaptureOrientation.isCaptureAngleLocked)
        XCTAssertEqual(recorder.currentCaptureOrientation.effectiveCaptureAngle, 180)
        XCTAssertEqual(recorder.captureOrientationLabel, "横屏")
        XCTAssertEqual(recorder.controlRotationDegrees, -90)
        XCTAssertEqual(recorder.previewOverlayOrientation, .left)
    }

    func testSimulatedRecorderDefaultsTo1080p60AndWithAudio() {
        let recorder = CameraRecorder(mode: .simulatedUITest)
        recorder.prepare()

        XCTAssertEqual(recorder.state, .ready)
        XCTAssertEqual(recorder.audioStatus, .withAudio)
        XCTAssertFalse(recorder.audioStatus.isSilent)
        XCTAssertEqual(recorder.activeVideoProfile?.width, 1920)
        XCTAssertEqual(recorder.activeVideoProfile?.height, 1080)
        XCTAssertEqual(recorder.activeVideoProfile?.targetFPS, 60)
        XCTAssertEqual(recorder.activeVideoProfile?.actualFPS, 60)
        XCTAssertNil(recorder.videoFormatFallbackReason)
        XCTAssertEqual(recorder.activeFormatLabel, "1920x1080 · 60 FPS")
        XCTAssertEqual(
            RecordViewModel.formatAndFPSLabel(profile: recorder.activeVideoProfile, formatSummary: recorder.activeFormatLabel),
            "1080P / 60FPS"
        )
        XCTAssertFalse(recorder.captureSource.detail?.contains("无声") ?? false)
    }

    func testSimulatedRecorderSupportsSilentRecordingAnd30FPSFallbackMetadata() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-record-silent-fallback-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let fallbackProfile = CaptureVideoProfileMetadata(
            width: 1920,
            height: 1080,
            targetFPS: 60,
            actualFPS: 30,
            fallbackReason: .deviceDoesNotSupport60FPS
        )
        let recorder = CameraRecorder(
            mode: .simulatedUITest,
            courtRegionProvider: FailingCourtRegionProvider(),
            personRegionProvider: FailingPersonRegionProvider()
        )
        recorder.configureSimulatedEnvironment(
            audioStatus: .silent(.permissionDenied),
            videoProfile: fallbackProfile
        )
        recorder.prepare()

        XCTAssertEqual(recorder.state, .ready)
        XCTAssertTrue(recorder.audioStatus.isSilent)
        XCTAssertEqual(recorder.audioStatus.reason, .permissionDenied)
        XCTAssertEqual(recorder.videoFormatFallbackReason, .deviceDoesNotSupport60FPS)
        XCTAssertEqual(recorder.activeFormatLabel, "1920x1080 · 30 FPS")
        XCTAssertTrue(recorder.captureSource.detail?.contains("无声") == true)

        let first = root.appendingPathComponent("segment-0001.mov")
        let second = root.appendingPathComponent("segment-0002.mov")
        let output = root.appendingPathComponent("primary.mov")
        let paused = expectation(description: "silent first segment paused")
        let finished = expectation(description: "silent merged recording finished")
        var deliveredURL: URL?

        recorder.onSegmentFinished = { url, succeeded, _ in
            XCTAssertTrue(succeeded)
            if url == first { paused.fulfill() }
        }
        recorder.onRecordingFinished = { url in
            deliveredURL = url
            finished.fulfill()
        }

        recorder.startRecording(to: first, exportURL: output)
        // AI assist failure must not disrupt silent recording.
        let frame = try Self.makePixelBuffer()
        _ = await recorder.detectCourt(in: frame)
        _ = await recorder.detectPeople(in: frame)

        recorder.pauseRecording()
        await fulfillment(of: [paused], timeout: 8)
        recorder.resumeRecording(to: second)
        recorder.stopRecording()
        await fulfillment(of: [finished], timeout: 12)

        let savedURL = try XCTUnwrap(deliveredURL)
        let asset = AVURLAsset(url: savedURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(videoTracks.count, 1)
        XCTAssertTrue(audioTracks.isEmpty)
    }

    // stopRecording enters .finalizing synchronously. @Published replays the current
    // state even if export already ended. The recorder sets .ready and delivers the
    // URL in the same MainActor turn, before this test can resume on MainActor.
    private func waitForSimulatedStop(_ recorder: CameraRecorder) async {
        for await state in recorder.$state.first(where: { $0 != .finalizing }).values {
            XCTAssertEqual(state, .ready)
            return
        }
        XCTFail("Recorder state stream ended during finalization")
    }

    func testCaptureCoordinatorPersistsSilentSessionAndLabelsSavedClip() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-record-coordinator-silent-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let suiteName = "com.kwils.tests.record.silent.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AppStore(defaults: defaults)
        let media = MediaStore(
            seedIfEmpty: false,
            monitorConnectivity: false,
            persistence: MediaPersistenceRepository(url: nil)
        )
        let recorder = CameraRecorder(mode: .simulatedUITest)
        recorder.configureSimulatedEnvironment(audioStatus: .silent(.permissionDenied))
        recorder.prepare()

        let sessionManager = RecordingSessionManager(rootURL: root)
        let coordinator = CaptureCoordinator(
            permissionService: CapturePermissionService(),
            captureEngine: CaptureEngine(recorder: recorder),
            recordingEngine: RecordingEngine(recorder: recorder),
            sessionManager: sessionManager
        )
        coordinator.configure(store: store, media: media)

        var segmentUpdate: Task<Void, Never>?
        recorder.onSegmentFinished = { url, succeeded, duration in
            XCTAssertNil(segmentUpdate)
            XCTAssertTrue(succeeded)
            segmentUpdate = Task {
                await coordinator.segmentFinished(at: url, succeeded: succeeded, duration: duration)
            }
        }
        var mergedURL: URL?
        recorder.onRecordingFinished = { url in
            XCTAssertNil(mergedURL)
            mergedURL = url
        }

        let startResult = try await coordinator.startRecording()
        XCTAssertTrue(startResult.preflight.canStart)
        XCTAssertTrue(startResult.preflight.isSilentRecording)
        XCTAssertEqual(startResult.session.audioMode, .silent)
        XCTAssertEqual(startResult.session.audioDegradationReason, .permissionDenied)
        XCTAssertEqual(startResult.session.videoProfile?.actualFPS, 60)

        try await coordinator.stopRecording()
        await waitForSimulatedStop(recorder)
        let update = try XCTUnwrap(segmentUpdate)
        await update.value

        let finalURL = try XCTUnwrap(mergedURL)
        let saveResult = try await coordinator.saveFinishedRecording(
            at: finalURL,
            durationSeconds: 3,
            courtName: "Kwils Record",
            motionReport: nil,
            liveMarkers: [],
            audioStatus: recorder.audioStatus
        )

        XCTAssertTrue(saveResult.session.isSilentRecording)
        XCTAssertEqual(saveResult.session.audioDegradationReason, .permissionDenied)
        XCTAssertEqual(saveResult.session.videoProfile?.actualFPS, 60)
        XCTAssertTrue(saveResult.recording.title.contains("无声"))
        XCTAssertTrue(saveResult.recording.tags.contains("无声"))
        XCTAssertTrue(saveResult.recording.reviewNotes.contains("无声录像"))
        XCTAssertTrue(media.asset(saveResult.recording.id)?.title.contains("无声") == true)
    }

    func testFramesPerSecondHandlesValidAndInvalidCMTimesSafely() {
        XCTAssertEqual(CameraRecorder.framesPerSecond(for: CMTime(value: 1, timescale: 60), fallback: 30), 60)
        XCTAssertEqual(CameraRecorder.framesPerSecond(for: CMTime(value: 1001, timescale: 60000), fallback: 30), 60)
        XCTAssertEqual(CameraRecorder.framesPerSecond(for: CMTime(value: 1, timescale: 30), fallback: 60), 30)
        XCTAssertEqual(CameraRecorder.framesPerSecond(for: .invalid, fallback: 30), 30)
        XCTAssertEqual(CameraRecorder.framesPerSecond(for: .indefinite, fallback: 30), 30)
        XCTAssertEqual(CameraRecorder.framesPerSecond(for: .zero, fallback: 30), 30)
    }

    func testPermissionServiceOnlyBlocksOnCameraAndReportsMicrophoneAsSilentNotice() {
        XCTAssertNil(CapturePermissionService.missingCameraPermissionMessage(videoStatus: .authorized))
        XCTAssertNotNil(CapturePermissionService.missingCameraPermissionMessage(videoStatus: .denied))
        XCTAssertNil(CapturePermissionService.microphoneSilentNotice(audioStatus: .authorized))
        XCTAssertEqual(
            CapturePermissionService.microphoneSilentNotice(audioStatus: .denied),
            "麦克风未授权，当前为无声录像"
        )
    }

    func testFileOutputErrorClassificationIdentifiesDiskFullAndInterruption() {
        XCTAssertEqual(CameraRecorder.classifyFileOutputError(nil), .normal)

        let diskFullSaved = NSError(
            domain: AVFoundationErrorDomain,
            code: AVError.Code.diskFull.rawValue,
            userInfo: [AVErrorRecordingSuccessfullyFinishedKey: true]
        )
        XCTAssertEqual(
            CameraRecorder.classifyFileOutputError(diskFullSaved),
            .diskFull(savedSuccessfully: true)
        )
        XCTAssertTrue(CameraRecorder.classifyFileOutputError(diskFullSaved).succeeded)

        let diskFullFailed = NSError(
            domain: AVFoundationErrorDomain,
            code: AVError.Code.diskFull.rawValue,
            userInfo: [AVErrorRecordingSuccessfullyFinishedKey: false]
        )
        XCTAssertEqual(
            CameraRecorder.classifyFileOutputError(diskFullFailed),
            .diskFull(savedSuccessfully: false)
        )
        XCTAssertFalse(CameraRecorder.classifyFileOutputError(diskFullFailed).succeeded)

        let interruptedSaved = NSError(
            domain: AVFoundationErrorDomain,
            code: AVError.Code.sessionWasInterrupted.rawValue,
            userInfo: [AVErrorRecordingSuccessfullyFinishedKey: true]
        )
        XCTAssertEqual(
            CameraRecorder.classifyFileOutputError(interruptedSaved),
            .interrupted(savedSuccessfully: true)
        )
    }

    func testSimulatedRecorderThermalThrottleStepsDownTo30FPSAndRestoresOnlyWhenIdle() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-record-thermal-throttle-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let recorder = CameraRecorder(mode: .simulatedUITest)
        let finished = expectation(description: "throttled recording finished")
        recorder.onRecordingFinished = { _ in finished.fulfill() }

        recorder.prepare()
        XCTAssertEqual(recorder.activeVideoProfile?.actualFPS, 60)
        XCTAssertFalse(recorder.isThermalFrameRateThrottled)

        recorder.startRecording(
            to: root.appendingPathComponent("segment-0001.mov"),
            exportURL: root.appendingPathComponent("primary.mov")
        )
        XCTAssertEqual(recorder.state, .recording)

        var stepDownApplied = false
        recorder.applyThermalFrameRateLimit(30) { applied in
            stepDownApplied = applied
        }
        XCTAssertTrue(stepDownApplied)
        XCTAssertTrue(recorder.isThermalFrameRateThrottled)
        XCTAssertEqual(recorder.activeVideoProfile?.actualFPS, 30)
        XCTAssertEqual(recorder.videoFormatFallbackReason, .thermalThrottled)
        XCTAssertEqual(recorder.state, .recording)

        // Must refuse restore while capture is active.
        var restoredMidRecording = true
        recorder.restoreThermalFrameRateIfNeeded { restored in
            restoredMidRecording = restored
        }
        XCTAssertFalse(restoredMidRecording)
        XCTAssertEqual(recorder.activeVideoProfile?.actualFPS, 30)

        recorder.stopRecording()
        await fulfillment(of: [finished], timeout: 12)
        XCTAssertEqual(recorder.state, .ready)

        var restoredIdle = false
        recorder.restoreThermalFrameRateIfNeeded { restored in
            restoredIdle = restored
        }
        XCTAssertTrue(restoredIdle)
        XCTAssertFalse(recorder.isThermalFrameRateThrottled)
        XCTAssertEqual(recorder.activeVideoProfile?.actualFPS, 60)
        XCTAssertNil(recorder.videoFormatFallbackReason)
    }

    func testRecordViewModelBlocksStartOnLowStorageAndThermalCritical() async throws {
        let storageRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-vm-preflight-storage-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: storageRoot) }

        let storageSuite = "com.kwils.tests.vm.storage.\(UUID().uuidString)"
        let storageDefaults = try XCTUnwrap(UserDefaults(suiteName: storageSuite))
        defer { storageDefaults.removePersistentDomain(forName: storageSuite) }

        let storageStore = AppStore(defaults: storageDefaults)
        let storageMedia = MediaStore(
            seedIfEmpty: false,
            monitorConnectivity: false,
            persistence: MediaPersistenceRepository(url: nil)
        )
        let lowStorageVM = RecordViewModel(
            recorder: CameraRecorder(mode: .simulatedUITest),
            sessionManager: RecordingSessionManager(rootURL: storageRoot),
            availableStorageBytesProvider: { 100 * 1024 * 1024 },
            thermalStateProvider: { .nominal }
        )
        lowStorageVM.configureIfNeeded(store: storageStore, media: storageMedia)
        for _ in 0..<40 where lowStorageVM.state != .ready {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(lowStorageVM.state, .ready)
        XCTAssertEqual(lowStorageVM.storageLevel, .critical)

        lowStorageVM.primaryAction()
        for _ in 0..<40 {
            if case .failed = lowStorageVM.state { break }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(lowStorageVM.state, .failed(.storageLow))
        XCTAssertTrue(lowStorageVM.bannerMessage?.contains("100MB") == true)
        XCTAssertTrue(lowStorageVM.bannerMessage?.contains("500MB") == true)
        lowStorageVM.shutdown()

        let thermalRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-vm-preflight-thermal-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: thermalRoot) }

        let thermalSuite = "com.kwils.tests.vm.thermal.\(UUID().uuidString)"
        let thermalDefaults = try XCTUnwrap(UserDefaults(suiteName: thermalSuite))
        defer { thermalDefaults.removePersistentDomain(forName: thermalSuite) }

        let thermalStore = AppStore(defaults: thermalDefaults)
        let thermalMedia = MediaStore(
            seedIfEmpty: false,
            monitorConnectivity: false,
            persistence: MediaPersistenceRepository(url: nil)
        )
        let hotVM = RecordViewModel(
            recorder: CameraRecorder(mode: .simulatedUITest),
            sessionManager: RecordingSessionManager(rootURL: thermalRoot),
            availableStorageBytesProvider: { 4 * 1024 * 1024 * 1024 },
            thermalStateProvider: { .critical }
        )
        hotVM.configureIfNeeded(store: thermalStore, media: thermalMedia)
        for _ in 0..<40 where hotVM.state != .ready {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(hotVM.state, .ready)
        XCTAssertEqual(hotVM.thermalState, .critical)

        hotVM.primaryAction()
        for _ in 0..<40 {
            if case .failed = hotVM.state { break }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(hotVM.state, .failed(.thermalWarning))
        XCTAssertTrue(hotVM.bannerMessage?.contains("温度过高") == true)
        hotVM.shutdown()
    }

    func testRecordViewModelStorageCriticalMidRecordingTriggersSafeStopWithGameProgressMessage() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-vm-storage-safestop-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let suiteName = "com.kwils.tests.vm.safestop.storage.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let storageBox = MutableAtomicStorage(initial: 4 * 1024 * 1024 * 1024)
        let store = AppStore(defaults: defaults)
        let media = MediaStore(
            seedIfEmpty: false,
            monitorConnectivity: false,
            persistence: MediaPersistenceRepository(url: nil)
        )
        let vm = RecordViewModel(
            recorder: CameraRecorder(mode: .simulatedUITest),
            sessionManager: RecordingSessionManager(rootURL: root),
            availableStorageBytesProvider: { storageBox.value },
            thermalStateProvider: { .nominal }
        )
        vm.configureIfNeeded(store: store, media: media)
        for _ in 0..<40 where vm.state != .ready {
            try await Task.sleep(nanoseconds: 25_000_000)
        }

        vm.primaryAction()
        for _ in 0..<40 where vm.state != .recording {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(vm.state, .recording)
        _ = vm.scoreViewModel.tapScore(for: .home, fallbackElapsedSeconds: 5)

        storageBox.value = nil
        vm.checkStorageProtectionDuringRecording()
        XCTAssertEqual(vm.state, .recording)
        XCTAssertEqual(vm.storageLevel, .unknown)
        XCTAssertEqual(vm.freeSpaceSummary, "可用存储未知")

        // Drop below 1GB warning first -> stays recording with warning pill.
        storageBox.value = 700 * 1024 * 1024
        vm.checkStorageProtectionDuringRecording()
        XCTAssertEqual(vm.state, .recording)
        XCTAssertEqual(vm.storageLevel, .warning)
        XCTAssertTrue(vm.bannerMessage?.contains("700MB") == true)

        // Drop below 200MB critical -> triggers safe-stop and saves recording.
        storageBox.value = 150 * 1024 * 1024
        vm.checkStorageProtectionDuringRecording()
        for _ in 0..<120 where vm.latestRecording == nil {
            try await Task.sleep(nanoseconds: 50_000_000)
        }

        let saved = try XCTUnwrap(vm.latestRecording)
        XCTAssertNotNil(saved.localURL)
        XCTAssertEqual(vm.state, .interrupted)
        XCTAssertTrue(vm.bannerMessage?.contains("已安全保存到") == true)
        XCTAssertTrue(vm.bannerMessage?.contains("第 1 局") == true)
        vm.shutdown()
    }

    func testRecordViewModelThermalSeriousDegradesFPSAndCriticalSafeStopsAndSaves() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-vm-thermal-safestop-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let suiteName = "com.kwils.tests.vm.safestop.thermal.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let thermalBox = MutableAtomicThermal(initial: .nominal)
        let store = AppStore(defaults: defaults)
        let media = MediaStore(
            seedIfEmpty: false,
            monitorConnectivity: false,
            persistence: MediaPersistenceRepository(url: nil)
        )
        let vm = RecordViewModel(
            recorder: CameraRecorder(mode: .simulatedUITest),
            sessionManager: RecordingSessionManager(rootURL: root),
            availableStorageBytesProvider: { 4 * 1024 * 1024 * 1024 },
            thermalStateProvider: { thermalBox.value }
        )
        vm.configureIfNeeded(store: store, media: media)
        for _ in 0..<40 where vm.state != .ready {
            try await Task.sleep(nanoseconds: 25_000_000)
        }

        vm.primaryAction()
        for _ in 0..<40 where vm.state != .recording {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(vm.state, .recording)

        // Serious thermal pressure steps down 60 -> 30fps without stopping capture.
        thermalBox.value = .serious
        vm.evaluateThermalProtection(for: .serious)
        for _ in 0..<40 where vm.activeVideoProfile?.actualFPS != 30 {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(vm.state, .recording)
        XCTAssertEqual(vm.activeVideoProfile?.actualFPS, 30)
        XCTAssertEqual(vm.videoFormatFallbackReason, .thermalThrottled)
        XCTAssertTrue(vm.bannerMessage?.contains("降帧") == true)

        // Critical thermal pressure proactively safe-stops and saves the match.
        thermalBox.value = .critical
        vm.evaluateThermalProtection(for: .critical)
        for _ in 0..<120 where vm.latestRecording == nil {
            try await Task.sleep(nanoseconds: 50_000_000)
        }

        XCTAssertNotNil(vm.latestRecording?.localURL)
        XCTAssertEqual(vm.state, .interrupted)
        XCTAssertTrue(vm.bannerMessage?.contains("设备温度过高") == true)
        XCTAssertTrue(vm.bannerMessage?.contains("已安全保存到") == true)
        vm.shutdown()
    }

    func testCoordinatorKeepsPlayableCrashSegmentOnlyAfterConfirmation() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-crash-recovery-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        // Produce a genuine playable .mov using simulated recorder to simulate a flushed fragmented segment.
        let producerRecorder = CameraRecorder(mode: .simulatedUITest)
        var producedURL: URL?
        let sourceSegment = root.appendingPathComponent("producer-segment.mov")
        let sourceExport = root.appendingPathComponent("producer-export.mov")
        producerRecorder.onRecordingFinished = { url in
            XCTAssertNil(producedURL)
            producedURL = url
        }
        producerRecorder.prepare()
        producerRecorder.startRecording(to: sourceSegment, exportURL: sourceExport)
        producerRecorder.stopRecording()
        await waitForSimulatedStop(producerRecorder)
        let exportedURL = try XCTUnwrap(producedURL)
        XCTAssertEqual(exportedURL, sourceExport)

        // Simulate a mid-recording crash: manifest still `.recording` and segment still `.writing`,
        // plus a live score checkpoint in analysis.json.
        let crashedManager = RecordingSessionManager(rootURL: root)
        let crashedSession = try await crashedManager.createSession(
            primaryCameraId: "camera-1",
            cameraIds: ["camera-1"],
            audioMode: .silent,
            audioDegradationReason: .permissionDenied
        )
        let writingSegmentURL = try await crashedManager.reserveNextSegment(cameraId: "camera-1")
        try FileManager.default.copyItem(at: exportedURL, to: writingSegmentURL)
        let checkpoint = RecordScoreSessionEventMerger.makeLiveCheckpoint(
            sessionID: crashedSession.id,
            elapsed: SessionTimelineTimestamp(seconds: 42),
            scoreEvents: [],
            scoreline: "15-12"
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        _ = try await crashedManager.writeAnalysisData(try encoder.encode(checkpoint), sessionID: crashedSession.id)

        // Relaunch coordinator and run crash recovery.
        let suiteName = "com.kwils.tests.crash.recovery.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AppStore(defaults: defaults)
        let media = MediaStore(
            seedIfEmpty: false,
            monitorConnectivity: false,
            persistence: MediaPersistenceRepository(url: nil)
        )
        let relaunchedManager = RecordingSessionManager(rootURL: root)
        let relaunchedRecorder = CameraRecorder(mode: .simulatedUITest)
        let coordinator = CaptureCoordinator(
            permissionService: CapturePermissionService(),
            captureEngine: CaptureEngine(recorder: relaunchedRecorder),
            recordingEngine: RecordingEngine(recorder: relaunchedRecorder),
            sessionManager: relaunchedManager
        )
        coordinator.configure(store: store, media: media)

        let corruptSegmentURL = try await crashedManager.reserveNextSegment(cameraId: "camera-1")
        try Data("truncated-header".utf8).write(to: corruptSegmentURL)
        let notices = try await coordinator.loadRecordingRecoveryNotices()
        let notice = try XCTUnwrap(notices.first)
        XCTAssertEqual(notices.count, 1)
        XCTAssertEqual(notice.keptSegmentIndices, [0])
        XCTAssertEqual(notice.reviewCount, 1)
        XCTAssertFalse(store.recordings.contains { $0.tags.contains("中断恢复") })
        let beforeConfirmation = try await relaunchedManager.loadManifest(sessionID: crashedSession.id)
        XCTAssertNil(beforeConfirmation.playbackURL)

        let recoveredRecording = try await coordinator.keepRecoveredRecording(notice)
        XCTAssertTrue(recoveredRecording.title.contains("不完整"))
        XCTAssertNotEqual(recoveredRecording.localURL, writingSegmentURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: writingSegmentURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: corruptSegmentURL.path))
        XCTAssertTrue(recoveredRecording.tags.contains("中断恢复"))
        XCTAssertTrue(recoveredRecording.tags.contains("无声"))
        XCTAssertEqual(recoveredRecording.scoreline, "15-12")
        XCTAssertNotNil(recoveredRecording.localURL)

        let persistedManifest = try await relaunchedManager.loadManifest(sessionID: crashedSession.id)
        XCTAssertEqual(persistedManifest.status, .interrupted)
        XCTAssertEqual(persistedManifest.localState, .available)
        XCTAssertEqual(persistedManifest.segments.first?.status, .complete)
        XCTAssertNotNil(persistedManifest.playbackURL)

        let secondRun = try await coordinator.loadRecordingRecoveryNotices()
        XCTAssertTrue(secondRun.isEmpty)
        do {
            _ = try await coordinator.keepRecoveredRecording(notice)
            XCTFail("The same recovery must not be kept twice")
        } catch RecordingSessionManager.SessionError.recoveryUnavailable {
            // The persisted playback resolves the recovery.
        }
        XCTAssertEqual(store.recordings.filter { $0.tags.contains("中断恢复") }.count, 1)
    }

    func testRecordViewModelInterruptionEndedWhileSavingAutoRecoversToReadyAfterSave() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-vm-interrupt-recover-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let suiteName = "com.kwils.tests.vm.interrupt.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AppStore(defaults: defaults)
        let media = MediaStore(
            seedIfEmpty: false,
            monitorConnectivity: false,
            persistence: MediaPersistenceRepository(url: nil)
        )
        let vm = RecordViewModel(
            recorder: CameraRecorder(mode: .simulatedUITest),
            sessionManager: RecordingSessionManager(rootURL: root),
            availableStorageBytesProvider: { 4 * 1024 * 1024 * 1024 },
            thermalStateProvider: { .nominal }
        )
        vm.configureIfNeeded(store: store, media: media)
        for _ in 0..<40 where vm.state != .ready {
            try await Task.sleep(nanoseconds: 25_000_000)
        }

        vm.primaryAction()
        for _ in 0..<40 where vm.state != .recording {
            try await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTAssertEqual(vm.state, .recording)

        // Incoming call interrupts capture, then ends while save is still in flight.
        vm.handleInterruption(.interrupted(
            .sessionInterrupted,
            reason: .audioSessionInterrupted,
            message: CaptureInterruptionReason.audioSessionInterrupted.userMessage
        ))
        XCTAssertEqual(vm.state, .interrupted)
        vm.handleInterruption(.interruptionEnded)

        // Wait until save completes AND deferred recovery transitions back to ready.
        for _ in 0..<120 where vm.latestRecording == nil || vm.state != .ready {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertNotNil(vm.latestRecording?.localURL)
        XCTAssertEqual(vm.state, .ready)
        XCTAssertTrue(vm.bannerMessage?.contains("已安全保存到") == true)
        vm.shutdown()
    }

    private static func detectCourt(with recorder: CameraRecorder) async throws -> (coverage: Double, confidence: Double)? {
        let frame = try makePixelBuffer()
        return await recorder.detectCourt(in: frame)
    }

    private static func makePixelBuffer() throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            64,
            64,
            kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary,
            &buffer
        )
        XCTAssertEqual(status, kCVReturnSuccess)
        let pixelBuffer = try XCTUnwrap(buffer)
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        if let base = CVPixelBufferGetBaseAddress(pixelBuffer) {
            memset(base, 0, CVPixelBufferGetDataSize(pixelBuffer))
        }
        CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
        return pixelBuffer
    }
}

private struct AssistFailure: Error {}

private struct FailingCourtRegionProvider: CourtRegionProviding {
    func detectCourtRegion(in pixelBuffer: CVPixelBuffer) throws -> CourtRegionObservation? {
        throw AssistFailure()
    }
}

private struct FailingPersonRegionProvider: PersonRegionProviding {
    func detectPersonRegions(in pixelBuffer: CVPixelBuffer) throws -> [CGRect] {
        throw AssistFailure()
    }
}

private struct FixedCourtRegionProvider: CourtRegionProviding {
    let observation: CourtRegionObservation

    func detectCourtRegion(in pixelBuffer: CVPixelBuffer) throws -> CourtRegionObservation? {
        observation
    }
}

private final class MutableAtomicStorage: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: Int64?

    init(initial: Int64) {
        storage = initial
    }

    var value: Int64? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
        set {
            lock.lock()
            storage = newValue
            lock.unlock()
        }
    }
}

private final class MutableAtomicThermal: @unchecked Sendable {
    private let lock = NSLock()
    private var state: CaptureThermalState

    init(initial: CaptureThermalState) {
        state = initial
    }

    var value: CaptureThermalState {
        get {
            lock.lock()
            defer { lock.unlock() }
            return state
        }
        set {
            lock.lock()
            state = newValue
            lock.unlock()
        }
    }
}
