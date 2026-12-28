import Foundation

enum CreatorStudioStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case draft
    case rendering
    case rendered
    case failed
}

enum TextOverlayPosition: String, Codable, CaseIterable, Hashable, Sendable {
    case top
    case center
    case bottom
}

enum TextOverlayStyle: String, Codable, CaseIterable, Hashable, Sendable {
    case clean
    case scoreboard
    case minimal
}

struct TextOverlay: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var content: String
    var position: TextOverlayPosition
    var style: TextOverlayStyle
    var timeRange: ClosedRange<TimeInterval>

    init(
        id: UUID = UUID(),
        content: String,
        position: TextOverlayPosition,
        style: TextOverlayStyle,
        timeRange: ClosedRange<TimeInterval>
    ) {
        self.id = id
        self.content = content
        self.position = position
        self.style = style
        self.timeRange = timeRange
    }
}

enum EditProjectCoverSource: String, Codable, CaseIterable, Hashable, Sendable {
    case recommendedFrame = "recommended_frame"
    case selectedFrame = "selected_frame"
    case uploadedImage = "uploaded_image"
}

struct EditProjectCover: Codable, Hashable, Sendable {
    var source: EditProjectCoverSource
    var frameTime: TimeInterval?
    var uploadedImagePath: String?
    var posterRenditionId: UUID?
}

struct ScoreOverlay: Codable, Hashable, Sendable {
    var homeScore: Int
    var awayScore: Int
}

struct MatchOverlay: Codable, Hashable, Sendable {
    var score: ScoreOverlay?
    var venue: String?
    var date: Date?
    var playerNames: [String]
}

struct BrandOverlay: Codable, Hashable, Sendable {
    var isEnabled: Bool
}

struct EditProject: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var sourceAssetIds: [UUID]
    var timeline: TimelineDraft
    var aspectRatio: AspectRatio
    var cover: EditProjectCover
    var textLayers: [TextOverlay]
    var scoreOverlay: MatchOverlay?
    var brandOverlay: BrandOverlay
    var audioSetting: TimelineDraft.AudioSettings
    var status: CreatorStudioStatus
    var sourceHighlightId: UUID?
    var directorTimeline: DirectorTimeline?
    var manualFramingX: Double?
    var renderJob: MediaProcessingJob?
    var playbackRendition: MediaRendition?
    var posterRendition: MediaRendition?
    var registeredPlaybackAssetId: UUID?
    var errorMessage: String?
    var createdAt: Date
    var updatedAt: Date

    static func make(
        asset: RecordingAsset,
        title: String,
        sourceIn: TimeInterval = 0,
        sourceOut: TimeInterval? = nil,
        highlightID: UUID? = nil
    ) -> EditProject {
        let now = Date()
        let end = min(asset.duration, max(sourceIn + 0.1, sourceOut ?? asset.duration))
        let clip = TimelineClip(
            id: highlightID ?? UUID(),
            assetID: asset.id,
            sourceIn: max(0, sourceIn),
            sourceOut: end,
            timelineStart: 0,
            title: title
        )
        var timeline = TimelineDraft.empty(name: title, assetID: asset.id)
        timeline.tracks[0].clips = [clip]
        timeline.coverFrame = max(0, sourceIn)
        return EditProject(
            id: UUID(),
            sourceAssetIds: [asset.id],
            timeline: timeline,
            aspectRatio: .landscape16x9,
            cover: EditProjectCover(source: .recommendedFrame, frameTime: max(0, sourceIn), uploadedImagePath: nil, posterRenditionId: nil),
            textLayers: [],
            scoreOverlay: nil,
            brandOverlay: BrandOverlay(isEnabled: false),
            audioSetting: timeline.audio,
            status: .draft,
            sourceHighlightId: highlightID,
            directorTimeline: nil,
            manualFramingX: nil,
            renderJob: nil,
            playbackRendition: nil,
            posterRendition: nil,
            registeredPlaybackAssetId: nil,
            errorMessage: nil,
            createdAt: now,
            updatedAt: now
        )
    }

    var requiresManualFraming: Bool {
        aspectRatio == .portrait9x16 && !hasDirectorFraming && manualFramingX == nil
    }

    var hasDirectorFraming: Bool {
        directorTimeline?.decisions.contains(where: { $0.cropRect != nil }) == true
    }
}

