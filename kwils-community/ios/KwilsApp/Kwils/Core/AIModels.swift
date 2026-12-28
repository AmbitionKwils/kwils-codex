import Foundation

struct ReviewSummaryRequest: Codable, Sendable {
    let text: String
}

struct ReviewSummaryResponse: Codable, Hashable, Sendable {
    let summary: String
    let problems: [String]
    let suggestions: [String]
    let nextTrainingFocus: String
}

struct VideoTitleRequest: Codable, Sendable {
    let type: String
    let tags: [String]
    let note: String
}

struct VideoTitleResponse: Codable, Hashable, Sendable {
    let title: String
}

struct CommunityCaptionRequest: Codable, Sendable {
    let title: String
    let tags: [String]
    let style: String
}

struct CommunityCaptionResponse: Codable, Hashable, Sendable {
    let caption: String
    let hashtags: [String]
}

struct TrainingTextAssistantRequest: Codable, Sendable {
    let trainingText: String
    let videoType: String
    let tags: [String]
    let style: String
}

struct TrainingTextAssistantResponse: Codable, Hashable, Sendable {
    let review: ReviewSummaryResponse
    let title: String
    let caption: String
    let hashtags: [String]
    let trainingAdvice: [String]
    let jobId: UUID?
    let jobStatus: String?
}

struct VideoAIStageRequest: Codable, Sendable {
    let jobId: UUID?
    let videoId: UUID?
    let localRecordingId: UUID?
    let targetDurationSeconds: Int?
    let title: String?
    let filterStyle: String?

    init(
        jobId: UUID? = nil,
        videoId: UUID?,
        localRecordingId: UUID?,
        targetDurationSeconds: Int? = nil,
        title: String? = nil,
        filterStyle: String? = nil
    ) {
        self.jobId = jobId
        self.videoId = videoId
        self.localRecordingId = localRecordingId
        self.targetDurationSeconds = targetDurationSeconds
        self.title = title
        self.filterStyle = filterStyle
    }
}

struct VideoAIStageResponse: Codable, Hashable, Sendable {
    let videoId: UUID?
    let jobId: UUID?
    let jobStatus: String?
    let metadata: VideoAIMetadata?
    let courtBounds: VideoAIBounds?
    let confidence: Double?
    let isCourtLikelyVisible: Bool?
    let isCentered: Bool?
    let isCourtFullyInFrame: Bool?
    let coverage: Double?
    let pan: String?
    let tilt: String?
    let suitableForHighlights: Bool?
    let suggestions: [String]?
    let summary: String?
    let videoSummary: String?
    let averageMotion: Double?
    let peakMotion: Double?
    let motionPeaks: [VideoAIMotionPeak]?
    let eventCandidates: [VideoAIEventCandidate]?
    let generatedTags: [String]?
    let segments: [VideoAISegment]?
    let labels: [String]?
    let recognitions: VideoAIRecognitions?
    let title: String?
    let durationSeconds: Double?
    let startSeconds: Double?
    let requestedDurationSeconds: Double?
    let clip: VideoAIClip?
    let render: VideoAIRender?
    let exported: VideoAIExport?
    let evidence: String?
    let limitation: String?

    var shortJobID: String? {
        jobId.map { String($0.uuidString.prefix(8)) }
    }
}

struct VideoAIMetadata: Codable, Hashable, Sendable {
    let width: Int
    let height: Int
    let durationSeconds: Double
    let frameCount: Int?
}

struct VideoAIBounds: Codable, Hashable, Sendable {
    let x: Int
    let y: Int
    let width: Int
    let height: Int
}

struct VideoAICourtProjection: Hashable, Sendable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double
    let centerOffsetX: Double
    let centerOffsetY: Double

    static func make(metadata: VideoAIMetadata?, bounds: VideoAIBounds?) -> VideoAICourtProjection? {
        guard let metadata, let bounds else { return nil }
        return make(metadata: metadata, bounds: bounds)
    }

    static func make(metadata: VideoAIMetadata, bounds: VideoAIBounds) -> VideoAICourtProjection? {
        guard
            metadata.width > 0,
            metadata.height > 0,
            bounds.width > 0,
            bounds.height > 0
        else {
            return nil
        }

        let frameWidth = Double(metadata.width)
        let frameHeight = Double(metadata.height)
        let minX = max(0, min(Double(bounds.x), frameWidth))
        let minY = max(0, min(Double(bounds.y), frameHeight))
        let maxX = max(minX, min(Double(bounds.x + bounds.width), frameWidth))
        let maxY = max(minY, min(Double(bounds.y + bounds.height), frameHeight))
        let normalizedWidth = (maxX - minX) / frameWidth
        let normalizedHeight = (maxY - minY) / frameHeight
        guard normalizedWidth > 0, normalizedHeight > 0 else { return nil }

        let centerX = (minX + maxX) / 2
        let centerY = (minY + maxY) / 2
        return VideoAICourtProjection(
            x: minX / frameWidth,
            y: minY / frameHeight,
            width: normalizedWidth,
            height: normalizedHeight,
            centerOffsetX: (centerX - frameWidth / 2) / (frameWidth / 2),
            centerOffsetY: (centerY - frameHeight / 2) / (frameHeight / 2)
        )
    }
}

