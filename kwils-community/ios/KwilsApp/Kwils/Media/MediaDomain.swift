import Foundation

// ============================================================================
// Kwils Media — Canonical Domain
// ----------------------------------------------------------------------------
// 整个“录制 / 播放 / 剪辑 / AI / 上传同步”体系的统一数据契约。App 与后台共用同
// 一套类型语义;UI、播放器、剪辑器、任务系统、Provider 系统都只依赖这些规范类型,
// 因此后续替换大模型 / 媒体后端时不需要推倒重来。
//
// 所有类型 Codable + Sendable,可整树持久化、可走网络、可跨 actor 传递。
// ============================================================================

// MARK: - 状态机:录制会话(需求第五.4 节,状态固定)

/// 录制会话生命周期。`idle → preflight → ready → recording ⇄ paused → finalizing
/// → local_saved → uploading → uploaded → ai_queued → ai_processing → ai_ready`,
/// 任意阶段可进入 `failed`(可重试回到上一个稳定态)。
enum RecordingSessionState: String, Codable, CaseIterable, Sendable {
    case idle, preflight, ready, recording, paused, finalizing
    case localSaved = "local_saved"
    case uploading, uploaded
    case aiQueued = "ai_queued"
    case aiProcessing = "ai_processing"
    case aiReady = "ai_ready"
    case failed

    var label: String {
        switch self {
        case .idle: "空闲"
        case .preflight: "录前预检"
        case .ready: "就绪"
        case .recording: "录制中"
        case .paused: "已暂停"
        case .finalizing: "正在落盘"
        case .localSaved: "本地已保存"
        case .uploading: "上传中"
        case .uploaded: "已上传"
        case .aiQueued: "AI 已排队"
        case .aiProcessing: "AI 处理中"
        case .aiReady: "AI 已完成"
        case .failed: "失败"
        }
    }

    /// 是否为可停留的稳定态(失败重试时回到这里)。
    var isStable: Bool {
        switch self {
        case .idle, .ready, .localSaved, .uploaded, .aiReady, .failed: true
        default: false
        }
    }

    /// 合法迁移表 —— 非法迁移会被 reducer 拒绝并记审计。
    func canTransition(to next: RecordingSessionState) -> Bool {
        if next == .failed { return self != .failed }
        switch self {
        case .idle: return next == .preflight
        case .preflight: return next == .ready || next == .idle
        case .ready: return next == .recording || next == .idle
        case .recording: return next == .paused || next == .finalizing
        case .paused: return next == .recording || next == .finalizing
        case .finalizing: return next == .localSaved
        case .localSaved: return next == .uploading || next == .aiQueued || next == .idle
        case .uploading: return next == .uploaded || next == .localSaved
        case .uploaded: return next == .aiQueued || next == .idle
        case .aiQueued: return next == .aiProcessing
        case .aiProcessing: return next == .aiReady
        case .aiReady: return next == .idle
        case .failed: return next.isStable || next == .preflight
        }
    }
}

// MARK: - Capture product state

enum CaptureDeviceState: Equatable, Sendable {
    case idle
    case requestingPermission
    case configuring
    case ready
    case starting
    case recording
    case pausing
    case paused
    case resuming
    case finalizing
    case denied(String)
    case failed(String)
}

enum CaptureHandoffState: Equatable, Sendable {
    case none
    case saving
    case startingPipeline
    case complete
    case failed(String)
}

struct CapturePresentation: Equatable, Sendable {
    enum Phase: String, Equatable, Sendable {
        case idle
        case requestingPermission = "requesting_permission"
        case configuring
        case ready
        case starting
        case recording
        case pausing
        case paused
        case resuming
        case finalizing
        case saving
        case handingOff = "handing_off"
        case complete
        case permissionDenied = "permission_denied"
        case failed
    }

    enum Tone: Equatable, Sendable {
        case neutral
        case active
        case recording
        case success
        case warning
        case error
    }

    enum Action: Equatable, Sendable {
        case openSettings
        case retryPreparation
        case startNewCapture
    }

    var phase: Phase
    var title: String
    var detail: String
    var tone: Tone
    var actionTitle: String? = nil
    var action: Action? = nil

    static func resolve(
        deviceState: CaptureDeviceState,
        sessionState: RecordingSessionState? = nil,
        handoffState: CaptureHandoffState = .none,
        elapsedSeconds: Int = 0
    ) -> CapturePresentation {
        switch handoffState {
        case .saving:
            return .init(
                phase: .saving,
                title: "正在安全保存",
                detail: "正在写入本地母片和录制元数据，请保持 Kwils 在前台。",
                tone: .active
            )
        case .startingPipeline:
            return .init(
                phase: .handingOff,
                title: "正在交给处理队列",
                detail: "本地母片已保存，正在创建可续传上传与 AI 分析任务。",
                tone: .active
            )
        case .complete:
            return .init(
                phase: .complete,
                title: "录像已安全保存",
                detail: "上传与 AI 处理已进入 Replay 队列，可离开此页继续使用 Kwils。",
                tone: .success,
                actionTitle: "再录一段",
                action: .startNewCapture
            )
        case .failed(let message):
            return .init(
                phase: .failed,
                title: "保存或任务交接失败",
                detail: message,
                tone: .error,
                actionTitle: "重新准备",
                action: .retryPreparation
            )
        case .none:
            break
        }

        if sessionState == .finalizing {
            return .init(
                phase: .finalizing,
                title: "正在结束录制",
                detail: "正在封装视频片段并校验本地文件，请勿退出。",
                tone: .active
            )
        }

        switch deviceState {
        case .idle:
            return .init(
                phase: .idle,
                title: "准备录像设备",
                detail: "Kwils 将检查相机和麦克风权限并建立本地录制会话。",
                tone: .neutral
            )
        case .requestingPermission:
            return .init(
                phase: .requestingPermission,
                title: "等待系统权限",
                detail: "请允许相机和麦克风访问，录像只会在你主动开始后进行。",
                tone: .warning
            )
        case .configuring:
            return .init(
                phase: .configuring,
                title: "正在配置录像设备",
                detail: "正在连接镜头、麦克风和本地编码器。",
                tone: .active
            )
        case .ready:
            return .init(
                phase: .ready,
                title: "录制已就绪",
                detail: "画面与声音通道正常，可开始录像。",
                tone: .success
            )
        case .starting:
            return .init(
                phase: .starting,
                title: "正在开始录制",
                detail: "正在创建本地母片并启动编码器。",
                tone: .active
            )
        case .recording:
            return .init(
                phase: .recording,
                title: "正在录制",
                detail: "\(timeText(elapsedSeconds)) · 本地优先写入，结束后进入可续传处理队列。",
                tone: .recording
            )
        case .pausing:
            return .init(
                phase: .pausing,
                title: "正在暂停",
                detail: "正在安全封装当前录像片段。",
                tone: .warning
            )
        case .paused:
            return .init(
                phase: .paused,
                title: "录像已暂停",
                detail: "\(timeText(elapsedSeconds)) · 当前片段已保留，可继续或结束保存。",
                tone: .warning
            )
        case .resuming:
            return .init(
                phase: .resuming,
                title: "正在继续录制",
                detail: "正在创建下一段录像并保持时间轴连续。",
                tone: .active
            )
        case .finalizing:
            return .init(
                phase: .finalizing,
                title: "正在结束录制",
                detail: "正在封装视频片段并校验本地文件，请勿退出。",
                tone: .active
            )
        case .denied(let message):
            return .init(
                phase: .permissionDenied,
                title: "需要相机和麦克风权限",
                detail: message,
                tone: .error,
                actionTitle: "打开系统设置",
                action: .openSettings
            )
        case .failed(let message):
            return .init(
                phase: .failed,
                title: "录像设备不可用",
                detail: message,
                tone: .error,
                actionTitle: "重新检查",
                action: .retryPreparation
            )
        }
    }

