import XCTest
import AVFoundation
import CoreGraphics
@testable import Kwils

@MainActor
final class MediaStoreTests: XCTestCase {
    override func setUp() {
        super.setUp()
        Self.removePersistedMediaState()
    }

    override func tearDown() {
        Self.removePersistedMediaState()
        super.tearDown()
    }

    func testExportProfilesUseThePromisedRenderSizeAndFrameRate() {
        XCTAssertEqual(
            MediaExportVideoProfile.make(for: .social9x16),
            MediaExportVideoProfile(renderSize: CGSize(width: 1080, height: 1920), frameRate: 30)
        )
        XCTAssertEqual(
            MediaExportVideoProfile.make(for: .square1x1),
            MediaExportVideoProfile(renderSize: CGSize(width: 1080, height: 1080), frameRate: 30)
        )
        XCTAssertEqual(MediaExportVideoProfile.make(for: .hd1080p60).frameRate, 60)
    }

    func testExportPresetsHaveCanonicalAspectRatios() {
        XCTAssertEqual(ExportPreset.hd720p30.canonicalAspectRatio, .landscape16x9)
        XCTAssertEqual(ExportPreset.hd1080p30.canonicalAspectRatio, .landscape16x9)
        XCTAssertEqual(ExportPreset.hd1080p60.canonicalAspectRatio, .landscape16x9)
        XCTAssertEqual(ExportPreset.uhd2160p30.canonicalAspectRatio, .landscape16x9)
        XCTAssertEqual(ExportPreset.social9x16.canonicalAspectRatio, .portrait9x16)
        XCTAssertEqual(ExportPreset.square1x1.canonicalAspectRatio, .square1x1)
    }

    func testExportTransformNormalizesPortraitPhoneVideo() {
        let naturalSize = CGSize(width: 1920, height: 1080)
        let portraitRotation = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 1080, ty: 0)
        let renderSize = CGSize(width: 1080, height: 1920)
        let transform = MediaExportVideoProfile.aspectFillTransform(
            naturalSize: naturalSize,
            preferredTransform: portraitRotation,
            renderSize: renderSize
        )
        let output = CGRect(origin: .zero, size: naturalSize).applying(transform).standardized

