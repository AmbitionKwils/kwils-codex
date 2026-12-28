import AVFoundation
import Foundation

enum AutoDirectorState: String, Codable, CaseIterable, Sendable {
    case idle, transitioning
    case rallyWide = "rally_wide"
    case playerFocus = "player_focus"
    case netPlay = "net_play"
    case lostTracking = "lost_tracking"
    case fallbackWide = "fallback_wide"
}

struct DirectorConfiguration: Equatable, Sendable {
    let minimumTrackingConfidence: Double
    let playerMargin: Double
    let deadZone: Double
    let smoothingFactor: Double
    let maximumPanPerSecond: Double
    let maximumZoomPerSecond: Double
    let minimumCropWidth: Double

    static let standard = DirectorConfiguration(
        minimumTrackingConfidence: 0.45,
        playerMargin: 0.12,
        deadZone: 0.025,
        smoothingFactor: 0.28,
        maximumPanPerSecond: 0.35,
        maximumZoomPerSecond: 0.30,
        minimumCropWidth: 0.36
    )
}

struct VirtualCameraKeyframe: Codable, Equatable, Sendable {
    let timestamp: SessionTime
    let center: NormalizedPoint
    let scale: Double
    let velocity: NormalizedPoint
}

struct VirtualCameraPath: Codable, Equatable, Sendable {
    let version: String
    let keyframes: [VirtualCameraKeyframe]
}

enum VirtualCameraPathBuilder {
    static func build(
        targets: [(SessionTime, NormalizedPoint, Double)],
        configuration: DirectorConfiguration = .standard
    ) -> VirtualCameraPath {
        var result: [VirtualCameraKeyframe] = []
        for (timestamp, rawCenter, rawScale) in targets.sorted(by: { $0.0 < $1.0 }) {
            let targetCenter = NormalizedPoint(x: clamp(rawCenter.x), y: clamp(rawCenter.y))
            let targetScale = min(max(rawScale, configuration.minimumCropWidth), 1)
            guard let previous = result.last else {
                result.append(.init(timestamp: timestamp, center: targetCenter, scale: targetScale, velocity: .init(x: 0, y: 0)))
                continue
            }
            let seconds = max(0.001, timestamp.seconds - previous.timestamp.seconds)
            let dx = targetCenter.x - previous.center.x
            let dy = targetCenter.y - previous.center.y
            let distance = hypot(dx, dy)
            let ratio = distance <= configuration.deadZone
                ? 0
                : min(1, configuration.maximumPanPerSecond * seconds / max(distance, 0.000_001))
                    * configuration.smoothingFactor
            let center = NormalizedPoint(
                x: clamp(previous.center.x + dx * ratio),
                y: clamp(previous.center.y + dy * ratio)
            )
            let zoomLimit = configuration.maximumZoomPerSecond * seconds
            let zoom = (targetScale - previous.scale) * configuration.smoothingFactor
            let scale = previous.scale + min(max(zoom, -zoomLimit), zoomLimit)
            result.append(.init(
                timestamp: timestamp,
                center: center,
                scale: scale,
                velocity: .init(x: (center.x - previous.center.x) / seconds, y: (center.y - previous.center.y) / seconds)
            ))
        }
        return VirtualCameraPath(version: "virtual-camera-v1", keyframes: result)
    }

    private static func clamp(_ value: Double) -> Double { min(max(value, 0), 1) }
}

