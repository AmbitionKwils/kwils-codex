import CoreMedia
import CoreVideo
import Foundation
import XCTest
@testable import Kwils

final class CourtCoordinateTransformerTests: XCTestCase {
    func testPerspectiveTransformMapsCornersAndRoundTrips() throws {
        let calibration = makeCalibration()
        let transformer = try CourtCoordinateTransformer(calibration: calibration)
        let expectedCourtCorners = [
            NormalizedPoint(x: 0, y: 0),
            NormalizedPoint(x: 1, y: 0),
            NormalizedPoint(x: 1, y: 1),
            NormalizedPoint(x: 0, y: 1),
        ]

        for (imagePoint, expectedCourtPoint) in zip(calibration.imageCorners, expectedCourtCorners) {
            let courtPoint = try XCTUnwrap(transformer.imageToCourt(imagePoint))
            XCTAssertEqual(courtPoint.x, expectedCourtPoint.x, accuracy: 0.000_001)
            XCTAssertEqual(courtPoint.y, expectedCourtPoint.y, accuracy: 0.000_001)
        }

        let original = NormalizedPoint(x: 0.43, y: 0.61)
        let courtPoint = try XCTUnwrap(transformer.imageToCourt(original))
        let roundTrip = try XCTUnwrap(transformer.courtToImage(courtPoint))
        XCTAssertEqual(roundTrip.x, original.x, accuracy: 0.000_001)
        XCTAssertEqual(roundTrip.y, original.y, accuracy: 0.000_001)
    }

    func testPreviewGeometryRoundTripsRotationMirrorAndGravity() {
        let point = NormalizedPoint(x: 0.32, y: 0.68)
        for orientation in PerceptionImageOrientation.allCases {
            for mirrored in [false, true] {
                for gravity in [PreviewGeometryTransformer.Gravity.aspectFill, .aspectFit] {
                    let imageSize = CGSize(width: 1_920, height: 1_080)
                    let viewSize = orientation == .up || orientation == .down
                        ? imageSize
                        : CGSize(width: imageSize.height, height: imageSize.width)
                    let transformer = PreviewGeometryTransformer(
                        imageSize: imageSize,
                        viewSize: viewSize,
                        orientation: orientation,
                        mirrored: mirrored,
                        gravity: gravity
                    )
                    let roundTrip = transformer.imagePoint(fromView: transformer.viewPoint(fromImage: point))
                    XCTAssertEqual(roundTrip.x, point.x, accuracy: 0.000_001)
                    XCTAssertEqual(roundTrip.y, point.y, accuracy: 0.000_001)
                }
            }
        }
    }

    func testCalibrationPersistsByCameraAndCourtProfile() async throws {
        let root = temporaryDirectory(prefix: "court-calibration")
        defer { try? FileManager.default.removeItem(at: root) }
        let service = CourtCalibrationService(rootURL: root)
        let calibration = makeCalibration(cameraID: "camera-a", courtProfileID: "court-a")

        try await service.save(calibration)
        let loaded = try await service.calibration(cameraID: "camera-a", courtProfileID: "court-a")
        let otherCamera = try await service.calibration(cameraID: "camera-b", courtProfileID: "court-a")

        XCTAssertEqual(loaded, calibration)
        XCTAssertNil(otherCamera)
    }
}