        XCTAssertEqual(output.minX, 0, accuracy: 0.01)
        XCTAssertEqual(output.minY, 0, accuracy: 0.01)
        XCTAssertEqual(output.width, renderSize.width, accuracy: 0.01)
        XCTAssertEqual(output.height, renderSize.height, accuracy: 0.01)
    }

    func testExportTransformCenterCropsLandscapeVideoToSquare() {
        let naturalSize = CGSize(width: 1920, height: 1080)
        let renderSize = CGSize(width: 1080, height: 1080)
        let transform = MediaExportVideoProfile.aspectFillTransform(
            naturalSize: naturalSize,
            preferredTransform: .identity,
            renderSize: renderSize
        )
        let output = CGRect(origin: .zero, size: naturalSize).applying(transform).standardized

        XCTAssertEqual(output.midX, renderSize.width / 2, accuracy: 0.01)
        XCTAssertEqual(output.midY, renderSize.height / 2, accuracy: 0.01)
        XCTAssertEqual(output.height, renderSize.height, accuracy: 0.01)
        XCTAssertGreaterThan(output.width, renderSize.width)
    }

    func testDefaultExportServiceProducesSocialVideoArtifacts() async throws {
        let sourceURL = try await Self.makeSyntheticVideo(size: CGSize(width: 1920, height: 1080))
        defer { try? FileManager.default.removeItem(at: sourceURL) }
        let sourceAsset = AVURLAsset(url: sourceURL)
        let sourceDuration = try await sourceAsset.load(.duration).seconds

        let assetID = UUID()
        let asset = RecordingAsset(
            id: assetID,
            sessionID: nil,
            title: "方形导出测试",
            courtName: "自动化球场",
            kind: .video,
            duration: sourceDuration,
            resolution: .p720,
            frameRate: 30,
            sessionState: .localSaved,
            cameraSlotIDs: nil,
            activeSlotID: nil,
            captureMode: .training,
            failureReason: nil,
            localPath: sourceURL.path,
            remoteID: nil,
            checksum: nil,
            byteSize: 1,
            coverFrame: nil,
            derived: [],
            markers: [],
            segments: [],
            highlights: [],
            motionReportJSON: nil,
            uploadState: .pending,
            aiState: nil,
            createdAt: Date(),
            updatedAt: Date()
        )
        let cases: [(ExportPreset, AspectRatio, CGSize)] = [
            (.square1x1, .square1x1, CGSize(width: 1080, height: 1080)),
            (.social9x16, .portrait9x16, CGSize(width: 1080, height: 1920)),
        ]

        for (preset, aspectRatio, expectedSize) in cases {
            var draft = DefaultEditorService().newDraft(name: "社交成片", asset: asset)
            draft.exportPreset = preset
            draft.aspectRatio = aspectRatio
            let progressRecorder = MediaExportProgressRecorder()

            let result = await DefaultExportService().export(draft, assets: [asset]) {
                progressRecorder.record($0)
            }
            let artifact: ExportArtifact
            switch result {
            case .success(let output):
                artifact = output
            case .failure(let error):
                XCTFail("真实导出失败: \(error.code) \(error.message)")
                return
            }
            defer { try? FileManager.default.removeItem(atPath: artifact.localPath) }

            let outputAsset = AVURLAsset(url: URL(fileURLWithPath: artifact.localPath))
            let tracks = try await outputAsset.loadTracks(withMediaType: .video)
            let track = try XCTUnwrap(tracks.first)
            let naturalSize = try await track.load(.naturalSize)
            let preferredTransform = try await track.load(.preferredTransform)
            let displayedSize = CGRect(origin: .zero, size: naturalSize)
                .applying(preferredTransform)
                .standardized
                .size

            XCTAssertEqual(displayedSize.width, expectedSize.width, accuracy: 0.5)
            XCTAssertEqual(displayedSize.height, expectedSize.height, accuracy: 0.5)
            XCTAssertGreaterThan(artifact.byteSize, 0)
            let values = progressRecorder.values
            XCTAssertEqual(values.last ?? -1, 1, accuracy: 0.001)
            XCTAssertTrue(zip(values, values.dropFirst()).allSatisfy { $0 <= $1 })
        }
    }

    func testDefaultExportServiceHandlesMixedOrientationAudioAndSpeed() async throws {
        let landscapeURL = try await Self.makeSyntheticVideo(size: CGSize(width: 640, height: 360))
        let portraitURL = try await Self.makeSyntheticVideo(
            size: CGSize(width: 360, height: 640),
            withAudio: true
        )
        defer {
            try? FileManager.default.removeItem(at: landscapeURL)
            try? FileManager.default.removeItem(at: portraitURL)
        }

        let landscape = try await Self.makeRecordingAsset(url: landscapeURL, title: "横屏无声片段")
        let portrait = try await Self.makeRecordingAsset(url: portraitURL, title: "竖屏有声片段")
        let first = TimelineClip(
            id: UUID(),
            assetID: landscape.id,
            sourceIn: 0,
            sourceOut: landscape.duration,
            timelineStart: 0,
            speed: 2
        )
        let second = TimelineClip(
            id: UUID(),
            assetID: portrait.id,
            sourceIn: 0,
            sourceOut: portrait.duration,
            timelineStart: first.playbackDuration,
            speed: 0.5
        )
        var draft = TimelineDraft.empty(name: "混合片段导出", assetID: landscape.id)
        draft.assetIDs = [landscape.id, portrait.id]
        draft.tracks[0].clips = [first, second]
        draft.exportPreset = .square1x1
        draft.aspectRatio = .square1x1

        let result = await DefaultExportService().export(draft, assets: [landscape, portrait]) { _ in }
        let artifact: ExportArtifact
        switch result {
        case .success(let output):
            artifact = output
        case .failure(let error):
            XCTFail("混合片段导出失败: \(error.code) \(error.message)")
            return
        }
        defer { try? FileManager.default.removeItem(atPath: artifact.localPath) }

        let expectedDuration = first.playbackDuration + second.playbackDuration
        let outputAsset = AVURLAsset(url: URL(fileURLWithPath: artifact.localPath))
        let outputDuration = try await outputAsset.load(.duration).seconds
        let videoTracks = try await outputAsset.loadTracks(withMediaType: .video)
        let videoTrack = try XCTUnwrap(videoTracks.first)
        let naturalSize = try await videoTrack.load(.naturalSize)
        let preferredTransform = try await videoTrack.load(.preferredTransform)
        let displayedSize = CGRect(origin: .zero, size: naturalSize)
            .applying(preferredTransform)
            .standardized
            .size
        let audioTracks = try await outputAsset.loadTracks(withMediaType: .audio)

        XCTAssertEqual(displayedSize.width, 1080, accuracy: 0.5)
        XCTAssertEqual(displayedSize.height, 1080, accuracy: 0.5)
        XCTAssertEqual(artifact.duration, expectedDuration, accuracy: 0.02)
        XCTAssertEqual(outputDuration, expectedDuration, accuracy: 0.08)
        XCTAssertEqual(audioTracks.count, 1)
        XCTAssertGreaterThan(artifact.byteSize, 0)
    }

    func testDefaultExportServiceRejectsClipOutsideSourceDuration() async throws {
        let sourceURL = try await Self.makeSyntheticVideo(size: CGSize(width: 640, height: 360))
        defer { try? FileManager.default.removeItem(at: sourceURL) }
        let asset = try await Self.makeRecordingAsset(url: sourceURL, title: "越界裁剪测试")
        var draft = DefaultEditorService().newDraft(name: "越界时间线", asset: asset)
        draft.tracks[0].clips[0].sourceOut = asset.duration + 1

        let result = await DefaultExportService().export(draft, assets: [asset]) { _ in }

        switch result {
        case .success(let artifact):
            try? FileManager.default.removeItem(atPath: artifact.localPath)
            XCTFail("越界片段不应生成导出文件")
        case .failure(let error):
            XCTAssertEqual(error.code, "CLIP_OUT_OF_BOUNDS")
            XCTAssertTrue(error.recoverable)
            XCTAssertTrue(error.message.contains("重新裁剪"))
        }
    }

    func testExportTaskNormalizesStaleDraftAspectRatio() throws {
        let probe = MediaExportCancellationProbe()
        let store = MediaStore(
            seedIfEmpty: false,
            monitorConnectivity: false,
            exporter: MediaExportProbeService(probe: probe)
        )
        let recording = Recording(
            id: UUID(),
            title: "旧草稿画幅测试",
            courtName: "自动化球场",
            duration: 30,
            createdAt: Date(),
            tags: [],
            source: .camera,
            captureMode: .training,
            localURLString: nil,
            isHighlight: false,
            aiStatus: "",
            scoreline: "",
            reviewNotes: ""
        )
        let asset = store.ingest(recording: recording)
        var draft = try XCTUnwrap(store.createDraft(assetID: asset.id))
        draft.exportPreset = .social9x16
        draft.aspectRatio = .landscape16x9
        store.updateDraft(draft)

        let task = try XCTUnwrap(store.export(timelineID: draft.id))
        XCTAssertEqual(task.aspectRatio, .portrait9x16)
        store.cancelExport(task.id)
    }

    func testMediaPersistenceCoalescesQueuedSnapshotsAndFlushesLatestState() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-media-persistence-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = MediaPersistenceRepository(
            url: directory.appendingPathComponent("media-state.json"),
            label: "com.kwils.tests.media.persistence.\(UUID().uuidString)"
        )

        repository.enqueue(Self.persistedState(courtName: "旧状态"))
        repository.enqueue(Self.persistedState(courtName: "最终状态"))
        repository.flush()

        XCTAssertEqual(repository.load()?.sessions.first?.courtName, "最终状态")
    }

    func testMediaPersistenceImmediateSaveSurvivesReload() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-media-persistence-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = MediaPersistenceRepository(
            url: directory.appendingPathComponent("media-state.json"),
            label: "com.kwils.tests.media.persistence.\(UUID().uuidString)"
        )

        repository.enqueue(Self.persistedState(courtName: "待合并状态"))
        repository.saveImmediately(Self.persistedState(courtName: "关键收尾状态"))

        XCTAssertEqual(repository.load()?.sessions.first?.courtName, "关键收尾状态")
    }

    func testBridgeRecordingsBatchesRealAssetsAndRemainsIdempotent() {
        let store = MediaStore(seedIfEmpty: false, monitorConnectivity: false)
        let first = Recording(
            id: UUID(),
            title: "比赛录像",
            courtName: "1号场",
            duration: 90,
            createdAt: Date(),
            tags: ["比赛"],
            source: .camera,
            captureMode: .match,
            localURLString: nil,
            isHighlight: false,
            aiStatus: "",
            scoreline: "21:18",
            reviewNotes: ""
        )
        let second = Recording(
            id: UUID(),
            title: "训练录像",
            courtName: "2号场",
            duration: 60,
            createdAt: Date().addingTimeInterval(-60),
            tags: ["训练"],
            source: .importVideo,
            captureMode: .training,
            localURLString: nil,
            isHighlight: false,
            aiStatus: "",
            scoreline: "",
            reviewNotes: ""
        )
        let demo = Recording(
            id: UUID(),
            title: "演示录像",
            courtName: "演示球场",
            duration: 30,
            createdAt: Date(),
            tags: [],
            source: .demo,
            localURLString: nil,
            isHighlight: false,
            aiStatus: "",
            scoreline: "",
            reviewNotes: ""
        )

        store.bridgeRecordings([first, first, demo, second])
        store.bridgeRecordings([second, first])

        XCTAssertEqual(Set(store.assets.map(\.id)), Set([first.id, second.id]))
        XCTAssertEqual(store.asset(first.id)?.captureMode, .match)
        XCTAssertEqual(store.asset(second.id)?.captureMode, .training)

        let reloaded = MediaStore(seedIfEmpty: false, monitorConnectivity: false)
        XCTAssertEqual(Set(reloaded.assets.map(\.id)), Set([first.id, second.id]))
    }

    func testRemovingAssetDeletesLocalFilesAndDependentMediaRecords() async throws {
        let sourceURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mov")
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mp4")
        try Data("source-video".utf8).write(to: sourceURL)
        try Data("export-video".utf8).write(to: outputURL)
        defer {
            try? FileManager.default.removeItem(at: sourceURL)
            try? FileManager.default.removeItem(at: outputURL)
        }

        let store = MediaStore(
            seedIfEmpty: false,
            monitorConnectivity: false,
            exporter: MediaDeletionExportService(outputURL: outputURL)
        )
        store.isOnline = false
        let recording = Recording(
            id: UUID(),
            title: "删除事务测试",
            courtName: "自动化球场",
            duration: 30,
            createdAt: Date(),
            tags: [],
            source: .camera,
            captureMode: .training,
            localURLString: sourceURL.path,
            isHighlight: false,
            aiStatus: "",
            scoreline: "",
            reviewNotes: ""
        )
        let asset = store.ingest(recording: recording)
        let draft = try XCTUnwrap(store.createDraft(assetID: asset.id))
        _ = store.enqueueAIJob(type: .qualityScore, assetID: asset.id)
        _ = store.startUpload(assetID: asset.id)
        let export = try XCTUnwrap(store.export(timelineID: draft.id))

        for _ in 0..<100 {
            if store.exportTasks.first(where: { $0.id == export.id })?.state == .completed { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        let impact = try XCTUnwrap(store.deletionImpact(assetID: asset.id))
        XCTAssertTrue(impact.hasLocalFile)
        XCTAssertEqual(impact.timelineCount, 1)
        XCTAssertEqual(impact.aiJobCount, 1)
        XCTAssertEqual(impact.uploadTaskCount, 1)
        XCTAssertEqual(impact.exportTaskCount, 1)

        XCTAssertNotNil(store.removeAsset(asset.id))

        XCTAssertFalse(FileManager.default.fileExists(atPath: sourceURL.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: outputURL.path))
        XCTAssertNil(store.asset(asset.id))
        XCTAssertFalse(store.timelines.contains { $0.assetIDs.contains(asset.id) })
        XCTAssertFalse(store.aiJobs.contains { $0.assetID == asset.id })
        XCTAssertFalse(store.uploadTasks.contains { $0.assetID == asset.id })
        XCTAssertFalse(store.exportTasks.contains { $0.timelineID == draft.id })
        XCTAssertTrue(store.auditLog.contains { $0.action == "asset.delete_local" && $0.subjectID == asset.id.uuidString })
        XCTAssertTrue(store.recentEvents.contains { $0.type == .mediaAssetDeleted && $0.subjectID == asset.id.uuidString })
    }

    func testRemovingAssetCancelsInFlightAIAndUploadWithoutLateCallbacks() async throws {
        let store = MediaStore(seedIfEmpty: false, monitorConnectivity: false)
        store.updateUploadAuthorization(true)
        let recording = Recording(
            id: UUID(),
            title: "并发删除测试",
            courtName: "自动化球场",
            duration: 30,
            createdAt: Date(),
            tags: [],
            source: .camera,
            captureMode: .training,
            localURLString: nil,
            isHighlight: false,
            aiStatus: "",
            scoreline: "",
            reviewNotes: ""
        )
        let asset = store.ingest(recording: recording)
        let upload = try XCTUnwrap(store.startUpload(assetID: asset.id))
        let job = store.enqueueAIJob(type: .qualityScore, assetID: asset.id)

        XCTAssertNotNil(store.removeAsset(asset.id))
        try await Task.sleep(nanoseconds: 900_000_000)

        XCTAssertNil(store.asset(asset.id))
        XCTAssertFalse(store.uploadTasks.contains { $0.id == upload.id })
        XCTAssertFalse(store.aiJobs.contains { $0.id == job.id })
        XCTAssertFalse(store.recentEvents.contains {
            ($0.type == .uploadCompleted || $0.type == .uploadProgress) && $0.subjectID == upload.id.uuidString
        })
        XCTAssertFalse(store.recentEvents.contains {
            $0.type == .aiJobCompleted && $0.subjectID == job.id.uuidString
        })
    }

    func testRemovingAssetTerminatesRemoteUploadAndAIJob() async throws {
        let uploadID = UUID().uuidString
        let counter = MediaRequestCounter()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MediaURLProtocolStub.self]
        MediaURLProtocolStub.handler = { request in
            let path = request.url?.path ?? ""
            counter.increment(path)
            let payload: String
            switch path {
            case "/media/uploads/\(uploadID)/abort":
                payload = """
                {"success":true,"data":{"aborted":true,"alreadyAborted":false},"requestId":"abort"}
                """
            case let path where path.hasPrefix("/api/ai/jobs/") && path.hasSuffix("/cancel"):
                payload = """
                {"success":true,"data":{"cancelled":true,"alreadyCancelled":false},"requestId":"cancel"}
                """
            case "/media/sync":
                payload = """
                {"success":true,"data":{"synced":{"assets":0,"aiJobs":0,"exports":0,"audit":0}},"requestId":"sync"}
                """
            default:
                XCTFail("Unexpected request: \(path)")
                payload = """
                {"success":false,"error":{"code":"NOT_FOUND","message":"Not found"},"requestId":"missing"}
                """
            }
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                Data(payload.utf8)
            )
        }
        defer { MediaURLProtocolStub.handler = nil }

        let client = APIClient(
            baseURL: URL(string: "https://api.kwils.test")!,
            session: URLSession(configuration: configuration),
            tokenProvider: MediaStaticTokenProvider(token: "test-token")
        )
        let store = MediaStore(
            seedIfEmpty: false,
            uploadAPI: client,
            syncClient: client,
            monitorConnectivity: false
        )
        let asset = store.ingest(recording: MediaDeletionTestFixture.recording())
        let now = Date()
        store.replaceUploadTasksForTesting([
            UploadTask(
                id: UUID(),
                assetID: asset.id,
                remoteUploadID: uploadID,
                fileName: "remote.mov",
                totalBytes: 100,
                uploadedBytes: 50,
                partSize: 25,
                completedParts: [0, 1],
                checksum: nil,
                state: .uploading,
                priority: 0,
                networkPolicy: .wifiAndCellular,
                retryCount: 0,
                error: nil,
                createdAt: now,
                updatedAt: now
            )
        ])
        var job = AIJob.new(type: .reelGenerate, assetID: asset.id)
        job.state = .processing
        job.executedLocally = false
        store.replaceAIJobsForTesting([job])

        let impact = try XCTUnwrap(store.deletionImpact(assetID: asset.id))
        XCTAssertEqual(impact.remoteUploadAbortCount, 1)
        XCTAssertEqual(impact.remoteAIJobCancelCount, 1)
        XCTAssertNotNil(store.removeAsset(asset.id))

        let uploadPath = "/media/uploads/\(uploadID)/abort"
        let jobPath = "/api/ai/jobs/\(job.id.uuidString)/cancel"
        for _ in 0..<100 {
            if counter.value(uploadPath) == 1,
               counter.value(jobPath) == 1,
               store.auditLog.contains(where: { $0.action == "asset.remote_termination.confirmed" }) {
                break
            }
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertEqual(counter.value(uploadPath), 1)
        XCTAssertEqual(counter.value(jobPath), 1)
        XCTAssertTrue(store.auditLog.contains {
            $0.action == "asset.remote_termination.confirmed"
                && $0.subjectID == asset.id.uuidString
                && $0.detail.contains("uploads_confirmed=1/1")
                && $0.detail.contains("ai_jobs_confirmed=1/1")
        })
        let completedTask = try XCTUnwrap(store.remoteTerminationTasks.first)
        XCTAssertEqual(completedTask.state, .completed)
        XCTAssertEqual(completedTask.pendingCount, 0)
        XCTAssertEqual(completedTask.confirmedCount, 2)
        XCTAssertEqual(completedTask.attemptCount, 1)
    }

    func testRemoteTerminationPartialFailurePersistsAndRetriesOnlyPendingWork() async throws {
        let uploadID = UUID().uuidString
        let counter = MediaRequestCounter()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MediaURLProtocolStub.self]
        MediaURLProtocolStub.handler = { request in
            let path = request.url?.path ?? ""
            counter.increment(path)
            if path.hasPrefix("/api/ai/jobs/") && path.hasSuffix("/cancel"), counter.value(path) == 1 {
                let payload = """
                {"success":false,"error":{"code":"SERVICE_UNAVAILABLE","message":"Unavailable"},"requestId":"cancel-failed"}
                """
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!,
                    Data(payload.utf8)
                )
            }
            if path.hasPrefix("/api/ai/jobs/") && path.hasSuffix("/cancel") {
                let payload = """
                {"success":true,"data":{"cancelled":true,"alreadyCancelled":false},"requestId":"cancel-retried"}
                """
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    Data(payload.utf8)
                )
            }
            let payload: String
            if path == "/media/uploads/\(uploadID)/abort" {
                payload = """
                {"success":true,"data":{"aborted":true,"alreadyAborted":false},"requestId":"abort"}
                """
            } else {
                payload = """
                {"success":true,"data":{"synced":{"assets":0,"aiJobs":0,"exports":0,"audit":0}},"requestId":"sync"}
                """
            }
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                Data(payload.utf8)
            )
        }
        defer { MediaURLProtocolStub.handler = nil }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-media-remote-termination-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let repository = MediaPersistenceRepository(
            url: directory.appendingPathComponent("media-state.json"),
            label: "com.kwils.tests.media.remote-termination.\(UUID().uuidString)"
        )
        defer {
            repository.flush()
            try? FileManager.default.removeItem(at: directory)
        }

        let client = APIClient(
            baseURL: URL(string: "https://api.kwils.test")!,
            session: URLSession(configuration: configuration),
            tokenProvider: MediaStaticTokenProvider(token: "test-token")
        )
        let store = MediaStore(
            seedIfEmpty: false,
            uploadAPI: client,
            syncClient: client,
            monitorConnectivity: false,
            persistence: repository
        )
        let asset = store.ingest(recording: MediaDeletionTestFixture.recording())
        let now = Date()
        store.replaceUploadTasksForTesting([
            UploadTask(
                id: UUID(), assetID: asset.id, remoteUploadID: uploadID, fileName: "remote.mov",
                totalBytes: 100, uploadedBytes: 50, partSize: 25, completedParts: [0, 1], checksum: nil,
                state: .uploading, priority: 0, networkPolicy: .wifiAndCellular, retryCount: 0,
                error: nil, createdAt: now, updatedAt: now
            )
        ])
        var job = AIJob.new(type: .reelGenerate, assetID: asset.id)
        job.state = .processing
        job.executedLocally = false
        store.replaceAIJobsForTesting([job])

        XCTAssertNotNil(store.removeAsset(asset.id))

        let uploadPath = "/media/uploads/\(uploadID)/abort"
        let jobPath = "/api/ai/jobs/\(job.id.uuidString)/cancel"
        let reachedPartialFailure = await waitUntil(timeout: 5) {
            store.auditLog.contains { $0.action == "asset.remote_termination.partial_failure" }
                && store.remoteTerminationTasks.first?.state == .partialFailure
        }
        XCTAssertTrue(reachedPartialFailure, "Timed out waiting for remote termination partial failure state")

        XCTAssertEqual(counter.value(uploadPath), 1)
        XCTAssertEqual(counter.value(jobPath), 1)
        XCTAssertTrue(store.auditLog.contains {
            $0.action == "asset.remote_termination.partial_failure"
                && $0.subjectID == asset.id.uuidString
                && $0.detail.contains("uploads_confirmed=1/1")
                && $0.detail.contains("ai_jobs_confirmed=0/1")
                && $0.detail.contains("cloud_asset_preserved=true")
        })

        let partialTask = try XCTUnwrap(store.remoteTerminationTasks.first)
        XCTAssertEqual(partialTask.state, .partialFailure)
        XCTAssertEqual(partialTask.pendingUploadIDs, [])
        XCTAssertEqual(partialTask.pendingAIJobIDs, [job.id])
        XCTAssertEqual(partialTask.confirmedUploadCount, 1)
        XCTAssertEqual(partialTask.attemptCount, 1)

        let reloaded = MediaStore(
            seedIfEmpty: false,
            uploadAPI: client,
            syncClient: client,
            monitorConnectivity: false,
            persistence: repository
        )
        let restoredTask = try XCTUnwrap(reloaded.remoteTerminationTasks.first)
        XCTAssertEqual(restoredTask.state, .partialFailure)
        XCTAssertEqual(restoredTask.pendingAIJobIDs, [job.id])

        reloaded.retryRemoteTermination(restoredTask.id)
        let reachedCompleted = await waitUntil(timeout: 5) {
            reloaded.remoteTerminationTasks.first?.state == .completed
        }
        XCTAssertTrue(reachedCompleted, "Timed out waiting for retried remote termination completion")

        let completedTask = try XCTUnwrap(reloaded.remoteTerminationTasks.first)
        XCTAssertEqual(completedTask.state, .completed)
        XCTAssertEqual(completedTask.pendingCount, 0)
        XCTAssertEqual(completedTask.confirmedCount, 2)
        XCTAssertEqual(completedTask.attemptCount, 2)
        XCTAssertEqual(counter.value(uploadPath), 1)
        XCTAssertEqual(counter.value(jobPath), 2)
        XCTAssertTrue(reloaded.auditLog.contains {
            $0.action == "asset.remote_termination.confirmed"
                && $0.detail.contains("uploads_confirmed=1/1")
                && $0.detail.contains("ai_jobs_confirmed=1/1")
        })
    }

    func testRemoteRefreshDoesNotRecreateJobForDeletedLocalAsset() async throws {
        let assetID = UUID()
        let jobID = UUID()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MediaURLProtocolStub.self]
        MediaURLProtocolStub.handler = { request in
            if request.url?.path == "/media/sync" {
                let payload = """
                {"success":true,"data":{"synced":{"assets":0,"aiJobs":0,"exports":0,"audit":0}},"requestId":"sync"}
                """
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    Data(payload.utf8)
                )
            }
            XCTAssertEqual(request.url?.path, "/media/jobs")
            let payload = """
            {
              "success": true,
              "data": {
                "jobs": [
                  {
                    "id": "\(jobID.uuidString)",
                    "type": "reel_generate",
                    "asset_id": "\(assetID.uuidString)",
                    "provider_id": "deepseek",
                    "model_name": "kwils-replay-v1",
                    "executed_locally": 0,
                    "state": "completed",
                    "progress": 1,
                    "cost_estimate": 0.03,
                    "retry_count": 0,
                    "error": null,
                    "created_at": "2026-08-04T08:00:00Z",
                    "updated_at": "2026-08-04T08:01:00Z"
                  }
                ]
              },
              "requestId": "deleted-asset-refresh"
            }
            """
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                Data(payload.utf8)
            )
        }
        defer { MediaURLProtocolStub.handler = nil }

        let store = MediaStore(
            seedIfEmpty: false,
            syncClient: APIClient(
                baseURL: URL(string: "https://api.kwils.test")!,
                session: URLSession(configuration: configuration),
                tokenProvider: MediaStaticTokenProvider(token: "test-token")
            ),
            monitorConnectivity: false
        )
        let recording = Recording(
            id: assetID,
            title: "已删除云端任务测试",
            courtName: "自动化球场",
            duration: 30,
            createdAt: Date(),
            tags: [],
            source: .camera,
            captureMode: .training,
            localURLString: nil,
            isHighlight: false,
            aiStatus: "",
            scoreline: "",
            reviewNotes: ""
        )
        _ = store.ingest(recording: recording)
        XCTAssertNotNil(store.removeAsset(assetID))

        await store.refreshRemoteAIJobs()

        XCTAssertNil(store.asset(assetID))
        XCTAssertFalse(store.aiJobs.contains { $0.id == jobID || $0.assetID == assetID })
        XCTAssertFalse(store.recentEvents.contains {
            $0.type == .aiJobCompleted && $0.subjectID == jobID.uuidString
        })
    }

    func testCancellingExportStopsExecutionAndPreservesCancelledState() async throws {
        let probe = MediaExportCancellationProbe()
        let store = MediaStore(
            seedIfEmpty: false,
            monitorConnectivity: false,
            exporter: MediaExportProbeService(probe: probe)
        )
        let recording = Recording(
            id: UUID(),
            title: "取消导出测试",
            courtName: "自动化球场",
            duration: 30,
            createdAt: Date(),
            tags: [],
            source: .camera,
            captureMode: .training,
            localURLString: nil,
            isHighlight: false,
            aiStatus: "",
            scoreline: "",
            reviewNotes: ""
        )
        let asset = store.ingest(recording: recording)
        let draft = try XCTUnwrap(store.createDraft(assetID: asset.id))
        let task = try XCTUnwrap(store.export(timelineID: draft.id))

        for _ in 0..<100 {
            if await probe.snapshot().started { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        let didStart = await probe.snapshot().started
        XCTAssertTrue(didStart)

        store.cancelExport(task.id)
        for _ in 0..<100 {
            if await probe.snapshot().cancelled { break }
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        let didCancel = await probe.snapshot().cancelled
        XCTAssertTrue(didCancel)
        XCTAssertEqual(store.exportTasks.first { $0.id == task.id }?.state, .cancelled)
        XCTAssertTrue(store.auditLog.contains { $0.action == "export.cancel" && $0.subjectID == task.id.uuidString })
        XCTAssertTrue(store.recentEvents.contains { $0.type == .exportCancelled && $0.subjectID == task.id.uuidString })
    }

    func testReleasePipelineIngestsRecordingMarkersAndQueuesStandardJobs() throws {
        AnalysisConsentStore.shared.update(true)
        defer { AnalysisConsentStore.shared.update(false) }
        let store = MediaStore(seedIfEmpty: false, monitorConnectivity: false)
        store.isOnline = false

        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mov")
        try Data("kwils release candidate video".utf8).write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let recordingID = UUID()
        let recording = Recording(
            id: recordingID,
            title: "发布候选录像",
            courtName: "青岛羽羽中心 · 3号场",
            duration: 96,
            createdAt: Date(timeIntervalSince1970: 1_781_932_800),
            tags: ["比赛"],
            source: .camera,
            captureMode: .match,
            localURLString: fileURL.path,
            isHighlight: false,
            aiStatus: "视频 AI · 同步后可分析",
            scoreline: "待复盘",
            reviewNotes: "标记高光点",
            liveMarkers: [
                RecordingMarker(second: 12, kind: "杀球"),
                RecordingMarker(second: 48, kind: "多拍"),
            ]
        )

        let asset = store.startReleasePipeline(for: recording)

        XCTAssertEqual(asset.id, recordingID)
        XCTAssertEqual(asset.markers.map(\.time), [12, 48])
        XCTAssertEqual(asset.markers.map(\.label), ["杀球", "多拍"])
        XCTAssertEqual(asset.captureMode, .match)
        XCTAssertGreaterThan(asset.byteSize, 0)

        let queuedTypes = Set(store.aiJobs.filter { $0.assetID == recordingID }.map(\.type))
        XCTAssertTrue(queuedTypes.isSuperset(of: [
            .qualityScore,
            .courtDetect,
            .highlightLocal,
            .rallySegment,
            .reelGenerate,
        ]))
        XCTAssertEqual(store.uploadTasks.filter { $0.assetID == recordingID }.count, 1)
        XCTAssertTrue(
            store.aiJobs
                .filter { $0.assetID == recordingID && !$0.type.canRunLocally }
                .allSatisfy { $0.state == .queued }
        )

        _ = store.startReleasePipeline(for: recording)
        XCTAssertEqual(store.uploadTasks.filter { $0.assetID == recordingID }.count, 1)
        XCTAssertEqual(store.aiJobs.filter { $0.assetID == recordingID }.count, 5)
    }

    func testReleasePipelineDoesNotQueueAutomaticAnalysisWithoutConsent() throws {
        AnalysisConsentStore.shared.update(false)
        let store = MediaStore(seedIfEmpty: false, monitorConnectivity: false)
        store.isOnline = false

        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mov")
        try Data("kwils private recording".utf8).write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let recording = Recording(
            id: UUID(),
            title: "未授权自动分析",
            courtName: "",
            duration: 10,
            createdAt: Date(),
            tags: [],
            source: .camera,
            captureMode: .training,
            localURLString: fileURL.path,
            isHighlight: false,
            aiStatus: "未启用自动分析",
            scoreline: "",
            reviewNotes: "",
            liveMarkers: []
        )

        let asset = store.startReleasePipeline(for: recording)

        XCTAssertTrue(store.aiJobs.filter { $0.assetID == recording.id }.isEmpty)
        XCTAssertNotEqual(asset.aiState, .queued)
        XCTAssertTrue(store.auditLog.contains {
            $0.action == "aijob.auto_skipped" && $0.subjectID == recording.id.uuidString
        })
    }

    func testCameraRecorderMergesSilentPauseSegments() async throws {
        let first = try await Self.makeSyntheticVideo(size: CGSize(width: 320, height: 180))
        let second = try await Self.makeSyntheticVideo(size: CGSize(width: 320, height: 180))
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mov")
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
            try? FileManager.default.removeItem(at: output)
        }

        let mergedURL = await CameraRecorder.mergeSegments([first, second], outputURL: output)
        let mergedAsset = AVURLAsset(url: try XCTUnwrap(mergedURL))
        let duration = try await mergedAsset.load(.duration)
        let videoTracks = try await mergedAsset.loadTracks(withMediaType: .video)
        let audioTracks = try await mergedAsset.loadTracks(withMediaType: .audio)

        XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
        XCTAssertGreaterThan(duration.seconds, 0.35)
        XCTAssertEqual(videoTracks.count, 1)
        XCTAssertTrue(audioTracks.isEmpty)
    }

    func testHighlightRenderServiceExportsAcrossSilentSegments() async throws {
        let first = try await Self.makeSyntheticVideo(size: CGSize(width: 320, height: 180))
        let second = try await Self.makeSyntheticVideo(size: CGSize(width: 320, height: 180))
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mov")
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
            try? FileManager.default.removeItem(at: output)
        }

        let sessionID = UUID()
        let parentAssetID = UUID()
        let cameraID = "camera-primary"
        let manifest = RecordingSessionManifest(
            id: sessionID,
            createdAt: Date(),
            startedAt: Date(),
            endedAt: Date(),
            sportType: "badminton",
            mode: "record",
            venueId: nil,
            courtId: nil,
            status: .saved,
            duration: 0.4,
            primaryCameraId: cameraID,
            cameraIds: [cameraID],
            segments: [
                RecordingSegmentManifest(
                    id: UUID(),
                    sessionId: sessionID,
                    cameraId: cameraID,
                    sequence: 1,
                    startTime: Date(),
                    duration: 0.2,
                    fileURL: first,
                    fileSize: 1,
                    checksum: nil,
                    status: .complete
                ),
                RecordingSegmentManifest(
                    id: UUID(),
                    sessionId: sessionID,
                    cameraId: cameraID,
                    sequence: 2,
                    startTime: Date(),
                    duration: 0.2,
                    fileURL: second,
                    fileSize: 1,
                    checksum: nil,
                    status: .complete
                ),
            ],
            highlights: [],
            localState: .available,
            uploadState: .notRequested,
            aiState: .notRequested,
            playbackURL: nil
        )
        let job = HighlightRenderJob(
            recordingSessionID: sessionID,
            parentAssetID: parentAssetID,
            startTime: SessionTimelineTimestamp(seconds: 0.1),
            endTime: SessionTimelineTimestamp(seconds: 0.3),
            cameraSourceID: cameraID
        )

        let mediaAsset = try await HighlightRenderService().render(
            job: job,
            manifest: manifest,
            outputURL: output
        )
        let renderedAsset = AVURLAsset(url: output)
        let duration = try await renderedAsset.load(.duration)
        let videoTracks = try await renderedAsset.loadTracks(withMediaType: .video)
        let audioTracks = try await renderedAsset.loadTracks(withMediaType: .audio)

        XCTAssertEqual(mediaAsset.parentAssetID, parentAssetID)
        XCTAssertEqual(mediaAsset.localPath, output.path)
        XCTAssertGreaterThan(mediaAsset.byteSize, 0)
        XCTAssertEqual(duration.seconds, 0.2, accuracy: 0.05)
        XCTAssertEqual(videoTracks.count, 1)
        XCTAssertTrue(audioTracks.isEmpty)
    }

    func testDirectorRenderCreatesDerivedVideoWithoutReplacingOriginal() async throws {
        let sourceURL = try await Self.makeSyntheticVideo(size: CGSize(width: 320, height: 180))
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mov")
        defer {
            try? FileManager.default.removeItem(at: sourceURL)
            try? FileManager.default.removeItem(at: outputURL)
        }
        let original = try await Self.makeRecordingAsset(url: sourceURL, title: "Director Source")
        let timeline = DirectorTimeline(
            sessionId: original.sessionID ?? UUID(),
            version: "director-v1",
            decisions: [DirectorDecision(
                timestamp: .zero,
                sourceCameraId: "primary",
                cropRect: NormalizedRect(x: 0, y: 0, width: 1, height: 1),
                reason: .courtOverview,
                confidence: 1,
                transition: .hold
            )]
        )
        let derived = try await DirectorRenderService().render(
            job: DirectorRenderJob(originalAssetID: original.id, timeline: timeline),
            original: original,
            outputURL: outputURL
        )
        let rendered = AVURLAsset(url: outputURL)
        let tracks = try await rendered.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        XCTAssertTrue(FileManager.default.fileExists(atPath: sourceURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: outputURL.path))
        XCTAssertNotEqual(sourceURL, outputURL)
        XCTAssertEqual(derived.parentAssetID, original.id)
        XCTAssertGreaterThan(derived.byteSize, 0)
        XCTAssertEqual(size, CGSize(width: 1920, height: 1080))
    }

    func testDirectorRenderUsesDynamicVirtualCameraPathForPortraitOutput() async throws {
        let sourceURL = try await Self.makeSyntheticVideo(
            size: CGSize(width: 320, height: 180),
            frameCount: 30,
            splitColors: true
        )
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mov")
        defer {
            try? FileManager.default.removeItem(at: sourceURL)
            try? FileManager.default.removeItem(at: outputURL)
        }
        let original = try await Self.makeRecordingAsset(url: sourceURL, title: "Portrait Director Source")
        let timeline = DirectorTimeline(
            sessionId: original.sessionID ?? UUID(),
            version: "director-v1",
            decisions: [
                DirectorDecision(
                    timestamp: .zero,
                    sourceCameraId: "primary",
                    cropRect: NormalizedRect(x: 0, y: 0, width: 0.32, height: 1),
                    reason: .rallyTracking,
                    confidence: 1,
                    transition: .hold
                ),
                DirectorDecision(
                    timestamp: SessionTime(seconds: 0.5),
                    sourceCameraId: "primary",
                    cropRect: NormalizedRect(x: 0.68, y: 0, width: 0.32, height: 1),
                    reason: .playerAction,
                    confidence: 1,
                    transition: .cut
                )
            ]
        )
        let cameraPath = VirtualCameraPath(version: "test-path", keyframes: [
            VirtualCameraKeyframe(
                timestamp: .zero,
                center: NormalizedPoint(x: 0.16, y: 0.5),
                scale: 0.32,
                velocity: NormalizedPoint(x: 0, y: 0)
            ),
            VirtualCameraKeyframe(
                timestamp: SessionTime(seconds: 0.5),
                center: NormalizedPoint(x: 0.84, y: 0.5),
                scale: 0.32,
                velocity: NormalizedPoint(x: 1.36, y: 0)
            )
        ])
        _ = try await DirectorRenderService().render(
            job: DirectorRenderJob(
                originalAssetID: original.id,
                timeline: timeline,
                preset: .portrait9x16,
                virtualCameraPath: cameraPath
            ),
            original: original,
            outputURL: outputURL
        )

        let rendered = AVURLAsset(url: outputURL)
        let tracks = try await rendered.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let naturalSize = try await track.load(.naturalSize)
        XCTAssertEqual(naturalSize, CGSize(width: 1080, height: 1920))
        let leftColor = try await Self.centerColor(url: outputURL, seconds: 0.03)
        let rightColor = try await Self.centerColor(url: outputURL, seconds: 0.7)
        XCTAssertGreaterThan(Int(leftColor.red), Int(leftColor.blue) + 50)
        XCTAssertGreaterThan(Int(rightColor.blue), Int(rightColor.red) + 50)
        XCTAssertTrue(FileManager.default.fileExists(atPath: sourceURL.path))
    }

    private static func makeSyntheticVideo(
        size: CGSize,
        withAudio: Bool = false,
        frameCount: Int = 6,
        splitColors: Bool = false
    ) async throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mov")
        let writer = try AVAssetWriter(url: url, fileType: .mov)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: Int(size.width),
                AVVideoHeightKey: Int(size.height),
            ]
        )
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: Int(size.width),
                kCVPixelBufferHeightKey as String: Int(size.height),
                kCVPixelBufferIOSurfacePropertiesKey as String: [:],
            ]
        )
        guard writer.canAdd(input) else { throw MediaExportTestError.writerSetup }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? MediaExportTestError.writerSetup }
        writer.startSession(atSourceTime: .zero)

        for frame in 0..<frameCount {
            while !input.isReadyForMoreMediaData { await Task.yield() }
            guard let pool = adaptor.pixelBufferPool else { throw MediaExportTestError.pixelBuffer }
            var buffer: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
                  let buffer else { throw MediaExportTestError.pixelBuffer }
            CVPixelBufferLockBaseAddress(buffer, [])
            if splitColors {
                fillSplitColors(buffer)
            } else if let base = CVPixelBufferGetBaseAddress(buffer) {
                memset(base, Int32(frame * 20), CVPixelBufferGetDataSize(buffer))
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: 30)) else {
                throw writer.error ?? MediaExportTestError.append
            }
        }

        input.markAsFinished()
        await withCheckedContinuation { continuation in
            writer.finishWriting { continuation.resume() }
        }
        guard writer.status == .completed else { throw writer.error ?? MediaExportTestError.finish }
        guard withAudio else { return url }

        do {
            let combinedURL = try await attachSyntheticAudio(to: url)
            try? FileManager.default.removeItem(at: url)
            return combinedURL
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    private static func fillSplitColors(_ buffer: CVPixelBuffer) {
        guard let baseAddress = CVPixelBufferGetBaseAddress(buffer) else { return }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let bytes = baseAddress.assumingMemoryBound(to: UInt8.self)
        for y in 0..<height {
            for x in 0..<width {
                let offset = y * bytesPerRow + x * 4
                let isLeft = x < width / 2
                bytes[offset] = isLeft ? 0 : 255
                bytes[offset + 1] = 0
                bytes[offset + 2] = isLeft ? 255 : 0
                bytes[offset + 3] = 255
            }
        }
    }

    private static func centerColor(url: URL, seconds: TimeInterval) async throws -> (red: UInt8, blue: UInt8) {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let result = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600))
        let image = result.image
        let centerRect = CGRect(x: max(0, image.width / 2), y: max(0, image.height / 2), width: 1, height: 1)
        guard let center = image.cropping(to: centerRect) else { throw MediaExportTestError.pixelBuffer }
        var pixel = [UInt8](repeating: 0, count: 4)
        let rendered = pixel.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(
                data: bytes.baseAddress,
                width: 1,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(center, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard rendered else { throw MediaExportTestError.pixelBuffer }
        return (red: pixel[0], blue: pixel[2])
    }

    private static func attachSyntheticAudio(to videoURL: URL) async throws -> URL {
        let videoAsset = AVURLAsset(url: videoURL)
        let duration = try await videoAsset.load(.duration)
        let videoTracks = try await videoAsset.loadTracks(withMediaType: .video)
        let videoTrack = try XCTUnwrap(videoTracks.first)
        let audioURL = try makeSyntheticAudio(duration: duration.seconds)
        defer { try? FileManager.default.removeItem(at: audioURL) }
        let audioAsset = AVURLAsset(url: audioURL)
        let audioTracks = try await audioAsset.loadTracks(withMediaType: .audio)
        let audioTrack = try XCTUnwrap(audioTracks.first)

        let composition = AVMutableComposition()
        guard let compositionVideo = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ), let compositionAudio = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw MediaExportTestError.composition
        }
        let range = CMTimeRange(start: .zero, duration: duration)
        try compositionVideo.insertTimeRange(range, of: videoTrack, at: .zero)
        try compositionAudio.insertTimeRange(range, of: audioTrack, at: .zero)

        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw MediaExportTestError.exportSession
        }
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mov")
        do {
            try await exportTestMOV(session: session, to: outputURL)
            return outputURL
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            throw error
        }
    }

    private static func makeSyntheticAudio(duration: TimeInterval) throws -> URL {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1) else {
            throw MediaExportTestError.audioBuffer
        }
        let frameCount = AVAudioFrameCount(max(1, Int(duration * format.sampleRate)))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let samples = buffer.floatChannelData?[0] else {
            throw MediaExportTestError.audioBuffer
        }
        buffer.frameLength = frameCount
        for frame in 0..<Int(frameCount) {
            samples[frame] = sin(Float(frame) * 2 * .pi * 440 / Float(format.sampleRate)) * 0.1
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("caf")
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
        return url
    }

    private static func makeRecordingAsset(url: URL, title: String) async throws -> RecordingAsset {
        let duration = try await AVURLAsset(url: url).load(.duration).seconds
        return RecordingAsset(
            id: UUID(),
            sessionID: nil,
            title: title,
            courtName: "自动化球场",
            kind: .video,
            duration: duration,
            resolution: .p720,
            frameRate: 30,
            sessionState: .localSaved,
            cameraSlotIDs: nil,
            activeSlotID: nil,
            captureMode: .training,
            failureReason: nil,
            localPath: url.path,
            remoteID: nil,
            checksum: nil,
            byteSize: 1,
            coverFrame: nil,
            derived: [],
            markers: [],
            segments: [],
            highlights: [],
            motionReportJSON: nil,
            uploadState: .pending,
            aiState: nil,
            createdAt: Date(),
            updatedAt: Date()
        )
    }

    func testCloudVideoJobWaitsForRemoteVideoContext() {
        var cloudJob = AIJob.new(type: .rallySegment, assetID: UUID())
        cloudJob.context = AIJobContext(
            remoteVideoID: nil,
            localRecordingID: cloudJob.assetID,
            title: "待上传录像",
            courtName: "1号场",
            targetDurationSeconds: 20
        )

        XCTAssertFalse(MediaStore.canRun(cloudJob))

        cloudJob.context?.remoteVideoID = UUID()
        XCTAssertTrue(MediaStore.canRun(cloudJob))
        XCTAssertTrue(MediaStore.canRun(AIJob.new(type: .qualityScore, assetID: UUID())))
    }

    func testRecordingPipelineStateReportsUploadAndAIWaitTruthfully() throws {
        let store = MediaStore(seedIfEmpty: false, monitorConnectivity: false)
        store.isOnline = false
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        try Data("pipeline-state".utf8).write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }
        let recording = Recording(
            id: UUID(),
            title: "状态闭环录像",
            courtName: "1号场",
            duration: 30,
            createdAt: Date(),
            tags: [],
            source: .camera,
            localURLString: fileURL.path,
            isHighlight: false,
            aiStatus: "",
            scoreline: "",
            reviewNotes: ""
        )

        _ = store.startReleasePipeline(for: recording)
        let state = try XCTUnwrap(store.recordingPipelineStates.first { $0.recordingID == recording.id })

        XCTAssertEqual(state.syncState, .pending)
        XCTAssertEqual(state.phase, .authenticationRequired)
        XCTAssertEqual(
            store.recordingPipelinePresentation(for: recording.id)?.title,
            "登录后继续云端处理"
        )
    }

    func testRecordingPipelineRecoveryRequestsLoginBeforeResumingUpload() throws {
        let store = MediaStore(seedIfEmpty: false, monitorConnectivity: false)
        let recording = Recording(
            id: UUID(),
            title: "待登录同步录像",
            courtName: "1号场",
            duration: 30,
            createdAt: Date(),
            tags: [],
            source: .camera,
            localURLString: nil,
            isHighlight: false,
            aiStatus: "",
            scoreline: "",
            reviewNotes: ""
        )
        _ = store.ingest(recording: recording)
        let now = Date()
        store.replaceUploadTasksForTesting([
            UploadTask(
                id: UUID(),
                assetID: recording.id,
                remoteUploadID: "resume-login",
                fileName: "login.mov",
                totalBytes: 100,
                uploadedBytes: 40,
                partSize: 25,
                completedParts: [0],
                checksum: nil,
                state: .paused,
                priority: 0,
                networkPolicy: .wifiAndCellular,
                retryCount: 0,
                error: nil,
                createdAt: now,
                updatedAt: now
            )
        ])

        let recovery = try XCTUnwrap(store.recordingPipelineRecovery(for: recording.id))

        XCTAssertEqual(recovery.title, "登录后继续云端处理")
        XCTAssertEqual(recovery.action, .requestAuthentication)
        XCTAssertEqual(recovery.severity, .warning)
    }

    func testRecordingPipelineRecoveryExposesRecoverableUploadFailure() throws {
        let store = MediaStore(seedIfEmpty: false, monitorConnectivity: false)
        store.updateUploadAuthorization(true)
        let recording = Recording(
            id: UUID(),
            title: "上传失败录像",
            courtName: "2号场",
            duration: 45,
            createdAt: Date(),
            tags: [],
            source: .camera,
            localURLString: nil,
            isHighlight: false,
            aiStatus: "",
            scoreline: "",
            reviewNotes: ""
        )
        _ = store.ingest(recording: recording)
        let taskID = UUID()
        let now = Date()
        store.replaceUploadTasksForTesting([
            UploadTask(
                id: taskID,
                assetID: recording.id,
                remoteUploadID: "resume-failed",
                fileName: "failed.mov",
                totalBytes: 100,
                uploadedBytes: 50,
                partSize: 25,
                completedParts: [0, 1],
                checksum: nil,
                state: .failed,
                priority: 0,
                networkPolicy: .wifiAndCellular,
                retryCount: 1,
                error: MediaError(code: "UPLOAD_TIMEOUT", message: "上传连接超时", recoverable: true),
                createdAt: now,
                updatedAt: now
            )
        ])

        let recovery = try XCTUnwrap(store.recordingPipelineRecovery(for: recording.id))
        let presentation = try XCTUnwrap(store.recordingPipelinePresentation(for: recording.id))

        XCTAssertEqual(recovery.title, "云端同步失败")
        XCTAssertEqual(recovery.detail, "上传连接超时")
        XCTAssertEqual(recovery.action, .retryUpload(taskID))
        XCTAssertEqual(recovery.severity, .error)
        XCTAssertEqual(presentation.phase, .uploadFailed)
        XCTAssertEqual(presentation.progress, 0.5)
        XCTAssertEqual(presentation.tone, .error)
    }

    func testRecordingPipelinePresentationAggregatesActiveAIProgress() throws {
        let store = MediaStore(seedIfEmpty: false, monitorConnectivity: false)
        let recording = Recording(
            id: UUID(),
            title: "AI 处理中录像",
            courtName: "2号场",
            duration: 45,
            createdAt: Date(),
            tags: [],
            source: .camera,
            localURLString: nil,
            isHighlight: false,
            aiStatus: "",
            scoreline: "",
            reviewNotes: "",
            remoteID: UUID(),
            syncState: .uploaded
        )
        _ = store.ingest(recording: recording)
        var trackingJob = AIJob.new(type: .shuttleTrack, assetID: recording.id)
        trackingJob.state = .processing
        trackingJob.progress = 0.4
        var highlightJob = AIJob.new(type: .highlightLocal, assetID: recording.id)
        highlightJob.state = .completed
        highlightJob.progress = 1
        store.replaceAIJobsForTesting([trackingJob, highlightJob])

        let presentation = try XCTUnwrap(store.recordingPipelinePresentation(for: recording.id))
        let progress = try XCTUnwrap(presentation.progress)

        XCTAssertEqual(presentation.phase, .aiProcessing)
        XCTAssertEqual(presentation.title, "视频 AI 处理中")
        XCTAssertEqual(progress, 0.7, accuracy: 0.001)
        XCTAssertEqual(presentation.tone, .active)
        XCTAssertNil(presentation.recovery)
    }

    func testRecordingPipelinePresentationReportsReadyWhenAllAIJobsComplete() throws {
        let store = MediaStore(seedIfEmpty: false, monitorConnectivity: false)
        let recording = Recording(
            id: UUID(),
            title: "AI 已完成录像",
            courtName: "2号场",
            duration: 45,
            createdAt: Date(),
            tags: [],
            source: .camera,
            localURLString: nil,
            isHighlight: false,
            aiStatus: "",
            scoreline: "",
            reviewNotes: "",
            remoteID: UUID(),
            syncState: .uploaded
        )
        _ = store.ingest(recording: recording)
        var trackingJob = AIJob.new(type: .shuttleTrack, assetID: recording.id)
        trackingJob.state = .completed
        trackingJob.progress = 1
        var highlightJob = AIJob.new(type: .highlightLocal, assetID: recording.id)
        highlightJob.state = .completed
        highlightJob.progress = 1
        store.replaceAIJobsForTesting([trackingJob, highlightJob])

        let presentation = try XCTUnwrap(store.recordingPipelinePresentation(for: recording.id))

        XCTAssertEqual(presentation.phase, .ready)
        XCTAssertEqual(presentation.title, "视频 AI 已完成")
        XCTAssertEqual(presentation.progress, 1)
        XCTAssertEqual(presentation.tone, .success)
        XCTAssertNil(presentation.recovery)
    }

    func testRecordingPipelineRecoveryRetriesOnlyRecoverableAIJobs() throws {
        let store = MediaStore(seedIfEmpty: false, monitorConnectivity: false)
        let recording = Recording(
            id: UUID(),
            title: "AI 失败录像",
            courtName: "3号场",
            duration: 60,
            createdAt: Date(),
            tags: [],
            source: .camera,
            localURLString: nil,
            isHighlight: false,
            aiStatus: "",
            scoreline: "",
            reviewNotes: "",
            remoteID: UUID(),
            syncState: .uploaded
        )
        _ = store.ingest(recording: recording)
        let recoverableID = UUID()
        let blockedID = UUID()
        let now = Date()
        store.replaceAIJobsForTesting([
            AIJob(
                id: recoverableID,
                type: .rallySegment,
                assetID: recording.id,
                timelineID: nil,
                providerID: "kwils-cloud",
                modelName: nil,
                inputFiles: [],
                state: .failed,
                progress: 0.3,
                executedLocally: false,
                resultAssetIDs: [],
                resultSummary: nil,
                costEstimate: nil,
                retryCount: 1,
                error: MediaError(code: "TIMEOUT", message: "服务响应超时", recoverable: true),
                createdAt: now,
                updatedAt: now,
                context: nil
            ),
            AIJob(
                id: blockedID,
                type: .shuttleTrack,
                assetID: recording.id,
                timelineID: nil,
                providerID: "kwils-cloud",
                modelName: nil,
                inputFiles: [],
                state: .failed,
                progress: 0,
                executedLocally: false,
                resultAssetIDs: [],
                resultSummary: nil,
                costEstimate: nil,
                retryCount: 0,
                error: MediaError(code: "UNSUPPORTED_VIDEO", message: "视频格式不受支持", recoverable: false),
                createdAt: now,
                updatedAt: now,
                context: nil
            ),
        ])

        let recovery = try XCTUnwrap(store.recordingPipelineRecovery(for: recording.id))

        XCTAssertEqual(recovery.title, "视频 AI 处理失败")
        XCTAssertEqual(recovery.action, .retryAI([recoverableID]))
        XCTAssertEqual(recovery.actionTitle, "重试 AI")
        XCTAssertEqual(recovery.severity, .error)
    }

    func testCompletedResumableUploadHydratesQueuedCloudJobExactlyOnce() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MediaURLProtocolStub.self]
        let requestCounter = MediaRequestCounter()
        let uploadCompleted = expectation(description: "resumable upload completes")
        uploadCompleted.assertForOverFulfill = true
        let remoteVideoID = UUID()

        MediaURLProtocolStub.handler = { request in
            let path = request.url?.path ?? ""
            requestCounter.increment(path)

            let data: Data
            switch path {
            case "/media/uploads/initiate":
                data = Data("""
                {"success":true,"data":{"uploadId":"upload-1","partSize":262144,"receivedParts":[]},"requestId":"init"}
                """.utf8)
            case "/media/uploads/upload-1/part/0":
                data = Data("""
                {"success":true,"data":{"index":0,"receivedCount":1},"requestId":"part"}
                """.utf8)
            case "/media/uploads/upload-1/complete":
                uploadCompleted.fulfill()
                data = Data("""
                {"success":true,"data":{"videoId":"\(remoteVideoID.uuidString)","integrityVerified":true},"requestId":"complete"}
                """.utf8)
            case "/media/sync":
                data = Data("""
                {"success":true,"data":{"synced":{"assets":1,"aiJobs":1,"exports":0,"audit":0}},"requestId":"sync"}
                """.utf8)
            default:
                throw URLError(.unsupportedURL)
            }

            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                data
            )
        }
        defer { MediaURLProtocolStub.handler = nil }

        let client = APIClient(
            baseURL: URL(string: "https://api.kwils.test")!,
            session: URLSession(configuration: configuration),
            tokenProvider: MediaStaticTokenProvider(token: "test-token")
        )
        let store = MediaStore(
            seedIfEmpty: false,
            uploadAPI: client,
            syncClient: client,
            monitorConnectivity: false
        )
        store.isOnline = true

        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        try Data(repeating: 0x4B, count: 128 * 1024).write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let recording = Recording(
            id: UUID(),
            title: "真实分片闭环",
            courtName: "1号场",
            duration: 18,
            createdAt: Date(),
            tags: [],
            source: .camera,
            localURLString: fileURL.path,
            isHighlight: false,
            aiStatus: "",
            scoreline: "",
            reviewNotes: ""
        )
        let asset = store.ingest(recording: recording)
        let cloudJob = store.enqueueAIJob(type: .rallySegment, assetID: asset.id)

        XCTAssertFalse(MediaStore.canRun(cloudJob))
        _ = store.startUpload(assetID: asset.id)
        store.updateUploadAuthorization(true)

        await fulfillment(of: [uploadCompleted], timeout: 2)
        for _ in 0..<50 where store.asset(asset.id)?.remoteID != remoteVideoID {
            try await Task.sleep(nanoseconds: 20_000_000)
        }

        let uploadedAsset = try XCTUnwrap(store.asset(asset.id))
        let hydratedJob = try XCTUnwrap(store.aiJobs.first { $0.id == cloudJob.id })
        try await Task.sleep(nanoseconds: 120_000_000)
        XCTAssertEqual(uploadedAsset.remoteID, remoteVideoID)
        XCTAssertEqual(uploadedAsset.uploadState, .completed)
        XCTAssertEqual(hydratedJob.context?.remoteVideoID, remoteVideoID)
        XCTAssertTrue(MediaStore.canRun(hydratedJob))
        XCTAssertEqual(requestCounter.value("/media/uploads/initiate"), 1)
        XCTAssertEqual(requestCounter.value("/media/uploads/upload-1/part/0"), 1)
        XCTAssertEqual(requestCounter.value("/media/uploads/upload-1/complete"), 1)
    }

    func testPersistedUploadResumesAfterRelaunchAndLoginRestored() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MediaURLProtocolStub.self]
        let requestCounter = MediaRequestCounter()
        let uploadCompleted = expectation(description: "persisted upload resumes")
        let remoteVideoID = UUID()

        MediaURLProtocolStub.handler = { request in
            let path = request.url?.path ?? ""
            requestCounter.increment(path)
            let data: Data
            switch path {
            case "/media/uploads/initiate":
                data = Data("""
                {"success":true,"data":{"uploadId":"resume-1","partSize":262144,"receivedParts":[]},"requestId":"init"}
                """.utf8)
            case "/media/uploads/resume-1/part/0":
                data = Data("""
                {"success":true,"data":{"index":0,"receivedCount":1},"requestId":"part"}
                """.utf8)
            case "/media/uploads/resume-1/complete":
                uploadCompleted.fulfill()
                data = Data("""
                {"success":true,"data":{"videoId":"\(remoteVideoID.uuidString)","integrityVerified":true},"requestId":"complete"}
                """.utf8)
            case "/media/sync":
                data = Data("""
                {"success":true,"data":{"synced":{"assets":1,"aiJobs":1,"exports":0,"audit":0}},"requestId":"sync"}
                """.utf8)
            default:
                throw URLError(.unsupportedURL)
            }
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                data
            )
        }
        defer { MediaURLProtocolStub.handler = nil }

        let client = APIClient(
            baseURL: URL(string: "https://api.kwils.test")!,
            session: URLSession(configuration: configuration),
            tokenProvider: MediaStaticTokenProvider(token: "test-token")
        )
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        try Data(repeating: 0x52, count: 64 * 1024).write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let recordingID = UUID()
        let recording = Recording(
            id: recordingID,
            title: "重启恢复录像",
            courtName: "2号场",
            duration: 24,
            createdAt: Date(),
            tags: [],
            source: .camera,
            localURLString: fileURL.path,
            isHighlight: false,
            aiStatus: "",
            scoreline: "",
            reviewNotes: ""
        )

        var firstStore: MediaStore? = MediaStore(
            seedIfEmpty: false,
            uploadAPI: client,
            syncClient: client,
            monitorConnectivity: false
        )
        firstStore?.isOnline = false
        _ = firstStore?.ingest(recording: recording)
        let queuedJobID = try XCTUnwrap(firstStore?.enqueueAIJob(type: .rallySegment, assetID: recordingID).id)
        _ = firstStore?.startUpload(assetID: recordingID)
        for _ in 0..<50 where firstStore?.uploadTasks.first?.state != .paused {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(firstStore?.uploadTasks.first?.state, .paused)
        firstStore = nil

        let relaunchedStore = MediaStore(
            seedIfEmpty: false,
            uploadAPI: client,
            syncClient: client,
            monitorConnectivity: false
        )
        XCTAssertEqual(relaunchedStore.uploadTasks.first?.state, .paused)
        XCTAssertEqual(relaunchedStore.aiJobs.first(where: { $0.id == queuedJobID })?.state, .queued)

        relaunchedStore.updateUploadAuthorization(true)
        await fulfillment(of: [uploadCompleted], timeout: 2)
        for _ in 0..<50 where relaunchedStore.asset(recordingID)?.remoteID != remoteVideoID {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        try await Task.sleep(nanoseconds: 120_000_000)

        XCTAssertEqual(relaunchedStore.asset(recordingID)?.remoteID, remoteVideoID)
        XCTAssertEqual(relaunchedStore.uploadTasks.first?.state, .completed)
        XCTAssertEqual(
            relaunchedStore.aiJobs.first(where: { $0.id == queuedJobID })?.context?.remoteVideoID,
            remoteVideoID
        )
        XCTAssertEqual(requestCounter.value("/media/uploads/initiate"), 1)
        XCTAssertEqual(requestCounter.value("/media/uploads/resume-1/part/0"), 1)
        XCTAssertEqual(requestCounter.value("/media/uploads/resume-1/complete"), 1)
    }

    func testMediaSyncIncludesRecordingSessionMetadataForAdminRecordings() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MediaURLProtocolStub.self]
        let metadataSynced = expectation(description: "media sync includes recording session metadata")

        MediaURLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/media/sync")
            if
                let body = requestBodyData(for: request),
                let json = try JSONSerialization.jsonObject(with: body) as? [String: Any],
                let assets = json["assets"] as? [[String: Any]],
                let asset = assets.first(where: { ($0["title"] as? String) == "4K 多机位训练" })
            {
                XCTAssertEqual(asset["resolution"] as? String, "2160p")
                XCTAssertEqual(asset["frameRate"] as? Int, 60)
                XCTAssertEqual(asset["sessionState"] as? String, "failed")
                XCTAssertEqual(asset["cameraSlotIds"] as? [String], ["wide", "tele"])
                XCTAssertEqual(asset["activeSlotId"] as? String, "tele")
                XCTAssertEqual(asset["captureMode"] as? String, "match")
                XCTAssertEqual(asset["failureReason"] as? String, "网络中断")
                metadataSynced.fulfill()
            }

            let payload = """
            {"success":true,"data":{"synced":{"assets":1,"aiJobs":0,"exports":0,"audit":0}},"requestId":"sync"}
            """
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(payload.utf8))
        }
        defer { MediaURLProtocolStub.handler = nil }

        let store = MediaStore(
            seedIfEmpty: false,
            syncClient: APIClient(
                baseURL: URL(string: "https://api.kwils.test")!,
                session: URLSession(configuration: configuration),
                tokenProvider: MediaStaticTokenProvider(token: "test-token")
            ),
            monitorConnectivity: false
        )

        var session = store.startSession(courtName: "青岛羽羽中心 · 8号场", resolution: .p4k, frameRate: 60)
        session.state = .failed
        session.cameraSlotIDs = ["wide", "tele"]
        session.activeSlotID = "tele"
        session.captureMode = .match
        session.lastError = MediaError(code: "NETWORK_INTERRUPTED", message: "网络中断")

        _ = store.finalizeAsset(
            from: session,
            title: "4K 多机位训练",
            localPath: nil,
            duration: 366,
            byteSize: 42_000
        )

        await fulfillment(of: [metadataSynced], timeout: 1)
    }

    func testRefreshRemoteAIJobsMergesAdminRetryAndCancelState() async throws {
        let failedJobID = UUID()
        let activeJobID = UUID()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MediaURLProtocolStub.self]
        let syncSeen = expectation(description: "remote AI job refresh syncs merged state")
        syncSeen.assertForOverFulfill = false

        MediaURLProtocolStub.handler = { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
            if request.url?.path == "/media/sync" {
                syncSeen.fulfill()
                let payload = """
                {"success":true,"data":{"synced":{"assets":0,"aiJobs":0,"exports":0,"audit":0}},"requestId":"sync"}
                """
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(payload.utf8))
            }

            XCTAssertEqual(request.url?.path, "/media/jobs")
            let payload = """
            {
              "success": true,
              "data": {
                "jobs": [
                  {
                    "id": "\(failedJobID.uuidString)",
                    "type": "shuttle_track",
                    "asset_id": null,
                    "provider_id": "deepseek",
                    "model_name": "kwils-shuttle-v0.1",
                    "executed_locally": 0,
                    "state": "queued",
                    "progress": 0,
                    "cost_estimate": 0.03,
                    "retry_count": 1,
                    "error": null,
                    "created_at": "2026-06-20T08:00:00Z",
                    "updated_at": "2026-06-20T09:00:00Z"
                  },
                  {
                    "id": "\(activeJobID.uuidString)",
                    "type": "rally_segment",
                    "asset_id": null,
                    "provider_id": "deepseek",
                    "model_name": "kwils-rally-v0.1",
                    "executed_locally": 0,
                    "state": "cancelled",
                    "progress": 0.55,
                    "cost_estimate": 0.01,
                    "retry_count": 0,
                    "error": null,
                    "created_at": "2026-06-20T08:05:00Z",
                    "updated_at": "2026-06-20T09:01:00Z"
                  }
                ]
              },
              "requestId": "test"
            }
            """
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(payload.utf8))
        }
        defer { MediaURLProtocolStub.handler = nil }

        let store = MediaStore(
            seedIfEmpty: false,
            syncClient: APIClient(
                baseURL: URL(string: "https://api.kwils.test")!,
                session: URLSession(configuration: configuration),
                tokenProvider: MediaStaticTokenProvider(token: "test-token")
            ),
            monitorConnectivity: false
        )
        store.replaceAIJobsForTesting([
            AIJob(id: failedJobID, type: .shuttleTrack, assetID: nil, timelineID: nil, providerID: "deepseek", modelName: nil, inputFiles: [], state: .failed, progress: 0, executedLocally: false, resultAssetIDs: [], resultSummary: nil, costEstimate: nil, retryCount: 0, error: MediaError(code: "OLD", message: "旧失败"), createdAt: Date(), updatedAt: Date(), context: nil),
            AIJob(id: activeJobID, type: .rallySegment, assetID: nil, timelineID: nil, providerID: "deepseek", modelName: nil, inputFiles: [], state: .processing, progress: 0.55, executedLocally: false, resultAssetIDs: [], resultSummary: nil, costEstimate: nil, retryCount: 0, error: nil, createdAt: Date(), updatedAt: Date(), context: nil),
        ])

        await store.refreshRemoteAIJobs()
        await fulfillment(of: [syncSeen], timeout: 1)

        let failedJob = try XCTUnwrap(store.aiJobs.first { $0.id == failedJobID })
        XCTAssertEqual(failedJob.state, .queued)
        XCTAssertEqual(failedJob.retryCount, 1)
        XCTAssertNil(failedJob.error)
        XCTAssertEqual(failedJob.modelName, "kwils-shuttle-v0.1")

        let activeJob = try XCTUnwrap(store.aiJobs.first { $0.id == activeJobID })
        XCTAssertEqual(activeJob.state, .cancelled)
        XCTAssertEqual(activeJob.progress, 0.55, accuracy: 0.001)
    }

    private func waitUntil(
        timeout: TimeInterval = 5,
        pollIntervalNanoseconds: UInt64 = 10_000_000,
        condition: @MainActor () -> Bool
    ) async -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + max(0, timeout)
        while !condition() {
            guard !Task.isCancelled, ProcessInfo.processInfo.systemUptime < deadline else {
                return condition()
            }
            try? await Task.sleep(nanoseconds: pollIntervalNanoseconds)
        }
        return true
    }

    private static func removePersistedMediaState() {
        MediaPersistenceRepository.shared.flush()
        guard let base = try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ) else { return }
        let url = base
            .appendingPathComponent("KwilsMedia", isDirectory: true)
            .appendingPathComponent("media-state.json")
        try? FileManager.default.removeItem(at: url)
    }

    private static func persistedState(courtName: String) -> MediaPersistedState {
        MediaPersistedState(
            sessions: [.new(courtName: courtName)],
            assets: [],
            timelines: [],
            aiJobs: [],
            uploadTasks: [],
            exportTasks: [],
            providers: [.mockLocal, .mockCloud],
            models: [],
            notifications: [],
            remoteTerminationTasks: []
        )
    }

    // JobStatusRefreshCoordinator 纯决策:只把活跃任务当作需要轮询/拉回的对象。
    func testJobStatusPollDecisionIdentifiesActiveJobsOnly() {
        let queued = AIJob.new(type: .qualityScore, assetID: nil)            // .queued(活跃)
        var processing = AIJob.new(type: .courtDetect, assetID: nil); processing.state = .processing
        var waitingRetry = AIJob.new(type: .highlightLocal, assetID: nil); waitingRetry.state = .waitingRetry
        var completed = AIJob.new(type: .titleSuggest, assetID: nil); completed.state = .completed
        var failed = AIJob.new(type: .shuttleTrack, assetID: nil); failed.state = .failed
        var cancelled = AIJob.new(type: .autoCover, assetID: nil); cancelled.state = .cancelled

        let jobs = [queued, processing, waitingRetry, completed, failed, cancelled]
        XCTAssertEqual(Set(MediaStore.activeJobIDs(in: jobs)), Set([queued.id, processing.id, waitingRetry.id]))
        XCTAssertTrue(MediaStore.shouldPollJobStatus(jobs))

        // 全部终态(完成/失败/取消)→ 无需继续轮询。
        let terminalOnly = [completed, failed, cancelled]
        XCTAssertTrue(MediaStore.activeJobIDs(in: terminalOnly).isEmpty)
        XCTAssertFalse(MediaStore.shouldPollJobStatus(terminalOnly))
        XCTAssertFalse(MediaStore.shouldPollJobStatus([]))
    }

    func testRealtimeJobEventDecisionIgnoresHeartbeatAndOwnSyncEcho() throws {
        let decoder = JSONDecoder()
        let adminEvent = try decoder.decode(APIEventStreamMessage.self, from: Data("""
        {"type":"media_ai_job.updated","data":{"userId":"u1","action":"retry","id":"j1"},"at":"2026-07-25T00:00:00Z"}
        """.utf8))
        let syncEcho = try decoder.decode(APIEventStreamMessage.self, from: Data("""
        {"type":"media_ai_job.updated","data":{"userId":"u1","source":"sync"},"at":"2026-07-25T00:00:01Z"}
        """.utf8))
        let heartbeat = try decoder.decode(APIEventStreamMessage.self, from: Data("""
        {"type":"heartbeat","data":{},"at":"2026-07-25T00:00:02Z"}
        """.utf8))

        XCTAssertTrue(MediaStore.shouldRefreshRemoteJobs(for: adminEvent))
        XCTAssertFalse(MediaStore.shouldRefreshRemoteJobs(for: syncEcho))
        XCTAssertFalse(MediaStore.shouldRefreshRemoteJobs(for: heartbeat))
    }

    func testNetworkPolicyUsesRealConnectionKind() {
        XCTAssertTrue(MediaStore.networkPolicyAllows(.wifiOnly, isOnline: true, connection: .wifi))
        XCTAssertTrue(MediaStore.networkPolicyAllows(.wifiOnly, isOnline: true, connection: .wired))
        XCTAssertFalse(MediaStore.networkPolicyAllows(.wifiOnly, isOnline: true, connection: .cellular))
        XCTAssertFalse(MediaStore.networkPolicyAllows(.wifiOnly, isOnline: true, connection: .unknown))
        XCTAssertTrue(MediaStore.networkPolicyAllows(.wifiAndCellular, isOnline: true, connection: .cellular))
        XCTAssertFalse(MediaStore.networkPolicyAllows(.wifiAndCellular, isOnline: false, connection: .offline))
    }

    func testFieldReleaseQADiagnosticsBlocksUntilUploadAndCloudAIComplete() throws {
        let store = MediaStore(seedIfEmpty: false, monitorConnectivity: false)
        let session = store.startSession(courtName: "真机验收场馆", resolution: .p1080, frameRate: 60)
        let asset = store.finalizeAsset(
            from: session,
            title: "真机闭环录像",
            localPath: nil,
            duration: 128,
            byteSize: 54_000_000
        )

        let blocked = store.fieldReleaseQADiagnostics()
        XCTAssertEqual(blocked.overallStatus, .blocked)
        XCTAssertTrue(blocked.items.contains { $0.id == "upload.remote_video" && $0.status == .blocked })
        XCTAssertTrue(blocked.copyableSummary.contains("真机闭环录像"))

        _ = store.startUpload(assetID: asset.id)
        store.markUploadCompletedForTesting(assetID: asset.id, remoteVideoID: UUID())
        let job = store.enqueueAIJob(type: .reelGenerate, assetID: asset.id)
        store.replaceAIJobsForTesting([
            AIJob(id: job.id, type: .reelGenerate, assetID: asset.id, timelineID: nil, providerID: "deepseek", modelName: "kwils-replay-v1", inputFiles: [], state: .processing, progress: 0.4, executedLocally: false, resultAssetIDs: [], resultSummary: nil, costEstimate: 0.03, retryCount: 0, error: nil, createdAt: Date(), updatedAt: Date(), context: nil)
        ])

        let warning = store.fieldReleaseQADiagnostics()
        XCTAssertEqual(warning.overallStatus, .warning)
        XCTAssertTrue(warning.items.contains { $0.id == "ai.cloud_finish" && $0.status == .warning })

        store.replaceAIJobsForTesting([
            AIJob(id: job.id, type: .reelGenerate, assetID: asset.id, timelineID: nil, providerID: "deepseek", modelName: "kwils-replay-v1", inputFiles: [], state: .completed, progress: 1, executedLocally: false, resultAssetIDs: [], resultSummary: "云端回放已生成", costEstimate: 0.03, retryCount: 0, error: nil, createdAt: Date(), updatedAt: Date(), context: nil)
        ])

        let ready = store.fieldReleaseQADiagnostics()
        XCTAssertEqual(ready.overallStatus, .ready)
        XCTAssertTrue(ready.items.allSatisfy { $0.status != .blocked })
        XCTAssertTrue(ready.copyableSummary.contains("可以进入发布前人工复核"))
    }

    func testFieldQAEvidenceGuideUsesScriptAlignedSevenItemIDs() {
        let guide = FieldQAEvidenceGuide(diagnostics: FieldReleaseQADiagnostics(overallStatus: .blocked, assetTitle: nil, items: [], generatedAt: Date()))

        XCTAssertEqual(guide.items.map(\.id), [
            "camera-permission",
            "capture-start",
            "capture-stop",
            "live-relay-ingest",
            "upload-visible",
            "admin-visible",
            "field-release-qa-summary",
        ])
        XCTAssertEqual(guide.items.map(\.evidenceFile), [
            "evidence/screenshots/01-camera-permission.png",
            "evidence/screenshots/02-capture-start.png",
            "evidence/screenshots/03-capture-stop.png",
            "evidence/screenshots/04-live-relay-ingest.png",
            "evidence/screenshots/05-upload-visible.png",
            "evidence/screenshots/06-admin-visible.png",
            "evidence/field-release-qa-summary.txt",
        ])
    }

    func testFieldQAEvidenceGuideMissingScreenshotsNeverBecomeReady() {
        let store = MediaStore(seedIfEmpty: false, monitorConnectivity: false)
        let session = store.startSession(courtName: "真机验收场馆", resolution: .p1080, frameRate: 60)
        _ = store.finalizeAsset(from: session, title: "真机闭环录像", localPath: nil, duration: 128, byteSize: 54_000_000)

        let guide = store.fieldQAEvidenceGuide()

        XCTAssertEqual(guide.overallState, .blocked)
        XCTAssertTrue(guide.items.contains { $0.id == "capture-stop" && $0.state == .manualPending && $0.scriptStatus == .blocked })
        XCTAssertTrue(guide.items.contains { $0.id == "field-release-qa-summary" && $0.state == .readyToExport && $0.scriptStatus == .manual })
        XCTAssertFalse(guide.exportText.contains("PASS"))
        XCTAssertTrue(guide.exportText.contains("camera-permission"))
        XCTAssertTrue(guide.exportText.contains("field-release-qa-summary"))
    }

    func testFieldQAEvidenceGuideRedactsSensitiveTextInExport() {
        let diagnostics = FieldReleaseQADiagnostics(
            overallStatus: .blocked,
            assetTitle: "含敏感测试",
            items: [
                .init(id: "token-test", title: "敏感测试", status: .blocked, detail: "Bearer abcdefghijklmnop signedUrl=https://host/path?token=secret-token-value", action: "secret=raw-value")
            ],
            generatedAt: Date()
        )

        let guide = FieldQAEvidenceGuide(diagnostics: diagnostics)
        XCTAssertFalse(guide.exportText.contains("abcdefghijklmnop"))
        XCTAssertFalse(guide.exportText.contains("secret-token-value"))
        XCTAssertFalse(guide.exportText.contains("raw-value"))
        XCTAssertTrue(guide.exportText.contains("<redacted>"))
    }

    func testCapturePresentationMapsPermissionDenialToSettingsRecovery() {
        let presentation = CapturePresentation.resolve(
            deviceState: .denied("请在系统设置中允许 Kwils 使用相机。")
        )

        XCTAssertEqual(presentation.phase, .permissionDenied)
        XCTAssertEqual(presentation.tone, .error)
        XCTAssertEqual(presentation.action, .openSettings)
        XCTAssertEqual(presentation.actionTitle, "打开系统设置")
        XCTAssertTrue(presentation.detail.contains("系统设置"))
    }

    func testCapturePresentationUsesRealRecordingClock() {
        let presentation = CapturePresentation.resolve(
            deviceState: .recording,
            elapsedSeconds: 125
        )

        XCTAssertEqual(presentation.phase, .recording)
        XCTAssertEqual(presentation.tone, .recording)
        XCTAssertEqual(presentation.title, "正在录制")
        XCTAssertTrue(presentation.detail.contains("02:05"))
    }

    func testCaptureHandoffPresentationOverridesRecorderReadyState() {
        let saving = CapturePresentation.resolve(
            deviceState: .ready,
            handoffState: .saving
        )
        let complete = CapturePresentation.resolve(
            deviceState: .ready,
            handoffState: .complete
        )

        XCTAssertEqual(saving.phase, .saving)
        XCTAssertEqual(saving.title, "正在安全保存")
        XCTAssertEqual(complete.phase, .complete)
        XCTAssertEqual(complete.tone, .success)
        XCTAssertEqual(complete.action, .startNewCapture)
    }

    func testCaptureFinalizingSessionCannotAppearReady() {
        let presentation = CapturePresentation.resolve(
            deviceState: .ready,
            sessionState: .finalizing
        )

        XCTAssertEqual(presentation.phase, .finalizing)
        XCTAssertEqual(presentation.title, "正在结束录制")
    }

    func testAIJobPresentationExplainsProcessingProgressAndExecution() {
        var job = AIJob.new(type: .shuttleTrack, assetID: UUID())
        job.state = .processing
        job.progress = 0.62
        job.providerID = "kwils-cloud"
        job.modelName = "kwils-shuttle-v1"

        let presentation = AIJobPresentation.resolve(job, assetTitle: "羽球追踪素材")

        XCTAssertEqual(presentation.title, "羽球追踪")
        XCTAssertEqual(presentation.stateTitle, "处理中")
        XCTAssertEqual(presentation.detail, "已完成 62%，可以离开此页继续使用 Kwils。")
        XCTAssertEqual(presentation.progress, 0.62)
        XCTAssertEqual(presentation.executionLabel, "云端")
        XCTAssertEqual(presentation.providerLabel, "kwils-cloud · kwils-shuttle-v1")
        XCTAssertEqual(presentation.assetTitle, "羽球追踪素材")
        XCTAssertTrue(presentation.canCancel)
        XCTAssertFalse(presentation.canRetry)
    }

    func testAIJobPresentationExplainsCloudUploadDependency() {
        var job = AIJob.new(type: .reelGenerate, assetID: UUID())
        job.context = AIJobContext(remoteVideoID: nil, localRecordingID: job.assetID)

        let presentation = AIJobPresentation.resolve(job, assetTitle: "待同步录像")

        XCTAssertEqual(presentation.stateTitle, "排队中")
        XCTAssertEqual(presentation.detail, "等待关联录像完成云端同步，之后会自动开始。")
        XCTAssertEqual(presentation.tone, .neutral)
        XCTAssertTrue(presentation.canCancel)
    }

    func testAIJobPresentationExposesRecoverableFailure() {
        var job = AIJob.new(type: .reelGenerate, assetID: UUID())
        job.state = .failed
        job.progress = 0.48
        job.error = MediaError(code: "TIMEOUT", message: "模型服务连接超时")

        let presentation = AIJobPresentation.resolve(job, assetTitle: "失败录像")

        XCTAssertEqual(presentation.detail, "模型服务连接超时")
        XCTAssertEqual(presentation.tone, .error)
        XCTAssertNil(presentation.progress)
        XCTAssertTrue(presentation.canRetry)
        XCTAssertFalse(presentation.canCancel)
    }

    func testAIActivitySummaryPrioritizesAttentionWhileWorkContinues() throws {
        var active = AIJob.new(type: .shuttleTrack, assetID: UUID())
        active.state = .processing
        active.progress = 0.62
        var failed = AIJob.new(type: .reelGenerate, assetID: UUID())
        failed.state = .failed

        let summary = try XCTUnwrap(AIActivitySummary.resolve(jobs: [active, failed]))

        XCTAssertEqual(summary.phase, .needsAttention)
        XCTAssertEqual(summary.title, "AI 任务需要处理")
        XCTAssertEqual(summary.detail, "1 项失败或等待重试 · 1 项仍在进行")
        XCTAssertEqual(summary.progress, 0.62)
        XCTAssertEqual(summary.activeCount, 1)
        XCTAssertEqual(summary.attentionCount, 1)
    }

    func testAIActivitySummaryHidesWhenAllWorkIsTerminal() {
        var completed = AIJob.new(type: .qualityScore, assetID: UUID())
        completed.state = .completed
        var cancelled = AIJob.new(type: .courtDetect, assetID: UUID())
        cancelled.state = .cancelled

        XCTAssertNil(AIActivitySummary.resolve(jobs: [completed, cancelled]))
    }

    func testMediaNotificationsPersistUnreadAndReadState() throws {
        let store = MediaStore(seedIfEmpty: false, monitorConnectivity: false)
        store.prepareAIActivityUITest()

        XCTAssertEqual(store.notifications.count, 2)
        XCTAssertEqual(store.unreadNotificationCount, 2)
        XCTAssertTrue(store.notifications.contains { $0.kind == .aiFailed && $0.detail.contains("模型服务连接超时") })
        XCTAssertTrue(store.notifications.contains { $0.kind == .aiCompleted })

        let firstID = try XCTUnwrap(store.notifications.first?.id)
        store.markNotificationRead(firstID)

        let restored = MediaStore(seedIfEmpty: false, monitorConnectivity: false)
        XCTAssertEqual(restored.notifications.count, 2)
        XCTAssertEqual(restored.unreadNotificationCount, 1)
        XCTAssertEqual(restored.notifications.first { $0.id == firstID }?.isRead, true)
    }

    func testMediaNotificationDeduplicatesRepeatedTerminalEvent() {
        let store = MediaStore(seedIfEmpty: false, monitorConnectivity: false)
        var failed = AIJob.new(type: .reelGenerate, assetID: nil)
        failed.state = .failed
        failed.error = MediaError(code: "TIMEOUT", message: "模型服务连接超时")
        store.replaceAIJobsForTesting([failed])
        let event = MediaRealtimeEvent(
            id: UUID(),
            type: .aiJobFailed,
            subjectID: failed.id.uuidString,
            progress: nil,
            message: failed.error?.message,
            at: Date()
        )

        store.recordRealtimeEventForTesting(event)
        store.recordRealtimeEventForTesting(event)

        XCTAssertEqual(store.notifications.count, 1)
        XCTAssertEqual(store.notifications.first?.title, "回放生成失败")
    }
}