actor DeterministicAutoDirector: AutoDirector {
    private let configuration: DirectorConfiguration
    private(set) var state: AutoDirectorState = .idle

    init(configuration: DirectorConfiguration = .standard) { self.configuration = configuration }

    func decide(
        at timestamp: SessionTime,
        court: CourtCalibration?,
        players: [TrackedPlayerPose],
        shuttle: TrackedShuttleObservation?,
        cameras: [CameraSourceState]
    ) async -> DirectorDecision? {
        guard let camera = cameras.first(where: { $0.source.connectionState == .ready && $0.source.role == .primary })
                ?? cameras.first(where: { $0.source.connectionState == .ready }) else {
            state = .lostTracking
            return nil
        }
        let reliable = players.filter { $0.confidence >= configuration.minimumTrackingConfidence }
        guard !reliable.isEmpty else {
            state = .fallbackWide
            return DirectorDecision(
                timestamp: timestamp,
                sourceCameraId: camera.id,
                cropRect: wideRect(court),
                reason: .courtOverview,
                confidence: court == nil ? 0.4 : 0.9,
                transition: .smoothCrop
            )
        }
        state = .playerFocus
        return DirectorDecision(
            timestamp: timestamp,
            sourceCameraId: camera.id,
            cropRect: playerRect(reliable, shuttle: shuttle),
            reason: .rallyTracking,
            confidence: reliable.map(\.confidence).reduce(0, +) / Double(reliable.count),
            transition: .smoothCrop
        )
    }

    private func wideRect(_ court: CourtCalibration?) -> NormalizedRect {
        guard let court else { return .init(x: 0, y: 0, width: 1, height: 1) }
        let points = court.imageCorners
        return clampedRect(
            minX: points.map(\.x).min() ?? 0,
            maxX: points.map(\.x).max() ?? 1,
            minY: points.map(\.y).min() ?? 0,
            maxY: points.map(\.y).max() ?? 1
        )
    }

    private func playerRect(_ players: [TrackedPlayerPose], shuttle: TrackedShuttleObservation?) -> NormalizedRect {
        var minX = players.map(\.boundingBox.x).min() ?? 0
        var maxX = players.map { $0.boundingBox.x + $0.boundingBox.width }.max() ?? 1
        var minY = players.map(\.boundingBox.y).min() ?? 0
        var maxY = players.map { $0.boundingBox.y + $0.boundingBox.height }.max() ?? 1
        if shuttle?.hasReliablePosition == true, let point = shuttle?.position {
            minX = min(minX, point.x); maxX = max(maxX, point.x)
            minY = min(minY, point.y); maxY = max(maxY, point.y)
        }
        return clampedRect(minX: minX, maxX: maxX, minY: minY, maxY: maxY)
    }

    private func clampedRect(minX: Double, maxX: Double, minY: Double, maxY: Double) -> NormalizedRect {
        let x = max(0, minX - configuration.playerMargin)
        let y = max(0, minY - configuration.playerMargin)
        let width = min(1 - x, max(configuration.minimumCropWidth, maxX - minX + configuration.playerMargin * 2))
        let height = min(1 - y, max(width * 9 / 16, maxY - minY + configuration.playerMargin * 2))
        return NormalizedRect(x: x, y: y, width: width, height: height)
    }
}

struct EventFusionConfig: Equatable, Sendable {
    let minimumPlayersForRally: Int
    let rallyStartConfidence: Double
    let rallyEndLostSeconds: TimeInterval
    let smashVelocityThreshold: Double
    let smashConfidenceThreshold: Double
    let smashCooldownSeconds: TimeInterval

    static let standard = EventFusionConfig(
        minimumPlayersForRally: 2,
        rallyStartConfidence: 0.6,
        rallyEndLostSeconds: 0.8,
        smashVelocityThreshold: 1.3,
        smashConfidenceThreshold: 0.65,
        smashCooldownSeconds: 1.2
    )
}

struct EventFusionEngine: Sendable {
    let configuration: EventFusionConfig
    private var sessionID: UUID?
    private var hadPlayers = false
    private var hadShuttle = false
    private var rallyActive = false
    private var shuttleLostAt: SessionTimelineTimestamp?
    private var lastSmashCandidateAt: SessionTimelineTimestamp?

    init(configuration: EventFusionConfig = .standard) {
        self.configuration = configuration
    }

    mutating func begin(sessionID: UUID) {
        self.sessionID = sessionID
        hadPlayers = false
        hadShuttle = false
        rallyActive = false
        shuttleLostAt = nil
        lastSmashCandidateAt = nil
    }

    mutating func reset() {
        sessionID = nil
        hadPlayers = false
        hadShuttle = false
        rallyActive = false
        shuttleLostAt = nil
        lastSmashCandidateAt = nil
    }

