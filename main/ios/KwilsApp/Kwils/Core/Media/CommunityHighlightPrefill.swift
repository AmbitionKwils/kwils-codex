import Foundation

// ============================================================================
// M5 社区高光帖预填链路 — 纯逻辑预填模型与只读会话加载器
// ----------------------------------------------------------------------------
// 职责边界：
// 1. 只读消费真实记分事件（`SessionAnalysis.events` 中的 `SessionEvent.scoreChanged`，
//    经 `BWFScoreTimelineProjector` 消解 `point_undone` 撤销事件）与真实会话/剪辑字段，
//    生成社区发布表单所需的：比分文案、局分、回合时长、标签建议、标题与场馆地点。
// 2. 严格区分「空数据 / 未记分」「已完赛」「未完赛」三态：未记分绝不伪造 0-0 或假比分；
//    未完赛诚实标注「未完赛」，绝不冒充整场完赛胜负。
// 3. 严格执行 AI 诚实门禁（总指令 3.1 / 5.4）：击球类型（杀球、吊球、高远、平抽、
//    放网、挑球、网前扑球等）在端云模型未达标验证（`isBenchmarkVerified == false`）前，
//    一律不自动填入、不从 `smashCandidate` 候选事件或标题字符串猜测冒充。
// ============================================================================

// MARK: - 完赛状态与局分值类型

/// 预填模型识别出的记分比赛状态。
enum CommunityPrefillMatchCompletionState: Equatable, Sendable {
    /// 无有效记分数据（含空输入、演示数据、仅 0-0 开局占位、或全部加分均已撤销）。
    case unscored
    /// 整场已按 BWF 规则完赛（`match_phase == "match_completed"`）。
    case completed(winner: MatchSide?)
    /// 存在真实有效比分，但尚未达到整场完赛条件（局内进行中、局中暂停、局间休息或仅存历史比分串）。
    case unfinished

    var hasScore: Bool {
        if case .unscored = self {
            return false
        }
        return true
    }

    var isCompleted: Bool {
        if case .completed = self {
            return true
        }
        return false
    }

    var statusLabel: String? {
        switch self {
        case .unscored:
            return nil
        case .completed:
            return "已完赛"
        case .unfinished:
            return "未完赛"
        }
    }
}

/// 单局比分摘要。
struct CommunityPrefillGameScore: Identifiable, Equatable, Sendable {
    let gameNumber: Int
    let score: BWFGameScore
    let isGameCompleted: Bool

    var id: Int { gameNumber }

    var formattedScore: String {
        score.formatted
    }

    var labeledText: String {
        "第 \(gameNumber) 局 \(score.formatted)"
    }
}

/// 高光片段所在时刻/区间的回合比分上下文。
struct CommunityPrefillClipScoreContext: Equatable, Sendable {
    let gameNumber: Int
    let startScore: BWFGameScore?
    let endScore: BWFGameScore
    let gamesWon: BWFGameScore
    let pointCountInClip: Int
    let criticalLabels: [String]

    var scoreOverlay: ScoreOverlay {
        endScore.scoreOverlay
    }

    var scoreProgressionText: String {
        if pointCountInClip > 1, let startScore, startScore != endScore {
            return "第 \(gameNumber) 局 \(startScore.formatted) → \(endScore.formatted)"
        }
        return "第 \(gameNumber) 局 \(endScore.formatted)"
    }

    var formattedText: String {
        guard !criticalLabels.isEmpty else {
            return scoreProgressionText
        }
        return "\(scoreProgressionText)（\(criticalLabels.joined(separator: " · "))）"
    }
}

// MARK: - 回合时长与片段时长来源

/// 时长字段的真实数据来源。
enum CommunityPrefillDurationSource: String, Codable, Equatable, Sendable {
    /// 来自 `SessionEvent.rallyStarted` / `SessionEvent.rallyEnded` 对齐区间。
    case rallyEvent = "rally_event"
    /// 来自 `RecordingAsset.segments` 回合区间片段。
    case mediaSegment = "media_segment"
    /// 无回合切分数据时，回退为高光剪辑区间时长（文案诚实标注“片段时长”，不冒充“回合时长”）。
    case highlightClip = "highlight_clip"
}

// MARK: - 击球类型 AI 达标门禁与标签来源

/// 羽毛球标准击球技术类别（仅在 AI 模型达总指令 3.1 指标并显式标记 `isBenchmarkVerified == true` 后才允许自动建议）。
enum BadmintonVerifiedStrokeKind: String, Codable, CaseIterable, Hashable, Sendable {
    case smash
    case dropShot = "drop_shot"
    case clear
    case drive
    case netShot = "net_shot"
    case lift
    case netKill = "net_kill"
    case defense
    case serve

    var tagLabel: String {
        switch self {
        case .smash:
            return "杀球"
        case .dropShot:
            return "吊球"
        case .clear:
            return "高远球"
        case .drive:
            return "平抽挡"
        case .netShot:
            return "放网"
        case .lift:
            return "挑球"
        case .netKill:
            return "网前扑球"
        case .defense:
            return "接杀防守"
        case .serve:
            return "发球"
        }
    }
}

/// 经过评测集验证的击球分类证据契约。
///
/// 在端侧/云端击球分类模型通过真实球场测试集评测前，`isBenchmarkVerified` 必须保持 `false`；
/// 预填构建器会拒绝一切 `isBenchmarkVerified == false` 或低于置信度阈值的证据。
struct VerifiedStrokeTagEvidence: Equatable, Sendable {
    static let minimumVerifiedConfidence: Double = 0.80

    let stroke: BadmintonVerifiedStrokeKind
    let confidence: Double
    let modelVersion: String
    let isBenchmarkVerified: Bool