private actor MediaStaticTokenProvider: UserTokenProviding {
    let token: String?

    init(token: String?) {
        self.token = token
    }

    func userToken() -> String? {
        token
    }
}

private enum MediaDeletionTestFixture {
    static func recording() -> Recording {
        Recording(
            id: UUID(),
            title: "远端终止测试",
            courtName: "自动化球场",
            duration: 30,
            createdAt: Date(),
            tags: [],
            source: .camera,
            captureMode: .training,
            localURLString: nil,
            isHighlight: false,
            aiStatus: "",
            scoreline: "",
            reviewNotes: ""
        )
    }
}

private func requestBodyData(for request: URLRequest) -> Data? {
    if let body = request.httpBody {
        return body
    }
    guard let stream = request.httpBodyStream else {
        return nil
    }

    stream.open()
    defer { stream.close() }

    var data = Data()
    var buffer = [UInt8](repeating: 0, count: 1024)
    while stream.hasBytesAvailable {
        let count = stream.read(&buffer, maxLength: buffer.count)
        if count > 0 {
            data.append(buffer, count: count)
        } else {
            break
        }
    }
    return data.isEmpty ? nil : data
}

private final class MediaURLProtocolStub: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private final class MediaRequestCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var counts: [String: Int] = [:]

    func increment(_ path: String) {
        lock.lock()
        counts[path, default: 0] += 1
        lock.unlock()
    }

    func value(_ path: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return counts[path, default: 0]
    }
}