final class FrameInferenceSchedulerTests: XCTestCase {
    func testLatestFrameWinsWithoutBuildingInferenceBacklog() async throws {
        let processed = ProcessedFrameStore()
        let firstFrameStarted = expectation(description: "first frame inference started")
        let releaseFirstFrame = AsyncGate()
        let scheduler = FrameInferenceScheduler { frame in
            let index = frame.timestamp.microseconds
            await processed.append(index)
            if index == 1 {
                firstFrameStarted.fulfill()
                await releaseFirstFrame.wait()
            }
        }
        defer { releaseFirstFrame.open() }

        scheduler.submit(try makeFrame(index: 1), requestedFramesPerSecond: 120)
        await fulfillment(of: [firstFrameStarted], timeout: 5)
        for index in 2...6 {
            scheduler.submit(try makeFrame(index: index), requestedFramesPerSecond: 120)
        }
        releaseFirstFrame.open()

        let becameIdle = await scheduler.waitUntilIdle(timeout: 5)
        let values = await processed.values()
        let metrics = scheduler.metrics()

        XCTAssertTrue(becameIdle)
        XCTAssertEqual(values.first, 1)
        XCTAssertEqual(values.last, 6)
        XCTAssertEqual(values.count, 2)
        XCTAssertEqual(metrics.droppedInferenceFrames, 4)
        XCTAssertEqual(metrics.completedInferenceFrames, 2)
    }

    func testResetCannotLetOldWorkerClearNewWorker() async throws {
        let processed = ProcessedFrameStore()
        let firstFrameStarted = expectation(description: "old worker started frame 1")
        let releaseFirstFrame = AsyncGate()
        let scheduler = FrameInferenceScheduler { frame in
            let index = frame.timestamp.microseconds
            await processed.append(index)
            if index == 1 {
                firstFrameStarted.fulfill()
                await releaseFirstFrame.wait()
            }
        }
        defer { releaseFirstFrame.open() }

        scheduler.submit(try makeFrame(index: 1), requestedFramesPerSecond: 120)
        await fulfillment(of: [firstFrameStarted], timeout: 5)
        scheduler.reset()
        scheduler.submit(try makeFrame(index: 2), requestedFramesPerSecond: 120)
        releaseFirstFrame.open()

        let becameIdle = await scheduler.waitUntilIdle(timeout: 5)
        let values = await processed.values()
        XCTAssertTrue(becameIdle)
        XCTAssertTrue(values.contains(2))
        XCTAssertEqual(scheduler.metrics().completedInferenceFrames, 1)
    }
}

final class PerceptionBudgetAndTrackingTests: XCTestCase {
    func testThermalPressureReducesOnlyInferenceBudget() {
        let controller = InferenceBudgetController(performanceTier: .high)
        let features = PerceptionFeatureConfiguration(
            playerTrackingEnabled: true,
            poseEnabled: true,
            shuttleEnabled: true,
            overlayEnabled: true,
            captureFramesPerSecond: 30
        )

        let nominal = controller.budget(thermalState: .nominal, averageLatencyMilliseconds: 0, features: features)
        let serious = controller.budget(thermalState: .serious, averageLatencyMilliseconds: 0, features: features)
        let critical = controller.budget(thermalState: .critical, averageLatencyMilliseconds: 0, features: features)

        XCTAssertEqual(nominal.poseFramesPerSecond, 8)
        XCTAssertEqual(nominal.shuttleFramesPerSecond, 15)
        XCTAssertLessThan(serious.maximumInferenceFramesPerSecond, nominal.maximumInferenceFramesPerSecond)
        XCTAssertEqual(critical.maximumInferenceFramesPerSecond, 0)
        XCTAssertTrue(critical.statusMessage.contains("录像不受影响"))
        XCTAssertEqual(features.captureFramesPerSecond, 30)
    }

    func testPlayerTrackerKeepsIdentityWhenObservationOrderChanges() {
        var tracker = PlayerTracker()
        let first = tracker.update(
            observations: [makePose(x: 0.2, timestamp: 0), makePose(x: 0.7, timestamp: 0)],
            timestamp: .zero
        )
        let second = tracker.update(
            observations: [makePose(x: 0.69, timestamp: 0.1), makePose(x: 0.21, timestamp: 0.1)],
            timestamp: SessionTimelineTimestamp(seconds: 0.1)
        )

        let leftID = first.min(by: { $0.boundingBox.center.x < $1.boundingBox.center.x })?.id
        let currentLeftID = second.min(by: { $0.boundingBox.center.x < $1.boundingBox.center.x })?.id
        XCTAssertEqual(leftID, currentLeftID)
        XCTAssertEqual(Set(second.map(\.id)).count, 2)
    }

