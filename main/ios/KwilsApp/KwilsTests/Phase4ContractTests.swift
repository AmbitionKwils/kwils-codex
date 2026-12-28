import CoreMedia
import XCTest
@testable import Kwils

final class Phase4ContractTests: XCTestCase {
    func testTypedDeepLinksRoundTripForSharedResourceRoutes() throws {
        let id = UUID()
        let routes: [(String, AppRouteDestination)] = [
            ("post", .post),
            ("venue", .venue),
            ("match", .match),
            ("session", .session),
        ]
        for (path, destination) in routes {
            let url = try XCTUnwrap(URL(string: "kwils://\(path)/\(id.uuidString.lowercased())"))
            let route = try XCTUnwrap(AppRoute(url: url))
            XCTAssertEqual(route.destination, destination)
            XCTAssertEqual(route.resourceId, id)
        }
        XCTAssertNil(AppRoute(url: try XCTUnwrap(URL(string: "https://example.com/post/\(id)"))))
        XCTAssertNil(AppRoute(url: try XCTUnwrap(URL(string: "kwils://unknown/\(id)"))))
    }

    func testCommunityUniversalLinkParsesToPostRoute() throws {
        let id = UUID()
        for text in [
            "https://kwils.app/community/posts/\(id.uuidString)",
            "https://kwils.app/community/posts/\(id.uuidString.lowercased())/",
            "https://KWILS.app/community/posts/\(id.uuidString)?utm_source=share",
        ] {
            let route = try XCTUnwrap(AppRoute(url: try XCTUnwrap(URL(string: text))), text)
            XCTAssertEqual(route, AppRoute.post(id: id), text)
        }
    }

    func testCommunityUniversalLinkRejectsOtherHostsPathsAndIDs() throws {
        let id = UUID()
        let rejected = [
            "http://kwils.app/community/posts/\(id)",
            "https://evil.example/community/posts/\(id)",
            "https://kwils.app.evil.example/community/posts/\(id)",
            "https://www.kwils.app/community/posts/\(id)",
            "https://kwils.app/community/post/\(id)",
            "https://kwils.app/posts/\(id)",
            "https://kwils.app/community/posts/not-a-uuid",
            "https://kwils.app/community/posts/\(id)/comments",
            "https://user@kwils.app/community/posts/\(id)",
        ]
        for text in rejected {
            XCTAssertNil(AppRoute(url: try XCTUnwrap(URL(string: text))), text)
        }
    }

    func testMediaRenditionRoundTripsAndIncludesHighlightVariant() throws {
        XCTAssertTrue(MediaVariant.allCases.contains(.highlight))
        let rendition = MediaRendition(
            assetId: UUID(),
            variant: .communityPlayback,
            codec: "h264",
            container: "m3u8",
            width: 1280,
            height: 720,
            fps: 30,
            bitrate: 2_500_000,
            duration: 42,
            remotePath: "media/renditions/test/master.m3u8",
            status: .available,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )

        XCTAssertEqual(try roundTrip(rendition), rendition)
    }

    func testMediaProcessingRetryPreservesIdempotencyAndOutputIdentity() throws {
        let outputAssetId = UUID()
        let job = MediaProcessingJob(
            type: .highlightRender,
            idempotencyKey: "session-1:highlight-4:renderer-v2",
            inputAssetId: UUID(),
            outputAssetId: outputAssetId,
            processorVersion: "renderer-v2",
            status: .failed,
            progress: 0.62,
            retryCount: 1,
            errorCode: "RENDER_TIMEOUT",
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )

        let retry = job.retrying()
        XCTAssertEqual(retry.id, job.id)
        XCTAssertEqual(retry.idempotencyKey, job.idempotencyKey)
        XCTAssertEqual(retry.outputAssetId, outputAssetId)
        XCTAssertEqual(retry.retryCount, 2)
        XCTAssertEqual(retry.status, .queued)
        XCTAssertEqual(retry.processingJob.status, .queued)
        XCTAssertEqual(try roundTrip(job), job)
    }

    func testDeviceProtocolHandshakeUsesStructuredVersionAndCapabilities() throws {
        let version = try XCTUnwrap(KwilsDeviceProtocolVersion("1.0"))
        XCTAssertEqual(version, KwilsDeviceProtocolVersion(major: 1, minor: 0))
        XCTAssertNil(KwilsDeviceProtocolVersion("firmware-1"))
        XCTAssertEqual(
            DeviceProtocolCompatibility.evaluate(client: version, device: .init(major: 2, minor: 0)),
            .unsupportedMajor
        )

        let capabilities = DeviceCapabilities(wireValues: ["record", "preview", "timecode", "remoteControl"])
        XCTAssertTrue(capabilities.supports(.clockSync))
        XCTAssertTrue(capabilities.supports(.remoteSettings))
        XCTAssertEqual(try roundTrip(capabilities), capabilities)
        XCTAssertTrue(DeviceHandshakePhase.discovered.canTransition(to: .protocolNegotiated))
        XCTAssertFalse(DeviceHandshakePhase.discovered.canTransition(to: .ready))
    }