    private static func timeText(_ seconds: Int) -> String {
        String(format: "%02d:%02d", max(0, seconds) / 60, max(0, seconds) % 60)
    }
}

// MARK: - 状态机:AI 任务(需求第八.3 节,状态固定)

enum AIJobState: String, Codable, CaseIterable, Sendable {
    case queued
    case uploadingInputs = "uploading_inputs"
    case processing
    case waitingModel = "waiting_model"
    case waitingRetry = "waiting_retry"
    case completed
    case failed
    case cancelled

    var label: String {
        switch self {
        case .queued: "排队中"
        case .uploadingInputs: "上传输入"
        case .processing: "处理中"
        case .waitingModel: "等待模型"
        case .waitingRetry: "等待重试"
        case .completed: "已完成"
        case .failed: "失败"
        case .cancelled: "已取消"
        }
    }

    var isTerminal: Bool { self == .completed || self == .failed || self == .cancelled }
    var isActive: Bool { !isTerminal }

    func canTransition(to next: AIJobState) -> Bool {
        if next == .cancelled { return !isTerminal }
        switch self {
        case .queued: return next == .uploadingInputs || next == .processing || next == .failed
        case .uploadingInputs: return next == .processing || next == .waitingRetry || next == .failed
        case .processing: return next == .completed || next == .waitingModel || next == .waitingRetry || next == .failed
        case .waitingModel: return next == .processing || next == .waitingRetry || next == .failed
        case .waitingRetry: return next == .queued || next == .processing || next == .failed
        case .completed, .failed, .cancelled: return false
        }
    }
}

// MARK: - 状态机:上传 / 导出

enum UploadState: String, Codable, CaseIterable, Sendable {
    case pending, hashing, uploading, paused, completed, failed, cancelled
    var label: String {
        switch self {
        case .pending: "待上传"
        case .hashing: "校验中"
        case .uploading: "上传中"
        case .paused: "已暂停"
        case .completed: "已完成"
        case .failed: "失败"
        case .cancelled: "已取消"
        }
    }
    var isTerminal: Bool { self == .completed || self == .cancelled }
}

enum MediaAssetStatus: String, Codable, CaseIterable, Sendable {
    case localOnly
    case queuedForUpload
    case uploading
    case uploaded
    case processing
    case ready
    case failed
    case deleting
}

enum ExportState: String, Codable, CaseIterable, Sendable {
    case queued, rendering, writing, completed, failed, cancelled
    var label: String {
        switch self {
        case .queued: "排队中"
        case .rendering: "渲染中"
        case .writing: "写文件"
        case .completed: "已完成"
        case .failed: "失败"
        case .cancelled: "已取消"
        }
    }
    var isTerminal: Bool { self == .completed || self == .failed || self == .cancelled }
}

// MARK: - 媒体规格

enum MediaKind: String, Codable, Sendable { case video, audio, image, hls }

enum CaptureResolution: String, Codable, CaseIterable, Hashable, Sendable {
    case p540 = "540p", p720 = "720p", p1080 = "1080p", p4k = "2160p"
    var pixelHeight: Int {
        switch self { case .p540: 540; case .p720: 720; case .p1080: 1080; case .p4k: 2160 }
    }
}

enum AspectRatio: String, Codable, CaseIterable, Sendable {
    case landscape16x9 = "16:9", portrait9x16 = "9:16", square1x1 = "1:1"
    var ratio: Double {
        switch self { case .landscape16x9: 16.0/9; case .portrait9x16: 9.0/16; case .square1x1: 1 }
    }
}

// MARK: - 资产:原始 / 派生 / 播放源