struct VideoAISegment: Codable, Hashable, Sendable {
    let id: UUID?
    let videoId: UUID?
    let jobId: UUID?
    let segmentType: String?
    let startSeconds: Double?
    let durationSeconds: Double?
    let confidence: Double?
    let labels: [String]?
}

struct VideoAIMotionPeak: Codable, Hashable, Sendable {
    let startSeconds: Double?
    let endSeconds: Double?
    let midpointSeconds: Double?
    let score: Double?
}

struct VideoAIEventCandidate: Codable, Hashable, Sendable {
    let type: String?
    let title: String?
    let startSeconds: Double?
    let durationSeconds: Double?
    let confidence: Double?
    let evidence: String?
    let requiresVisionModel: Bool?
}

enum VideoAIHighlightCandidateMapper {
    static func makeMoment(from event: VideoAIEventCandidate, sourceDuration: TimeInterval) -> HighlightMoment? {
        guard
            sourceDuration > 0,
            let startSeconds = event.startSeconds,
            let durationSeconds = event.durationSeconds,
            startSeconds >= 0,
            durationSeconds > 0,
            startSeconds < sourceDuration
        else {
            return nil
        }

        let remainingDuration = sourceDuration - startSeconds
        let clampedDuration = min(durationSeconds, remainingDuration)
        guard clampedDuration > 0 else { return nil }

        var reasonParts: [String] = []
        if let evidence = event.evidence?.trimmingCharacters(in: .whitespacesAndNewlines), !evidence.isEmpty {
            reasonParts.append(evidence)
        } else if let type = event.type?.trimmingCharacters(in: .whitespacesAndNewlines), !type.isEmpty {
            reasonParts.append("视频理解候选：\(type)")
        } else {
            reasonParts.append("视频理解候选片段")
        }
        if let confidence = event.confidence {
            reasonParts.append("置信度 \(Int((confidence * 100).rounded()))%")
        }
        if event.requiresVisionModel == true {
            reasonParts.append("待接入视觉模型确认")
        }

        let cleanTitle = event.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        return HighlightMoment(
            id: UUID(),
            timestamp: startSeconds,
            duration: clampedDuration,
            title: cleanTitle?.isEmpty == false ? cleanTitle! : "AI 候选片段",
            reason: reasonParts.joined(separator: " · ")
        )
    }
}

struct VideoAIRecognitions: Codable, Hashable, Sendable {
    let longRally: VideoAIRecognitionState?
    let smash: VideoAIRecognitionState?
    let defensiveCounter: VideoAIRecognitionState?
    let celebration: VideoAIRecognitionState?
}

struct VideoAIRecognitionState: Codable, Hashable, Sendable {
    let status: String?
    let confidence: Double?
    let evidence: String?
}

struct VideoAIClip: Codable, Hashable, Sendable {
    let id: UUID?
    let videoId: UUID?
    let jobId: UUID?
    let title: String?
    let durationSeconds: Double?
    let storageFilename: String?
    let coverFilename: String?
    let status: String?
}

struct VideoAIRender: Codable, Hashable, Sendable {
    let titleOverlay: String?
    let filterStyle: String?
    let titleBurnedIn: Bool?
    let matchFilterApplied: Bool?
}

struct VideoAIExport: Codable, Hashable, Sendable {
    let storageFilename: String?
    let coverFilename: String?
    let exists: Bool?
}

struct AutoEditPreviewClip: Identifiable, Hashable {
    let id: UUID
    let localURL: URL
    let coverLocalURL: URL?
    let title: String
    let duration: TimeInterval
    let sourceTitle: String

    static func make(
        result: VideoAIStageResponse,
        sourceRecording: Recording,
        localURL: URL,
        coverLocalURL: URL? = nil
    ) -> AutoEditPreviewClip? {
        guard
            let clipID = result.clip?.id,
            localURL.isFileURL,
            coverLocalURL?.isFileURL != false
        else {
            return nil
        }

        let duration = result.durationSeconds ?? result.clip?.durationSeconds ?? sourceRecording.duration
        guard duration.isFinite, duration > 0 else { return nil }

        let cleanTitle = (result.clip?.title ?? result.title ?? "Kwils AI 高光")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        return AutoEditPreviewClip(
            id: clipID,
            localURL: localURL,
            coverLocalURL: coverLocalURL,
            title: cleanTitle.isEmpty ? "Kwils AI 高光" : cleanTitle,
            duration: duration,
            sourceTitle: sourceRecording.title
        )
    }
}

struct AIHighlightPublishDraft: Hashable, Sendable {
    let title: String
    let content: String
    let tags: [String]
    let usedGeneratedAIText: Bool