    mutating func process(
        timestamp: SessionTimelineTimestamp,
        players: [TrackedPlayerPose],
        shuttle: TrackedShuttleObservation
    ) -> [SessionEvent] {
        guard let sessionID else { return [] }
        var events: [SessionEvent] = []
        let hasPlayers = !players.isEmpty
        let hasShuttle = shuttle.hasReliablePosition

        if hasPlayers && !hadPlayers {
            events.append(SessionEvent(
                sessionId: sessionID,
                timestamp: timestamp,
                type: .playerDetected,
                source: .poseProvider,
                confidence: players.map(\.confidence).max()
            ))
        } else if !hasPlayers && hadPlayers {
            events.append(SessionEvent(
                sessionId: sessionID,
                timestamp: timestamp,
                type: .playerLost,
                source: .poseProvider
            ))
        }

        if hasShuttle && !hadShuttle {
            events.append(SessionEvent(
                sessionId: sessionID,
                timestamp: timestamp,
                type: .shuttleDetected,
                source: .shuttleProvider,
                confidence: shuttle.confidence
            ))
        } else if !hasShuttle && hadShuttle {
            shuttleLostAt = timestamp
            events.append(SessionEvent(
                sessionId: sessionID,
                timestamp: timestamp,
                type: .shuttleLost,
                source: .shuttleProvider
            ))
        }

        let playerConfidence = players.map(\.confidence).reduce(0, +) / Double(max(1, players.count))
        if !rallyActive,
           players.count >= configuration.minimumPlayersForRally,
           hasShuttle,
           min(playerConfidence, shuttle.confidence) >= configuration.rallyStartConfidence {
            rallyActive = true
            shuttleLostAt = nil
            events.append(SessionEvent(
                sessionId: sessionID,
                timestamp: timestamp,
                type: .rallyStarted,
                source: .system,
                confidence: min(playerConfidence, shuttle.confidence),
                metadata: ["candidate": "true", "rule_version": "event-fusion-v1"]
            ))
        }

        if rallyActive,
           !hasShuttle,
           let shuttleLostAt,
           timestamp.seconds - shuttleLostAt.seconds >= configuration.rallyEndLostSeconds {
            rallyActive = false
            events.append(SessionEvent(
                sessionId: sessionID,
                timestamp: timestamp,
                type: .rallyEnded,
                source: .system,
                confidence: 0.6,
                metadata: ["candidate": "true", "rule_version": "event-fusion-v1"]
            ))
        }

        if hasShuttle,
           let velocity = shuttle.velocity,
           hypot(velocity.x, velocity.y) >= configuration.smashVelocityThreshold,
           shuttle.confidence >= configuration.smashConfidenceThreshold,
           lastSmashCandidateAt.map({
               timestamp.seconds - $0.seconds >= configuration.smashCooldownSeconds
           }) ?? true {
            lastSmashCandidateAt = timestamp
            events.append(SessionEvent(
                sessionId: sessionID,
                timestamp: timestamp,
                type: .smashCandidate,
                source: .shuttleProvider,
                confidence: shuttle.confidence,
                metadata: ["rule_version": "event-fusion-v1"]
            ))
        }

        hadPlayers = hasPlayers
        hadShuttle = hasShuttle
        return events
    }
}

enum HighlightReason: String, Codable, CaseIterable, Sendable {
    case manual
    case smashCandidate = "smash_candidate"
    case rallyCandidate = "rally_candidate"
    case longRally = "long_rally"
    case scoreChange = "score_change"
    case highMovement = "high_movement"
    case directorSignal = "director_signal"
}

struct HighlightCandidate: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let sessionID: UUID
    let eventTime: SessionTimelineTimestamp
    let startTime: SessionTimelineTimestamp
    let endTime: SessionTimelineTimestamp
    let reason: HighlightReason
    let confidence: Double
    let sourceEventIDs: [UUID]

    init(
        id: UUID = UUID(),
        sessionID: UUID,
        eventTime: SessionTimelineTimestamp,
        startTime: SessionTimelineTimestamp,
        endTime: SessionTimelineTimestamp,
        reason: HighlightReason,
        confidence: Double,
        sourceEventIDs: [UUID]
    ) {
        self.id = id
        self.sessionID = sessionID
        self.eventTime = eventTime
        self.startTime = startTime
        self.endTime = endTime
        self.reason = reason
        self.confidence = min(max(confidence, 0), 1)
        self.sourceEventIDs = sourceEventIDs
    }
}