/// 一次录制会话(可含多机位、多次暂停)。是“录制行为”的实体,产出 RecordingAsset。
struct RecordingSession: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var state: RecordingSessionState
    var startedAt: Date?
    var endedAt: Date?
    var courtName: String
    var resolution: CaptureResolution
    var frameRate: Int
    var captureMode: RecordingCaptureMode?
    var venueId: UUID?
    var courtId: UUID?
    var matchId: UUID?
    var bookingId: UUID?
    var captureReservationId: UUID?
    var captureSource: CaptureContextSource?
    var cameraSlotIDs: [String]          // 参与录制的机位
    var activeSlotID: String?
    var markers: [MediaMarker]           // 录制中实时打的标记
    var producedAssetID: UUID?           // 落盘后产出的 RecordingAsset
    var lastError: MediaError?
    var createdAt: Date
    var updatedAt: Date

    static func new(courtName: String, resolution: CaptureResolution = .p1080, frameRate: Int = 30) -> RecordingSession {
        let now = Date()
        return .init(id: UUID(), state: .idle, startedAt: nil, endedAt: nil, courtName: courtName,
                     resolution: resolution, frameRate: frameRate, captureMode: nil,
                     venueId: nil, courtId: nil, matchId: nil, bookingId: nil,
                     captureReservationId: nil, captureSource: nil,
                     cameraSlotIDs: [], activeSlotID: nil,
                     markers: [], producedAssetID: nil, lastError: nil, createdAt: now, updatedAt: now)
    }
}

/// 原始录制资产(本地落盘的母片)。所有播放/剪辑/AI/上传都引用它。
struct RecordingAsset: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var sessionID: UUID?
    var title: String
    var courtName: String
    var kind: MediaKind
    var duration: TimeInterval
    var resolution: CaptureResolution
    var frameRate: Int?
    var sessionState: RecordingSessionState?
    var cameraSlotIDs: [String]?
    var activeSlotID: String?
    var captureMode: RecordingCaptureMode?
    var failureReason: String?
    var localPath: String?               // 本机文件
    var remoteID: UUID?                  // 云端 video id(上传后)
    var checksum: String?                // sha256,用于完整性/续传
    var byteSize: Int64
    var coverFrame: TimeInterval?        // 选定封面时间点
    var derived: [DerivedMediaAsset]     // 封面/缩略图/HLS/导出件
    var markers: [MediaMarker]
    var segments: [MediaSegment]         // 回合切分(AI/手动)
    var highlights: [HighlightSuggestion]
    var motionReportJSON: Data?          // 复用既有 MotionReport(设备端真实数据)
    var uploadState: UploadState
    var aiState: AIJobState?
    var createdAt: Date
    var updatedAt: Date

    var durationText: String {
        let t = max(0, Int(duration.rounded())); return String(format: "%02d:%02d", t/60, t%60)
    }
    var localURL: URL? { localPath.map { URL(fileURLWithPath: $0) } }
    func derived(_ role: DerivedMediaAsset.Role) -> DerivedMediaAsset? { derived.first { $0.role == role } }

    var mediaStatus: MediaAssetStatus {
        switch uploadState {
        case .pending, .hashing, .paused:
            return remoteID == nil ? (localPath == nil ? .failed : .queuedForUpload) : .uploaded
        case .uploading:
            return .uploading
        case .cancelled:
            return localPath == nil ? .failed : .localOnly
        case .failed:
            return .failed
        case .completed:
            if derived.contains(where: { $0.role == .communityPlayback && $0.remotePath != nil }) {
                return .ready
            }
            return aiState == .processing ? .processing : .uploaded
        }
    }
}

struct MediaAssetDeletionImpact: Equatable, Sendable {
    let assetID: UUID
    let title: String
    let hasLocalFile: Bool
    let hasRemoteCopy: Bool
    let localBytes: Int64
    let timelineCount: Int
    let aiJobCount: Int
    let uploadTaskCount: Int
    let exportTaskCount: Int
    let remoteUploadAbortCount: Int
    let remoteAIJobCancelCount: Int

    var remoteTerminationRequestCount: Int { remoteUploadAbortCount + remoteAIJobCancelCount }
}

/// 删除本机录像后仍需由服务器确认的上传/AI 收尾任务。云端录像副本不属于此任务。
struct RemoteTerminationTask: Identifiable, Codable, Hashable, Sendable {
    enum State: String, Codable, Hashable, Sendable {
        case pending
        case running
        case partialFailure = "partial_failure"
        case completed

        var label: String {
            switch self {
            case .pending: "待确认"
            case .running: "确认中"
            case .partialFailure: "需要重试"
            case .completed: "已完成"
            }
        }
    }

    let id: UUID
    var assetID: UUID
    var assetTitle: String
    var pendingUploadIDs: [String]
    var pendingAIJobIDs: [UUID]
    var confirmedUploadCount: Int
    var confirmedAIJobCount: Int
    var state: State
    var attemptCount: Int
    var lastError: String?
    var createdAt: Date
    var updatedAt: Date

    var pendingCount: Int { pendingUploadIDs.count + pendingAIJobIDs.count }
    var confirmedCount: Int { confirmedUploadCount + confirmedAIJobCount }
    var totalCount: Int { confirmedCount + pendingCount }
}

/// 派生媒体:封面、缩略图精灵图、HLS、导出成片等。
struct DerivedMediaAsset: Identifiable, Codable, Hashable, Sendable {
    enum Role: String, Codable, Sendable {
        case cover, thumbnailSprite, poster, hls, waveform, exportClip, exportReel, proxy, communityPlayback
    }
    let id: UUID
    var parentAssetID: UUID
    var role: Role
    var kind: MediaKind
    var localPath: String?
    var remotePath: String?
    var byteSize: Int64
    var createdAt: Date

    var variant: MediaVariant {
        switch role {
        case .cover, .thumbnailSprite: .thumbnail
        case .poster: .poster
        case .proxy: .proxy
        case .communityPlayback, .hls: .communityPlayback
        case .exportClip, .exportReel, .waveform: .export
        }
    }
}

/// 播放源(自有播放器消费)。一条资产可有多档清晰度/多机位/本地+云端多个源。
struct MediaPlaybackSource: Identifiable, Codable, Hashable, Sendable {
    enum Transport: String, Codable, Sendable { case localFile, progressive, hls }
    let id: UUID
    var assetID: UUID
    var transport: Transport
    var url: String
    var qualityLabel: String             // "1080p" / "auto"
    var bitrateKbps: Int?
    var angleID: String?                 // 多机位:机位标识
    var isDefault: Bool
}

// MARK: - 标记 / 片段 / 高光