    static func generated(
        title: VideoTitleResponse,
        caption: CommunityCaptionResponse,
        sourceTitle: String,
        fallbackTitle: String,
        fallbackTags: [String]
    ) -> AIHighlightPublishDraft {
        let cleanTitle = title.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanCaption = caption.caption.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTags = cleanedTags(caption.hashtags.isEmpty ? fallbackTags : caption.hashtags)
        let hashtags = cleanTags.map { "#\($0)" }.joined(separator: " ")
        let content = [
            cleanCaption.isEmpty ? "这条短视频由 Kwils AI 一键剪辑生成。" : cleanCaption,
            hashtags,
            "来源：\(cleanSourceTitle(sourceTitle))"
        ]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")

        return AIHighlightPublishDraft(
            title: cleanTitle.isEmpty ? cleanFallbackTitle(fallbackTitle) : cleanTitle,
            content: content,
            tags: cleanTags,
            usedGeneratedAIText: true
        )
    }

    static func fallback(title: String, sourceTitle: String, labels: [String]) -> AIHighlightPublishDraft {
        let cleanTags = cleanedTags(labels.isEmpty ? ["AI高光", "自动剪辑", "羽毛球"] : labels)
        return AIHighlightPublishDraft(
            title: cleanFallbackTitle(title),
            content: [
                "这条短视频由 Kwils AI 一键剪辑生成。",
                "来源：\(cleanSourceTitle(sourceTitle))",
                "标签：\(cleanTags.joined(separator: "、"))"
            ].joined(separator: "\n"),
            tags: cleanTags,
            usedGeneratedAIText: false
        )
    }

    static func make(
        fallbackTitle: String,
        sourceTitle: String,
        labels: [String],
        note: String,
        generateTitle: (VideoTitleRequest) async throws -> VideoTitleResponse,
        generateCaption: (CommunityCaptionRequest) async throws -> CommunityCaptionResponse
    ) async -> AIHighlightPublishDraft {
        let fallback = AIHighlightPublishDraft.fallback(
            title: fallbackTitle,
            sourceTitle: sourceTitle,
            labels: labels
        )

        do {
            let title = try await generateTitle(
                VideoTitleRequest(
                    type: "AI高光",
                    tags: fallback.tags,
                    note: note
                )
            )
            let caption = try await generateCaption(
                CommunityCaptionRequest(
                    title: title.title,
                    tags: fallback.tags,
                    style: "真实球场高光"
                )
            )
            return AIHighlightPublishDraft.generated(
                title: title,
                caption: caption,
                sourceTitle: sourceTitle,
                fallbackTitle: fallbackTitle,
                fallbackTags: fallback.tags
            )
        } catch {
            return fallback
        }
    }

    private static func cleanedTags(_ tags: [String]) -> [String] {
        let cleaned = tags
            .map { $0.replacingOccurrences(of: "#", with: "").trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return Array(cleaned.prefix(8))
    }

    private static func cleanFallbackTitle(_ title: String) -> String {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleanTitle.isEmpty ? "Kwils AI 高光" : cleanTitle
    }

    private static func cleanSourceTitle(_ sourceTitle: String) -> String {
        let cleanTitle = sourceTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleanTitle.isEmpty ? "未命名录像" : cleanTitle
    }
}

struct RemoteAIJob: Codable, Hashable, Sendable {
    let id: UUID
    let kind: String
    let status: String
    let errorMessage: String?
    let statusHistory: [RemoteAIJobStatusEvent]?
    let createdAt: Date?
    let updatedAt: Date?

    var shortID: String {
        String(id.uuidString.prefix(8))
    }

    var statusText: String {
        aiJobStatusText(status)
    }
}

struct RemoteAIJobStatusEvent: Codable, Hashable, Sendable {
    let status: String
    let message: String?
    let createdAt: Date?

    var statusText: String {
        aiJobStatusText(status)
    }
}

private func aiJobStatusText(_ status: String) -> String {
    switch status {
    case "completed": "已完成"
    case "processing": "处理中"
    case "running": "处理中"
    case "queued": "排队中"
    case "failed": "失败"
    case "not_ready": "功能未接入"
    default: status
    }
}

enum APIError: Error, Equatable {
    case invalidConfiguration
    case invalidInput(String)
    case timeout
    case offline
    case unauthorized
    case serverUnavailable
    case rejected(String, job: RemoteAIJob?)
    case invalidResponse
}

extension APIError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .invalidConfiguration:
            "服务地址尚未配置，请联系管理员。"
        case .invalidInput(let message):
            message
        case .timeout:
            "连接服务器超时，请检查网络后重试。"
        case .offline:
            "网络不可用，请检查连接后重试。"
        case .unauthorized:
            "登录状态已失效，请重新登录。"
        case .serverUnavailable:
            "服务器暂时不可用，请稍后重试。"
        case .rejected(let message, _):
            message
        case .invalidResponse:
            "服务器返回格式异常，请稍后重试。"
        }
    }
}

extension APIError {
    var isRetryable: Bool {
        switch self {
        case .timeout, .offline, .serverUnavailable:
            true
        default:
            false
        }
    }

    var aiJob: RemoteAIJob? {
        guard case .rejected(_, let job) = self else { return nil }
        return job
    }
}
