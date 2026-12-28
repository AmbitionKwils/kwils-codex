import Foundation

enum RecordingSource: String, Codable, CaseIterable {
    case camera
    case professionalCamera = "professional_camera"
    case importVideo
    case demo

    var label: String {
        switch self {
        case .camera: "本机录像"
        case .professionalCamera: "专业设备录像"
        case .importVideo: "本地导入"
        case .demo: "演示内容"
        }
    }

    var isCapturedVideo: Bool {
        self == .camera || self == .professionalCamera
    }
}

/// 录像用途的统一产品语义。rawValue 已作为 App -> Node -> Admin 的稳定协议值。
enum RecordingCaptureMode: String, Codable, CaseIterable, Hashable, Sendable {
    case record
    case highlight
    case training
    case match
    case live

    static let setupCases: [RecordingCaptureMode] = [.match, .training, .record]

    var label: String {
        switch self {
        case .record: "自由录制"
        case .highlight: "高光优先"
        case .training: "训练复盘"
        case .match: "正式比赛"
        case .live: "直播模式"
        }
    }

    var shortLabel: String {
        switch self {
        case .record: "自由"
        case .highlight: "高光"
        case .training: "训练"
        case .match: "比赛"
        case .live: "直播"
        }
    }

    var iconName: String {
        switch self {
        case .record: "video.fill"
        case .highlight: "sparkles"
        case .training: "figure.badminton"
        case .match: "trophy.fill"
        case .live: "dot.radiowaves.left.and.right"
        }
    }

    var guidance: String {
        switch self {
        case .record: "不启用比赛或专项训练面板，保留完整现场"
        case .highlight: "强化实时标记与高光候选，适合短视频素材"
        case .training: "启用训练项目和动作标记，便于专项复盘"
        case .match: "启用比分与回合标记，生成完整比赛复盘"
        case .live: "配合直播中继，同时保留本地录像与 AI 分析"
        }
    }
}

/// 录制中打的实时标记(随 Recording 持久化)。
struct RecordingMarker: Codable, Hashable {
    var second: Int
    var kind: String
}

enum RecordingSyncOwner: String, Codable, Hashable, Sendable {
    case mediaPipeline = "media_pipeline"
}

enum RecordingPipelinePhase: String, Codable, Hashable, Sendable {
    case localOnly = "local_only"
    case authenticationRequired = "authentication_required"
    case waitingForNetwork = "waiting_for_network"
    case waitingForPolicy = "waiting_for_policy"
    case uploadQueued = "upload_queued"
    case uploading
    case uploadPaused = "upload_paused"
    case uploadFailed = "upload_failed"
    case cloudReady = "cloud_ready"
    case aiQueued = "ai_queued"
    case aiProcessing = "ai_processing"
    case aiFailed = "ai_failed"
    case ready

    var isProcessing: Bool {
        switch self {
        case .uploadQueued, .uploading, .aiQueued, .aiProcessing:
            true
        default:
            false
        }
    }

    var isFailure: Bool {
        self == .uploadFailed || self == .aiFailed
    }
}

struct RecordingPipelineState: Hashable, Sendable {
    let recordingID: UUID
    let remoteID: UUID?
    let syncState: RecordingSyncState
    let phase: RecordingPipelinePhase
    let progress: Double?
}

struct Recording: Identifiable, Codable, Hashable {
    let id: UUID
    var title: String
    var courtName: String
    var duration: TimeInterval
    var createdAt: Date
    var tags: [String]
    var source: RecordingSource
    var captureMode: RecordingCaptureMode? = nil
    var localURLString: String?
    var coverURLString: String? = nil
    var isHighlight: Bool
    var aiStatus: String
    var scoreline: String
    var reviewNotes: String
    var remoteID: UUID? = nil
    var syncState: RecordingSyncState? = nil
    var syncOwner: RecordingSyncOwner? = nil
    var pipelinePhase: RecordingPipelinePhase? = nil
    var pipelineProgress: Double? = nil
    var sourceHighlightClipID: UUID? = nil
    /// On-device motion analytics captured live while recording (nil for imports/demo).
    var motionReport: MotionReport? = nil
    /// Asset-catalog cover name for demo entries (real badminton frames, no local video).
    var demoCoverAsset: String? = nil
    /// 录制中用户实时打的标记(秒+类型),回放时间轴可见(旧数据为 nil,向后兼容)。
    var liveMarkers: [RecordingMarker]? = nil