struct HighlightEngine: Sendable {
    struct Configuration: Equatable, Sendable {
        let manualLeadSeconds: TimeInterval
        let manualTailSeconds: TimeInterval
        let automaticLeadSeconds: TimeInterval
        let automaticTailSeconds: TimeInterval
        let automaticMinimumConfidence: Double

        static let standard = Configuration(
            manualLeadSeconds: 8,
            manualTailSeconds: 5,
            automaticLeadSeconds: 6,
            automaticTailSeconds: 4,
            automaticMinimumConfidence: 0.72
        )
    }

    let configuration: Configuration

    init(configuration: Configuration = .standard) {
        self.configuration = configuration
    }

    func manualCandidate(for event: SessionEvent) -> HighlightCandidate? {
        guard event.type == .manualHighlight else { return nil }
        return candidate(
            event: event,
            reason: .manual,
            lead: configuration.manualLeadSeconds,
            tail: configuration.manualTailSeconds,
            confidence: 1
        )
    }

    func automaticCandidate(for event: SessionEvent) -> HighlightCandidate? {
        guard let confidence = event.confidence,
              confidence >= configuration.automaticMinimumConfidence
        else { return nil }
        let reason: HighlightReason
        switch event.type {
        case .smashCandidate: reason = .smashCandidate
        case .rallyEnded: reason = .rallyCandidate
        default: return nil
        }
        return candidate(
            event: event,
            reason: reason,
            lead: configuration.automaticLeadSeconds,
            tail: configuration.automaticTailSeconds,
            confidence: confidence
        )
    }

    private func candidate(
        event: SessionEvent,
        reason: HighlightReason,
        lead: TimeInterval,
        tail: TimeInterval,
        confidence: Double
    ) -> HighlightCandidate {
        HighlightCandidate(
            sessionID: event.sessionId,
            eventTime: event.timestamp,
            startTime: SessionTimelineTimestamp(seconds: max(0, event.timestamp.seconds - lead)),
            endTime: SessionTimelineTimestamp(seconds: event.timestamp.seconds + tail),
            reason: reason,
            confidence: confidence,
            sourceEventIDs: [event.eventId]
        )
    }
}

struct HighlightScore: Equatable, Sendable {
    let score: Double
    let reasons: [HighlightReason]
}

struct HighlightScorer: Sendable {
    struct Configuration: Equatable, Sendable {
        let manualScore: Double
        let smashScore: Double
        let rallyScore: Double
        let scoreChangeScore: Double
        let directorSignalScore: Double

        static let standard = Configuration(
            manualScore: 1,
            smashScore: 0.82,
            rallyScore: 0.74,
            scoreChangeScore: 0.78,
            directorSignalScore: 0.70
        )
    }

    let configuration: Configuration

    init(configuration: Configuration = .standard) { self.configuration = configuration }

    func score(events: [SessionEvent]) -> HighlightScore {
        var values: [(HighlightReason, Double)] = []
        for event in events {
            switch event.type {
            case .manualHighlight: values.append((.manual, configuration.manualScore))
            case .smashCandidate: values.append((.smashCandidate, configuration.smashScore * (event.confidence ?? 0)))
            case .rallyEnded: values.append((.longRally, configuration.rallyScore * (event.confidence ?? 0)))
            case .scoreChanged: values.append((.scoreChange, configuration.scoreChangeScore * (event.confidence ?? 1)))
            default:
                if event.metadata["director_signal"] == "true" {
                    values.append((.directorSignal, configuration.directorSignalScore * (event.confidence ?? 1)))
                }
            }
        }
        return HighlightScore(
            score: min(1, values.map(\.1).max() ?? 0),
            reasons: Array(Set(values.map(\.0))).sorted { $0.rawValue < $1.rawValue }
        )
    }
}

struct HighlightMerger: Sendable {
    let maximumGapSeconds: TimeInterval

    init(maximumGapSeconds: TimeInterval = 2) {
        self.maximumGapSeconds = max(0, maximumGapSeconds)
    }