    func testMasterTimelineMapsRemoteAndPresentationTimes() throws {
        let mapping = SessionClockMapping(
            sourceClockId: "cam-02",
            sourceOriginMicroseconds: 5_000_000,
            masterOrigin: SessionTime(microseconds: 1_000_000)
        )
        let timeline = MasterTimeline(sessionId: UUID(), clocks: [mapping])
        XCTAssertEqual(
            try timeline.time(sourceClockId: "cam-02", sourceMicroseconds: 7_500_000),
            SessionTime(microseconds: 3_500_000)
        )
        XCTAssertEqual(
            try SessionTimeConverter.fromPresentationTime(
                CMTime(seconds: 12.5, preferredTimescale: 600),
                sourceStart: CMTime(seconds: 10, preferredTimescale: 600),
                sessionStart: SessionTime(microseconds: 4_000_000)
            ),
            SessionTime(microseconds: 6_500_000)
        )
        XCTAssertEqual(try roundTrip(timeline), timeline)
    }

    func testDirectorTimelineIsMasterTimeOrdered() throws {
        let sessionId = UUID()
        let late = DirectorDecision(
            timestamp: SessionTime(seconds: 12),
            sourceCameraId: "cam-02",
            reason: .rallyTracking,
            confidence: 0.9,
            transition: .cut
        )
        let early = DirectorDecision(
            timestamp: SessionTime(seconds: 4),
            sourceCameraId: "cam-01",
            reason: .courtOverview,
            confidence: 0.8,
            transition: .hold
        )
        let timeline = DirectorTimeline(sessionId: sessionId, version: "director-v1", decisions: [late, early])
        XCTAssertEqual(timeline.decisions.map(\.id), [early.id, late.id])
        XCTAssertEqual(try roundTrip(timeline), timeline)
    }

    func testPerformanceReportTreatsAIInducedCaptureDropAsP0() {
        let report = PerformanceReport(
            sessionId: UUID(),
            measuredFrom: Date(timeIntervalSince1970: 100),
            measuredUntil: Date(timeIntervalSince1970: 110),
            captureFPS: 59.8,
            recordingDroppedFrames: 1,
            aiInducedRecordingDroppedFrames: 1,
            aiInferenceFPS: 12,
            aiInferenceLatencyMilliseconds: 18,
            previewLatencyMilliseconds: 40,
            remoteClockOffsetMilliseconds: 2,
            remoteClockJitterMilliseconds: 1,
            cpuPercent: 54,
            memoryBytes: 250_000_000,
            thermalState: .nominal,
            uploadThroughputMbps: 20
        )
        let budget = PerformanceBudget(
            identifier: "iphone-lab",
            version: "measured-v1",
            minimumCaptureFPS: nil,
            maximumRecordingDroppedFrames: nil,
            minimumAIInferenceFPS: nil,
            maximumAIInferenceLatencyMilliseconds: nil,
            maximumPreviewLatencyMilliseconds: nil,
            maximumRemoteClockOffsetMilliseconds: nil,
            maximumRemoteClockJitterMilliseconds: nil,
            maximumCPUPercent: nil,
            maximumMemoryBytes: nil,
            minimumUploadThroughputMbps: nil
        )

        XCTAssertTrue(report.hasP0CaptureRegression)
        XCTAssertEqual(
            report.evaluate(against: budget),
            [PerformanceBreach(metric: .aiInducedRecordingDroppedFrames, severity: .p0)]
        )
    }

    func testEnvironmentsRequireSeparateAPIAndNamespaces() throws {
        let development = try environment(.development, host: "dev.kwils.invalid")
        let staging = try environment(.staging, host: "staging.kwils.invalid")
        let production = try environment(.production, host: "api.kwils.invalid")
        XCTAssertNoThrow(try EnvironmentIsolationPolicy.validate([development, staging, production]))
        XCTAssertThrowsError(try EnvironmentIsolationPolicy.validate([development, development]))
    }