actor EditProjectRepository {
    private struct Snapshot: Codable { var projects: [EditProject] }

    private let fileURL: URL
    private var projects: [EditProject]?

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("KwilsCreatorStudio", isDirectory: true)
            self.fileURL = root.appendingPathComponent("edit-projects.json")
        }
    }

    func project(id: UUID) -> EditProject? {
        loadIfNeeded()
        return projects?.first(where: { $0.id == id })
    }

    func latest(sourceAssetID: UUID, sourceHighlightID: UUID? = nil) -> EditProject? {
        loadIfNeeded()
        return projects?
            .filter {
                $0.sourceAssetIds.contains(sourceAssetID)
                    && (sourceHighlightID == nil || $0.sourceHighlightId == sourceHighlightID)
            }
            .max(by: { $0.updatedAt < $1.updatedAt })
    }

    func save(_ project: EditProject) throws {
        loadIfNeeded()
        var updated = project
        updated.updatedAt = Date()
        if let index = projects?.firstIndex(where: { $0.id == project.id }) {
            projects?[index] = updated
        } else {
            projects?.append(updated)
        }
        try persist()
    }

    func delete(id: UUID) throws {
        loadIfNeeded()
        projects?.removeAll { $0.id == id }
        try persist()
    }

    private func loadIfNeeded() {
        guard projects == nil else { return }
        guard let data = try? Data(contentsOf: fileURL),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) else {
            projects = []
            return
        }
        projects = snapshot.projects
    }

    private func persist() throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(Snapshot(projects: projects ?? []))
        try data.write(to: fileURL, options: .atomic)
    }
}

enum CreatorStudioRenderError: LocalizedError {
    case emptyTimeline
    case framingRequired
    case sourceMissing
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .emptyTimeline: "时间线至少需要一个片段。"
        case .framingRequired: "9:16 导出需要 AutoDirector 时间线或用户手动选择取景位置。"
        case .sourceMissing: "源录像不可用，无法渲染。"
        case .exportFailed(let message): "渲染失败：\(message)"
        }
    }
}

struct CreatorStudioRenderResult: Sendable {
    let job: MediaProcessingJob
    let rendition: MediaRendition
}

struct CreatorStudioRenderCoordinator: Sendable {
    func render(
        project: EditProject,
        assets: [RecordingAsset],
        progress: @Sendable @escaping (Double) -> Void
    ) async throws -> CreatorStudioRenderResult {
        guard !project.timeline.tracks.flatMap(\.clips).isEmpty else {
            throw CreatorStudioRenderError.emptyTimeline
        }
        guard let sourceAssetID = project.sourceAssetIds.first,
              assets.contains(where: { $0.id == sourceAssetID && $0.localPath != nil }) else {
            throw CreatorStudioRenderError.sourceMissing
        }
        let framingX = project.manualFramingX
        if project.aspectRatio == .portrait9x16, !project.hasDirectorFraming, framingX == nil {
            throw CreatorStudioRenderError.framingRequired
        }

        var timeline = project.timeline
        timeline.aspectRatio = project.aspectRatio
        timeline.exportPreset = project.aspectRatio == .portrait9x16 ? .social9x16 : .hd720p30
        timeline.audio = project.audioSetting
        let startedAt = Date()
        let pendingJob = project.renderJob ?? MediaProcessingJob(
            type: .communityTranscode,
            idempotencyKey: "creator:\(project.id.uuidString.lowercased()):v\(timeline.version)",
            inputAssetId: sourceAssetID,
            processorVersion: "default-export-v2",
            status: .processing,
            progress: 0,
            createdAt: project.createdAt,
            startedAt: startedAt
        )
        var exportAssets = assets
        var directorOutputs: [URL] = []
        defer { directorOutputs.forEach { try? FileManager.default.removeItem(at: $0) } }
        if project.aspectRatio == .portrait9x16, project.hasDirectorFraming,
           let directorTimeline = project.directorTimeline {
            let targets = directorTimeline.decisions.compactMap { decision -> (SessionTime, NormalizedPoint, Double)? in
                guard let crop = decision.cropRect else { return nil }
                return (decision.timestamp, crop.center, crop.width)
            }
            let cameraPath = VirtualCameraPathBuilder.build(targets: targets)
            let clipAssetIDs = Set(timeline.tracks.filter { $0.kind == .video }.flatMap(\.clips).map(\.assetID))
            for (index, assetID) in clipAssetIDs.enumerated() {
                guard let assetIndex = exportAssets.firstIndex(where: { $0.id == assetID }) else {
                    throw CreatorStudioRenderError.sourceMissing
                }
                let outputURL = try MediaExportFiles.makeURL(ext: "mov")
                do {
                    let derived = try await DirectorRenderService().render(
                        job: DirectorRenderJob(
                            originalAssetID: assetID,
                            timeline: directorTimeline,
                            preset: .portrait9x16,
                            virtualCameraPath: cameraPath
                        ),
                        original: exportAssets[assetIndex],
                        outputURL: outputURL
                    )
                    directorOutputs.append(outputURL)
                    exportAssets[assetIndex].localPath = derived.localPath
                    exportAssets[assetIndex].byteSize = derived.byteSize
                } catch {
                    throw CreatorStudioRenderError.exportFailed(error.localizedDescription)
                }
                progress(0.3 * Double(index + 1) / Double(max(1, clipAssetIDs.count)))
            }
        }
        let directorProgressBase = directorOutputs.isEmpty ? 0.0 : 0.3
        let result = await DefaultExportService(
            horizontalFraming: framingX,
            textOverlays: project.textLayers,
            matchOverlay: project.scoreOverlay,
            brandOverlay: project.brandOverlay
        ).export(timeline, assets: exportAssets) { value in
            progress(directorProgressBase + value * (1 - directorProgressBase))
        }
        switch result {
        case .failure(let error):
            throw CreatorStudioRenderError.exportFailed(error.message)
        case .success(let artifact):
            let completedAt = Date()
            let job = MediaProcessingJob(
                id: pendingJob.id,
                type: pendingJob.type,
                idempotencyKey: pendingJob.idempotencyKey,
                inputAssetId: sourceAssetID,
                processorVersion: pendingJob.processorVersion,
                status: .completed,
                progress: 1,
                createdAt: pendingJob.createdAt,
                startedAt: startedAt,
                completedAt: completedAt
            )
            let rendition = MediaRendition(
                assetId: sourceAssetID,
                variant: .communityPlayback,
                codec: "h264",
                container: "mp4",
                width: project.aspectRatio == .portrait9x16 ? 1080 : 1280,
                height: project.aspectRatio == .portrait9x16 ? 1920 : 720,
                fps: 30,
                bitrate: 0,
                duration: artifact.duration,
                remotePath: "",
                localPath: artifact.localPath,
                status: .available,
                createdAt: completedAt
            )
            return CreatorStudioRenderResult(job: job, rendition: rendition)
        }
    }
}