/// 时间轴上的点标记:回合开始/结束、比分、手动高光、AI 事件。
struct MediaMarker: Identifiable, Codable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case rallyStart = "rally_start", rallyEnd = "rally_end"
        case score, highlight, aiEvent = "ai_event", chapter, fault, note
        var label: String {
            switch self {
            case .rallyStart: "回合开始"; case .rallyEnd: "回合结束"; case .score: "比分"
            case .highlight: "高光"; case .aiEvent: "AI 事件"; case .chapter: "章节"
            case .fault: "故障"; case .note: "备注"
            }
        }
    }
    let id: UUID
    var time: TimeInterval
    var kind: Kind
    var label: String
    var payload: String?                 // 比分文本 / 事件类型等
    var createdBy: String                // "user" / "ai:<provider>" / "system"
    var createdAt: Date
}

/// 区间片段(回合):有起止。剪辑器与播放器章节轨共用。
struct MediaSegment: Identifiable, Codable, Hashable, Sendable {
    enum Origin: String, Codable, Sendable { case manual, ai, rule }
    let id: UUID
    var start: TimeInterval
    var end: TimeInterval
    var title: String
    var origin: Origin
    var confidence: Double?              // AI 置信度 0..1
    var duration: TimeInterval { max(0, end - start) }
}

/// AI/规则产出的高光候选(可一键插入时间线)。
struct HighlightSuggestion: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var assetID: UUID
    var start: TimeInterval
    var duration: TimeInterval
    var title: String
    var reason: String
    var score: Double                    // 0..1 综合评分
    var source: String                   // "local" / "cloud:<provider>"
    var accepted: Bool
    var createdAt: Date
}

// MARK: - Canonical Timeline(剪辑器统一 schema,需求第七节)

/// 剪辑草稿。稳定 JSON schema,后续可向 OTIO 风格兼容。
struct TimelineDraft: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    var assetIDs: [UUID]
    var tracks: [TimelineTrack]
    var markers: [MediaMarker]
    var aiSuggestedSegments: [HighlightSuggestion]
    var audio: AudioSettings
    var coverFrame: TimeInterval?
    var aspectRatio: AspectRatio
    var exportPreset: ExportPreset
    var version: Int
    var revisions: [TimelineRevision]    // 版本历史
    var createdAt: Date
    var updatedAt: Date

    struct AudioSettings: Codable, Hashable, Sendable {
        var keepOriginal: Bool = true
        var musicTrackPath: String? = nil
        var originalVolume: Double = 1.0
        var musicVolume: Double = 0.6
    }

    static func empty(name: String, assetID: UUID) -> TimelineDraft {
        let now = Date()
        return .init(id: UUID(), name: name, assetIDs: [assetID],
                     tracks: [TimelineTrack(id: UUID(), kind: .video, name: "主轨", clips: [])],
                     markers: [], aiSuggestedSegments: [], audio: .init(), coverFrame: nil,
                     aspectRatio: .landscape16x9, exportPreset: .hd1080p30, version: 1,
                     revisions: [], createdAt: now, updatedAt: now)
    }

    var totalDuration: TimeInterval {
        tracks.filter { $0.kind == .video }.map(\.duration).max() ?? 0
    }
}

struct TimelineTrack: Identifiable, Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable { case video, audio, marker, aiCandidate, title, overlay }
    let id: UUID
    var kind: Kind
    var name: String
    var clips: [TimelineClip]
    var muted: Bool = false
    var duration: TimeInterval { clips.map { $0.timelineStart + $0.playbackDuration }.max() ?? 0 }
}

/// 时间线上的一个片段(引用某资产的某区间,带变速/音量/裁切)。
struct TimelineClip: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var assetID: UUID
    var sourceIn: TimeInterval           // 源 in 点
    var sourceOut: TimeInterval          // 源 out 点
    var timelineStart: TimeInterval      // 在时间线上的起点
    var speed: Double = 1.0              // 0.25..3.0
    var muted: Bool = false
    var title: String? = nil
    var transitionIn: String? = nil
    /// 实际占用时长(含变速)。
    var playbackDuration: TimeInterval { max(0, (sourceOut - sourceIn)) / max(0.05, speed) }
}

struct TimelineRevision: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var version: Int
    var note: String
    var createdAt: Date
}

enum ExportPreset: String, Codable, CaseIterable, Sendable {
    case hd720p30, hd1080p30, hd1080p60, uhd2160p30, social9x16, square1x1

    var canonicalAspectRatio: AspectRatio {
        switch self {
        case .social9x16: .portrait9x16
        case .square1x1: .square1x1
        default: .landscape16x9
        }
    }

    var label: String {
        switch self {
        case .hd720p30: "720p · 30fps"
        case .hd1080p30: "1080p · 30fps"
        case .hd1080p60: "1080p · 60fps"
        case .uhd2160p30: "4K · 30fps"
        case .social9x16: "竖屏 9:16"
        case .square1x1: "方形 1:1"
        }
    }
}

// MARK: - 任务实体:AIJob / UploadTask / ExportTask

/// AI 任务执行上下文:provider 调真实后端所需的素材信息(云端视频任务需 remoteVideoID)。
struct AIJobContext: Codable, Hashable, Sendable {
    var remoteVideoID: UUID?
    var localRecordingID: UUID?
    var title: String?
    var courtName: String?
    var tags: [String] = []
    var reviewText: String?
    var targetDurationSeconds: Int?
}

/// 通用 AI 任务(需求第八.4 节,字段固定)。区分本地/云端、Provider/模型、成本、重试。
struct AIJob: Identifiable, Codable, Hashable, Sendable {
    enum JobType: String, Codable, CaseIterable, Sendable {
        case qualityScore = "quality_score"     // 本地可做
        case courtDetect = "court_detect"       // 本地可做
        case highlightLocal = "highlight_local" // 本地候选
        case coverFrame = "cover_frame"         // 本地候选
        case rallySegment = "rally_segment"     // 云端
        case shuttleTrack = "shuttle_track"     // 云端
        case highlightCloud = "highlight_cloud" // 云端提炼
        case autoCover = "auto_cover"           // 云端
        case titleSuggest = "title_suggest"     // 云端(文本)
        case captionSuggest = "caption_suggest" // 云端(文本)
        case multiAngleReconstruct = "multi_angle" // 云端
        case reelGenerate = "reel_generate"     // 云端回放生成