    func merge(_ candidates: [HighlightCandidate]) -> [HighlightCandidate] {
        let sorted = candidates.sorted { $0.startTime < $1.startTime }
        var result: [HighlightCandidate] = []
        for candidate in sorted {
            guard let previous = result.last,
                  previous.sessionID == candidate.sessionID,
                  candidate.startTime.seconds <= previous.endTime.seconds + maximumGapSeconds else {
                result.append(candidate)
                continue
            }
            result[result.count - 1] = HighlightCandidate(
                id: previous.id,
                sessionID: previous.sessionID,
                eventTime: min(previous.eventTime, candidate.eventTime),
                startTime: min(previous.startTime, candidate.startTime),
                endTime: max(previous.endTime, candidate.endTime),
                reason: previous.confidence >= candidate.confidence ? previous.reason : candidate.reason,
                confidence: max(previous.confidence, candidate.confidence),
                sourceEventIDs: Array(Set(previous.sourceEventIDs + candidate.sourceEventIDs))
            )
        }
        return result
    }
}

enum HighlightRenderPreset: String, Codable, CaseIterable, Sendable {
    case landscape16x9 = "16:9"
    case portrait9x16 = "9:16"

    var requiresVirtualCameraPath: Bool { self == .portrait9x16 }
}

struct BrandOverlayConfiguration: Codable, Equatable, Sendable {
    enum Corner: String, Codable, Sendable { case topLeading, topTrailing, bottomLeading, bottomTrailing }
    let isEnabled: Bool
    let corner: Corner
    let safeAreaInset: Double
    let opacity: Double
}

struct ScoreOverlayEvent: Codable, Equatable, Sendable {
    let timestamp: SessionTime
    let homeScore: Int
    let awayScore: Int
    let confidence: Double
}

struct HighlightRenderJob: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let recordingSessionID: UUID
    let parentAssetID: UUID
    let startTime: SessionTimelineTimestamp
    let endTime: SessionTimelineTimestamp
    let cameraSourceID: String
    let renderPreset: HighlightRenderPreset
    let virtualCameraPath: VirtualCameraPath?

    init(
        id: UUID = UUID(),
        recordingSessionID: UUID,
        parentAssetID: UUID,
        startTime: SessionTimelineTimestamp,
        endTime: SessionTimelineTimestamp,
        cameraSourceID: String,
        renderPreset: HighlightRenderPreset = .landscape16x9,
        virtualCameraPath: VirtualCameraPath? = nil
    ) {
        self.id = id
        self.recordingSessionID = recordingSessionID
        self.parentAssetID = parentAssetID
        self.startTime = startTime
        self.endTime = endTime
        self.cameraSourceID = cameraSourceID
        self.renderPreset = renderPreset
        self.virtualCameraPath = virtualCameraPath
    }
}

struct HighlightSegmentSlice: Equatable, Sendable {
    let fileURL: URL
    let sourceStart: TimeInterval
    let duration: TimeInterval
}

enum HighlightRenderError: LocalizedError {
    case invalidTimeRange
    case noSegments
    case invalidSegment(URL)
    case exportFailed
    case virtualCameraPathRequired
    case renderPresetNotImplemented

    var errorDescription: String? {
        switch self {
        case .invalidTimeRange: "精彩片段时间范围无效。"
        case .noSegments: "没有可用于生成精彩片段的录像分段。"
        case .invalidSegment: "录像分段无法读取。"
        case .exportFailed: "精彩片段导出失败。"
        case .virtualCameraPathRequired: "竖屏导出需要有效的虚拟相机路径。"
        case .renderPresetNotImplemented: "该导出规格尚未接入虚拟相机渲染。"
        }
    }
}

enum HighlightSegmentPlanner {
    static func slices(
        for job: HighlightRenderJob,
        manifest: RecordingSessionManifest
    ) throws -> [HighlightSegmentSlice] {
        guard job.endTime > job.startTime else { throw HighlightRenderError.invalidTimeRange }
        let segments = manifest.segments
            .filter { $0.cameraId == job.cameraSourceID && $0.status == .complete && $0.duration > 0 }
            .sorted { $0.sequence < $1.sequence }
        guard !segments.isEmpty else { throw HighlightRenderError.noSegments }

        let requestedStart = job.startTime.seconds
        let requestedEnd = job.endTime.seconds
        var sessionCursor: TimeInterval = 0
        var slices: [HighlightSegmentSlice] = []
        for segment in segments {
            let segmentStart = sessionCursor
            let segmentEnd = segmentStart + segment.duration
            let intersectionStart = max(requestedStart, segmentStart)
            let intersectionEnd = min(requestedEnd, segmentEnd)
            if intersectionEnd > intersectionStart {
                slices.append(HighlightSegmentSlice(
                    fileURL: segment.fileURL,
                    sourceStart: intersectionStart - segmentStart,
                    duration: intersectionEnd - intersectionStart
                ))
            }
            sessionCursor = segmentEnd
        }
        guard !slices.isEmpty else { throw HighlightRenderError.noSegments }
        return slices
    }
}

