import AVFoundation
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