    var isEligibleForAutoSuggestion: Bool {
        isBenchmarkVerified
            && confidence.isFinite
            && confidence >= Self.minimumVerifiedConfidence
            && !modelVersion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// 击球类型标签的可用性说明（供发布页展示诚实说明）。
enum CommunityPrefillStrokeTagAvailability: Equatable, Sendable {
    case verified(tags: [String])
    case unavailablePendingVerifiedAI(notice: String)

    var noticeText: String? {
        switch self {
        case .verified:
            return nil
        case .unavailablePendingVerifiedAI(let notice):
            return notice
        }
    }
}

/// 每条标签建议的可审计真实来源。
enum CommunityPrefillTagSource: String, Codable, Equatable, Sendable {
    case contentType = "content_type"
    case discipline
    case criticalScore = "critical_score"
    case matchStage = "match_stage"
    case captureMode = "capture_mode"
    case rallyDuration = "rally_duration"
    case scoringPreset = "scoring_preset"
    case verifiedStrokeAI = "verified_stroke_ai"
    case sport
}

struct CommunityPrefillTagSuggestion: Identifiable, Equatable, Sendable {
    let tag: String
    let source: CommunityPrefillTagSource
    let isAutoSelected: Bool

    var id: String { tag }
}

// MARK: - 剪辑时间窗与预填输入 / 输出模型

/// 经过安全边界校验的剪辑时间区间（单位：`SessionTime` 秒）。
struct CommunityPrefillClipWindow: Equatable, Sendable {
    let startSeconds: TimeInterval
    let endSeconds: TimeInterval

    var durationSeconds: TimeInterval {
        max(0, endSeconds - startSeconds)
    }

    init?(start: TimeInterval, end: TimeInterval) {
        guard start.isFinite, end.isFinite else { return nil }
        let clampedStart = max(0, start)
        guard end > clampedStart else { return nil }
        self.startSeconds = clampedStart
        self.endSeconds = end
    }

    init?(range: ClosedRange<TimeInterval>?) {
        guard let range else { return nil }
        self.init(start: range.lowerBound, end: range.upperBound)
    }
}

/// 纯逻辑预填构建输入（无文件 I/O、无全局状态）。
struct CommunityHighlightPrefillInput: Equatable, Sendable {
    var assetTitle: String
    var clipTitle: String?
    var courtName: String?
    var recordingSource: RecordingSource?
    var captureMode: RecordingCaptureMode?
    var isHighlight: Bool
    var clipWindow: CommunityPrefillClipWindow?
    var assetDuration: TimeInterval?
    var segments: [MediaSegment]
    var analysis: SessionAnalysis?
    var legacyScoreline: String?
    var explicitOverlayScore: ScoreOverlay?
    var explicitVenue: String?
    var verifiedStrokes: [VerifiedStrokeTagEvidence]

    init(
        assetTitle: String = "",
        clipTitle: String? = nil,
        courtName: String? = nil,
        recordingSource: RecordingSource? = nil,
        captureMode: RecordingCaptureMode? = nil,
        isHighlight: Bool = false,
        clipWindow: CommunityPrefillClipWindow? = nil,
        assetDuration: TimeInterval? = nil,
        segments: [MediaSegment] = [],
        analysis: SessionAnalysis? = nil,
        legacyScoreline: String? = nil,
        explicitOverlayScore: ScoreOverlay? = nil,
        explicitVenue: String? = nil,
        verifiedStrokes: [VerifiedStrokeTagEvidence] = []
    ) {
        self.assetTitle = assetTitle
        self.clipTitle = clipTitle
        self.courtName = courtName
        self.recordingSource = recordingSource
        self.captureMode = captureMode
        self.isHighlight = isHighlight
        self.clipWindow = clipWindow
        self.assetDuration = assetDuration
        self.segments = segments
        self.analysis = analysis
        self.legacyScoreline = legacyScoreline
        self.explicitOverlayScore = explicitOverlayScore
        self.explicitVenue = explicitVenue
        self.verifiedStrokes = verifiedStrokes
    }

    init(
        assetTitle: String = "",
        clipTitle: String? = nil,
        courtName: String? = nil,
        recordingSource: RecordingSource? = nil,
        captureMode: RecordingCaptureMode? = nil,
        isHighlight: Bool = false,
        clipRange: ClosedRange<TimeInterval>?,
        assetDuration: TimeInterval? = nil,
        segments: [MediaSegment] = [],
        analysis: SessionAnalysis? = nil,
        legacyScoreline: String? = nil,
        explicitOverlayScore: ScoreOverlay? = nil,
        explicitVenue: String? = nil,
        verifiedStrokes: [VerifiedStrokeTagEvidence] = []
    ) {
        self.init(
            assetTitle: assetTitle,
            clipTitle: clipTitle,
            courtName: courtName,
            recordingSource: recordingSource,
            captureMode: captureMode,
            isHighlight: isHighlight,
            clipWindow: CommunityPrefillClipWindow(range: clipRange),
            assetDuration: assetDuration,
            segments: segments,
            analysis: analysis,
            legacyScoreline: legacyScoreline,
            explicitOverlayScore: explicitOverlayScore,
            explicitVenue: explicitVenue,
            verifiedStrokes: verifiedStrokes
        )
    }

    /// 从真实 `RecordingAsset`、可选 `SessionAnalysis` 与 `EditProject` 组装输入。
    static func from(
        asset: RecordingAsset,
        analysis: SessionAnalysis? = nil,
        project: EditProject? = nil,
        recordingSource: RecordingSource? = nil,
        legacyScoreline: String? = nil
    ) -> CommunityHighlightPrefillInput {
        let videoClips = project?.timeline.tracks.first(where: { $0.kind == .video })?.clips ?? []
        let resolvedWindow: CommunityPrefillClipWindow? = {
            guard !videoClips.isEmpty,
                  let minStart = videoClips.map(\.sourceIn).min(),
                  let maxEnd = videoClips.map(\.sourceOut).max() else {
                return nil
            }
            return CommunityPrefillClipWindow(start: minStart, end: maxEnd)
        }()

        let isHighlightPost = (project?.sourceHighlightId != nil)
            || (asset.captureMode == .highlight)

        return CommunityHighlightPrefillInput(
            assetTitle: asset.title,
            clipTitle: project?.timeline.name,
            courtName: asset.courtName,
            recordingSource: recordingSource,
            captureMode: asset.captureMode,
            isHighlight: isHighlightPost,
            clipWindow: resolvedWindow,
            assetDuration: asset.duration,
            segments: asset.segments,
            analysis: analysis,
            legacyScoreline: legacyScoreline,
            explicitOverlayScore: project?.scoreOverlay?.score,
            explicitVenue: project?.scoreOverlay?.venue
        )
    }
}

/// 纯逻辑预填结果（可直接转换为 `CommunityComposerDraftForm` 或非破坏式补全现有草稿）。
struct CommunityHighlightPrefill: Equatable, Sendable {
    let suggestedType: CommunityContentType
    let suggestedTitle: String
    let suggestedLocation: String?

    let matchStatus: CommunityPrefillMatchCompletionState
    let discipline: BadmintonDiscipline?
    let scoringPreset: BWFScoringPreset?
    let gamesWon: BWFGameScore?
    let gameScores: [CommunityPrefillGameScore]
    let gameScoresText: String?
    let clipScore: CommunityPrefillClipScoreContext?
    let scoreSummaryText: String?
    let matchOverlayScore: ScoreOverlay?

    let rallyDurationSeconds: TimeInterval?
    let rallyCountInClip: Int
    let totalSessionRallyCount: Int?
    let clipDurationSeconds: TimeInterval?
    let durationSource: CommunityPrefillDurationSource?
    let durationSummaryText: String?

    let tagSuggestions: [CommunityPrefillTagSuggestion]
    let strokeTagAvailability: CommunityPrefillStrokeTagAvailability
    let captionBody: String

    var autoSelectedTags: [String] {
        tagSuggestions.filter(\.isAutoSelected).map(\.tag)
    }

    var suggestedTags: [String] {
        tagSuggestions.map(\.tag)
    }

    var hasPrefilledContext: Bool {
        matchStatus.hasScore || durationSummaryText != nil || !autoSelectedTags.isEmpty
    }

    /// 生成供 `ReferenceCommunityPublishFlow` 直接消费的发布草稿表单（默认 `status` 为草稿，绝不假装已发布）。
    func makeDraftForm(
        type: CommunityContentType? = nil,
        videoPath: String? = nil,
        imagePaths: [String] = [],
        uploadedImageMedia: [PostMedia] = [],
        visibility: PostVisibility = .private,
        mediaReference: CommunityMediaReference? = nil
    ) -> CommunityComposerDraftForm {
        CommunityComposerDraftForm(
            type: type ?? suggestedType,
            title: suggestedTitle,
            body: captionBody,
            tags: autoSelectedTags,
            location: suggestedLocation,
            videoPath: videoPath ?? mediaReference?.localPath,
            imagePaths: imagePaths,
            uploadedImageMedia: uploadedImageMedia,
            visibility: visibility,
            mediaReference: mediaReference
        )
    }

    /// 非破坏式合并：仅填充用户尚未填写的空白字段，绝不覆盖用户已手工编辑的标题、正文、标签或地点。
    func applyingIfEmpty(to form: CommunityComposerDraftForm) -> CommunityComposerDraftForm {
        var merged = form
        if merged.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !suggestedTitle.isEmpty {
            merged.title = suggestedTitle
        }
        if merged.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !captionBody.isEmpty {
            merged.body = captionBody
        }
        if merged.tags.isEmpty, !autoSelectedTags.isEmpty {
            merged.tags = autoSelectedTags
        }
        let cleanedLocation = CommunityHighlightPrefillBuilder.sanitizeLocation(merged.location)
        if cleanedLocation == nil {
            merged.location = suggestedLocation
        } else {
            merged.location = cleanedLocation
        }
        return merged
    }
}

// MARK: - 纯逻辑预填构建器

enum CommunityHighlightPrefillBuilder {
    static let longRallyThresholdSeconds: TimeInterval = 15.0
    static let postClipScoreTapGraceSeconds: TimeInterval = 4.0
    static let maxAutoSelectedTagCount = 5
    static let defaultStrokePendingNotice = "击球类型识别（如杀球、吊球、放网）当前为测试版，未自动填入，可按实际球路手动添加。"

    private static let placeholderLocations: Set<String> = [
        "未命名球场",
        "本地导入",
        "未知球场",
        "未填写",
        "暂无",
        "--",
        "—"
    ]

    private static let placeholderScorelines: Set<String> = [
        "待复盘",
        "待补充",
        "专项",
        "暂无",
        "未记分",
        "--",
        "—",
        "0-0"
    ]

    private static let genericClipTitles: Set<String> = [
        "高光",
        "高光片段",
        "精彩片段",
        "精彩标记",
        "标记",
        "回放片段",
        "片段"
    ]

    static func sanitizeLocation(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              !placeholderLocations.contains(trimmed) else {
            return nil
        }
        return trimmed
    }

    static func sanitizeScoreline(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              !placeholderScorelines.contains(trimmed) else {
            return nil
        }
        return trimmed
    }

    static func formatDurationChinese(_ seconds: TimeInterval) -> String? {
        guard seconds.isFinite, seconds > 0 else { return nil }
        let rounded = max(1, Int(seconds.rounded()))
        if rounded < 60 {
            return "\(rounded) 秒"
        }
        let minutes = rounded / 60
        let remainder = rounded % 60
        if remainder == 0 {
            return "\(minutes) 分钟"
        }
        return "\(minutes) 分 \(remainder) 秒"
    }

    static func build(_ input: CommunityHighlightPrefillInput) -> CommunityHighlightPrefill {
        // 演示素材严格隔离：绝不把 `.demo` 种子比分、标题或标签当成真实记分预填。
        if input.recordingSource == .demo {
            return buildEmptyDemoSafeResult(for: input)
        }

        let suggestedType: CommunityContentType = resolveContentType(for: input)
        let resolvedLocation = sanitizeLocation(input.explicitVenue) ?? sanitizeLocation(input.courtName)

        let scoreResolution = resolveScoreContext(for: input)
        let durationResolution = resolveDurationContext(for: input, scoredRallyCount: scoreResolution.scoredPointCount)
        let strokeResolution = resolveVerifiedStrokeTags(from: input.verifiedStrokes)

        let tagSuggestions = buildTagSuggestions(
            input: input,
            suggestedType: suggestedType,
            score: scoreResolution,
            duration: durationResolution,
            verifiedStrokeTags: strokeResolution.tags
        )

        let suggestedTitle = resolveSuggestedTitle(
            input: input,
            score: scoreResolution
        )

        let captionLines = [
            scoreResolution.scoreSummaryText,
            durationResolution.durationSummaryText
        ].compactMap { $0 }.filter { !$0.isEmpty }

        return CommunityHighlightPrefill(
            suggestedType: suggestedType,
            suggestedTitle: suggestedTitle,
            suggestedLocation: resolvedLocation,
            matchStatus: scoreResolution.matchStatus,
            discipline: scoreResolution.discipline,
            scoringPreset: scoreResolution.scoringPreset,
            gamesWon: scoreResolution.gamesWon,
            gameScores: scoreResolution.gameScores,
            gameScoresText: scoreResolution.gameScoresText,
            clipScore: scoreResolution.clipScore,
            scoreSummaryText: scoreResolution.scoreSummaryText,
            matchOverlayScore: input.explicitOverlayScore ?? scoreResolution.matchOverlayScore,
            rallyDurationSeconds: durationResolution.rallyDurationSeconds,
            rallyCountInClip: durationResolution.rallyCountInClip,
            totalSessionRallyCount: durationResolution.totalSessionRallyCount,
            clipDurationSeconds: durationResolution.clipDurationSeconds,
            durationSource: durationResolution.durationSource,
            durationSummaryText: durationResolution.durationSummaryText,
            tagSuggestions: tagSuggestions,
            strokeTagAvailability: strokeResolution.availability,
            captionBody: captionLines.joined(separator: "\n")
        )
    }

    // MARK: - Private Score Resolution

    private struct ScoreResolution {
        let matchStatus: CommunityPrefillMatchCompletionState
        let discipline: BadmintonDiscipline?
        let scoringPreset: BWFScoringPreset?
        let gamesWon: BWFGameScore?
        let gameScores: [CommunityPrefillGameScore]
        let gameScoresText: String?
        let clipScore: CommunityPrefillClipScoreContext?
        let scoreSummaryText: String?
        let matchOverlayScore: ScoreOverlay?
        let scoredPointCount: Int
        let isDecidingGameClip: Bool
    }

    private static func resolveScoreContext(for input: CommunityHighlightPrefillInput) -> ScoreResolution {
        let allEvents = input.analysis?.events ?? []
        let hasRawScoreEvents = allEvents.contains { $0.type == .scoreChanged }
        let effectiveEvents = BWFScoreTimelineProjector.effectiveScoreEvents(
            from: allEvents,
            collapseUndonePoints: true
        )
        let matchSegments = splitActiveMatchSegments(from: effectiveEvents)

        if let selectedSegment = selectMatchSegment(from: matchSegments, for: input.clipWindow) {
            return resolveStructuredSegmentScore(
                segment: selectedSegment,
                allSessionEvents: allEvents,
                clipWindow: input.clipWindow
            )
        }

        // 若原始时间轴曾有 `.scoreChanged` 但已全部通过 `point_undone` 撤销回零，绝不回退旧比分串。
        if !hasRawScoreEvents,
           let fallbackScoreline = sanitizeScoreline(input.analysis?.summary.scoreline)
            ?? sanitizeScoreline(input.legacyScoreline) {
            return ScoreResolution(
                matchStatus: .unfinished,
                discipline: nil,
                scoringPreset: nil,
                gamesWon: nil,
                gameScores: [],
                gameScoresText: fallbackScoreline,
                clipScore: nil,
                scoreSummaryText: "当前局分：\(fallbackScoreline)（未完赛）",
                matchOverlayScore: nil,
                scoredPointCount: 0,
                isDecidingGameClip: false
            )
        }

        return ScoreResolution(
            matchStatus: .unscored,
            discipline: nil,
            scoringPreset: nil,
            gamesWon: nil,
            gameScores: [],
            gameScoresText: nil,
            clipScore: nil,
            scoreSummaryText: nil,
            matchOverlayScore: nil,
            scoredPointCount: 0,
            isDecidingGameClip: false
        )
    }

    private static func resolveStructuredSegmentScore(
        segment: [BWFParsedScoreEvent],
        allSessionEvents: [SessionEvent],
        clipWindow: CommunityPrefillClipWindow?
    ) -> ScoreResolution {
        guard let lastEvent = segment.last else {
            return ScoreResolution(
                matchStatus: .unscored,
                discipline: nil,
                scoringPreset: nil,
                gamesWon: nil,
                gameScores: [],
                gameScoresText: nil,
                clipScore: nil,
                scoreSummaryText: nil,
                matchOverlayScore: nil,
                scoredPointCount: 0,
                isDecidingGameClip: false
            )
        }

        let segmentEventIDs = Set(segment.map(\.eventId))
        let rawSegmentScoreEvents = allSessionEvents.filter { event in
            event.type == .scoreChanged && segmentEventIDs.contains(event.eventId)
        }

        let discipline = extractDiscipline(from: rawSegmentScoreEvents)
        let scoringPreset = extractScoringPreset(from: rawSegmentScoreEvents)
        let resolvedGamesWon = resolveGamesWon(for: lastEvent)

        let matchStatus: CommunityPrefillMatchCompletionState
        if lastEvent.matchPhase == "match_completed" {
            let winner = resolveMatchWinner(for: lastEvent, resolvedGames: resolvedGamesWon)
            matchStatus = .completed(winner: winner)
        } else {
            matchStatus = .unfinished
        }

        let gameScores = reconstructGameScores(
            from: segment,
            scoringPreset: scoringPreset,
            isMatchCompleted: matchStatus.isCompleted
        )
        let gameScoresText = gameScores.isEmpty
            ? nil
            : gameScores.map(\.formattedScore).joined(separator: " / ")

        let segmentTimeline = ReplayScoreTimelineBuilder.build(from: rawSegmentScoreEvents)
        let clipScore = resolveClipScore(
            clipWindow: clipWindow,
            segmentTimeline: segmentTimeline,
            allSessionEvents: allSessionEvents,
            segmentEventIDs: segmentEventIDs
        )

        let scoredPointCount = segment.reduce(0) { count, item in
            if case .pointScored = item.action {
                return count + 1
            }
            return count
        }

        let isDecidingGameClip: Bool = {
            if let clipScore {
                return clipScore.gameNumber >= 3
                    || (clipScore.gamesWon.home >= 1 && clipScore.gamesWon.away >= 1 && !matchStatus.isCompleted)
                    || (clipScore.gameNumber >= 2 && resolvedGamesWon.home >= 1 && resolvedGamesWon.away >= 1)
            }
            return gameScores.count >= 3
        }()

        let scoreSummaryText = composeScoreSummaryText(
            matchStatus: matchStatus,
            gamesWon: resolvedGamesWon,
            gameScores: gameScores,
            gameScoresText: gameScoresText,
            clipScore: clipScore
        )

        let overlayScore = clipScore?.scoreOverlay
            ?? gameScores.last?.score.scoreOverlay

        return ScoreResolution(
            matchStatus: matchStatus,
            discipline: discipline,
            scoringPreset: scoringPreset,
            gamesWon: resolvedGamesWon,
            gameScores: gameScores,
            gameScoresText: gameScoresText,
            clipScore: clipScore,
            scoreSummaryText: scoreSummaryText,
            matchOverlayScore: overlayScore,
            scoredPointCount: scoredPointCount,
            isDecidingGameClip: isDecidingGameClip
        )
    }

    private static func composeScoreSummaryText(
        matchStatus: CommunityPrefillMatchCompletionState,
        gamesWon: BWFGameScore,
        gameScores: [CommunityPrefillGameScore],
        gameScoresText: String?,
        clipScore: CommunityPrefillClipScoreContext?
    ) -> String? {
        guard matchStatus.hasScore, let gameScoresText else {
            return nil
        }

        var lines: [String] = []
        if let clipScore {
            lines.append("本球比分：\(clipScore.formattedText)")
        }

        switch matchStatus {
        case .unscored:
            return nil
        case .completed:
            let totalGamesPlayed = gamesWon.home + gamesWon.away
            if totalGamesPlayed > 1 || gameScores.count > 1 {
                let prefix = clipScore == nil ? "比赛比分" : "整场局分"
                lines.append("\(prefix)：总比分 \(gamesWon.formatted)（\(gameScoresText) · 已完赛）")
            } else {
                let prefix = clipScore == nil ? "比赛比分" : "整场局分"
                lines.append("\(prefix)：\(gameScoresText)（已完赛）")
            }
        case .unfinished:
            if (gamesWon.home + gamesWon.away) > 0 || gameScores.count > 1 {
                lines.append("当前局分：\(gameScoresText)（大局 \(gamesWon.formatted) · 未完赛）")
            } else if let onlyGame = gameScores.first {
                // 若片段比分已包含相同的单局比分且无关键分附加信息，避免机械重复同一串数字。
                if let clipScore,
                   clipScore.pointCountInClip <= 1,
                   clipScore.criticalLabels.isEmpty,
                   clipScore.gameNumber == onlyGame.gameNumber,
                   clipScore.endScore == onlyGame.score {
                    lines = ["当前比分：\(onlyGame.labeledText)（未完赛）"]
                } else {
                    lines.append("当前局分：\(onlyGame.labeledText)（未完赛）")
                }
            } else {
                lines.append("当前局分：\(gameScoresText)（未完赛）")
            }
        }

        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private static func resolveClipScore(
        clipWindow: CommunityPrefillClipWindow?,
        segmentTimeline: ReplayScoreTimeline,
        allSessionEvents: [SessionEvent],
        segmentEventIDs: Set<UUID>
    ) -> CommunityPrefillClipScoreContext? {
        guard let clipWindow else { return nil }
        let pointItems = segmentTimeline.items.filter { !$0.isGameStartMarker }
        guard !pointItems.isEmpty else { return nil }

        let tolerance: TimeInterval = 0.05
        let directMatches = pointItems.filter { item in
            item.timestampSeconds >= clipWindow.startSeconds - tolerance
                && item.timestampSeconds <= clipWindow.endSeconds + tolerance
        }

        if !directMatches.isEmpty {
            return makeClipScoreContext(matchedPoints: directMatches, allPointItems: pointItems)
        }

        // 回合结束与场边点按加分常有 1~3 秒延迟：优先检查与片段重叠的对齐回合是否绑定了该记分事件。
        let alignedRallies = BWFScoreTimelineProjector.alignRalliesWithScores(in: allSessionEvents)
        let overlappingRallyScoreIDs = alignedRallies.compactMap { rally -> UUID? in
            let overlapStart = max(rally.startTime.seconds, clipWindow.startSeconds)
            let overlapEnd = min(rally.endTime.seconds, clipWindow.endSeconds)
            guard overlapEnd > overlapStart,
                  let scoreID = rally.scoreEventId,
                  segmentEventIDs.contains(scoreID) else {
                return nil
            }
            return scoreID
        }
        if !overlappingRallyScoreIDs.isEmpty {
            let idSet = Set(overlappingRallyScoreIDs)
            let rallyMatchedPoints = pointItems.filter { idSet.contains($0.id) }
            if !rallyMatchedPoints.isEmpty {
                return makeClipScoreContext(matchedPoints: rallyMatchedPoints, allPointItems: pointItems)
            }
        }

        // 无回合切分事件时，检查片段结束后短窗口内（且在下一回合开始前）的紧邻加分事件。
        let nextRallyStartAfterClip = allSessionEvents
            .filter { $0.type == .rallyStarted && $0.timestamp.seconds > clipWindow.endSeconds }
            .map { $0.timestamp.seconds }
            .min()
        let graceUpperBound = min(
            clipWindow.endSeconds + postClipScoreTapGraceSeconds,
            nextRallyStartAfterClip ?? (clipWindow.endSeconds + postClipScoreTapGraceSeconds)
        )
        if let postClipTap = pointItems.first(where: {
            $0.timestampSeconds > clipWindow.endSeconds + tolerance
                && $0.timestampSeconds <= graceUpperBound
        }) {
            return makeClipScoreContext(matchedPoints: [postClipTap], allPointItems: pointItems)
        }

        // 回退至片段结束时刻场上的生效比分。
        if let active = pointItems.last(where: { $0.timestampSeconds <= clipWindow.endSeconds + tolerance }) {
            return makeClipScoreContext(matchedPoints: [active], allPointItems: pointItems)
        }

        return nil
    }

    private static func makeClipScoreContext(
        matchedPoints: [ReplayScoreEventItem],
        allPointItems: [ReplayScoreEventItem]
    ) -> CommunityPrefillClipScoreContext? {
        guard let firstPoint = matchedPoints.first,
              let lastPoint = matchedPoints.last else {
            return nil
        }

        let sameGameMatches = matchedPoints.filter { $0.gameNumber == lastPoint.gameNumber }
        let anchorFirst = sameGameMatches.first ?? lastPoint
        let startScore: BWFGameScore? = {
            guard sameGameMatches.count > 1 else { return nil }
            if let anchorIndex = allPointItems.firstIndex(where: { $0.id == anchorFirst.id }),
               anchorIndex > 0 {
                let preceding = allPointItems[anchorIndex - 1]
                if preceding.gameNumber == lastPoint.gameNumber {
                    return preceding.score
                }
            }
            if let side = anchorFirst.scoringSide {
                switch side {
                case .home:
                    return BWFGameScore(home: max(0, anchorFirst.score.home - 1), away: anchorFirst.score.away)
                case .away:
                    return BWFGameScore(home: anchorFirst.score.home, away: max(0, anchorFirst.score.away - 1))
                }
            }
            return .zero
        }()

        var seenLabels = Set<String>()
        var labels: [String] = []
        for item in sameGameMatches {
            for tag in item.criticalTags where seenLabels.insert(tag.label).inserted {
                labels.append(tag.label)
            }
        }
        // 若多球连得片段中同时包含“连得 3 分”与“连得 4 分”，只保留最高连得文案。
        if sameGameMatches.count > 1 {
            let runTags = sameGameMatches.flatMap(\.criticalTags).filter { $0.kind == .scoringRun }
            if let longestRunLabel = runTags.last?.label {
                labels.removeAll { label in
                    label.hasPrefix("连得 ") && label != longestRunLabel
                }
            }
        }

        _ = firstPoint
        return CommunityPrefillClipScoreContext(
            gameNumber: lastPoint.gameNumber,
            startScore: startScore,
            endScore: lastPoint.score,
            gamesWon: lastPoint.gamesWon,
            pointCountInClip: sameGameMatches.count,
            criticalLabels: labels
        )
    }

    private static func splitActiveMatchSegments(
        from effectiveEvents: [BWFParsedScoreEvent]
    ) -> [[BWFParsedScoreEvent]] {
        guard !effectiveEvents.isEmpty else { return [] }

        var segments: [[BWFParsedScoreEvent]] = []
        var current: [BWFParsedScoreEvent] = []

        for event in effectiveEvents {
            if let previous = current.last {
                let endedPreviousMatch = previous.matchPhase == "match_completed"
                let restartedFreshMatch: Bool
                if case .gameStarted(let gameNumber) = event.action,
                   gameNumber == 1,
                   event.gamesWon == .zero,
                   event.score == .zero,
                   hasMatchProgress(current) {
                    restartedFreshMatch = true
                } else {
                    restartedFreshMatch = false
                }

                if endedPreviousMatch || restartedFreshMatch {
                    segments.append(current)
                    current = [event]
                    continue
                }
            }
            current.append(event)
        }

        if !current.isEmpty {
            segments.append(current)
        }

        return segments.filter(hasMatchProgress)
    }

    private static func selectMatchSegment(
        from segments: [[BWFParsedScoreEvent]],
        for clipWindow: CommunityPrefillClipWindow?
    ) -> [BWFParsedScoreEvent]? {
        guard !segments.isEmpty else { return nil }
        guard let clipWindow, segments.count > 1 else {
            return segments.last
        }

        // 1. 优先选择时间范围与高光片段有交集（含片段结束后短延迟加分窗口）的比赛段。
        for segment in segments {
            guard let first = segment.first, let last = segment.last else { continue }
            let segStart = first.timestamp.seconds
            let segEnd = last.timestamp.seconds + postClipScoreTapGraceSeconds
            if min(segEnd, clipWindow.endSeconds) >= max(segStart, clipWindow.startSeconds) {
                return segment
            }
        }

        // 2. 否则选择在片段结束前已开赛的最近一段比赛。
        if let preceding = segments.last(where: { ($0.first?.timestamp.seconds ?? 0) <= clipWindow.endSeconds }) {
            return preceding
        }

        return segments.first
    }

    private static func hasMatchProgress(_ events: [BWFParsedScoreEvent]) -> Bool {
        events.contains { item in
            if case .pointScored = item.action {
                return true
            }
            return item.score != .zero || item.gamesWon != .zero
        }
    }

    private static func reconstructGameScores(
        from segment: [BWFParsedScoreEvent],
        scoringPreset: BWFScoringPreset?,
        isMatchCompleted: Bool
    ) -> [CommunityPrefillGameScore] {
        var gameOrder: [Int] = []
        var latestEventByGame: [Int: BWFParsedScoreEvent] = [:]
        var hasPointInGame: [Int: Bool] = [:]

        for event in segment {
            if latestEventByGame[event.gameNumber] == nil {
                gameOrder.append(event.gameNumber)
            }
            latestEventByGame[event.gameNumber] = event
            if case .pointScored = event.action {
                hasPointInGame[event.gameNumber] = true
            } else if event.score != .zero {
                hasPointInGame[event.gameNumber] = true
            }
        }

        let preset = scoringPreset ?? .points21
        var results: [CommunityPrefillGameScore] = []
        for (idx, gameNumber) in gameOrder.enumerated() {
            guard let lastInGame = latestEventByGame[gameNumber] else { continue }
            let isTrailingZeroPlaceholder = (lastInGame.score == .zero)
                && (hasPointInGame[gameNumber] != true)
                && (gameOrder.count > 1)
                && (idx == gameOrder.count - 1)
            if isTrailingZeroPlaceholder {
                continue
            }
            if lastInGame.score == .zero && hasPointInGame[gameNumber] != true {
                continue
            }

            let hasLaterScoredGame = gameOrder.dropFirst(idx + 1).contains { laterGame in
                hasPointInGame[laterGame] == true
            }
            let wonByRule = preset.gameWinner(
                homeScore: lastInGame.score.home,
                awayScore: lastInGame.score.away
            ) != nil
            let completedByPhase = lastInGame.matchPhase == "between_games"
                || lastInGame.matchPhase == "match_completed"
                || (isMatchCompleted && idx == gameOrder.count - 1)

            results.append(
                CommunityPrefillGameScore(
                    gameNumber: gameNumber,
                    score: lastInGame.score,
                    isGameCompleted: hasLaterScoredGame || completedByPhase || wonByRule
                )
            )
        }
        return results
    }

    private static func resolveGamesWon(for lastEvent: BWFParsedScoreEvent) -> BWFGameScore {
        if lastEvent.gamesWon != .zero {
            return lastEvent.gamesWon
        }
        if lastEvent.matchPhase == "match_completed" || lastEvent.matchPhase == "between_games" {
            if lastEvent.score.home > lastEvent.score.away {
                return BWFGameScore(home: 1, away: 0)
            }
            if lastEvent.score.away > lastEvent.score.home {
                return BWFGameScore(home: 0, away: 1)
            }
        }
        return .zero
    }

    private static func resolveMatchWinner(
        for lastEvent: BWFParsedScoreEvent,
        resolvedGames: BWFGameScore
    ) -> MatchSide? {
        if resolvedGames.home != resolvedGames.away {
            return resolvedGames.home > resolvedGames.away ? .home : .away
        }
        if lastEvent.score.home != lastEvent.score.away {
            return lastEvent.score.home > lastEvent.score.away ? .home : .away
        }
        return nil
    }

    private static func extractDiscipline(from rawScoreEvents: [SessionEvent]) -> BadmintonDiscipline? {
        for event in rawScoreEvents.reversed() {
            if let token = event.metadata[BWFScoreEventMetadataKey.discipline],
               let parsed = BadmintonDiscipline(rawValue: token) {
                return parsed
            }
        }
        return nil
    }

    private static func extractScoringPreset(from rawScoreEvents: [SessionEvent]) -> BWFScoringPreset? {
        for event in rawScoreEvents.reversed() {
            if let token = event.metadata[BWFScoreEventMetadataKey.scoringPreset],
               let rawInt = Int(token),
               let parsed = BWFScoringPreset(rawValue: rawInt) {
                return parsed
            }
        }
        return nil
    }

    // MARK: - Private Rally & Clip Duration Resolution

    private struct RallyWindow {
        let startSeconds: TimeInterval
        let endSeconds: TimeInterval
        let source: CommunityPrefillDurationSource

        var durationSeconds: TimeInterval {
            max(0, endSeconds - startSeconds)
        }
    }

    private struct DurationResolution {
        let rallyDurationSeconds: TimeInterval?
        let rallyCountInClip: Int
        let totalSessionRallyCount: Int?
        let clipDurationSeconds: TimeInterval?
        let durationSource: CommunityPrefillDurationSource?
        let durationSummaryText: String?
    }

    private static func resolveDurationContext(
        for input: CommunityHighlightPrefillInput,
        scoredRallyCount: Int
    ) -> DurationResolution {
        let eventRallyWindows = extractRallyWindowsFromEvents(input.analysis?.events ?? [])
        let segmentRallyWindows: [RallyWindow] = eventRallyWindows.isEmpty
            ? input.segments.compactMap { segment in
                guard segment.start.isFinite,
                      segment.end.isFinite,
                      segment.end > max(0, segment.start) else {
                    return nil
                }
                return RallyWindow(
                    startSeconds: max(0, segment.start),
                    endSeconds: segment.end,
                    source: .mediaSegment
                )
            }
            : []
        let activeRallyWindows = eventRallyWindows.isEmpty ? segmentRallyWindows : eventRallyWindows

        let summaryRallyCount = input.analysis?.summary.rallyCount.flatMap { $0 > 0 ? $0 : nil }
        let totalSessionRallyCount: Int? = {
            let best = max(activeRallyWindows.count, scoredRallyCount)
            if best > 0 { return best }
            return summaryRallyCount
        }()

        let validClipDuration: TimeInterval? = {
            guard let window = input.clipWindow, window.durationSeconds > 0 else {
                return nil
            }
            return window.durationSeconds
        }()

        if let clipWindow = input.clipWindow {
            let overlapping = activeRallyWindows.compactMap { rally -> (window: RallyWindow, overlap: TimeInterval)? in
                let overlapStart = max(rally.startSeconds, clipWindow.startSeconds)
                let overlapEnd = min(rally.endSeconds, clipWindow.endSeconds)
                let overlap = overlapEnd - overlapStart
                guard overlap > 0 else { return nil }
                return (rally, overlap)
            }

            if !overlapping.isEmpty,
               let primary = overlapping.max(by: { lhs, rhs in
                   if abs(lhs.overlap - rhs.overlap) > 0.001 {
                       return lhs.overlap < rhs.overlap
                   }
                   return lhs.window.durationSeconds < rhs.window.durationSeconds
               }) {
                let primaryDuration = primary.window.durationSeconds
                let formatted = formatDurationChinese(primaryDuration)
                let summary: String?
                if let formatted {
                    if overlapping.count > 1 {
                        summary = "回合时长：共 \(overlapping.count) 个回合（主回合 \(formatted)）"
                    } else {
                        summary = "回合时长：\(formatted)"
                    }
                } else {
                    summary = nil
                }

                return DurationResolution(
                    rallyDurationSeconds: primaryDuration,
                    rallyCountInClip: overlapping.count,
                    totalSessionRallyCount: totalSessionRallyCount,
                    clipDurationSeconds: validClipDuration,
                    durationSource: primary.window.source,
                    durationSummaryText: summary
                )
            }

            // 无回合切分窗口时，诚实标注为高光剪辑“片段时长”，绝不用两分之间的捡球休息间隔冒充回合时长。
            if let validClipDuration,
               let formattedClip = formatDurationChinese(validClipDuration) {
                return DurationResolution(
                    rallyDurationSeconds: nil,
                    rallyCountInClip: 0,
                    totalSessionRallyCount: totalSessionRallyCount,
                    clipDurationSeconds: validClipDuration,
                    durationSource: .highlightClip,
                    durationSummaryText: "片段时长：\(formattedClip)"
                )
            }
        } else if !activeRallyWindows.isEmpty {
            if activeRallyWindows.count == 1,
               let only = activeRallyWindows.first,
               let formatted = formatDurationChinese(only.durationSeconds) {
                return DurationResolution(
                    rallyDurationSeconds: only.durationSeconds,
                    rallyCountInClip: 1,
                    totalSessionRallyCount: totalSessionRallyCount,
                    clipDurationSeconds: nil,
                    durationSource: only.source,
                    durationSummaryText: "回合时长：\(formatted)"
                )
            }
            if let longest = activeRallyWindows.max(by: { $0.durationSeconds < $1.durationSeconds }),
               let formattedLongest = formatDurationChinese(longest.durationSeconds) {
                let totalCount = totalSessionRallyCount ?? activeRallyWindows.count
                return DurationResolution(
                    rallyDurationSeconds: longest.durationSeconds,
                    rallyCountInClip: activeRallyWindows.count,
                    totalSessionRallyCount: totalCount,
                    clipDurationSeconds: nil,
                    durationSource: longest.source,
                    durationSummaryText: "回合记录：共 \(totalCount) 个回合（最长回合 \(formattedLongest)）"
                )
            }
        }

        return DurationResolution(
            rallyDurationSeconds: nil,
            rallyCountInClip: 0,
            totalSessionRallyCount: totalSessionRallyCount,
            clipDurationSeconds: validClipDuration,
            durationSource: nil,
            durationSummaryText: nil
        )
    }

    private static func extractRallyWindowsFromEvents(_ events: [SessionEvent]) -> [RallyWindow] {
        guard !events.isEmpty else { return [] }
        let ordered = events.enumerated().sorted { lhs, rhs in
            if lhs.element.timestamp != rhs.element.timestamp {
                return lhs.element.timestamp < rhs.element.timestamp
            }
            return lhs.offset < rhs.offset
        }.map(\.element)

        var windows: [RallyWindow] = []
        var openStart: SessionTimelineTimestamp?
        for event in ordered {
            switch event.type {
            case .rallyStarted:
                if openStart == nil {
                    openStart = event.timestamp
                }
            case .rallyEnded:
                if let start = openStart, event.timestamp > start {
                    windows.append(
                        RallyWindow(
                            startSeconds: start.seconds,
                            endSeconds: event.timestamp.seconds,
                            source: .rallyEvent
                        )
                    )
                    openStart = nil
                }
            default:
                break
            }
        }
        return windows
    }

    // MARK: - Private Tag Suggestions & AI Stroke Honesty Guard

    private static func resolveVerifiedStrokeTags(
        from evidences: [VerifiedStrokeTagEvidence]
    ) -> (tags: [String], availability: CommunityPrefillStrokeTagAvailability) {
        let eligible = evidences
            .filter(\.isEligibleForAutoSuggestion)
            .sorted { lhs, rhs in
                if lhs.confidence != rhs.confidence {
                    return lhs.confidence > rhs.confidence
                }
                return lhs.stroke.rawValue < rhs.stroke.rawValue
            }

        var seen = Set<String>()
        var tags: [String] = []
        for item in eligible where seen.insert(item.stroke.tagLabel).inserted {
            tags.append(item.stroke.tagLabel)
        }

        if tags.isEmpty {
            return ([], .unavailablePendingVerifiedAI(notice: defaultStrokePendingNotice))
        }
        return (tags, .verified(tags: tags))
    }

    private static func buildTagSuggestions(
        input: CommunityHighlightPrefillInput,
        suggestedType: CommunityContentType,
        score: ScoreResolution,
        duration: DurationResolution,
        verifiedStrokeTags: [String]
    ) -> [CommunityPrefillTagSuggestion] {
        let hasAnyContext = input.isHighlight
            || input.captureMode != nil
            || score.matchStatus.hasScore
            || duration.durationSummaryText != nil
            || sanitizeLocation(input.explicitVenue) != nil
            || sanitizeLocation(input.courtName) != nil
            || !input.assetTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !(input.clipTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            || !verifiedStrokeTags.isEmpty

        guard hasAnyContext else {
            return []
        }

        var orderedCandidates: [(tag: String, source: CommunityPrefillTagSource, preferredAuto: Bool)] = []

        if suggestedType == .highlight || input.isHighlight || input.captureMode == .highlight {
            orderedCandidates.append(("高光", .contentType, true))
        }

        if let discipline = score.discipline {
            switch discipline {
            case .singles:
                orderedCandidates.append(("单打", .discipline, true))
            case .doubles:
                orderedCandidates.append(("双打", .discipline, true))
            }
        }

        if let clipScore = score.clipScore {
            for label in clipScore.criticalLabels {
                if label == "赛胜分" {
                    orderedCandidates.append(("赛胜分", .criticalScore, true))
                } else if label.contains("赛点") {
                    orderedCandidates.append(("赛点", .criticalScore, true))
                } else if label == "局胜分" {
                    orderedCandidates.append(("局胜分", .criticalScore, true))
                } else if label.contains("局点") {
                    orderedCandidates.append(("局点", .criticalScore, true))
                } else if label == "平分" {
                    orderedCandidates.append(("平分延分", .criticalScore, false))
                } else if label.hasPrefix("连得 ") {
                    orderedCandidates.append(("连续得分", .criticalScore, true))
                }
            }
        }

        if score.isDecidingGameClip {
            orderedCandidates.append(("决胜局", .matchStage, false))
        }

        for strokeTag in verifiedStrokeTags {
            orderedCandidates.append((strokeTag, .verifiedStrokeAI, true))
        }

        if input.captureMode == .training {
            orderedCandidates.append(("训练", .captureMode, true))
        } else if input.captureMode == .match || score.matchStatus.hasScore {
            orderedCandidates.append(("比赛", .captureMode, true))
        }

        if let rallyDuration = duration.rallyDurationSeconds,
           rallyDuration >= longRallyThresholdSeconds {
            orderedCandidates.append(("长回合", .rallyDuration, true))
        }

        orderedCandidates.append(("羽毛球", .sport, true))

        if let preset = score.scoringPreset {
            let presetTag = "\(preset.targetPoints)分制"
            let autoSelectPreset = preset != .points21
            orderedCandidates.append((presetTag, .scoringPreset, autoSelectPreset))
        }

        var seen = Set<String>()
        var deduplicated: [(tag: String, source: CommunityPrefillTagSource, preferredAuto: Bool)] = []
        for candidate in orderedCandidates {
            let clean = sanitizeTagToken(candidate.tag)
            guard !clean.isEmpty, seen.insert(clean).inserted else { continue }
            deduplicated.append((clean, candidate.source, candidate.preferredAuto))
        }

        var autoCount = 0
        return deduplicated.map { item in
            let shouldAutoSelect: Bool
            if item.preferredAuto && autoCount < maxAutoSelectedTagCount {
                shouldAutoSelect = true
                autoCount += 1
            } else {
                shouldAutoSelect = false
            }
            return CommunityPrefillTagSuggestion(
                tag: item.tag,
                source: item.source,
                isAutoSelected: shouldAutoSelect
            )
        }
    }

    private static func sanitizeTagToken(_ raw: String) -> String {
        raw.replacingOccurrences(of: "#", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Private Title & Type Resolution

    private static func resolveContentType(for input: CommunityHighlightPrefillInput) -> CommunityContentType {
        if input.isHighlight || input.captureMode == .highlight {
            return .highlight
        }
        if input.captureMode == .training {
            return .training
        }
        return .video
    }

    private static func resolveSuggestedTitle(
        input: CommunityHighlightPrefillInput,
        score: ScoreResolution
    ) -> String {
        let trimmedClip = input.clipTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let trimmedAsset = input.assetTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawBase = !trimmedClip.isEmpty ? trimmedClip : trimmedAsset

        // 若原始标题是未经验证的端侧候选事件名（如“杀球候选”），不将其包装成已确认击球技术，
        // 若当前无已验证击球证据则统一归并为诚实的“高光片段”前缀或保留“候选”提示。
        guard !rawBase.isEmpty else {
            if let clipScore = score.clipScore {
                let prefix = disciplinePrefix(score.discipline)
                return "\(prefix)高光 · \(clipScore.scoreProgressionText)"
            }
            if score.matchStatus.hasScore, let scoresText = score.gameScoresText {
                let prefix = disciplinePrefix(score.discipline)
                return "\(prefix)对局 · \(scoresText)"
            }
            return ""
        }

        if genericClipTitles.contains(rawBase), let clipScore = score.clipScore {
            return "\(rawBase) · \(clipScore.scoreProgressionText)"
        }

        return rawBase
    }

    private static func disciplinePrefix(_ discipline: BadmintonDiscipline?) -> String {
        switch discipline {
        case .singles:
            return "单打"
        case .doubles:
            return "双打"
        case nil:
            return ""
        }
    }

    private static func buildEmptyDemoSafeResult(
        for input: CommunityHighlightPrefillInput
    ) -> CommunityHighlightPrefill {
        CommunityHighlightPrefill(
            suggestedType: input.isHighlight ? .highlight : .video,
            suggestedTitle: "",
            suggestedLocation: nil,
            matchStatus: .unscored,
            discipline: nil,
            scoringPreset: nil,
            gamesWon: nil,
            gameScores: [],
            gameScoresText: nil,
            clipScore: nil,
            scoreSummaryText: nil,
            matchOverlayScore: nil,
            rallyDurationSeconds: nil,
            rallyCountInClip: 0,
            totalSessionRallyCount: nil,
            clipDurationSeconds: nil,
            durationSource: nil,
            durationSummaryText: nil,
            tagSuggestions: [],
            strokeTagAvailability: .unavailablePendingVerifiedAI(notice: defaultStrokePendingNotice),
            captionBody: ""
        )
    }
}

// MARK: - 只读会话预填加载器（对接 LocalSessionAnalysisReader）

struct CommunityHighlightPrefillLoader: Sendable {
    private let analysisReader: any SessionAnalysisReading

    init(analysisReader: any SessionAnalysisReading = LocalSessionAnalysisReader()) {
        self.analysisReader = analysisReader
    }

    func loadPrefill(
        for asset: RecordingAsset,
        project: EditProject? = nil,
        clipWindowOverride: CommunityPrefillClipWindow? = nil,
        isHighlightOverride: Bool? = nil
    ) async -> CommunityHighlightPrefill {
        let lookup = await analysisReader.loadAnalysis(for: asset)
        let loadedAnalysis: SessionAnalysis?
        switch lookup {
        case .loaded(let analysis, _):
            loadedAnalysis = analysis
        case .missing, .failed:
            // 分析文件缺失或损坏时优雅降级为无记分预填，绝不阻断用户发布高光视频。
            loadedAnalysis = nil
        }

        var input = CommunityHighlightPrefillInput.from(
            asset: asset,
            analysis: loadedAnalysis,
            project: project
        )
        if let clipWindowOverride {
            input.clipWindow = clipWindowOverride
        }
        if let isHighlightOverride {
            input.isHighlight = isHighlightOverride
        }
        return CommunityHighlightPrefillBuilder.build(input)
    }

    func loadPrefill(
        for reference: CommunityMediaReference,
        sourceAsset: RecordingAsset?,
        requestedHighlight: Bool
    ) async -> CommunityHighlightPrefill {
        let lookup = await analysisReader.loadAnalysis(
            sessionID: reference.sourceSessionID ?? sourceAsset?.sessionID,
            assetID: reference.sourceAssetID,
            localVideoURL: sourceAsset?.localURL
        )
        let loadedAnalysis: SessionAnalysis?
        switch lookup {
        case .loaded(let analysis, _):
            loadedAnalysis = analysis
        case .missing, .failed:
            loadedAnalysis = nil
        }

        let highlightClipWindow: CommunityPrefillClipWindow? = {
            if let highlightID = reference.sourceHighlightID {
                if let matched = sourceAsset?.highlights.first(where: { $0.id == highlightID }) {
                    return CommunityPrefillClipWindow(
                        start: matched.start,
                        end: matched.start + matched.duration
                    )
                }
                if let marker = sourceAsset?.markers.first(where: { $0.id == highlightID }) {
                    let assetLimit = sourceAsset?.duration ?? (marker.time + 6)
                    let clipSpan = min(12, max(0.2, assetLimit))
                    let start = min(max(0, marker.time - clipSpan / 2), max(0, assetLimit - clipSpan))
                    return CommunityPrefillClipWindow(
                        start: start,
                        end: min(assetLimit, start + clipSpan)
                    )
                }
            }
            return nil
        }()

        let fallbackClipDurationWindow: CommunityPrefillClipWindow? = {
            if let highlightClipWindow { return highlightClipWindow }
            guard (requestedHighlight || reference.sourceHighlightID != nil),
                  loadedAnalysis == nil,
                  reference.duration.isFinite,
                  reference.duration > 0 else {
                return nil
            }
            return CommunityPrefillClipWindow(start: 0, end: reference.duration)
        }()

        let matchedClipTitle = sourceAsset?.highlights.first(where: { $0.id == reference.sourceHighlightID })?.title
            ?? sourceAsset?.markers.first(where: { $0.id == reference.sourceHighlightID })?.label

        let input = CommunityHighlightPrefillInput(
            assetTitle: sourceAsset?.title ?? "",
            clipTitle: matchedClipTitle,
            courtName: sourceAsset?.courtName,
            recordingSource: nil,
            captureMode: sourceAsset?.captureMode,
            isHighlight: requestedHighlight || reference.sourceHighlightID != nil || sourceAsset?.captureMode == .highlight,
            clipWindow: fallbackClipDurationWindow,
            assetDuration: sourceAsset?.duration ?? reference.duration,
            segments: sourceAsset?.segments ?? [],
            analysis: loadedAnalysis
        )
        return CommunityHighlightPrefillBuilder.build(input)
    }
}