    func testTelemetryIsVersionedAndLoggerRejectsSensitiveEventNames() throws {
        XCTAssertNotNil(AppLogEvent("capture.started"))
        XCTAssertNil(AppLogEvent("authorization_token_received"))
        XCTAssertNil(AppLogEvent("https://private.example/video"))

        let event = TelemetryEvent(
            schemaVersion: 1,
            name: .captureCompleted,
            occurredAt: Date(timeIntervalSince1970: 1_700_000_000),
            environment: .staging,
            sessionId: UUID(),
            durationMilliseconds: 42_000
        )
        XCTAssertEqual(try roundTrip(event), event)
    }

    func testEdgeCommandRetryIsIdempotentInSimulator() async throws {
        let simulator = KwilsEdgeSimulator()
        let command = EdgeCommand(
            timestamp: .zero,
            name: .startCapture
        )
        let first = try await simulator.send(command)
        let retry = try await simulator.send(command)
        let status = await simulator.status()
        XCTAssertEqual(first, retry)
        XCTAssertTrue(status.isRecording)
    }

    func testEdgeConnectionStateMachineRejectsSkippingAuthentication() async {
        let manager = EdgeConnectionManager()
        let skipped = await manager.transition(to: .ready)
        let connecting = await manager.transition(to: .connecting)
        let authenticating = await manager.transition(to: .authenticating)
        let synchronizing = await manager.transition(to: .synchronizingClock)
        let ready = await manager.transition(to: .ready)
        XCTAssertFalse(skipped)
        XCTAssertTrue(connecting)
        XCTAssertTrue(authenticating)
        XCTAssertTrue(synchronizing)
        XCTAssertTrue(ready)
    }

    func testHealthMonitorMovesFromHealthyToUnreachable() async {
        let monitor = EdgeHealthMonitor(degradedAfterFailures: 2, unreachableAfterFailures: 3)
        let first = await monitor.recordFailure()
        let second = await monitor.recordFailure()
        let third = await monitor.recordFailure()
        let recovered = await monitor.recordSuccess()
        XCTAssertEqual(first.state, .healthy)
        XCTAssertEqual(second.state, .degraded)
        XCTAssertEqual(third.state, .unreachable)
        XCTAssertEqual(recovered.state, .healthy)
    }

    func testClockSyncV2ReportsOffsetJitterAndDrift() async throws {
        var configuration = KwilsEdgeSimulator.Configuration.standard
        configuration.oneWayLatencyMilliseconds = 25
        configuration.clockOffsetMilliseconds = 50
        configuration.clockDriftPartsPerMillion = 100
        let simulator = KwilsEdgeSimulator(configuration: configuration)
        let synchronizer = RemoteClockSynchronizer()
        let origin = KwilsEdgeSimulator.monotonicMicroseconds
        for index in 0..<8 {
            let exchange = try await simulator.exchangeClock(
                localSendMicroseconds: origin + Int64(index) * 10_000_000
            )
            await synchronizer.add(exchange)
        }
        let metrics = await synchronizer.metrics()
        XCTAssertGreaterThan(metrics.estimatedOffsetMilliseconds, 48)
        XCTAssertLessThan(metrics.estimatedOffsetMilliseconds, 60)
        XCTAssertEqual(metrics.driftPartsPerMillion, 100, accuracy: 5)
        XCTAssertEqual(metrics.quality, .good)
    }

    func testMultiAngleReplayKeepsMasterTimeAcrossCameraSwitch() throws {
        let duration = SessionTime(seconds: 60)
        let offsets: [Int64] = [0, 20_000, 50_000, 100_000]
        let angles = offsets.enumerated().map { index, offset in
            ReplayCameraAngle(
                id: "cam-\(index)",
                displayName: "Cam \(index + 1)",
                clock: SessionClockMapping(
                    sourceClockId: "cam-\(index)",
                    sourceOriginMicroseconds: offset,
                    masterOrigin: .zero
                ),
                duration: duration,
                isAvailable: true
            )
        }
        var replay = try MultiAngleReplayCoordinator(angles: angles)
        replay.seek(to: SessionTime(seconds: 32.4))
        for (index, offset) in offsets.enumerated() {
            try replay.selectCamera("cam-\(index)")
            XCTAssertEqual(replay.position, SessionTime(seconds: 32.4))
            XCTAssertEqual(try replay.selectedSourceTimeMicroseconds(), 32_400_000 + offset)
        }
    }