        var label: String {
            switch self {
            case .qualityScore: "画质评分"; case .courtDetect: "球场识别"
            case .highlightLocal: "本地高光候选"; case .coverFrame: "封面帧建议"
            case .rallySegment: "回合切分"; case .shuttleTrack: "羽球追踪"
            case .highlightCloud: "高光提炼"; case .autoCover: "自动封面"
            case .titleSuggest: "标题建议"; case .captionSuggest: "文案建议"
            case .multiAngleReconstruct: "多机位重构"; case .reelGenerate: "回放生成"
            }
        }
        /// 离线可执行(本地优先)。
        var canRunLocally: Bool {
            switch self {
            case .qualityScore, .courtDetect, .highlightLocal, .coverFrame: true
            default: false
            }
        }
    }

    let id: UUID
    var type: JobType
    var assetID: UUID?
    var timelineID: UUID?
    var providerID: String?
    var modelName: String?
    var inputFiles: [String]
    var state: AIJobState
    var progress: Double                 // 0..1
    var executedLocally: Bool
    var resultAssetIDs: [UUID]
    var resultSummary: String?
    var costEstimate: Double?            // 估算成本(¥/credits)
    var retryCount: Int
    var error: MediaError?
    var createdAt: Date
    var updatedAt: Date
    /// 执行所需的输入上下文(provider 据此调真实后端)。可选,向后兼容旧持久化数据。
    var context: AIJobContext? = nil

    static func new(type: JobType, assetID: UUID?, timelineID: UUID? = nil) -> AIJob {
        let now = Date()
        return .init(id: UUID(), type: type, assetID: assetID, timelineID: timelineID,
                     providerID: nil, modelName: nil, inputFiles: [], state: .queued, progress: 0,
                     executedLocally: false, resultAssetIDs: [], resultSummary: nil, costEstimate: nil,
                     retryCount: 0, error: nil, createdAt: now, updatedAt: now)
    }
}

enum AIJobFilter: String, CaseIterable, Hashable, Sendable {
    case active
    case attention
    case completed
    case all

    var label: String {
        switch self {
        case .active: "进行中"
        case .attention: "需处理"
        case .completed: "已完成"
        case .all: "全部"
        }
    }

    func includes(_ state: AIJobState) -> Bool {
        switch self {
        case .active: state.isActive && state != .waitingRetry
        case .attention: state == .failed || state == .waitingRetry
        case .completed: state == .completed
        case .all: true
        }
    }
}

struct AIJobPresentation: Equatable, Sendable {
    enum Tone: Equatable, Sendable {
        case neutral
        case active
        case warning
        case success
        case error
    }

    let jobID: UUID
    let title: String
    let stateTitle: String
    let detail: String
    let tone: Tone
    let progress: Double?
    let executionLabel: String
    let providerLabel: String?
    let assetID: UUID?
    let assetTitle: String?
    let canRetry: Bool
    let canCancel: Bool

    static func resolve(_ job: AIJob, assetTitle: String?) -> AIJobPresentation {
        let detail: String
        let tone: Tone

        switch job.state {
        case .queued:
            if !job.type.canRunLocally && job.context?.remoteVideoID == nil {
                detail = "等待关联录像完成云端同步，之后会自动开始。"
            } else {
                detail = "任务已进入队列，将按顺序自动开始。"
            }
            tone = .neutral
        case .uploadingInputs:
            detail = "正在准备并上传模型所需的输入数据。"
            tone = .active
        case .processing:
            detail = "已完成 \(Int(job.progress * 100))%，可以离开此页继续使用 Kwils。"
            tone = .active
        case .waitingModel:
            detail = "模型资源正在调度，任务会自动继续。"
            tone = .warning
        case .waitingRetry:
            detail = job.error?.message ?? "任务将按重试策略自动再次执行。"
            tone = .warning
        case .completed:
            detail = job.resultSummary ?? "结果已写入关联素材。"
            tone = .success
        case .failed:
            detail = job.error?.message ?? "任务未完成，请查看原因后重试。"
            tone = .error
        case .cancelled:
            detail = "任务已取消，没有产生新的处理结果。"
            tone = .neutral
        }

        return AIJobPresentation(
            jobID: job.id,
            title: job.type.label,
            stateTitle: job.state.label,
            detail: detail,
            tone: tone,
            progress: job.state.isActive ? job.progress : (job.state == .completed ? 1 : nil),
            executionLabel: job.executedLocally ? "设备端" : "云端",
            providerLabel: job.providerID.map { provider in
                job.modelName.map { "\(provider) · \($0)" } ?? provider
            },
            assetID: job.assetID,
            assetTitle: assetTitle,
            canRetry: job.state == .failed || job.state == .waitingRetry,
            canCancel: job.state.isActive
        )
    }
}

struct AIActivitySummary: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case running
        case needsAttention
    }

    let phase: Phase
    let title: String
    let detail: String
    let progress: Double?
    let activeCount: Int
    let attentionCount: Int

    static func resolve(jobs: [AIJob]) -> AIActivitySummary? {
        let active = jobs.filter { $0.state.isActive && $0.state != .waitingRetry }
        let attention = jobs.filter { $0.state == .failed || $0.state == .waitingRetry }

        if !attention.isEmpty {
            let activeDetail = active.isEmpty ? "" : " · \(active.count) 项仍在进行"
            return AIActivitySummary(
                phase: .needsAttention,
                title: "AI 任务需要处理",
                detail: "\(attention.count) 项失败或等待重试\(activeDetail)",
                progress: activeProgress(active),
                activeCount: active.count,
                attentionCount: attention.count
            )
        }

        guard !active.isEmpty else { return nil }
        return AIActivitySummary(
            phase: .running,
            title: "AI 正在处理 \(active.count) 项任务",
            detail: "可以继续浏览，完成后结果会自动写入 Replay。",
            progress: activeProgress(active),
            activeCount: active.count,
            attentionCount: 0
        )
    }

    private static func activeProgress(_ jobs: [AIJob]) -> Double? {
        guard !jobs.isEmpty else { return nil }
        return jobs.reduce(0) { $0 + $1.progress } / Double(jobs.count)
    }
}