    var localURL: URL? {
        guard let localURLString else { return nil }
        return URL(fileURLWithPath: localURLString)
    }

    var coverURL: URL? {
        guard let coverURLString else { return nil }
        return URL(fileURLWithPath: coverURLString)
    }

    var durationText: String {
        let total = max(0, Int(duration.rounded()))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    var effectiveSyncState: RecordingSyncState? {
        source == .demo ? nil : (syncState ?? .pending)
    }
}

/// Real, on-device motion analytics for one recording. Computed live from the
/// player-tracking box (Vision) while the camera is recording — no upload, no guesswork.
struct MotionReport: Codable, Hashable, Sendable {
    var durationSeconds: Int
    var samples: Int            // analyzed frames during the recording
    var detectionRate: Double   // 0..1 — fraction of frames a player was found
    var movementIndex: Double   // 0..100 — total roam (normalized, scaled)
    var activityRate: Double    // 0..1 — fraction of frames with active movement
    var horizontalRange: Double // 0..1 — court width covered
    var verticalRange: Double   // 0..1 — court depth covered
    var leftRatio: Double       // 0..1 — time spent on the left
    var midRatio: Double        // 0..1 — time spent in the middle
    var rightRatio: Double      // 0..1 — time spent on the right
    // Movement heatmap (optional for backward compatibility): row-major visit counts.
    var heatCols: Int? = nil
    var heatRows: Int? = nil
    var heat: [Int]? = nil
    // Shuttle trajectory analytics (Apple Vision), optional for backward compatibility.
    var shotCount: Int? = nil
    var topSpeedIndex: Double? = nil   // 0..100 relative shuttle speed index

    var hasSignal: Bool { samples >= 8 && detectionRate >= 0.15 }

    /// Normalized heatmap (0..1 per cell) when capture recorded grid data.
    var heatGrid: (cols: Int, rows: Int, cells: [Double])? {
        guard let cols = heatCols, let rows = heatRows,
              let heat, heat.count == cols * rows,
              let maxV = heat.max(), maxV > 0 else { return nil }
        return (cols, rows, heat.map { Double($0) / Double(maxV) })
    }

    var dominantStance: String {
        let maxV = max(leftRatio, max(midRatio, rightRatio))
        if maxV <= 0 { return "暂未识别" }
        if maxV == midRatio { return "居中站位" }
        return maxV == leftRatio ? "偏左站位" : "偏右站位"
    }

    var intensityLabel: String {
        switch movementIndex {
        case ..<25: return "轻松"
        case ..<55: return "中等强度"
        case ..<80: return "高强度"
        default: return "极高强度"
        }
    }

    /// A compact, factual brief for the AI coach prompt (real numbers only).
    var coachBrief: String {
        let cov = Int((horizontalRange * 100).rounded())
        let depth = Int((verticalRange * 100).rounded())
        let act = Int((activityRate * 100).rounded())
        let det = Int((detectionRate * 100).rounded())
        var lines = """
        本场实测运动数据（设备端 Vision 追踪，时长约 \(durationSeconds) 秒）：
        - 跑动强度指数：\(Int(movementIndex.rounded()))/100（\(intensityLabel)）
        - 活跃移动占比：\(act)%
        - 横向覆盖范围：占球场宽度约 \(cov)%
        - 纵向覆盖范围：占球场纵深约 \(depth)%
        - 站位分布：左 \(Int((leftRatio*100).rounded()))% / 中 \(Int((midRatio*100).rounded()))% / 右 \(Int((rightRatio*100).rounded()))%（主要 \(dominantStance)）
        - 主体识别率：\(det)%（采样 \(samples) 帧）
        """
        if let shots = shotCount, shots > 0 {
            lines += "\n- 识别到的击球（球路）次数：约 \(shots) 次"
        }
        if let spd = topSpeedIndex, spd > 0 {
            lines += "\n- 最快球速指数：\(Int(spd.rounded()))/100（相对值）"
        }
        return lines
    }
}

enum AIAnalysisStage: String, Codable, Hashable {
    case queued
    case analyzing
    case reviewReady
    case failed