    func testAutoDirectorFallsBackWideImmediatelyWhenTrackingIsLost() async throws {
        let camera = CameraSourceState(
            source: CameraSource(
                id: "cam-01",
                name: "Primary",
                type: .localBackCamera,
                role: .primary,
                connectionState: .ready
            ),
            resolution: "3840x2160",
            framesPerSecond: 60,
            batteryLevel: nil,
            storageAvailableBytes: nil
        )
        let director = DeterministicAutoDirector()
        let value = await director.decide(
            at: SessionTime(seconds: 3),
            court: nil,
            players: [],
            shuttle: nil,
            cameras: [camera]
        )
        let state = await director.state
        let decision = try XCTUnwrap(value)
        XCTAssertEqual(state, .fallbackWide)
        XCTAssertEqual(decision.cropRect, NormalizedRect(x: 0, y: 0, width: 1, height: 1))
    }

    func testVirtualCameraPathLimitsPanAndZoomSpeed() throws {
        let path = VirtualCameraPathBuilder.build(targets: [
            (.zero, NormalizedPoint(x: 0.1, y: 0.2), 1),
            (SessionTime(seconds: 1), NormalizedPoint(x: 0.9, y: 0.8), 0.36)
        ])
        let last = try XCTUnwrap(path.keyframes.last)
        XCTAssertLessThanOrEqual(hypot(last.velocity.x, last.velocity.y), DirectorConfiguration.standard.maximumPanPerSecond)
        XCTAssertGreaterThanOrEqual(last.scale, 1 - DirectorConfiguration.standard.maximumZoomPerSecond)
    }