/// 上传任务(分片/断点续传/网络策略/校验)。
struct UploadTask: Identifiable, Codable, Hashable, Sendable {
    enum NetworkPolicy: String, Codable, CaseIterable, Sendable {
        case wifiOnly = "wifi_only", wifiAndCellular = "wifi_cellular", cellularConfirmed = "cellular_confirmed"
        var label: String {
            switch self { case .wifiOnly: "仅 Wi-Fi"; case .wifiAndCellular: "Wi-Fi 与蜂窝"; case .cellularConfirmed: "蜂窝(已确认)" }
        }
    }
    let id: UUID
    var assetID: UUID
    var remoteUploadID: String?          // 服务端 multipart 会话
    var fileName: String
    var totalBytes: Int64
    var uploadedBytes: Int64
    var partSize: Int64
    var completedParts: [Int]
    var checksum: String?
    var state: UploadState
    var priority: Int                    // 越大越优先
    var networkPolicy: NetworkPolicy
    var retryCount: Int
    var error: MediaError?
    var createdAt: Date
    var updatedAt: Date

    var progress: Double { totalBytes > 0 ? Double(uploadedBytes) / Double(totalBytes) : 0 }
}

/// 导出任务(剪辑成片)。
struct ExportTask: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var timelineID: UUID
    var preset: ExportPreset
    var aspectRatio: AspectRatio
    var state: ExportState
    var progress: Double
    var outputAssetID: UUID?
    var outputPath: String?
    var error: MediaError?
    var createdAt: Date
    var updatedAt: Date
}

// MARK: - Provider / 模型(需求第八.6 节)

/// AI Provider 配置 —— 可接入 OpenAI / Claude / Gemini / DeepSeek / Ollama / vLLM / 自定义。
struct AIProvider: Identifiable, Codable, Hashable, Sendable {
    let id: String                       // providerId
    var providerName: String
    var baseUrl: String
    var apiKeyRef: String?               // 仅存引用/掩码,真实 key 不落客户端明文
    var defaultModel: String
    var supportedTasks: [AIJob.JobType]
    var supportsVision: Bool
    var supportsVideo: Bool
    var supportsToolCalling: Bool
    var enabled: Bool
    var fallbackProviderID: String?
    var isLocalRuntime: Bool             // Ollama/vLLM 等本地运行时

    static let mockLocal = AIProvider(
        id: "kwils-local", providerName: "Kwils 本地引擎", baseUrl: "device://vision",
        apiKeyRef: nil, defaultModel: "vision-on-device",
        supportedTasks: [.qualityScore, .courtDetect, .highlightLocal, .coverFrame],
        supportsVision: true, supportsVideo: false, supportsToolCalling: false,
        enabled: true, fallbackProviderID: nil, isLocalRuntime: true)

    static let mockCloud = AIProvider(
        id: "deepseek", providerName: "DeepSeek", baseUrl: "https://api.deepseek.com/v1",
        apiKeyRef: "***", defaultModel: "deepseek-chat",
        supportedTasks: AIJob.JobType.allCases,
        supportsVision: true, supportsVideo: true, supportsToolCalling: true,
        enabled: true, fallbackProviderID: "kwils-local", isLocalRuntime: false)
}

struct ModelConfig: Identifiable, Codable, Hashable, Sendable {
    let id: String                       // modelName
    var providerID: String
    var displayName: String
    var version: String
    var contextWindow: Int?
    var supportsVision: Bool
    var supportsVideo: Bool
    var enabled: Bool
    var notes: String?
}

// MARK: - 审计日志

struct MediaAuditLog: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var at: Date
    var actor: String                    // "user" / "system" / "ai:<provider>"
    var action: String                   // "session.transition" / "upload.retry" ...
    var subjectType: String              // "RecordingSession" / "AIJob" ...
    var subjectID: String
    var detail: String
}

// MARK: - 错误(可解释、可恢复)

struct MediaError: Codable, Hashable, Sendable, Error {
    var code: String
    var message: String
    var recoverable: Bool
    var at: Date
    init(code: String, message: String, recoverable: Bool = true, at: Date = Date()) {
        self.code = code; self.message = message; self.recoverable = recoverable; self.at = at
    }
}

// MARK: - Replay 恢复

/// Replay 面向用户的可恢复问题。任务 ID 只封装在 action 中，UI 不需要理解上传或 AI 队列。
struct RecordingPipelineRecovery: Hashable, Sendable {
    enum Severity: Hashable, Sendable {
        case warning
        case error
    }

    enum Action: Hashable, Sendable {
        case requestAuthentication
        case resumeUpload(UUID)
        case retryUpload(UUID)
        case retryAI([UUID])
    }

    var title: String
    var detail: String
    var severity: Severity
    var actionTitle: String?
    var action: Action?
}

struct RecordingPipelinePresentation: Hashable, Sendable {
    enum Tone: Hashable, Sendable {
        case neutral
        case active
        case success
        case warning
        case error
    }

    var recordingID: UUID
    var phase: RecordingPipelinePhase
    var title: String
    var detail: String
    var progress: Double?
    var tone: Tone
    var recovery: RecordingPipelineRecovery?
}

// MARK: - 预检(需求第五.1 节)

struct PreflightReport: Codable, Hashable, Sendable {
    struct Check: Identifiable, Codable, Hashable, Sendable {
        enum Status: String, Codable, Sendable { case pass, warn, fail, unknown }
        var id: String
        var title: String
        var status: Status
        var detail: String
    }
    var checks: [Check]
    var generatedAt: Date
    /// 任一 fail 则不允许开录。
    var canRecord: Bool { !checks.contains { $0.status == .fail } }
    var hasWarnings: Bool { checks.contains { $0.status == .warn } }
}

// MARK: - 现场发布 QA 诊断