private enum MediaExportTestError: Error {
    case writerSetup
    case pixelBuffer
    case append
    case finish
    case composition
    case exportSession
    case audioBuffer
}

private final class MediaExportProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Double] = []

    var values: [Double] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func record(_ value: Double) {
        lock.lock()
        storage.append(value)
        lock.unlock()
    }
}

private actor MediaExportCancellationProbe {
    private var started = false
    private var cancelled = false

    func markStarted() {
        started = true
    }

    func markCancelled() {
        cancelled = true
    }

    func snapshot() -> (started: Bool, cancelled: Bool) {
        (started, cancelled)
    }
}

private struct MediaExportProbeService: ExportServing {
    let probe: MediaExportCancellationProbe

    func export(
        _ draft: TimelineDraft,
        assets: [RecordingAsset],
        progress: @Sendable @escaping (Double) -> Void
    ) async -> Result<ExportArtifact, MediaError> {
        await probe.markStarted()
        do {
            try await Task.sleep(nanoseconds: 30_000_000_000)
            return .failure(MediaError(code: "EXPORT_NOT_CANCELLED", message: "测试导出未被取消。"))
        } catch {
            await probe.markCancelled()
            return .failure(MediaError(code: "EXPORT_CANCELLED", message: "导出已取消。"))
        }
    }
}