    var label: String {
        switch self {
        case .queued: "排队中"
        case .analyzing: "处理中"
        case .reviewReady: "复盘已就绪"
        case .failed: "处理失败"
        }
    }
}

struct HighlightMoment: Identifiable, Codable, Hashable {
    let id: UUID
    var timestamp: TimeInterval
    var duration: TimeInterval
    var title: String
    var reason: String

    var timestampText: String {
        let total = max(0, Int(timestamp.rounded()))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

struct AIAnalysisTask: Identifiable, Codable, Hashable {
    let id: UUID
    let recordingID: Recording.ID
    var stage: AIAnalysisStage
    var progress: Double
    var createdAt: Date
    var updatedAt: Date
    var moments: [HighlightMoment]

    var isRunning: Bool {
        stage == .queued || stage == .analyzing
    }
}

enum HighlightShareDraftStage: String, Codable, Hashable {
    case localDraft
    case postedLocally

    var label: String {
        switch self {
        case .localDraft: "本机草稿"
        case .postedLocally: "已加入本机社区"
        }
    }
}

struct HighlightShareDraft: Identifiable, Codable, Hashable {
    let id: UUID
    let recordingID: Recording.ID
    let momentID: HighlightMoment.ID
    var title: String
    var caption: String
    var createdAt: Date
    var stage: HighlightShareDraftStage
}

struct LocalHighlightExport: Identifiable, Codable, Hashable {
    let id: UUID
    let recordingID: Recording.ID
    let momentID: HighlightMoment.ID
    var localURLString: String
    var duration: TimeInterval
    var createdAt: Date

    var localURL: URL {
        URL(fileURLWithPath: localURLString)
    }
}

struct CommunityPost: Identifiable, Codable, Hashable {
    let id: UUID
    var videoId: UUID? = nil
    var title: String
    var content: String
    var category: String
    var authorId: UUID? = nil
    var author: String
    var likes: Int
    var comments: Int
    var favorites: Int
    var liked: Bool
    var favorited: Bool
    var createdAt: Date
    var badge: String
    var sportTag: String
    var followingAuthor: Bool? = nil
    var hasVideoCover: Bool? = nil
    var videoCoverPath: String? = nil
    var authorAvatarPath: String? = nil
    var authorVerified: Bool? = nil
    var contentTypeRaw: String? = nil
    var mediaAspectRatio: Double? = nil
    var mediaDurationSeconds: Int? = nil
    var hlsPlaybackPath: String? = nil
    var proxyPlaybackPath: String? = nil
    var locationName: String? = nil
    var hotScore: Double? = nil
    var feedReason: String? = nil
    var aiSummary: String? = nil
    var aiTags: [String]? = nil
    var aiOrganized: Bool? = nil
    var externalStory: Bool? = nil
    var externalSourceURL: URL? = nil
    var sourceName: String? = nil
    var status: PostPublicationStatus? = nil
    var moderationState: ModerationState? = nil
    var visibility: PostVisibility? = nil
    var media: [PostMedia]? = nil
    var mediaVariant: MediaVariant? = nil
    var mediaVariantId: UUID? = nil
    var mediaStatus: String? = nil
    var topics: [Topic]? = nil
    var rankReason: String? = nil
    var isSeedData: Bool

    var videoCoverURL: URL? {
        guard hasVideoCover == true else { return nil }
        return APIClient.absoluteURL(for: videoCoverPath)
    }

    var authorAvatarURL: URL? {
        APIClient.absoluteURL(for: authorAvatarPath)
    }
}

struct CommunityComment: Identifiable, Codable, Hashable {
    let id: UUID
    let postID: CommunityPost.ID
    var author: String
    var content: String
    var createdAt: Date
    var isSeedData: Bool
}

enum PostVisibility: String, Codable, Hashable, Sendable {
    case `public`
    case unlisted
    case followersOnly = "followers_only"
    case `private`
}

enum ModerationState: String, Codable, CaseIterable, Hashable, Sendable {
    case pending
    case visible
    case limited
    case removed
}

struct PostStatistics: Codable, Hashable, Sendable {
    var likeCount: Int
    var commentCount: Int
    var collectCount: Int
    var shareCount: Int
}

struct PostViewerState: Codable, Hashable, Sendable {
    var isLiked: Bool
    var isCollected: Bool
    var isFollowingAuthor: Bool
}

struct PostMedia: Identifiable, Codable, Hashable, Sendable {
    let mediaAssetId: UUID
    var sortOrder: Int
    var aspectRatio: Double
    var thumbnailPath: String? = nil
    var playbackPath: String? = nil
    var hlsPlaybackPath: String? = nil
    var proxyPlaybackPath: String? = nil
    var durationSeconds: Int? = nil
    var variant: MediaVariant? = nil

    var id: UUID { mediaAssetId }
    var thumbnailURL: URL? { APIClient.absoluteURL(for: thumbnailPath) }
    var playbackURL: URL? {
        PlaybackSourceResolver().resolveURL(
            hlsPath: hlsPlaybackPath,
            proxyPath: proxyPlaybackPath ?? playbackPath
        )
    }
}

enum PostType: String, Codable, CaseIterable, Hashable, Sendable {
    case video
    case images
    case highlight
    case training
    case equipmentReview = "equipment_review"
    case matchMoment = "match_moment"

    var label: String {
        switch self {
        case .video: "视频"
        case .images: "图片"
        case .highlight: "高光"
        case .training: "训练"
        case .equipmentReview: "装备评测"
        case .matchMoment: "比赛片段"
        }
    }
}

struct Post: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var authorId: UUID
    var type: PostType
    var title: String
    var body: String
    var location: String? = nil
    var createdAt: Date
    var visibility: PostVisibility
    var media: [PostMedia]
    var statistics: PostStatistics
    var viewerState: PostViewerState
    var authorName: String
    var authorAvatarPath: String? = nil
    var authorVerified: Bool = false
    var tags: [String] = []
    var summary: String? = nil
    var sourceBadge: String? = nil
    var publicationStatus: PostPublicationStatus? = nil
    var moderationState: ModerationState? = nil
    var topics: [Topic] = []
    var rankReason: String? = nil

    var authorAvatarURL: URL? {
        APIClient.absoluteURL(for: authorAvatarPath)
    }
}

struct Comment: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let postId: UUID
    let authorId: UUID?
    let parentId: UUID?
    var body: String
    var createdAt: Date
    var likeCount: Int
    var authorName: String
}

struct PagedResult<Item: Codable & Hashable & Sendable>: Codable, Hashable, Sendable {
    var items: [Item]
    var nextCursor: String?
    var hasMore: Bool
}

enum FeedLoadState: String, Codable, Hashable, Sendable {
    case loadingSkeleton = "loading_skeleton"
    case loaded
    case refreshing
    case empty
    case offlineWithCache = "offline_with_cache"
    case error
}

enum PostComposerState: String, Codable, Hashable, Sendable {
    case selectingMedia = "selecting_media"
    case editing
    case ready
    case uploading
    case queuedUpload = "queued_upload"
    case processing
    case publishing
    case completed
    case failed
}

extension CommunityPost {
    func asPost() -> Post {
        let resolvedType: PostType
        if let raw = contentTypeRaw {
            switch raw {
            case "video": resolvedType = .video
            case "images": resolvedType = .images
            case "highlight": resolvedType = .highlight
            case "training": resolvedType = .training
            case "equipment_review": resolvedType = .equipmentReview
            case "match", "match_moment": resolvedType = .matchMoment
            default: resolvedType = videoId != nil ? .video : .training
            }
        } else if category.contains("高光") {
            resolvedType = .highlight
        } else if category.contains("装备") {
            resolvedType = .equipmentReview
        } else if category.contains("比赛") {
            resolvedType = .matchMoment
        } else if category.contains("训练") {
            resolvedType = .training
        } else if videoId != nil {
            resolvedType = .video
        } else {
            resolvedType = .training
        }

        let resolvedAuthorId = authorId ?? id
        let resolvedAspectRatio = max(0.35, mediaAspectRatio ?? (resolvedType == .video || resolvedType == .highlight ? 9.0 / 16.0 : 1.0))
        let location = locationName ?? Self.extractLocation(from: content)
        let topicNames = topics?.map(\.displayName) ?? []
        let tags = topicNames.isEmpty
            ? Self.extractTags(from: content, explicit: aiTags, fallback: category)
            : topicNames
        let summary = aiSummary?.isEmpty == false ? aiSummary : nil
        let sourceBadge = externalStory == true ? "来源 \(sourceName ?? author)" : feedReason
        let resolvedMedia: [PostMedia]
        if let media, !media.isEmpty {
            resolvedMedia = media.sorted { $0.sortOrder < $1.sortOrder }
        } else {
            resolvedMedia = videoId.flatMap { videoID -> [PostMedia]? in
                guard mediaVariant == .communityPlayback, mediaStatus == nil || mediaStatus == "ready" else { return nil }
                return [
                    PostMedia(
                        mediaAssetId: mediaVariantId ?? videoID,
                        sortOrder: 0,
                        aspectRatio: resolvedAspectRatio,
                        thumbnailPath: videoCoverPath,
                        playbackPath: proxyPlaybackPath ?? "/videos/\(videoID.uuidString.lowercased())/file/public",
                        hlsPlaybackPath: hlsPlaybackPath,
                        proxyPlaybackPath: proxyPlaybackPath,
                        durationSeconds: mediaDurationSeconds,
                        variant: .communityPlayback
                    )
                ]
            } ?? []
        }

        return Post(
            id: id,
            authorId: resolvedAuthorId,
            type: resolvedType,
            title: title,
            body: content,
            location: location,
            createdAt: createdAt,
            visibility: visibility ?? .public,
            media: resolvedMedia,
            statistics: PostStatistics(
                likeCount: likes,
                commentCount: comments,
                collectCount: favorites,
                shareCount: 0
            ),
            viewerState: PostViewerState(
                isLiked: liked,
                isCollected: favorited,
                isFollowingAuthor: followingAuthor ?? false
            ),
            authorName: author,
            authorAvatarPath: authorAvatarPath,
            authorVerified: authorVerified == true || externalStory == true,
            tags: tags,
            summary: summary,
            sourceBadge: sourceBadge,
            publicationStatus: status ?? .published,
            moderationState: moderationState ?? .visible,
            topics: topics ?? [],
            rankReason: rankReason ?? feedReason
        )
    }