    func testShuttleTrackerStopsReliableTrailAfterLoss() {
        var tracker = ShuttleTracker()
        let observation = ShuttleObservation(
            timestamp: .zero,
            position: NormalizedPoint(x: 0.4, y: 0.4),
            confidence: 0.9,
            modelVersion: "test-only"
        )
        let detected = tracker.update(observation: observation, timestamp: .zero)
        let weak = tracker.update(observation: nil, timestamp: SessionTimelineTimestamp(seconds: 0.1))
        _ = tracker.update(observation: nil, timestamp: SessionTimelineTimestamp(seconds: 0.2))
        let lost = tracker.update(observation: nil, timestamp: SessionTimelineTimestamp(seconds: 0.3))

        XCTAssertTrue(detected.hasReliablePosition)
        XCTAssertEqual(weak.state, .weak)
        XCTAssertFalse(weak.hasReliablePosition)
        XCTAssertEqual(lost.state, .lost)
        XCTAssertNil(lost.position)
        XCTAssertTrue(lost.trail.isEmpty)
    }

    func testMissingApprovedShuttleModelKeepsProviderDisabled() {
        XCTAssertThrowsError(try CoreMLShuttleDetectionProvider(bundle: .main))
        XCTAssertFalse(PerceptionCoordinator(shuttleProvider: nil).isShuttleDetectionAvailable)
    }
}

final class EventAndHighlightPipelineTests: XCTestCase {
    func testSmashCandidatesRespectConfiguredCooldown() {
        let sessionID = UUID()
        var engine = EventFusionEngine()
        engine.begin(sessionID: sessionID)
        let players = [trackedPlayer(id: "a"), trackedPlayer(id: "b")]

        let first = engine.process(timestamp: timestamp(1), players: players, shuttle: fastShuttle(at: 1))
        let repeated = engine.process(timestamp: timestamp(1.2), players: players, shuttle: fastShuttle(at: 1.2))
        let afterCooldown = engine.process(timestamp: timestamp(2.3), players: players, shuttle: fastShuttle(at: 2.3))

        XCTAssertEqual(first.filter { $0.type == .smashCandidate }.count, 1)
        XCTAssertTrue(repeated.allSatisfy { $0.type != .smashCandidate })
        XCTAssertEqual(afterCooldown.filter { $0.type == .smashCandidate }.count, 1)
    }

    func testManualHighlightUsesConfiguredLeadAndTail() throws {
        let event = SessionEvent(
            sessionId: UUID(),
            timestamp: timestamp(10),
            type: .manualHighlight,
            source: .user,
            confidence: 1
        )
        let candidate = try XCTUnwrap(HighlightEngine().manualCandidate(for: event))

        XCTAssertEqual(candidate.startTime.seconds, 2, accuracy: 0.000_001)
        XCTAssertEqual(candidate.endTime.seconds, 15, accuracy: 0.000_001)
        XCTAssertEqual(candidate.reason, .manual)
    }

    func testHighlightPlannerSlicesAcrossRecordingSegments() throws {
        let sessionID = UUID()
        let cameraID = "camera-1"
        let manifest = RecordingSessionManifest(
            id: sessionID,
            createdAt: Date(),
            startedAt: Date(),
            endedAt: nil,
            sportType: "badminton",
            mode: "record",
            venueId: nil,
            courtId: nil,
            status: .saved,
            duration: 10,
            primaryCameraId: cameraID,
            cameraIds: [cameraID],
            segments: [
                segment(sessionID: sessionID, cameraID: cameraID, sequence: 1, duration: 5),
                segment(sessionID: sessionID, cameraID: cameraID, sequence: 2, duration: 5),
            ],
            highlights: [],
            localState: .available,
            uploadState: .notRequested,
            aiState: .complete,
            playbackURL: nil
        )
        let job = HighlightRenderJob(
            recordingSessionID: sessionID,
            parentAssetID: UUID(),
            startTime: timestamp(3),
            endTime: timestamp(8),
            cameraSourceID: cameraID
        )

        let slices = try HighlightSegmentPlanner.slices(for: job, manifest: manifest)

        XCTAssertEqual(slices.count, 2)
        XCTAssertEqual(slices[0].sourceStart, 3, accuracy: 0.000_001)
        XCTAssertEqual(slices[0].duration, 2, accuracy: 0.000_001)
        XCTAssertEqual(slices[1].sourceStart, 0, accuracy: 0.000_001)
        XCTAssertEqual(slices[1].duration, 3, accuracy: 0.000_001)
    }
}