    func testHighlightScoringAndMergerDeduplicateOneRally() throws {
        let sessionID = UUID()
        let eventA = UUID()
        let eventB = UUID()
        let first = HighlightCandidate(
            sessionID: sessionID,
            eventTime: SessionTime(seconds: 15),
            startTime: SessionTime(seconds: 10),
            endTime: SessionTime(seconds: 20),
            reason: .longRally,
            confidence: 0.8,
            sourceEventIDs: [eventA]
        )
        let second = HighlightCandidate(
            sessionID: sessionID,
            eventTime: SessionTime(seconds: 20),
            startTime: SessionTime(seconds: 16),
            endTime: SessionTime(seconds: 25),
            reason: .smashCandidate,
            confidence: 0.9,
            sourceEventIDs: [eventB]
        )
        let merged = HighlightMerger().merge([first, second])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].startTime, SessionTime(seconds: 10))
        XCTAssertEqual(merged[0].endTime, SessionTime(seconds: 25))
        XCTAssertEqual(Set(merged[0].sourceEventIDs), [eventA, eventB])

        let score = HighlightScorer().score(events: [SessionEvent(
            sessionId: sessionID,
            timestamp: SessionTime(seconds: 20),
            type: .manualHighlight,
            source: .user
        )])
        XCTAssertEqual(score.score, 1)
        XCTAssertEqual(score.reasons, [.manual])
    }

    func testMediaAssetStatusContractIncludesDeletionAndProcessingStates() throws {
        XCTAssertEqual(Set(MediaAssetStatus.allCases), Set([
            .localOnly, .queuedForUpload, .uploading, .uploaded, .processing, .ready, .failed, .deleting
        ]))
        XCTAssertEqual(try roundTrip(MediaAssetStatus.allCases), MediaAssetStatus.allCases)
    }

    func testActivityCenterMergeUsesOneJobIdentityAndNewestFirst() {
        let id = UUID()
        let old = Date(timeIntervalSince1970: 100)
        let new = Date(timeIntervalSince1970: 200)
        let remote = ProcessingJob(id: id, type: .mediaValidation, resourceId: "asset", status: .queued,
                                   progress: 0, createdAt: old)
        let local = ProcessingJob(id: id, type: .mediaValidation, resourceId: "asset", status: .running,
                                  progress: 0.5, createdAt: new)
        let other = ProcessingJob(type: .upload, resourceId: "other", status: .completed,
                                  progress: 1, createdAt: old)
        let merged = ActivityCenterRepository.merge(local: [local], remote: [remote, other])
        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged.first?.id, id)
        XCTAssertEqual(merged.first?.status, .running)
    }

    func testCreatorStudioProjectPersistsAndRequiresExplicitPortraitFraming() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let repository = EditProjectRepository(fileURL: root.appendingPathComponent("projects.json"))
        let asset = creatorAsset()
        var project = EditProject.make(asset: asset, title: "决胜分", sourceIn: 4, sourceOut: 12, highlightID: UUID())
        project.aspectRatio = .portrait9x16
        XCTAssertTrue(project.requiresManualFraming)
        project.directorTimeline = DirectorTimeline(
            sessionId: try XCTUnwrap(asset.sessionID),
            version: "director-v1",
            decisions: []
        )
        XCTAssertTrue(project.requiresManualFraming, "An empty timeline has no framing information.")
        project.directorTimeline = DirectorTimeline(
            sessionId: try XCTUnwrap(asset.sessionID),
            version: "director-v1",
            decisions: [DirectorDecision(
                timestamp: .zero,
                sourceCameraId: "primary",
                cropRect: NormalizedRect(x: 0.18, y: 0, width: 0.32, height: 1),
                reason: .rallyTracking,
                confidence: 0.9,
                transition: .smoothCrop
            )]
        )
        XCTAssertFalse(project.requiresManualFraming)
        project.textLayers = [TextOverlay(content: "关键分", position: .bottom, style: .clean, timeRange: 0...5)]
        try await repository.save(project)

        let persistedProject = await repository.project(id: project.id)
        let restored = try XCTUnwrap(persistedProject)
        XCTAssertFalse(restored.requiresManualFraming)
        XCTAssertEqual(restored.sourceAssetIds, [asset.id])
        XCTAssertEqual(restored.timeline.tracks[0].clips[0].sourceIn, 4)
        XCTAssertEqual(restored.timeline.tracks[0].clips[0].sourceOut, 12)
        XCTAssertEqual(restored.textLayers.first?.content, "关键分")
    }

    func testPlaybackSourceResolverPrefersHLSAndFallsBackWithoutOriginal() throws {
        let assetID = UUID()
        let hls = MediaRendition(
            assetId: assetID, variant: .communityPlayback, codec: "h264", container: "m3u8",
            width: 1280, height: 720, fps: 30, bitrate: 2_000_000, duration: 8,
            remotePath: "https://cdn.invalid/master.m3u8", status: .available, createdAt: .now
        )
        let proxy = MediaRendition(
            assetId: assetID, variant: .proxy, codec: "h264", container: "mp4",
            width: 1280, height: 720, fps: 30, bitrate: 2_000_000, duration: 8,
            remotePath: "https://cdn.invalid/proxy.mp4", status: .available, createdAt: .now
        )
        let original = MediaRendition(
            assetId: assetID, variant: .original, codec: "h265", container: "mov",
            width: 3840, height: 2160, fps: 60, bitrate: 20_000_000, duration: 8,
            remotePath: "https://cdn.invalid/original.mov", status: .available, createdAt: .now
        )
        let resolver = PlaybackSourceResolver()
        XCTAssertEqual(resolver.resolve(from: [original, proxy, hls], hlsEnabled: true)?.kind, .hls)
        XCTAssertEqual(resolver.resolve(from: [original, proxy, hls], hlsEnabled: false)?.kind, .proxyMP4)
        XCTAssertNil(resolver.resolve(from: [original], hlsEnabled: true))
        XCTAssertEqual(
            resolver.resolveURL(
                hlsPath: "https://cdn.invalid/community/master.m3u8",
                proxyPath: "https://cdn.invalid/community/proxy.mp4"
            )?.absoluteString,
            "https://cdn.invalid/community/master.m3u8"
        )
        XCTAssertEqual(
            resolver.resolveURL(hlsPath: nil, proxyPath: "https://cdn.invalid/community/proxy.mp4")?.absoluteString,
            "https://cdn.invalid/community/proxy.mp4"
        )
    }

    private func creatorAsset() -> RecordingAsset {
        RecordingAsset(
            id: UUID(), sessionID: UUID(), title: "比赛原片", courtName: "测试球馆", kind: .video,
            duration: 30, resolution: .p1080, frameRate: 30, sessionState: .localSaved,
            cameraSlotIDs: ["local"], activeSlotID: "local", captureMode: .match,
            failureReason: nil, localPath: "/tmp/original.mp4", remoteID: nil, checksum: nil,
            byteSize: 1_024, coverFrame: nil, derived: [], markers: [], segments: [], highlights: [],
            motionReportJSON: nil, uploadState: .pending, aiState: nil, createdAt: .now, updatedAt: .now
        )
    }

    private func environment(_ value: BackendEnvironment, host: String) throws -> RuntimeEnvironmentConfiguration {
        try RuntimeEnvironmentConfiguration(
            environment: value,
            apiBaseURL: XCTUnwrap(URL(string: "https://\(host)")),
            databaseNamespace: "\(value.rawValue).database",
            storageNamespace: "\(value.rawValue).storage",
            featureFlagNamespace: "\(value.rawValue).flags"
        )
    }

    private func roundTrip<Value: Codable & Equatable>(_ value: Value) throws -> Value {
        let data = try JSONEncoder().encode(value)
        return try JSONDecoder().decode(Value.self, from: data)
    }
}