/// 真机录制 → 上传 → 云端 AI → 后台可见的发布前闸口摘要。
struct FieldReleaseQADiagnostics: Codable, Hashable, Sendable {
    enum Status: String, Codable, Sendable {
        case ready, warning, blocked

        var label: String {
            switch self {
            case .ready: "可发布前复核"
            case .warning: "需要注意"
            case .blocked: "暂不可发布"
            }
        }
    }

    struct Item: Identifiable, Codable, Hashable, Sendable {
        let id: String
        var title: String
        var status: Status
        var detail: String
        var action: String?
    }

    var overallStatus: Status
    var assetTitle: String?
    var items: [Item]
    var generatedAt: Date

    var copyableSummary: String {
        let title = assetTitle ?? "未选择素材"
        let lines = items.map { item in
            "- [\(item.status.label)] \(item.title): \(item.detail)"
        }.joined(separator: "\n")
        let next = switch overallStatus {
        case .ready: "可以进入发布前人工复核。"
        case .warning: "建议处理警告项后再做最终发布复核。"
        case .blocked: "请先处理阻断项,再继续发布链路。"
        }
        return """
        Kwils 现场发布 QA 摘要
        素材: \(title)
        状态: \(overallStatus.label)
        \(lines)
        下一步: \(next)
        """
    }
}

/// 与 device-field-qa.sh / Admin 发布证据闸门对齐的 7 项人工证据向导。
/// App 只能生成文字摘要和辅助判断,不能把缺失截图误判为 PASS。
struct FieldQAEvidenceGuide: Codable, Hashable, Sendable {
    enum State: String, Codable, Sendable {
        case missing
        case blocked
        case manualPending = "manual_pending"
        case readyToExport = "ready_to_export"

        var label: String {
            switch self {
            case .missing: "缺少证据"
            case .blocked: "阻塞"
            case .manualPending: "待人工截图"
            case .readyToExport: "可导出"
            }
        }
    }

    enum ScriptStatus: String, Codable, Sendable {
        case manual
        case blocked

        var label: String {
            switch self {
            case .manual: "MANUAL"
            case .blocked: "BLOCKED"
            }
        }
    }

    struct Item: Identifiable, Codable, Hashable, Sendable {
        let id: String
        var title: String
        var evidenceFile: String
        var state: State
        var scriptStatus: ScriptStatus
        var operatorAction: String
        var acceptance: String
        var detail: String
    }

    var diagnostics: FieldReleaseQADiagnostics
    var items: [Item]
    var generatedAt: Date

    init(diagnostics: FieldReleaseQADiagnostics, generatedAt: Date = Date()) {
        self.diagnostics = diagnostics
        self.generatedAt = generatedAt
        self.items = Self.requiredItems(diagnostics: diagnostics)
    }

    var overallState: State {
        items.contains { $0.scriptStatus == .blocked } ? .blocked : .readyToExport
    }

    var exportText: String {
        let title = Self.redact(diagnostics.assetTitle ?? "未选择素材")
        let itemLines = items.enumerated().map { index, item in
            """
            \(index + 1). [\(item.scriptStatus.label)] \(item.id) · \(Self.redact(item.title))
               文件: \(item.evidenceFile)
               App 状态: \(item.state.label)
               操作员动作: \(Self.redact(item.operatorAction))
               验收口径: \(Self.redact(item.acceptance))
               当前提示: \(Self.redact(item.detail))
            """
        }.joined(separator: "\n")
        return Self.redact("""
        Kwils Field QA Evidence Guide
        素材: \(title)
        整体: \(overallState == .readyToExport ? "MANUAL" : "BLOCKED")
        说明: 本摘要只生成证据清单,截图仍需真人真机采集。缺少任一截图时发布证据闸门必须保持 BLOCKED。

        \(itemLines)

        App diagnostic summary:
        \(diagnostics.copyableSummary)
        """)
    }

    private static func requiredItems(diagnostics: FieldReleaseQADiagnostics) -> [Item] {
        let hasAsset = diagnostics.assetTitle != nil || diagnostics.items.contains { $0.id == "capture.saved" && $0.status != .blocked }
        let uploadItem = diagnostics.items.first { $0.id == "upload.remote_video" }

        return [
            Item(
                id: "camera-permission",
                title: "相机权限已授予",
                evidenceFile: "evidence/screenshots/01-camera-permission.png",
                state: .missing,
                scriptStatus: .blocked,
                operatorAction: "真机进入录制页,截取系统相机权限允许状态。",
                acceptance: "能看清是 Kwils App 的权限弹窗或设置项,且状态为允许。",
                detail: "App 不能替用户截图;请补充权限证据。"
            ),
            Item(
                id: "capture-start",
                title: "已开始一次真实录像",
                evidenceFile: "evidence/screenshots/02-capture-start.png",
                state: hasAsset ? .manualPending : .missing,
                scriptStatus: .blocked,
                operatorAction: "点击开始录制后,截取录制中计时或红点可见的画面。",
                acceptance: "画面能证明真机正在录制,不是模拟器或静态页面。",
                detail: hasAsset ? "已发现媒体库素材,仍需录制中截图。" : "尚未发现可验收素材。"
            ),
            Item(
                id: "capture-stop",
                title: "已停止并保存录像",
                evidenceFile: "evidence/screenshots/03-capture-stop.png",
                state: hasAsset ? .manualPending : .missing,
                scriptStatus: .blocked,
                operatorAction: "停止录制后,截取素材出现在媒体工作台素材库的画面。",
                acceptance: "素材标题和时长与本次录制一致。",
                detail: hasAsset ? "App 已发现素材入库信号,脚本仍需要截图文件。" : "请先完成一次真机录制并保存。"
            ),
            Item(
                id: "live-relay-ingest",
                title: "已获取直播中继地址",
                evidenceFile: "evidence/screenshots/04-live-relay-ingest.png",
                state: .missing,
                scriptStatus: .blocked,
                operatorAction: "登录后点击获取中继地址并填入,截取已取到或已填入状态。",
                acceptance: "状态文案为已取到或已填入,不是登录提示或失败文案。",
                detail: "此项依赖真机登录和服务器中继状态,App 摘要不代替截图。"
            ),
            Item(
                id: "upload-visible",
                title: "素材在 App 内显示已上传",
                evidenceFile: "evidence/screenshots/05-upload-visible.png",
                state: uploadItem?.status == .ready || uploadItem?.status == .warning ? .manualPending : .missing,
                scriptStatus: .blocked,
                operatorAction: "在上传同步中心截取该素材上传完成状态。",
                acceptance: "必须是真实上传完成并能看到云端 remoteVideoId;演示上传不算。",
                detail: uploadItem?.detail ?? "尚未发现上传状态。"
            ),
            Item(
                id: "admin-visible",
                title: "素材在后台真实可见",
                evidenceFile: "evidence/screenshots/06-admin-visible.png",
                state: .missing,
                scriptStatus: .blocked,
                operatorAction: "打开后台媒体控制台或录像管理,截取同一素材所在行。",
                acceptance: "后台行的云端视频 id 与 App 摘要里的 remoteVideoId 互相印证。",
                detail: "App 端无法证明后台页面可见,必须补充后台截图。"
            ),
            Item(
                id: "field-release-qa-summary",
                title: "现场 QA 文字摘要",
                evidenceFile: "evidence/field-release-qa-summary.txt",
                state: .readyToExport,
                scriptStatus: .manual,
                operatorAction: "点击复制本摘要,保存为 evidence/field-release-qa-summary.txt。",
                acceptance: "摘要内容与 6 张截图一致;含 remoteVideoId 时要与后台截图对上。",
                detail: "此文本可由 App 直接导出,但仍需要人工复核。"
            ),
        ]
    }