final class RemoteCaptureSynchronizationTests: XCTestCase {
    func testMultiRoundClockExchangeProducesExcellentEstimateAndMapping() async {
        let synchronizer = RemoteClockSynchronizer()
        for index in 0..<3 {
            let local = Int64(index) * 1_000_000
            _ = await synchronizer.add(exchange(localSend: local, offset: 15_000, oneWayDelay: 10_000))
        }

        let estimate = await synchronizer.estimate()
        let mapped = await synchronizer.mapRemoteTimeToMaster(remoteMicroseconds: 1_015_000)

        XCTAssertEqual(estimate.sampleCount, 3)
        XCTAssertEqual(estimate.roundTripTimeMilliseconds, 20, accuracy: 0.001)
        XCTAssertEqual(estimate.estimatedClockOffsetMilliseconds, 15, accuracy: 0.001)
        XCTAssertEqual(estimate.quality, .excellent)
        XCTAssertEqual(mapped, 1_000_000)
    }

    func testHighLatencyProducesDegradedQuality() async {
        let synchronizer = RemoteClockSynchronizer()
        for index in 0..<3 {
            let local = Int64(index) * 1_000_000
            _ = await synchronizer.add(exchange(localSend: local, offset: 12_000, oneWayDelay: 80_000))
        }
        let estimate = await synchronizer.estimate()
        XCTAssertEqual(estimate.quality, .degraded)
    }

    func testEdgeSimulatorDisconnectAndReconnectAreHonest() async throws {
        let simulator = KwilsEdgeSimulator()
        let discoveredSource = await simulator.availableSources().first
        XCTAssertEqual(discoveredSource?.type, .mock)
        try await simulator.startRecording()
        let recordingStatus = await simulator.status()
        XCTAssertTrue(recordingStatus.isRecording)

        await simulator.disconnect()
        let disconnectedState = await simulator.connectionState()
        XCTAssertEqual(disconnectedState, .disconnected)
        do {
            _ = try await simulator.heartbeat()
            XCTFail("Disconnected simulator must reject heartbeat")
        } catch {
            XCTAssertEqual(error as? KwilsEdgeSimulatorError, .disconnected)
        }

        try await simulator.connect()
        let reconnectedState = await simulator.connectionState()
        let reconnectedStatus = await simulator.status()
        XCTAssertEqual(reconnectedState, .connected)
        XCTAssertFalse(reconnectedStatus.isRecording)
    }
}