struct CreatorPosterService: Sendable {
    func render(project: EditProject, sourceAsset: RecordingAsset) async throws -> MediaRendition {
        let data: Data
        switch project.cover.source {
        case .uploadedImage:
            guard let path = project.cover.uploadedImagePath else {
                throw CreatorStudioRenderError.sourceMissing
            }
            data = try Data(contentsOf: URL(fileURLWithPath: path))
        case .recommendedFrame, .selectedFrame:
            guard let path = sourceAsset.localPath,
                  let thumbnail = await LocalThumbnailService().thumbnail(
                    assetLocalPath: path,
                    at: project.cover.frameTime ?? project.timeline.coverFrame ?? 0,
                    maxPixel: 1600
                  ) else {
                throw CreatorStudioRenderError.sourceMissing
            }
            data = thumbnail
        }
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("KwilsCreatorStudio/Posters", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let output = root.appendingPathComponent("poster-\(UUID().uuidString)").appendingPathExtension("jpg")
        try data.write(to: output, options: .atomic)
        return MediaRendition(
            assetId: sourceAsset.id,
            variant: .poster,
            codec: "jpeg",
            container: "jpg",
            width: 0,
            height: 0,
            fps: 0,
            bitrate: 0,
            duration: 0,
            remotePath: "",
            localPath: output.path,
            status: .available,
            createdAt: Date()
        )
    }
}

struct ResolvedPlaybackSource: Equatable, Sendable {
    enum Kind: String, Sendable { case hls, proxyMP4 = "proxy_mp4" }
    let renditionID: UUID
    let url: URL
    let kind: Kind
}

struct PlaybackSourceResolver: Sendable {
    func resolveURL(hlsPath: String?, proxyPath: String?) -> URL? {
        if let hlsURL = APIClient.absoluteURL(for: hlsPath) {
            return hlsURL
        }
        return APIClient.absoluteURL(for: proxyPath)
    }

    func resolve(from renditions: [MediaRendition], hlsEnabled: Bool) -> ResolvedPlaybackSource? {
        let ready = renditions.filter { $0.status == .available && $0.variant != .original }
        if hlsEnabled,
           let hls = ready.first(where: { $0.variant == .communityPlayback && $0.container.lowercased() == "m3u8" }),
           let url = playbackURL(for: hls) {
            return ResolvedPlaybackSource(renditionID: hls.id, url: url, kind: .hls)
        }
        guard let proxy = ready.first(where: {
            ($0.variant == .proxy || $0.variant == .communityPlayback) && $0.container.lowercased() != "m3u8"
        }), let url = playbackURL(for: proxy) else { return nil }
        return ResolvedPlaybackSource(renditionID: proxy.id, url: url, kind: .proxyMP4)
    }