    private static func extractLocation(from body: String) -> String? {
        for line in body.split(separator: "\n") {
            if line.hasPrefix("地点：") {
                let value = line.replacingOccurrences(of: "地点：", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty {
                    return value
                }
            }
        }
        return nil
    }

    private static func extractTags(from body: String, explicit: [String]?, fallback: String) -> [String] {
        let cleanExplicit = (explicit ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !cleanExplicit.isEmpty {
            return Array(cleanExplicit.prefix(4))
        }

        let inlineTags = body
            .split(separator: "#")
            .dropFirst()
            .compactMap { chunk -> String? in
                let clean = chunk.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
                return clean.isEmpty ? nil : clean
            }
        if !inlineTags.isEmpty {
            return Array(inlineTags.prefix(4))
        }
        return [fallback]
    }
}

extension CommunityComment {
    func asComment() -> Comment {
        Comment(
            id: id,
            postId: postID,
            authorId: nil,
            parentId: nil,
            body: content,
            createdAt: createdAt,
            likeCount: 0,
            authorName: author
        )
    }
}

enum CommunityContentType: String, Codable, CaseIterable, Hashable, Sendable {
    case video
    case images
    case article
    case training
    case highlight
    case equipmentReview = "equipment_review"
    case match

    var label: String {
        switch self {
        case .video: "视频"
        case .images: "图片"
        case .article: "文章"
        case .training: "训练"
        case .highlight: "高光"
        case .equipmentReview: "装备评测"
        case .match: "比赛"
        }
    }
}

struct GearListing: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var category: String
    var price: Int
    var condition: String
    var seller: String
    var description: String
    var likes: Int
    var favorited: Bool
    var createdAt: Date
    var isSeedData: Bool
}

struct Venue: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    var distance: String
    var feature: String
    var courts: Int
    var activity: String
}

struct AthleteProfile: Codable, Hashable {
    var nickname: String
    var level: String
    var badge: String
    var cloudUsed: Int
    var cloudTotal: Int
    var formScore: Int
    var matches: Int
    var highlights: Int
    var weeklyHours: Double
}

struct AppSnapshot: Codable {
    var profile: AthleteProfile
    var recordings: [Recording]
    var aiTasks: [AIAnalysisTask]
    var shareDrafts: [HighlightShareDraft]
    var clipExports: [LocalHighlightExport]
    var posts: [CommunityPost]
    var comments: [CommunityComment]
    var gear: [GearListing]
    var venues: [Venue]
}

extension Date {
    var kwilsShortText: String {
        formatted(.dateTime.month().day().hour().minute())
    }
}

enum Fixtures {
    static var snapshot: AppSnapshot {
        let trainingID = UUID()
        let footworkID = UUID()
        let matchID = UUID()
        let defensePostID = UUID()
        let rotationPostID = UUID()
        let meetupPostID = UUID()

        return AppSnapshot(
            profile: AthleteProfile(
                nickname: "Kwils Player",
                level: "LV.8 城市双打选手",
                badge: "PRO MATCH",
                cloudUsed: 72,
                cloudTotal: 128,
                formScore: 91,
                matches: 128,
                highlights: 56,
                weeklyHours: 7.5
            ),
            recordings: [
                Recording(
                    id: trainingID,
                    title: "周三双打训练回放",
                    courtName: "青岛羽羽中心 · 3号场",
                    duration: 426,
                    createdAt: .now.addingTimeInterval(-86_400),
                    tags: ["双打", "训练", "多拍"],
                    source: .demo,
                    isHighlight: true,
                    aiStatus: "AI 高光 · 已整理 9 个片段",
                    scoreline: "21-17",
                    reviewNotes: "第三拍回位速度比上周更稳，继续观察中场衔接。",
                    demoCoverAsset: "demoCover1"
                ),
                Recording(
                    id: footworkID,
                    title: "反手接杀专项",
                    courtName: "市北运动公园 · 2号场",
                    duration: 318,
                    createdAt: .now.addingTimeInterval(-172_800),
                    tags: ["反手", "步法"],
                    source: .demo,
                    isHighlight: false,
                    aiStatus: "AI 复盘 · 待运行",
                    scoreline: "专项",
                    reviewNotes: "",
                    demoCoverAsset: "demoCover2"
                ),
                Recording(
                    id: matchID,
                    title: "队内积分赛第二局",
                    courtName: "青岛羽羽中心 · 1号场",
                    duration: 612,
                    createdAt: .now.addingTimeInterval(-259_200),
                    tags: ["比赛", "复盘"],
                    source: .demo,
                    isHighlight: true,
                    aiStatus: "AI 复盘 · 待确认",
                    scoreline: "19-21",
                    reviewNotes: "后半局连续丢分，准备重点看接发球后的第一拍。",
                    demoCoverAsset: "demoCover3"
                )
            ],
            aiTasks: [
                AIAnalysisTask(
                    id: UUID(),
                    recordingID: trainingID,
                    stage: .reviewReady,
                    progress: 1,
                    createdAt: .now.addingTimeInterval(-80_000),
                    updatedAt: .now.addingTimeInterval(-79_000),
                    moments: [
                        HighlightMoment(
                            id: UUID(),
                            timestamp: 72,
                            duration: 14,
                            title: "连续防守后的反击",
                            reason: "演示标签 · 多拍回合转入主动进攻"
                        ),
                        HighlightMoment(
                            id: UUID(),
                            timestamp: 201,
                            duration: 11,
                            title: "网前抢点",
                            reason: "演示标签 · 前场衔接节奏清晰"
                        ),
                        HighlightMoment(
                            id: UUID(),
                            timestamp: 338,
                            duration: 16,
                            title: "局末连续得分",
                            reason: "演示标签 · 回合强度较高"
                        )
                    ]
                )
            ],
            shareDrafts: [],
            clipExports: [],
            posts: [
                CommunityPost(
                    id: defensePostID,
                    title: "这次防守反击终于打出来了",
                    content: "昨晚回看 Kwils 录像，发现自己第三拍开始回位更快，连续两个回合都抢到了反击点。",
                    category: "高光分享",
                    author: "林川",
                    likes: 42,
                    comments: 8,
                    favorites: 11,
                    liked: false,
                    favorited: false,
                    createdAt: .now.addingTimeInterval(-40_000),
                    badge: "高光创作者",
                    sportTag: "DEFENSE TO ATTACK",
                    isSeedData: true
                ),
                CommunityPost(
                    id: rotationPostID,
                    title: "双打后场被压制时，前场应该怎么站？",
                    content: "看了几段自己的比赛，对面连续平抽时我和搭档站位有点重叠，想听听大家建议。",
                    category: "技术交流",
                    author: "阿伟",
                    likes: 18,
                    comments: 15,
                    favorites: 6,
                    liked: false,
                    favorited: false,
                    createdAt: .now.addingTimeInterval(-74_000),
                    badge: "战术提问",
                    sportTag: "DOUBLES ROTATION",
                    isSeedData: true
                ),
                CommunityPost(
                    id: meetupPostID,
                    title: "青岛羽羽中心周五晚约一组混双",
                    content: "水平 4.0 左右，想找稳定搭档一起练轮转，有录像复盘更好。",
                    category: "约球组队",
                    author: "Mia",
                    likes: 9,
                    comments: 5,
                    favorites: 3,
                    liked: false,
                    favorited: false,
                    createdAt: .now.addingTimeInterval(-98_000),
                    badge: "约球认证",
                    sportTag: "MIXED DOUBLES",
                    isSeedData: true
                )
            ],
            comments: [
                CommunityComment(
                    id: UUID(),
                    postID: defensePostID,
                    author: "Mia",
                    content: "第二个回合的回位特别明显，录像复盘确实有用。",
                    createdAt: .now.addingTimeInterval(-32_000),
                    isSeedData: true
                ),
                CommunityComment(
                    id: UUID(),
                    postID: defensePostID,
                    author: "阿伟",
                    content: "可以再看一下反手位的启动，下一场继续录。",
                    createdAt: .now.addingTimeInterval(-28_000),
                    isSeedData: true
                ),
                CommunityComment(
                    id: UUID(),
                    postID: rotationPostID,
                    author: "林川",
                    content: "前场要更早给搭档留出斜线回位空间。",
                    createdAt: .now.addingTimeInterval(-60_000),
                    isSeedData: true
                )
            ],
            gear: [
                GearListing(
                    id: UUID(),
                    name: "YONEX ASTROX 77 PRO",
                    category: "球拍",
                    price: 980,
                    condition: "95新",
                    seller: "林川",
                    description: "适合连续进攻，拍框稳定，已换 27 磅 BG80。",
                    likes: 28,
                    favorited: false,
                    createdAt: .now.addingTimeInterval(-50_000),
                    isSeedData: true
                ),
                GearListing(
                    id: UUID(),
                    name: "VICTOR P9200II 球鞋",
                    category: "球鞋",
                    price: 520,
                    condition: "9成新",
                    seller: "阿伟",
                    description: "保护性强，适合启动多的双打选手。",
                    likes: 14,
                    favorited: false,
                    createdAt: .now.addingTimeInterval(-120_000),
                    isSeedData: true
                )
            ],
            venues: [
                Venue(
                    id: UUID(),
                    name: "青岛羽羽中心",
                    distance: "1.8km",
                    feature: "智能球场合作意向",
                    courts: 12,
                    activity: "周末双打积分赛"
                ),
                Venue(
                    id: UUID(),
                    name: "市北运动公园羽毛球馆",
                    distance: "3.4km",
                    feature: "适合训练复盘",
                    courts: 8,
                    activity: "教练公开课"
                )
            ]
        )
    }
}