final class PerceptionCoordinatorIntegrationTests: XCTestCase {
    func testPoseFailureProducesPartialAnalysisWithoutCaptureDependency() async throws {
        let invocation = ProviderInvocation()
        let coordinator = PerceptionCoordinator(
            poseProvider: FailingPoseProvider(invocation: invocation),
            shuttleProvider: nil,
            frameEncoder: TestFrameEncoder(),
            thermalState: { .nominal }
        )
        coordinator.updateConfiguration(PerceptionFeatureConfiguration(
            playerTrackingEnabled: false,
            poseEnabled: true,
            shuttleEnabled: false,
            overlayEnabled: true,
            captureFramesPerSecond: 30
        ))
        let sessionID = UUID()
        coordinator.beginSession(id: sessionID, cameraID: "local-camera")
        coordinator.receive(try makeCapturedFrame(index: 1))
        for _ in 0..<100 {
            if await invocation.wasCalled() { break }
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
        let providerWasCalled = await invocation.wasCalled()
        XCTAssertTrue(providerWasCalled)
        try? await Task.sleep(nanoseconds: 10_000_000)

        let finishedAnalysis = await coordinator.finishAnalysis(duration: timestamp(1))
        let analysis = try XCTUnwrap(finishedAnalysis)

        XCTAssertEqual(analysis.sessionId, sessionID)
        XCTAssertEqual(analysis.status, .partial)
        XCTAssertEqual(analysis.events.first?.type, .sessionStarted)
        XCTAssertEqual(analysis.events.last?.type, .sessionEnded)
        XCTAssertTrue(analysis.quality.warnings.contains { $0.contains("Pose") })
    }

    func testAnalysisDataPersistsWithVersionedPayload() async throws {
        let root = temporaryDirectory(prefix: "analysis-persistence")
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = RecordingSessionManager(rootURL: root)
        let session = try await manager.createSession(primaryCameraId: "camera-1", cameraIds: ["camera-1"])
        let payload = Data("{\"analysisVersion\":\"3.0.0\",\"modelVersion\":\"vision-v1\"}".utf8)

        let url = try await manager.writeAnalysisData(payload, sessionID: session.id)
        let expectedURL = await manager.analysisURL(sessionID: session.id)

        XCTAssertEqual(url, expectedURL)
        XCTAssertEqual(try Data(contentsOf: url), payload)
    }
}

private actor ProcessedFrameStore {
    private var timestamps: [Int64] = []

    func append(_ timestamp: Int64) {
        timestamps.append(timestamp)
    }

    func values() -> [Int64] {
        timestamps
    }
}

private final class AsyncGate: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func open() {
        lock.lock()
        guard !isOpen else {
            lock.unlock()
            return
        }
        isOpen = true
        let pending = waiters
        waiters.removeAll()
        lock.unlock()
        for waiter in pending {
            waiter.resume()
        }
    }

    func wait() async {
        await withCheckedContinuation { continuation in
            lock.lock()
            if isOpen {
                lock.unlock()
                continuation.resume()
            } else {
                waiters.append(continuation)
                lock.unlock()
            }
        }
    }
}

private struct FailingPoseProvider: PoseProvider {
    enum Failure: LocalizedError {
        case forced

        var errorDescription: String? { "forced provider failure" }
    }

    let invocation: ProviderInvocation

    func detectPose(in frame: AIFrameInput) async throws -> PoseObservation? {
        await invocation.markCalled()
        throw Failure.forced
    }
}

private struct TestFrameEncoder: PerceptionFrameEncoding {
    func encode(_ frame: PerceptionFrame, compressionQuality: CGFloat) throws -> AIFrameInput {
        AIFrameInput(
            encodedFrame: Data([1]),
            pixelWidth: frame.captured.pixelWidth,
            pixelHeight: frame.captured.pixelHeight,
            encoding: "test-only",
            timestamp: frame.timestamp
        )
    }
}

private actor ProviderInvocation {
    private var called = false

    func markCalled() {
        called = true
    }

    func wasCalled() -> Bool {
        called
    }
}

private func makeCalibration(
    cameraID: String = "camera-1",
    courtProfileID: String = "court-1"
) -> CourtCalibration {
    CourtCalibration(
        cameraID: cameraID,
        courtProfileID: courtProfileID,
        topLeft: NormalizedPoint(x: 0.2, y: 0.15),
        topRight: NormalizedPoint(x: 0.8, y: 0.18),
        bottomLeft: NormalizedPoint(x: 0.08, y: 0.9),
        bottomRight: NormalizedPoint(x: 0.92, y: 0.88),
        imageWidth: 1_920,
        imageHeight: 1_080,
        createdAt: Date(timeIntervalSince1970: 100),
        updatedAt: Date(timeIntervalSince1970: 100)
    )
}