actor HighlightRenderService {
    func render(
        job: HighlightRenderJob,
        manifest: RecordingSessionManifest,
        outputURL: URL
    ) async throws -> DerivedMediaAsset {
        if job.renderPreset.requiresVirtualCameraPath, job.virtualCameraPath == nil {
            throw HighlightRenderError.virtualCameraPathRequired
        }
        if job.renderPreset == .portrait9x16 {
            throw HighlightRenderError.renderPresetNotImplemented
        }
        let slices = try HighlightSegmentPlanner.slices(for: job, manifest: manifest)
        let composition = AVMutableComposition()
        guard let videoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else {
            throw HighlightRenderError.exportFailed
        }
        var audioTrack: AVMutableCompositionTrack?
        var cursor = CMTime.zero
        for slice in slices {
            let asset = AVURLAsset(url: slice.fileURL)
            guard let sourceVideo = try await asset.loadTracks(withMediaType: .video).first else {
                throw HighlightRenderError.invalidSegment(slice.fileURL)
            }
            let range = CMTimeRange(
                start: CMTime(seconds: slice.sourceStart, preferredTimescale: 600),
                duration: CMTime(seconds: slice.duration, preferredTimescale: 600)
            )
            try videoTrack.insertTimeRange(range, of: sourceVideo, at: cursor)
            if let sourceAudio = try await asset.loadTracks(withMediaType: .audio).first {
                if audioTrack == nil {
                    audioTrack = composition.addMutableTrack(
                        withMediaType: .audio,
                        preferredTrackID: kCMPersistentTrackID_Invalid
                    )
                }
                try audioTrack?.insertTimeRange(range, of: sourceAudio, at: cursor)
            }
            if cursor == .zero {
                videoTrack.preferredTransform = try await sourceVideo.load(.preferredTransform)
            }
            cursor = cursor + range.duration
        }

        try? FileManager.default.removeItem(at: outputURL)
        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw HighlightRenderError.exportFailed
        }
        do {
            try await exportHighlightMOV(exporter: exporter, to: outputURL)
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            throw HighlightRenderError.exportFailed
        }
        let attributes = try? FileManager.default.attributesOfItem(atPath: outputURL.path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        guard size > 0 else { throw HighlightRenderError.exportFailed }
        return DerivedMediaAsset(
            id: UUID(),
            parentAssetID: job.parentAssetID,
            role: .exportClip,
            kind: .video,
            localPath: outputURL.path,
            remotePath: nil,
            byteSize: size,
            createdAt: Date()
        )
    }
}

struct DirectorRenderJob: Identifiable, Sendable {
    let id: UUID
    let originalAssetID: UUID
    let timeline: DirectorTimeline
    let preset: HighlightRenderPreset
    let virtualCameraPath: VirtualCameraPath?

    init(
        id: UUID = UUID(),
        originalAssetID: UUID,
        timeline: DirectorTimeline,
        preset: HighlightRenderPreset = .landscape16x9,
        virtualCameraPath: VirtualCameraPath? = nil
    ) {
        self.id = id
        self.originalAssetID = originalAssetID
        self.timeline = timeline
        self.preset = preset
        self.virtualCameraPath = virtualCameraPath
    }
}