    private static func redact(_ raw: String) -> String {
        var text = raw
        let patterns = [
            #"Bearer\s+[A-Za-z0-9._\-]+"#,
            #"sk-[A-Za-z0-9._\-]+"#,
            #"(?i)(secret|password|api[_-]?key|token|signature|sign)=([^\s&]+)"#,
            #"(?i)signedUrl=https?://[^\s]+"#,
        ]
        for pattern in patterns {
            text = text.replacingOccurrences(of: pattern, with: "<redacted>", options: .regularExpression)
        }
        return text
    }
}

// MARK: - 实时事件总线(需求第十五节,事件名固定)

struct MediaRealtimeEvent: Identifiable, Codable, Hashable, Sendable {
    enum EventType: String, Codable, Sendable {
        case recordingSessionUpdated = "recording.session.updated"
        case recordingSaved = "recording.saved"
        case uploadProgress = "upload.progress"
        case uploadCompleted = "upload.completed"
        case uploadFailed = "upload.failed"
        case aiJobProgress = "ai.job.progress"
        case aiJobCompleted = "ai.job.completed"
        case aiJobFailed = "ai.job.failed"
        case exportProgress = "export.progress"
        case exportCompleted = "export.completed"
        case exportFailed = "export.failed"
        case exportCancelled = "export.cancelled"
        case mediaAssetUpdated = "media.asset.updated"
        case mediaAssetDeleted = "media.asset.deleted"
        case timelineUpdated = "timeline.updated"
    }
    let id: UUID
    var type: EventType
    var subjectID: String
    var progress: Double?
    var message: String?
    var at: Date
}

/// 只保留需要用户回看的媒体终态，不把普通进度和短暂提示塞进通知中心。
struct MediaNotification: Identifiable, Codable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        case aiCompleted
        case aiFailed
        case uploadCompleted
        case uploadFailed
    }

    enum Destination: Codable, Hashable, Sendable {
        case aiJobs
        case sync
        case asset(UUID)
    }

    let id: UUID
    var eventKey: String
    var kind: Kind
    var title: String
    var detail: String
    var destination: Destination
    var isRead: Bool
    var createdAt: Date

    static func resolve(
        event: MediaRealtimeEvent,
        jobs: [AIJob],
        uploads: [UploadTask],
        assets: [RecordingAsset]
    ) -> MediaNotification? {
        let key = "\(event.type.rawValue):\(event.subjectID)"

        switch event.type {
        case .aiJobCompleted, .aiJobFailed:
            guard
                let jobID = UUID(uuidString: event.subjectID),
                let job = jobs.first(where: { $0.id == jobID })
            else { return nil }
            let asset = job.assetID.flatMap { id in assets.first(where: { $0.id == id }) }
            let assetTitle = asset?.title ?? "关联录像"

            if event.type == .aiJobCompleted {
                return MediaNotification(
                    id: UUID(),
                    eventKey: key,
                    kind: .aiCompleted,
                    title: "\(job.type.label)已完成",
                    detail: job.resultSummary ?? "\(assetTitle) 的处理结果已写入 Replay。",
                    destination: asset.map { .asset($0.id) } ?? .aiJobs,
                    isRead: false,
                    createdAt: event.at
                )
            }

            return MediaNotification(
                id: UUID(),
                eventKey: key,
                kind: .aiFailed,
                title: "\(job.type.label)失败",
                detail: "\(assetTitle) · \(job.error?.message ?? event.message ?? "任务执行失败")",
                destination: .aiJobs,
                isRead: false,
                createdAt: event.at
            )

        case .uploadCompleted, .uploadFailed:
            guard
                let uploadID = UUID(uuidString: event.subjectID),
                let upload = uploads.first(where: { $0.id == uploadID }),
                let asset = assets.first(where: { $0.id == upload.assetID })
            else { return nil }

            if event.type == .uploadCompleted {
                return MediaNotification(
                    id: UUID(),
                    eventKey: key,
                    kind: .uploadCompleted,
                    title: "录像已同步",
                    detail: "\(asset.title) 已安全同步到云端。",
                    destination: .asset(asset.id),
                    isRead: false,
                    createdAt: event.at
                )
            }

            return MediaNotification(
                id: UUID(),
                eventKey: key,
                kind: .uploadFailed,
                title: "录像同步失败",
                detail: "\(asset.title) · \(upload.error?.message ?? event.message ?? "上传失败")",
                destination: .sync,
                isRead: false,
                createdAt: event.at
            )

        default:
            return nil
        }
    }
}