private struct MediaDeletionExportService: ExportServing {
    let outputURL: URL

    func export(
        _ draft: TimelineDraft,
        assets: [RecordingAsset],
        progress: @Sendable @escaping (Double) -> Void
    ) async -> Result<ExportArtifact, MediaError> {
        progress(1)
        let size = (try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size] as? Int64) ?? 0
        return .success(ExportArtifact(localPath: outputURL.path, duration: draft.totalDuration, byteSize: size))
    }
}

private func exportTestMOV(session: AVAssetExportSession, to outputURL: URL) async throws {
    if #available(iOS 18.0, *) {
        try await session.export(to: outputURL, as: .mov)
        return
    }

    let box = TestExportSessionBox(session)
    try await withTaskCancellationHandler {
        try await box.exportLegacyMOV(to: outputURL)
    } onCancel: {
        box.cancel()
    }
}

private final class TestExportSessionBox: @unchecked Sendable {
    private let session: AVAssetExportSession

    init(_ session: AVAssetExportSession) {
        self.session = session
    }

    func cancel() {
        session.cancelExport()
    }

    func exportLegacyMOV(to outputURL: URL) async throws {
        try Task.checkCancellation()
        session.outputURL = outputURL
        session.outputFileType = .mov
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            session.exportAsynchronously { [session] in
                switch session.status {
                case .completed:
                    continuation.resume()
                case .cancelled:
                    continuation.resume(throwing: CancellationError())
                case .failed:
                    continuation.resume(throwing: session.error ?? MediaError(
                        code: "EXPORT_FAILED",
                        message: "测试视频导出失败。",
                        recoverable: false
                    ))
                case .unknown, .waiting, .exporting:
                    continuation.resume(throwing: session.error ?? MediaError(
                        code: "EXPORT_FAILED",
                        message: "测试视频导出未完成（状态：\(session.status.rawValue)）。",
                        recoverable: false
                    ))
                @unknown default:
                    continuation.resume(throwing: session.error ?? MediaError(
                        code: "EXPORT_FAILED",
                        message: "测试视频导出状态异常（状态：\(session.status.rawValue)）。",
                        recoverable: false
                    ))
                }
            }
        }
    }
}