actor DirectorRenderService {
    func render(job: DirectorRenderJob, original: MediaAsset, outputURL: URL) async throws -> DerivedMediaAsset {
        guard let sourceURL = original.localURL else { throw HighlightRenderError.invalidSegment(outputURL) }
        if job.preset.requiresVirtualCameraPath, job.virtualCameraPath == nil {
            throw HighlightRenderError.virtualCameraPathRequired
        }
        let source = AVURLAsset(url: sourceURL)
        guard let sourceVideo = try await source.loadTracks(withMediaType: .video).first else {
            throw HighlightRenderError.invalidSegment(sourceURL)
        }
        let duration = try await source.load(.duration)
        let composition = AVMutableComposition()
        guard let videoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) else { throw HighlightRenderError.exportFailed }
        try videoTrack.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: sourceVideo, at: .zero)
        if let sourceAudio = try await source.loadTracks(withMediaType: .audio).first,
           let audioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try audioTrack.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: sourceAudio, at: .zero)
        }

        let naturalSize = try await sourceVideo.load(.naturalSize)
        let preferredTransform = try await sourceVideo.load(.preferredTransform)
        let orientedBounds = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform).standardized
        let renderSize = job.preset == .landscape16x9
            ? CGSize(width: 1920, height: 1080)
            : CGSize(width: 1080, height: 1920)
        let frames = framingFrames(
            job: job,
            duration: duration.seconds,
            orientedSize: orientedBounds.size,
            renderSize: renderSize
        )
        var instructions: [AVMutableVideoCompositionInstruction] = []
        for (index, frame) in frames.enumerated() {
            let start = CMTime(seconds: frame.timestamp, preferredTimescale: 600)
            let nextSeconds = index + 1 < frames.count ? frames[index + 1].timestamp : duration.seconds
            let end = CMTime(seconds: min(max(start.seconds, nextSeconds), duration.seconds), preferredTimescale: 600)
            guard end > start else { continue }
            let transform = renderTransform(
                crop: frame.cropRect,
                orientedBounds: orientedBounds,
                preferredTransform: preferredTransform,
                renderSize: renderSize
            )
            let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: videoTrack)
            if index + 1 < frames.count, frames[index + 1].transition == .smoothCrop {
                let nextTransform = renderTransform(
                    crop: frames[index + 1].cropRect,
                    orientedBounds: orientedBounds,
                    preferredTransform: preferredTransform,
                    renderSize: renderSize
                )
                layer.setTransformRamp(
                    fromStart: transform,
                    toEnd: nextTransform,
                    timeRange: CMTimeRange(start: start, end: end)
                )
            } else {
                layer.setTransform(transform, at: start)
            }
            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = CMTimeRange(start: start, end: end)
            instruction.layerInstructions = [layer]
            instructions.append(instruction)
        }
        guard !instructions.isEmpty else { throw HighlightRenderError.exportFailed }
        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = renderSize
        videoComposition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(max(1, original.frameRate ?? 30)))
        videoComposition.instructions = instructions

        try? FileManager.default.removeItem(at: outputURL)
        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality) else {
            throw HighlightRenderError.exportFailed
        }
        exporter.videoComposition = videoComposition
        do {
            try await exportHighlightMOV(exporter: exporter, to: outputURL)
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            throw HighlightRenderError.exportFailed
        }
        let size = ((try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size]) as? NSNumber)?.int64Value ?? 0
        guard size > 0 else { throw HighlightRenderError.exportFailed }
        return DerivedMediaAsset(
            id: UUID(),
            parentAssetID: original.id,
            role: .exportClip,
            kind: .video,
            localPath: outputURL.path,
            remotePath: nil,
            byteSize: size,
            createdAt: Date()
        )
    }

    private struct FramingFrame {
        let timestamp: TimeInterval
        let cropRect: CGRect
        let transition: DirectorTransition
    }

    private func framingFrames(
        job: DirectorRenderJob,
        duration: TimeInterval,
        orientedSize: CGSize,
        renderSize: CGSize
    ) -> [FramingFrame] {
        let safeDuration = duration.isFinite ? max(0, duration) : 0
        let frames: [FramingFrame]
        if job.preset == .portrait9x16, let keyframes = job.virtualCameraPath?.keyframes, !keyframes.isEmpty {
            frames = keyframes.compactMap { keyframe in
                guard keyframe.timestamp.seconds.isFinite, keyframe.timestamp.seconds <= safeDuration else { return nil }
                return FramingFrame(
                    timestamp: min(max(0, keyframe.timestamp.seconds), safeDuration),
                    cropRect: virtualCropRect(keyframe: keyframe, sourceSize: orientedSize, renderSize: renderSize),
                    transition: .smoothCrop
                )
            }
        } else {
            frames = job.timeline.decisions.compactMap { decision in
                guard decision.timestamp.seconds.isFinite, decision.timestamp.seconds <= safeDuration else { return nil }
                return FramingFrame(
                    timestamp: min(max(0, decision.timestamp.seconds), safeDuration),
                    cropRect: normalizedCropRect(decision.cropRect, sourceSize: orientedSize),
                    transition: decision.transition
                )
            }
        }
        let sorted = frames.sorted { $0.timestamp < $1.timestamp }
        guard let first = sorted.first else {
            return [FramingFrame(
                timestamp: 0,
                cropRect: normalizedCropRect(nil, sourceSize: orientedSize),
                transition: .hold
            )]
        }
        if first.timestamp > 0 {
            return [FramingFrame(timestamp: 0, cropRect: first.cropRect, transition: .hold)] + sorted
        }
        return sorted
    }

    private func virtualCropRect(
        keyframe: VirtualCameraKeyframe,
        sourceSize: CGSize,
        renderSize: CGSize
    ) -> CGRect {
        let sourceAspect = sourceSize.width / max(1, sourceSize.height)
        let targetAspect = renderSize.width / max(1, renderSize.height)
        var width = CGFloat(min(max(keyframe.scale, 0.05), 1))
        var height = width * sourceAspect / targetAspect
        if height > 1 {
            height = 1
            width = min(1, targetAspect / sourceAspect)
        }
        let centerX = CGFloat(min(max(keyframe.center.x, 0), 1))
        let centerY = CGFloat(min(max(keyframe.center.y, 0), 1))
        let x = min(max(0, centerX - width / 2), 1 - width)
        let y = min(max(0, centerY - height / 2), 1 - height)
        return CGRect(x: x * sourceSize.width, y: y * sourceSize.height,
                      width: width * sourceSize.width, height: height * sourceSize.height)
    }

    private func normalizedCropRect(_ crop: NormalizedRect?, sourceSize: CGSize) -> CGRect {
        let requested = crop ?? NormalizedRect(x: 0, y: 0, width: 1, height: 1)
        let x = CGFloat(min(max(requested.x, 0), 0.999))
        let y = CGFloat(min(max(requested.y, 0), 0.999))
        let width = CGFloat(min(max(requested.width, 0.001), 1 - Double(x)))
        let height = CGFloat(min(max(requested.height, 0.001), 1 - Double(y)))
        return CGRect(x: x * sourceSize.width, y: y * sourceSize.height,
                      width: width * sourceSize.width, height: height * sourceSize.height)
    }

    private func renderTransform(
        crop: CGRect,
        orientedBounds: CGRect,
        preferredTransform: CGAffineTransform,
        renderSize: CGSize
    ) -> CGAffineTransform {
        let scale = max(renderSize.width / crop.width, renderSize.height / crop.height)
        let x = (renderSize.width - crop.width * scale) / 2 - crop.minX * scale
        let y = (renderSize.height - crop.height * scale) / 2 - crop.minY * scale
        return preferredTransform
            .concatenating(CGAffineTransform(translationX: -orientedBounds.minX, y: -orientedBounds.minY))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: x, y: y))
    }
}

private func exportHighlightMOV(exporter: AVAssetExportSession, to outputURL: URL) async throws {
    if #available(iOS 18.0, *) {
        try await exporter.export(to: outputURL, as: .mov)
        return
    }

    let box = HighlightPipelineExportBox(exporter)
    try await withTaskCancellationHandler {
        try await box.exportLegacyMOV(to: outputURL)
    } onCancel: {
        box.cancel()
    }
}

private final class HighlightPipelineExportBox: @unchecked Sendable {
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
                    continuation.resume(throwing: session.error ?? HighlightRenderError.exportFailed)
                case .unknown, .waiting, .exporting:
                    continuation.resume(throwing: session.error ?? HighlightRenderError.exportFailed)
                @unknown default:
                    continuation.resume(throwing: session.error ?? HighlightRenderError.exportFailed)
                }
            }
        }
    }
}