private func makePose(x: Double, timestamp seconds: TimeInterval) -> PlayerPoseObservation {
    PlayerPoseObservation(
        timestamp: timestamp(seconds),
        boundingBox: NormalizedRect(x: x, y: 0.2, width: 0.15, height: 0.55),
        joints: [PoseJoint(name: "root", position: NormalizedPoint(x: x + 0.075, y: 0.65), confidence: 0.9)],
        confidence: 0.9,
        modelVersion: "test-only"
    )
}

private func trackedPlayer(id: String) -> TrackedPlayerPose {
    TrackedPlayerPose(
        id: id,
        timestamp: .zero,
        boundingBox: NormalizedRect(x: 0.2, y: 0.2, width: 0.2, height: 0.5),
        joints: [],
        confidence: 0.9
    )
}

private func fastShuttle(at seconds: TimeInterval) -> TrackedShuttleObservation {
    TrackedShuttleObservation(
        timestamp: timestamp(seconds),
        position: NormalizedPoint(x: 0.5, y: 0.5),
        velocity: NormalizedPoint(x: 2, y: 0),
        confidence: 0.9,
        state: .tracking,
        trail: [NormalizedPoint(x: 0.4, y: 0.5), NormalizedPoint(x: 0.5, y: 0.5)]
    )
}

private func segment(
    sessionID: UUID,
    cameraID: String,
    sequence: Int,
    duration: TimeInterval
) -> RecordingSegmentManifest {
    RecordingSegmentManifest(
        id: UUID(),
        sessionId: sessionID,
        cameraId: cameraID,
        sequence: sequence,
        startTime: Date(),
        duration: duration,
        fileURL: URL(fileURLWithPath: "/tmp/segment-\(sequence).mov"),
        fileSize: 1,
        checksum: nil,
        status: .complete
    )
}

private func exchange(localSend: Int64, offset: Int64, oneWayDelay: Int64) -> RemoteClockExchange {
    let remoteReceive = localSend + oneWayDelay + offset
    let remoteSend = remoteReceive + 1_000
    let localReceive = localSend + oneWayDelay * 2 + 1_000
    return RemoteClockExchange(
        localSendMicroseconds: localSend,
        remoteReceiveMicroseconds: remoteReceive,
        remoteSendMicroseconds: remoteSend,
        localReceiveMicroseconds: localReceive
    )
}

private func makeFrame(index: Int) throws -> PerceptionFrame {
    PerceptionFrame(
        captured: try makeCapturedFrame(index: index),
        timestamp: SessionTimelineTimestamp(microseconds: Int64(index))
    )
}

private func makeCapturedFrame(index: Int) throws -> CapturedVideoFrame {
    var pixelBuffer: CVPixelBuffer?
    let attributes = [
        kCVPixelBufferCGImageCompatibilityKey: true,
        kCVPixelBufferCGBitmapContextCompatibilityKey: true,
    ] as CFDictionary
    let result = CVPixelBufferCreate(
        nil,
        16,
        16,
        kCVPixelFormatType_32BGRA,
        attributes,
        &pixelBuffer
    )
    guard result == kCVReturnSuccess, let pixelBuffer else {
        throw TestSupportError.pixelBufferCreationFailed
    }
    CVPixelBufferLockBaseAddress(pixelBuffer, [])
    if let address = CVPixelBufferGetBaseAddress(pixelBuffer) {
        memset(address, Int32(index), CVPixelBufferGetDataSize(pixelBuffer))
    }
    CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
    return CapturedVideoFrame(
        pixelBuffer: pixelBuffer,
        presentationTime: CMTime(value: Int64(index), timescale: 30),
        orientation: .up,
        mirrored: false,
        cameraID: "test-camera"
    )
}

private func timestamp(_ seconds: TimeInterval) -> SessionTimelineTimestamp {
    SessionTimelineTimestamp(seconds: seconds)
}

private func temporaryDirectory(prefix: String) -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("kwils-\(prefix)-\(UUID().uuidString)", isDirectory: true)
}

private enum TestSupportError: Error {
    case pixelBufferCreationFailed
}