    private func playbackURL(for rendition: MediaRendition) -> URL? {
        if let localPath = rendition.localPath, !localPath.isEmpty {
            return URL(fileURLWithPath: localPath)
        }
        return APIClient.absoluteURL(for: rendition.remotePath)
    }
}

struct PlaybackPerformanceSample: Codable, Hashable, Sendable {
    let postId: UUID
    let timeToFirstFrameMilliseconds: Int?
    let bufferingEventCount: Int
    let bufferingDurationMilliseconds: Int?
    let measuredAt: Date

    init(
        postId: UUID,
        timeToFirstFrameMilliseconds: Int?,
        bufferingEventCount: Int,
        bufferingDurationMilliseconds: Int? = nil,
        measuredAt: Date
    ) {
        self.postId = postId
        self.timeToFirstFrameMilliseconds = timeToFirstFrameMilliseconds
        self.bufferingEventCount = max(0, bufferingEventCount)
        self.bufferingDurationMilliseconds = bufferingDurationMilliseconds.map { max(0, $0) }
        self.measuredAt = measuredAt
    }
}

struct PlaybackPerformanceReport: Codable, Equatable, Sendable {
    let sampleCount: Int
    let timeToFirstFrameSampleCount: Int
    let p50TimeToFirstFrameMilliseconds: Int?
    let p95TimeToFirstFrameMilliseconds: Int?
    let totalBufferingEventCount: Int
    let totalBufferingDurationMilliseconds: Int
    let maxConcurrentPlayers: Int
    let measuredFrom: Date?
    let measuredUntil: Date?
}

actor PlaybackPerformanceStore {
    private struct Snapshot: Codable {
        var samples: [PlaybackPerformanceSample]
        var maxConcurrentPlayers: Int
    }

    static let shared = PlaybackPerformanceStore()

    private let fileURL: URL
    private let maximumSampleCount: Int
    private var snapshot = Snapshot(samples: [], maxConcurrentPlayers: 0)
    private var loaded = false

    init(fileURL: URL? = nil, maximumSampleCount: Int = 500) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("KwilsCommunityPerformance", isDirectory: true)
            self.fileURL = root.appendingPathComponent("playback-samples.json")
        }
        self.maximumSampleCount = max(1, maximumSampleCount)
    }

    func record(_ sample: PlaybackPerformanceSample, concurrentPlayerCount: Int) {
        loadIfNeeded()
        snapshot.samples.append(sample)
        if snapshot.samples.count > maximumSampleCount {
            snapshot.samples.removeFirst(snapshot.samples.count - maximumSampleCount)
        }
        snapshot.maxConcurrentPlayers = max(snapshot.maxConcurrentPlayers, max(0, concurrentPlayerCount))
        persist()
    }

    func report() -> PlaybackPerformanceReport {
        loadIfNeeded()
        let firstFrame = snapshot.samples.compactMap(\.timeToFirstFrameMilliseconds).sorted()
        return PlaybackPerformanceReport(
            sampleCount: snapshot.samples.count,
            timeToFirstFrameSampleCount: firstFrame.count,
            p50TimeToFirstFrameMilliseconds: percentile(firstFrame, fraction: 0.5),
            p95TimeToFirstFrameMilliseconds: percentile(firstFrame, fraction: 0.95),
            totalBufferingEventCount: snapshot.samples.reduce(0) { $0 + $1.bufferingEventCount },
            totalBufferingDurationMilliseconds: snapshot.samples.reduce(0) {
                $0 + ($1.bufferingDurationMilliseconds ?? 0)
            },
            maxConcurrentPlayers: snapshot.maxConcurrentPlayers,
            measuredFrom: snapshot.samples.map(\.measuredAt).min(),
            measuredUntil: snapshot.samples.map(\.measuredAt).max()
        )
    }

    func reset() {
        loaded = true
        snapshot = Snapshot(samples: [], maxConcurrentPlayers: 0)
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        guard let data = try? Data(contentsOf: fileURL),
              let stored = try? JSONDecoder().decode(Snapshot.self, from: data) else { return }
        snapshot = stored
        if snapshot.samples.count > maximumSampleCount {
            snapshot.samples.removeFirst(snapshot.samples.count - maximumSampleCount)
        }
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(snapshot).write(to: fileURL, options: .atomic)
        } catch {
            // Metrics must never interrupt playback.
        }
    }

    private func percentile(_ sorted: [Int], fraction: Double) -> Int? {
        guard !sorted.isEmpty else { return nil }
        let index = max(0, min(sorted.count - 1, Int(ceil(fraction * Double(sorted.count))) - 1))
        return sorted[index]
    }
}
