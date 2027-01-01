import Foundation
import SwiftUI

// ============================================================================
// Replay Rally List & Pure Filter Engine — M4 回放分析（5.3 第 1 项）
// ----------------------------------------------------------------------------
// 基于已合并的记分时间轴（PR #11 `ReplayScoreTimeline`）及可选对齐的
// `rallyStarted` / `rallyEnded` 会话事件，构建回放回合列表并提供纯逻辑筛选：
//   - 全部 / 我得分 / 对手得分 / 长回合
// 诚实边界：
//   - 无记分事件（或仅含开局标记、全部得分被撤销）时返回空列表，不生成 mock；
//   - 当前尚无端侧 AI 拍数/失误字段，绝不编造拍数或把对手得分伪装成失误；
//   - 长回合时长阈值优先采用「本场有效回合时长的中位数」与最低常量下限较大值，
//     样本不足时回退明确常量，并在界面透明展示判定标准与时长来源。
// ============================================================================

enum ReplayRallyFilterDefaults {
    /// 长回合最低时长下限常量（秒）。
    /// 避免全短球局把 5–8 秒回合误判为长回合；本场中位数高于此值时自动采用本场中位数。
    static let longRallyMinimumFloorSeconds: TimeInterval = 12.0

    /// 启用「本场中位数」所需的最小有效时长回合样本数；样本不足时回退使用明确常量。
    static let medianMinimumSampleCount: Int = 3

    /// 微秒时间差转浮点秒时的比较容差（1 纳秒），避免 IEEE 754 精度误差导致边界漏判。
    static let durationComparisonTolerance: TimeInterval = 1e-9
}

enum ReplayRallyFilter: String, CaseIterable, Identifiable, Hashable, Sendable {
    case all
    case myPoints = "my_points"
    case opponentPoints = "opponent_points"
    case longRallies = "long_rallies"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all:
            return "全部"
        case .myPoints:
            return "我得分"
        case .opponentPoints:
            return "对手得分"
        case .longRallies:
            return "长回合"
        }
    }
}

enum ReplayRallyDurationSource: String, Codable, Hashable, Sendable {
    /// 来自 `rally_started` / `rally_ended` 事件对齐后的精确回合区间。
    case rallyWindow = "rally_window"
    case candidateWindow = "candidate_window"
    /// 来自同局相邻记分/开局事件时间差（包含少量球间捡球间隔）。
    case scoreInterval = "score_interval"
    /// 无起点锚点（例如未标记开球时刻的首分或跨局/跨场首分）或零时长，不臆造时长。
    case unavailable

    var detailSuffix: String? {
        switch self {
        case .rallyWindow:
            return nil
        case .candidateWindow:
            return "AI 推断 · 测试版"
        case .scoreInterval:
            return "记分间隔估算"
        case .unavailable:
            return nil
        }
    }
}

enum ReplayLongRallyThresholdPolicy: Equatable, Hashable, Sendable {
    /// 动态自适应：有效样本数 ≥ `minimumSampleCount` 时取 `max(本场中位数, minimumFloorSeconds)`；
    /// 样本不足时回退固定常量 `minimumFloorSeconds`。
    case matchMedianWithFloor(
        minimumFloorSeconds: TimeInterval = ReplayRallyFilterDefaults.longRallyMinimumFloorSeconds,
        minimumSampleCount: Int = ReplayRallyFilterDefaults.medianMinimumSampleCount
    )

    /// 纯本场中位数；无有效时长样本时回退 `fallbackSeconds`。
    case matchMedian(
        fallbackSeconds: TimeInterval = ReplayRallyFilterDefaults.longRallyMinimumFloorSeconds
    )

    /// 明确常量阈值（秒）。
    case fixedSeconds(TimeInterval)

    static let standard: ReplayLongRallyThresholdPolicy = .matchMedianWithFloor()
}

enum ReplayLongRallyThresholdBasis: Equatable, Hashable, Sendable {
    case matchMedian(sampleCount: Int)
    case minimumFloor(medianSeconds: TimeInterval, sampleCount: Int)
    case fallbackConstant(sampleCount: Int)
    case fixedConstant
}

struct ReplayLongRallyThreshold: Equatable, Hashable, Sendable {
    let seconds: TimeInterval
    let basis: ReplayLongRallyThresholdBasis
    let medianSeconds: TimeInterval?

    var thresholdSecondsText: String {
        ReplayRallyFilterEngine.formatDurationSeconds(seconds)
    }

    var summaryText: String {
        switch basis {
        case .matchMedian:
            return "≥ \(thresholdSecondsText)（本场中位数）"
        case .minimumFloor:
            return "≥ \(thresholdSecondsText)（最低标准）"
        case .fallbackConstant:
            return "≥ \(thresholdSecondsText)（默认标准）"
        case .fixedConstant:
            return "≥ \(thresholdSecondsText)（固定标准）"
        }
    }
}

struct ReplayRallyFilterCounts: Equatable, Hashable, Sendable {
    let all: Int
    let myPoints: Int
    let opponentPoints: Int
    let longRallies: Int

    static let zero = ReplayRallyFilterCounts(all: 0, myPoints: 0, opponentPoints: 0, longRallies: 0)

    func count(for filter: ReplayRallyFilter) -> Int {
        switch filter {
        case .all:
            return all
        case .myPoints:
            return myPoints
        case .opponentPoints:
            return opponentPoints
        case .longRallies:
            return longRallies
        }
    }
}

struct ReplayRallyItem: Identifiable, Hashable, Sendable {
    let id: UUID
    let rallyNumber: Int
    let gameNumber: Int
    let rallyNumberInGame: Int
    let scoreBefore: BWFGameScore?
    let scoreAfter: BWFGameScore
    let gamesWon: BWFGameScore
    let scoringSide: MatchSide?
    let startTime: SessionTimelineTimestamp?
    let endTime: SessionTimelineTimestamp
    let scoreEventTime: SessionTimelineTimestamp
    let durationSeconds: TimeInterval?
    let durationSource: ReplayRallyDurationSource
    let isLongRally: Bool
    let serviceSummaryText: String
    let criticalTags: [ReplayScoreCriticalTag]
    let shotCount: Int?

    /// 点击该回合时播放器的目标跳转时刻：
    /// 有起点锚点（精确回合起点或上一分锚点）时跳至回合起点以便回看整球；无起点时跳至记分时刻。
    var playbackSeekSeconds: TimeInterval {
        startTime?.seconds ?? scoreEventTime.seconds
    }

    var seekTimestampText: String {
        ReplayScoreTimelineBuilder.formatTimestamp(playbackSeekSeconds)
    }

    var seekLabel: String {
        switch durationSource {
        case .rallyWindow: return "回合起点"
        case .candidateWindow: return "推断起点"
        case .scoreInterval: return "间隔起点"
        case .unavailable: return "起点未知，跳至记分"
        }
    }

    var scoreText: String {
        "\(scoreAfter.home) - \(scoreAfter.away)"
    }

    var scoreTransitionText: String {
        if let scoreBefore {
            return "\(scoreBefore.formatted) → \(scoreAfter.formatted)"
        }
        return scoreAfter.formatted
    }

    var gamesWonText: String {
        "大局 \(gamesWon.home)-\(gamesWon.away)"
    }

    var scoringSideBadgeText: String {
        switch scoringSide {
        case .home:
            return "我得分"
        case .away:
            return "对手得分"
        case nil:
            return "得分方未记录"
        }
    }

    var durationText: String {
        guard let durationSeconds, durationSeconds.isFinite, durationSeconds > 0 else {
            return "起点未知 · 时长未知"
        }
        let formatted = ReplayRallyFilterEngine.formatDurationSeconds(durationSeconds)
        if let suffix = durationSource.detailSuffix {
            return "时长 \(formatted)（\(suffix)）"
        }
        return "时长 \(formatted)"
    }

    var detailSummaryText: String {
        "\(durationText) · \(shotCountText) · \(serviceSummaryText)"
    }

    private var shotCountText: String {
        shotCount.map { "拍数 \($0) 拍" } ?? "拍数未知"
    }

    var primaryCriticalTag: ReplayScoreCriticalTag? {
        criticalTags.first
    }

    var accessibilityLabelText: String {
        var parts: [String] = [
            "第 \(gameNumber) 局第 \(rallyNumberInGame) 回合",
            "\(seekLabel) \(seekTimestampText)",
            "比分 \(scoreAfter.home) 比 \(scoreAfter.away)",
            scoringSideBadgeText,
            durationText,
            shotCountText
        ]
        if isLongRally {
            parts.append("长回合")
        }
        if let tag = primaryCriticalTag {
            parts.append(tag.label)
        }
        parts.append(serviceSummaryText)
        return parts.joined(separator: "，")
    }
}

enum ReplayRallyListLoadState: Equatable, Sendable {
    case loading
    case loaded(ReplayRallyList)
    case failed(String)
}

struct ReplayRallyList: Equatable, Sendable {
    static let empty = ReplayRallyList(
        rallies: [],
        longRallyThreshold: ReplayRallyFilterEngine.resolveLongRallyThreshold(
            for: [],
            policy: .standard
        ),
        thresholdPolicy: .standard
    )

    let rallies: [ReplayRallyItem]
    let longRallyThreshold: ReplayLongRallyThreshold
    let thresholdPolicy: ReplayLongRallyThresholdPolicy

    var isEmpty: Bool {
        rallies.isEmpty
    }

    var availableGames: [Int] {
        Array(Set(rallies.map(\.gameNumber))).sorted()
    }

    var measurableDurationCount: Int {
        rallies.filter { item in
            guard let seconds = item.durationSeconds else { return false }
            return seconds.isFinite && seconds > 0
        }.count
    }

    var usesScoreIntervalDurations: Bool {
        rallies.contains { $0.durationSource == .scoreInterval }
    }

    var usesExactRallyWindows: Bool {
        rallies.contains { $0.durationSource == .rallyWindow }
    }

    func filteredRallies(
        filter: ReplayRallyFilter,
        gameNumber: Int? = nil,
        perspectiveSide: MatchSide = .home
    ) -> [ReplayRallyItem] {
        ReplayRallyFilterEngine.filter(
            rallies,
            by: filter,
            gameNumber: gameNumber,
            perspectiveSide: perspectiveSide,
            threshold: longRallyThreshold,
            policy: thresholdPolicy
        )
    }

    func filterCounts(
        gameNumber: Int? = nil,
        perspectiveSide: MatchSide = .home
    ) -> ReplayRallyFilterCounts {
        ReplayRallyFilterEngine.counts(
            for: rallies,
            gameNumber: gameNumber,
            perspectiveSide: perspectiveSide,
            threshold: longRallyThreshold,
            policy: thresholdPolicy
        )
    }

    /// 返回当前播放时刻对应的活跃回合：优先命中 `[startTime, endTime)` 区间，
    /// 否则回退到不超过当前时刻的最新已记分回合。
    func activeRally(at seconds: TimeInterval, tolerance: TimeInterval = 0.05) -> ReplayRallyItem? {
        guard !rallies.isEmpty, seconds.isFinite else { return nil }
        let safeSeconds = max(0, seconds)
        let safeTolerance = max(0, tolerance)

        if let containing = rallies.last(where: { rally in
            guard let start = rally.startTime?.seconds else { return false }
            return start <= safeSeconds + safeTolerance && safeSeconds < rally.endTime.seconds
        }) {
            return containing
        }

        let threshold = safeSeconds + safeTolerance
        return rallies.last { $0.scoreEventTime.seconds <= threshold }
    }
}

// MARK: - Pure Filtering & Threshold Engine

enum ReplayRallyFilterEngine {
    /// 计算有限正数集合的中位数；空集返回 `nil`。
    static func median(of durations: [TimeInterval]) -> TimeInterval? {
        let valid = durations
            .filter { $0.isFinite && $0 > 0 }
            .sorted()
        return median(ofSortedPositive: valid)
    }

    /// 按策略计算本场长回合判定阈值（纯函数，无副作用）。
    static func resolveLongRallyThreshold(
        for durations: [TimeInterval],
        policy: ReplayLongRallyThresholdPolicy = .standard
    ) -> ReplayLongRallyThreshold {
        let valid = durations
            .filter { $0.isFinite && $0 > 0 }
            .sorted()
        let computedMedian = median(ofSortedPositive: valid)

        switch policy {
        case .fixedSeconds(let rawSeconds):
            let threshold = sanitizePositiveThreshold(
                rawSeconds,
                fallback: ReplayRallyFilterDefaults.longRallyMinimumFloorSeconds
            )
            return ReplayLongRallyThreshold(
                seconds: threshold,
                basis: .fixedConstant,
                medianSeconds: computedMedian
            )

        case .matchMedian(let rawFallback):
            let fallback = sanitizePositiveThreshold(
                rawFallback,
                fallback: ReplayRallyFilterDefaults.longRallyMinimumFloorSeconds
            )
            if let computedMedian {
                return ReplayLongRallyThreshold(
                    seconds: computedMedian,
                    basis: .matchMedian(sampleCount: valid.count),
                    medianSeconds: computedMedian
                )
            }
            return ReplayLongRallyThreshold(
                seconds: fallback,
                basis: .fallbackConstant(sampleCount: 0),
                medianSeconds: nil
            )

        case .matchMedianWithFloor(let rawFloor, let rawMinimumSampleCount):
            let floor = sanitizePositiveThreshold(
                rawFloor,
                fallback: ReplayRallyFilterDefaults.longRallyMinimumFloorSeconds
            )
            let minSamples = max(1, rawMinimumSampleCount)
            if let computedMedian, valid.count >= minSamples {
                if computedMedian >= floor {
                    return ReplayLongRallyThreshold(
                        seconds: computedMedian,
                        basis: .matchMedian(sampleCount: valid.count),
                        medianSeconds: computedMedian
                    )
                }
                return ReplayLongRallyThreshold(
                    seconds: floor,
                    basis: .minimumFloor(medianSeconds: computedMedian, sampleCount: valid.count),
                    medianSeconds: computedMedian
                )
            }
            return ReplayLongRallyThreshold(
                seconds: floor,
                basis: .fallbackConstant(sampleCount: valid.count),
                medianSeconds: computedMedian
            )
        }
    }

    /// 判定单条回合时长是否达到长回合阈值（含浮点精度安全容差）。
    static func isLongRally(
        durationSeconds: TimeInterval?,
        thresholdSeconds: TimeInterval
    ) -> Bool {
        guard let durationSeconds,
              durationSeconds.isFinite,
              durationSeconds > 0,
              thresholdSeconds.isFinite,
              thresholdSeconds > 0 else {
            return false
        }
        return durationSeconds + ReplayRallyFilterDefaults.durationComparisonTolerance >= thresholdSeconds
    }

    /// 纯逻辑回合筛选函数：支持「全部 / 我得分 / 对手得分 / 长回合」及可选按局过滤。
    ///
    /// - Note: 当未显式传入 `threshold` 时，默认基于传入 `rallies`（整场集合）的有效时长解析阈值，
    ///   保证按局查看与整场查看对同一回合的长回合判定一致。
    static func filter(
        _ rallies: [ReplayRallyItem],
        by filter: ReplayRallyFilter,
        gameNumber: Int? = nil,
        perspectiveSide: MatchSide = .home,
        threshold: ReplayLongRallyThreshold? = nil,
        policy: ReplayLongRallyThresholdPolicy = .standard
    ) -> [ReplayRallyItem] {
        guard !rallies.isEmpty else { return [] }

        let resolvedThreshold = threshold ?? resolveLongRallyThreshold(
            for: rallies.compactMap(\.durationSeconds),
            policy: policy
        )

        return rallies.filter { rally in
            if let gameNumber, rally.gameNumber != gameNumber {
                return false
            }
            switch filter {
            case .all:
                return true
            case .myPoints:
                return rally.scoringSide == perspectiveSide
            case .opponentPoints:
                return rally.scoringSide == perspectiveSide.opponent
            case .longRallies:
                return isLongRally(
                    durationSeconds: rally.durationSeconds,
                    thresholdSeconds: resolvedThreshold.seconds
                )
            }
        }
    }

    /// 统计当前局范围（或整场）下 4 个筛选项的精确数量。
    static func counts(
        for rallies: [ReplayRallyItem],
        gameNumber: Int? = nil,
        perspectiveSide: MatchSide = .home,
        threshold: ReplayLongRallyThreshold? = nil,
        policy: ReplayLongRallyThresholdPolicy = .standard
    ) -> ReplayRallyFilterCounts {
        guard !rallies.isEmpty else { return .zero }

        let resolvedThreshold = threshold ?? resolveLongRallyThreshold(
            for: rallies.compactMap(\.durationSeconds),
            policy: policy
        )

        var allCount = 0
        var myCount = 0
        var opponentCount = 0
        var longCount = 0

        for rally in rallies {
            if let gameNumber, rally.gameNumber != gameNumber {
                continue
            }
            allCount += 1
            if rally.scoringSide == perspectiveSide {
                myCount += 1
            } else if rally.scoringSide == perspectiveSide.opponent {
                opponentCount += 1
            }
            if isLongRally(
                durationSeconds: rally.durationSeconds,
                thresholdSeconds: resolvedThreshold.seconds
            ) {
                longCount += 1
            }
        }

        return ReplayRallyFilterCounts(
            all: allCount,
            myPoints: myCount,
            opponentPoints: opponentCount,
            longRallies: longCount
        )
    }

    /// 将时长格式化为纯中文文本（如 `"15 秒"`、`"16.5 秒"`、`"1 分 12 秒"`）。
    static func formatDurationSeconds(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0 秒" }
        if seconds < 60 {
            let rounded = seconds.rounded()
            if abs(seconds - rounded) < 0.05 {
                return "\(Int(rounded)) 秒"
            }
            return String(format: "%.1f 秒", seconds)
        }
        let totalSeconds = Int(seconds.rounded())
        let minutes = totalSeconds / 60
        let remainder = totalSeconds % 60
        if remainder == 0 {
            return "\(minutes) 分"
        }
        return "\(minutes) 分 \(remainder) 秒"
    }

    private static func median(ofSortedPositive sorted: [TimeInterval]) -> TimeInterval? {
        guard !sorted.isEmpty else { return nil }
        let mid = sorted.count / 2
        if sorted.count.isMultiple(of: 2) {
            return (sorted[mid - 1] + sorted[mid]) / 2.0
        }
        return sorted[mid]
    }

    private static func sanitizePositiveThreshold(
        _ value: TimeInterval,
        fallback: TimeInterval
    ) -> TimeInterval {
        guard value.isFinite, value > 0 else {
            return fallback
        }
        return value
    }
}

// MARK: - Rally List Builder (Consumes ReplayScoreTimeline + Optional Rally Windows)

extension SessionAnalysis {
    func replayEvents(for assetSessionID: UUID? = nil) -> [SessionEvent] {
        guard assetSessionID == nil || assetSessionID == sessionId else { return [] }
        return events.filter { $0.sessionId == sessionId && $0.timestamp >= .zero }
    }
}

enum ReplayRallyListBuilder {
    static func build(
        from analysis: SessionAnalysis,
        thresholdPolicy: ReplayLongRallyThresholdPolicy = .standard
    ) -> ReplayRallyList {
        build(from: analysis.replayEvents(), thresholdPolicy: thresholdPolicy)
    }

    static func build(
        from events: [SessionEvent],
        thresholdPolicy: ReplayLongRallyThresholdPolicy = .standard
    ) -> ReplayRallyList {
        let scoreTimeline = ReplayScoreTimelineBuilder.build(from: events)
        return build(from: scoreTimeline, events: events, thresholdPolicy: thresholdPolicy)
    }

    static func build(
        from scoreTimeline: ReplayScoreTimeline,
        events: [SessionEvent] = [],
        thresholdPolicy: ReplayLongRallyThresholdPolicy = .standard,
        statistics: ReplayRallyStatistics? = nil
    ) -> ReplayRallyList {
        guard !scoreTimeline.items.isEmpty else {
            return .empty
        }

        // Event fusion emits system events with candidate metadata on both boundaries.
        let candidates = events.filter { $0.metadata["candidate"] == "true" }
        let candidateStarts = Set(candidates.filter { $0.type == .rallyStarted }.map(\.id))
        let candidateEnds = Set(candidates.filter { $0.type == .rallyEnded }.map(\.timestamp))
        let alignedRalliesByScoreEventID: [UUID: BWFScoredRally]
        if events.contains(where: { $0.type == .rallyStarted || $0.type == .rallyEnded }) {
            let aligned = BWFScoreTimelineProjector.alignRalliesWithScores(in: events)
            var mapping: [UUID: BWFScoredRally] = [:]
            mapping.reserveCapacity(aligned.count)
            for rally in aligned {
                if let scoreEventID = rally.scoreEventId, mapping[scoreEventID] == nil {
                    mapping[scoreEventID] = rally
                }
            }
            alignedRalliesByScoreEventID = mapping
        } else {
            alignedRalliesByScoreEventID = [:]
        }

        let recordedShotCounts = (statistics?.rallies ?? []).compactMap { rally in
            rally.shotCount.map { (rally.id, $0) }
        }
        let shotCountsByWindowID = Dictionary(recordedShotCounts, uniquingKeysWith: { first, _ in first })

        struct RawRally {
            let item: ReplayScoreEventItem
            let rallyNumber: Int
            let rallyNumberInGame: Int
            let scoreBefore: BWFGameScore?
            let startTime: SessionTimelineTimestamp?
            let endTime: SessionTimelineTimestamp
            let durationSeconds: TimeInterval?
            let durationSource: ReplayRallyDurationSource
        }

        var rawRallies: [RawRally] = []
        rawRallies.reserveCapacity(scoreTimeline.items.count)

        var previousGameNumber: Int?
        var previousAnchorTime: SessionTimelineTimestamp?
        var previousScoreInGame: BWFGameScore?
        var rallyNumberInMatch = 0
        var rallyNumberInGame = 0

        for item in scoreTimeline.items {
            if previousGameNumber != item.gameNumber {
                previousGameNumber = item.gameNumber
                previousAnchorTime = nil
                previousScoreInGame = nil
                rallyNumberInGame = 0
            }

            if item.isGameStartMarker {
                previousAnchorTime = item.timestamp
                previousScoreInGame = item.score
                rallyNumberInGame = 0
                continue
            }

            rallyNumberInMatch += 1
            rallyNumberInGame += 1

            let aligned = alignedRalliesByScoreEventID[item.id]
            let resolvedStart: SessionTimelineTimestamp?
            let resolvedEnd: SessionTimelineTimestamp
            let resolvedDuration: TimeInterval?
            let resolvedSource: ReplayRallyDurationSource

            if let aligned, aligned.startTime >= .zero, aligned.endTime > aligned.startTime {
                let deltaMicros = aligned.endTime.microseconds - aligned.startTime.microseconds
                resolvedStart = aligned.startTime
                resolvedEnd = aligned.endTime
                resolvedDuration = TimeInterval(deltaMicros) / 1_000_000
                let inferred = candidateStarts.contains(aligned.id) || candidateEnds.contains(aligned.endTime)
                resolvedSource = inferred ? .candidateWindow : .rallyWindow
            } else if let anchor = previousAnchorTime, item.timestamp.microseconds > anchor.microseconds {
                let deltaMicros = item.timestamp.microseconds - anchor.microseconds
                resolvedStart = anchor
                resolvedEnd = item.timestamp
                resolvedDuration = TimeInterval(deltaMicros) / 1_000_000
                resolvedSource = .scoreInterval
            } else {
                resolvedStart = nil
                resolvedEnd = item.timestamp
                resolvedDuration = nil
                resolvedSource = .unavailable
            }

            let resolvedScoreBefore: BWFGameScore?
            if let aligned {
                resolvedScoreBefore = aligned.scoreBefore
            } else if let previousScoreInGame {
                resolvedScoreBefore = previousScoreInGame
            } else if let scoringSide = item.scoringSide {
                resolvedScoreBefore = inferredScoreBeforePoint(after: item.score, scoringSide: scoringSide)
            } else {
                resolvedScoreBefore = nil
            }

            rawRallies.append(
                RawRally(
                    item: item,
                    rallyNumber: rallyNumberInMatch,
                    rallyNumberInGame: rallyNumberInGame,
                    scoreBefore: resolvedScoreBefore,
                    startTime: resolvedStart,
                    endTime: resolvedEnd,
                    durationSeconds: resolvedDuration,
                    durationSource: resolvedSource
                )
            )

            if item.matchPhase == "between_games" || item.matchPhase == "match_completed" {
                previousAnchorTime = nil
                previousScoreInGame = nil
                rallyNumberInGame = 0
            } else {
                previousAnchorTime = item.timestamp
                previousScoreInGame = item.score
            }
        }

        guard !rawRallies.isEmpty else {
            return .empty
        }

        let threshold = ReplayRallyFilterEngine.resolveLongRallyThreshold(
            for: rawRallies.compactMap(\.durationSeconds),
            policy: thresholdPolicy
        )

        let rallies = rawRallies.map { raw in
            ReplayRallyItem(
                id: raw.item.id,
                rallyNumber: raw.rallyNumber,
                gameNumber: raw.item.gameNumber,
                rallyNumberInGame: raw.rallyNumberInGame,
                scoreBefore: raw.scoreBefore,
                scoreAfter: raw.item.score,
                gamesWon: raw.item.gamesWon,
                scoringSide: raw.item.scoringSide,
                startTime: raw.startTime,
                endTime: raw.endTime,
                scoreEventTime: raw.item.timestamp,
                durationSeconds: raw.durationSeconds,
                durationSource: raw.durationSource,
                isLongRally: ReplayRallyFilterEngine.isLongRally(
                    durationSeconds: raw.durationSeconds,
                    thresholdSeconds: threshold.seconds
                ),
                serviceSummaryText: raw.item.serviceSummaryText,
                criticalTags: raw.item.criticalTags,
                shotCount: alignedRalliesByScoreEventID[raw.item.id].flatMap { shotCountsByWindowID[$0.id] }
            )
        }

        return ReplayRallyList(
            rallies: rallies,
            longRallyThreshold: threshold,
            thresholdPolicy: thresholdPolicy
        )
    }

    private static func inferredScoreBeforePoint(
        after score: BWFGameScore,
        scoringSide: MatchSide
    ) -> BWFGameScore {
        switch scoringSide {
        case .home:
            return BWFGameScore(home: max(0, score.home - 1), away: score.away)
        case .away:
            return BWFGameScore(home: score.home, away: max(0, score.away - 1))
        }
    }
}

// MARK: - Reusable Replay Rally List Section View

struct ReplayRallyListSectionView: View {
    let state: ReplayRallyListLoadState
    let activeRallyID: UUID?
    let initialVisibleLimit: Int?
    let onSelectRally: (ReplayRallyItem) -> Void
    let onRetry: () -> Void

    @State private var selectedFilter: ReplayRallyFilter = .all
    @State private var selectedGame: Int?
    @State private var isExpanded = false

    init(
        state: ReplayRallyListLoadState,
        activeRallyID: UUID? = nil,
        initialVisibleLimit: Int? = nil,
        onSelectRally: @escaping (ReplayRallyItem) -> Void,
        onRetry: @escaping () -> Void
    ) {
        self.state = state
        self.activeRallyID = activeRallyID
        self.initialVisibleLimit = initialVisibleLimit
        self.onSelectRally = onSelectRally
        self.onRetry = onRetry
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            header
            content
        }
        .padding(Space.md)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                .stroke(Brand.hairline, lineWidth: 1)
        }
        .accessibilityIdentifier("kwils.replay.rally-list")
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: Space.xs) {
                headerTitle
                Spacer(minLength: Space.xs)
                headerBadge
            }
            VStack(alignment: .leading, spacing: Space.xs) {
                headerTitle
                headerBadge
            }
        }
    }

    private var headerTitle: some View {
        Label("回合列表", systemImage: "figure.badminton")
            .font(.subheadline.weight(.heavy))
            .foregroundStyle(Brand.textPrimary)
    }

    @ViewBuilder
    private var headerBadge: some View {
        if case .loaded(let list) = state, !list.isEmpty {
            let summary = list.availableGames.count > 1
                ? "\(list.availableGames.count) 局 · \(list.rallies.count) 回合"
                : "共 \(list.rallies.count) 回合"
            Text(summary)
                .font(.caption2.monospacedDigit().weight(.bold))
                .foregroundStyle(Brand.sport)
                .padding(.horizontal, Space.sm)
                .padding(.vertical, 4)
                .background(Brand.lime.opacity(0.18), in: Capsule())
        }
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .loading:
            loadingView
        case .failed(let message):
            errorView(message)
        case .loaded(let list):
            if list.isEmpty {
                emptyView
            } else {
                populatedView(list)
            }
        }
    }

    private var loadingView: some View {
        HStack(spacing: Space.sm) {
            ProgressView()
                .controlSize(.small)
            Text("正在整理本场回合列表…")
                .font(.caption)
                .foregroundStyle(Brand.textSecondary)
            Spacer(minLength: 0)
        }
        .padding(Space.sm)
        .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
        .accessibilityIdentifier("kwils.replay.rally-list.loading")
    }

    private var emptyView: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Label("本段录像暂无记分回合", systemImage: "list.bullet.rectangle")
                .font(.caption.weight(.bold))
                .foregroundStyle(Brand.textSecondary)
            Text("录制时使用比赛记分并写入会话时间轴后，这里会自动生成回合列表，支持按「我得分」「对手得分」「长回合」筛选复盘。无记分事件的录像不会生成模拟回合，也不编造拍数或失误。")
                .font(.caption2)
                .foregroundStyle(Brand.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.sm)
        .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
        .accessibilityIdentifier("kwils.replay.rally-list.empty")
    }

    private func errorView(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Brand.statusCritical)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                onRetry()
            } label: {
                Label("重新读取", systemImage: "arrow.clockwise")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Brand.textPrimary)
                    .padding(.horizontal, Space.md)
                    .frame(minHeight: 44)
                    .background(Brand.surface, in: Capsule())
                    .overlay { Capsule().stroke(Brand.hairline, lineWidth: 1) }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("kwils.replay.rally-list.retry")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.sm)
        .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
        .accessibilityIdentifier("kwils.replay.rally-list.error")
    }

    @ViewBuilder
    private func populatedView(_ list: ReplayRallyList) -> some View {
        let activeSelectedGame = selectedGame.flatMap { game in
            list.availableGames.contains(game) ? game : nil
        }
        let counts = list.filterCounts(gameNumber: activeSelectedGame)
        let filteredRallies = list.filteredRallies(
            filter: selectedFilter,
            gameNumber: activeSelectedGame
        )
        let visibleRallies: [ReplayRallyItem] = {
            guard !isExpanded, let limit = initialVisibleLimit, filteredRallies.count > limit else {
                return filteredRallies
            }
            return Array(filteredRallies.prefix(limit))
        }()

        VStack(alignment: .leading, spacing: Space.sm) {
            filterStrip(counts: counts)

            if list.availableGames.count > 1 {
                gameStrip(games: list.availableGames, activeSelectedGame: activeSelectedGame)
            }

            if selectedFilter == .longRallies, list.measurableDurationCount > 0 {
                longRallyThresholdNote(list)
            }

            if visibleRallies.isEmpty {
                filteredEmptyView(list: list)
            } else {
                VStack(spacing: Space.xs) {
                    ForEach(visibleRallies) { rally in
                        rallyRow(
                            rally,
                            isActive: activeRallyID == rally.id,
                            showGamesWon: list.availableGames.count > 1
                                || rally.gamesWon.home > 0
                                || rally.gamesWon.away > 0
                        )
                    }
                }
            }

            if let limit = initialVisibleLimit, filteredRallies.count > limit {
                Button {
                    isExpanded.toggle()
                } label: {
                    HStack(spacing: Space.xs) {
                        Text(isExpanded ? "收起回合列表" : "展开全部 \(filteredRallies.count) 个回合")
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    }
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Brand.sport)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("kwils.replay.rally-list.toggle-expand")
            }

            Text("注：当前基于本场记分事件与回合时长筛选；拍数与失误筛选需待 AI 击球识别达标后开放。")
                .font(.caption2)
                .foregroundStyle(Brand.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func filterStrip(counts: ReplayRallyFilterCounts) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.xs) {
                ForEach(ReplayRallyFilter.allCases) { filter in
                    let isSelected = selectedFilter == filter
                    filterChip(
                        title: "\(filter.label) (\(counts.count(for: filter)))",
                        isSelected: isSelected,
                        identifier: "kwils.replay.rally-filter.\(filter.rawValue)"
                    ) {
                        selectedFilter = filter
                    }
                }
            }
        }
    }

    private func gameStrip(games: [Int], activeSelectedGame: Int?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.xs) {
                filterChip(
                    title: "全部局",
                    isSelected: activeSelectedGame == nil,
                    identifier: "kwils.replay.rally-game.all"
                ) {
                    selectedGame = nil
                }
                ForEach(games, id: \.self) { game in
                    filterChip(
                        title: "第 \(game) 局",
                        isSelected: activeSelectedGame == game,
                        identifier: "kwils.replay.rally-game.\(game)"
                    ) {
                        selectedGame = game
                    }
                }
            }
        }
    }

    private func filterChip(
        title: String,
        isSelected: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(isSelected ? Brand.onAccent : Brand.textSecondary)
                .padding(.horizontal, Space.sm)
                .frame(minHeight: 44)
                .background(
                    isSelected ? Brand.lime : Brand.surfaceAlt,
                    in: Capsule()
                )
                .overlay {
                    Capsule().stroke(isSelected ? Brand.sport : Brand.hairline, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : AccessibilityTraits())
        .accessibilityIdentifier(identifier)
    }

    private func longRallyThresholdNote(_ list: ReplayRallyList) -> some View {
        let sourceNote: String
        if list.usesScoreIntervalDurations && list.usesExactRallyWindows {
            sourceNote = " · 含记分间隔估算"
        } else if list.usesScoreIntervalDurations {
            sourceNote = " · 按记分间隔计算"
        } else {
            sourceNote = ""
        }
        return Label(
            "长回合阈值 \(list.longRallyThreshold.summaryText)\(sourceNote)",
            systemImage: "timer"
        )
        .font(.caption2.weight(.semibold))
        .foregroundStyle(Brand.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.xs)
        .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
        .accessibilityIdentifier("kwils.replay.rally-list.threshold-note")
    }

    private func filteredEmptyView(list: ReplayRallyList) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text(filteredEmptyMessage(for: list))
                .font(.caption)
                .foregroundStyle(Brand.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            if selectedFilter != .all {
                Button {
                    selectedFilter = .all
                } label: {
                    Text("查看全部回合")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Brand.textPrimary)
                        .padding(.horizontal, Space.md)
                        .frame(minHeight: 44)
                        .background(Brand.surface, in: Capsule())
                        .overlay { Capsule().stroke(Brand.hairline, lineWidth: 1) }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("kwils.replay.rally-list.reset-filter")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.sm)
        .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
        .accessibilityIdentifier("kwils.replay.rally-list.filtered-empty")
    }

    private func filteredEmptyMessage(for list: ReplayRallyList) -> String {
        switch selectedFilter {
        case .all:
            return "当前范围暂无回合记录。"
        case .myPoints:
            return "当前范围暂无我方得分回合，可切换为「全部」查看整场。"
        case .opponentPoints:
            return "当前范围暂无对手得分回合，可切换为「全部」查看整场。"
        case .longRallies:
            if list.measurableDurationCount == 0 {
                return "本场回合暂无可用时长数据（如单分或未记录起点），暂无法筛选长回合。"
            }
            return "当前范围暂无达到 \(list.longRallyThreshold.thresholdSecondsText) 的长回合，可切换为「全部」查看整场。"
        }
    }

    private func rallyRow(
        _ rally: ReplayRallyItem,
        isActive: Bool,
        showGamesWon: Bool
    ) -> some View {
        Button {
            onSelectRally(rally)
        } label: {
            HStack(alignment: .center, spacing: Space.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(rally.seekTimestampText)
                        .font(.caption.monospacedDigit().weight(.heavy))
                        .foregroundStyle(isActive ? Brand.sport : Brand.textPrimary)
                    Text(rally.durationSource == .unavailable ? "记分时刻" : rally.seekLabel)
                        .font(.caption2)
                        .foregroundStyle(Brand.textSecondary)
                    Text("第 \(rally.gameNumber) 局 · #\(rally.rallyNumberInGame)")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Brand.textTertiary)
                }
                .frame(minWidth: 64, alignment: .leading)

                VStack(alignment: .leading, spacing: 4) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Space.xs) {
                            scoreLine(rally, showGamesWon: showGamesWon)
                            rallyBadges(rally)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            scoreLine(rally, showGamesWon: showGamesWon)
                            rallyBadges(rally)
                        }
                    }

                    Text(rally.detailSummaryText)
                        .font(.caption2)
                        .foregroundStyle(Brand.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: Space.xs)

                Image(systemName: isActive ? "waveform" : "play.circle.fill")
                    .font(.headline)
                    .foregroundStyle(isActive ? Brand.sport : Brand.textTertiary)
            }
            .padding(.horizontal, Space.sm)
            .padding(.vertical, Space.sm)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(
                isActive ? Brand.lime.opacity(0.14) : Brand.surfaceAlt,
                in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                    .stroke(
                        isActive
                            ? Brand.sport
                            : (rally.isLongRally ? Brand.statusWarning.opacity(0.45) : Brand.hairline),
                        lineWidth: isActive ? 1.5 : 1
                    )
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(rally.accessibilityLabelText)
        .accessibilityHint("双击从所示时间播放")
        .accessibilityIdentifier("kwils.replay.rally-item.\(rally.id.uuidString.lowercased())")
    }

    private func scoreLine(_ rally: ReplayRallyItem, showGamesWon: Bool) -> some View {
        HStack(spacing: Space.xs) {
            Text(rally.scoreText)
                .font(.subheadline.monospacedDigit().weight(.black))
                .foregroundStyle(Brand.textPrimary)
            if showGamesWon {
                Text(rally.gamesWonText)
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(Brand.textSecondary)
            }
        }
    }

    private func rallyBadges(_ rally: ReplayRallyItem) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                sideBadge(rally.scoringSide, text: rally.scoringSideBadgeText)
                if rally.isLongRally {
                    longRallyBadge
                }
                if let tag = rally.primaryCriticalTag {
                    criticalTagBadge(tag)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    sideBadge(rally.scoringSide, text: rally.scoringSideBadgeText)
                    if rally.isLongRally {
                        longRallyBadge
                    }
                }
                if let tag = rally.primaryCriticalTag {
                    criticalTagBadge(tag)
                }
            }
        }
    }

    private func sideBadge(_ side: MatchSide?, text: String) -> some View {
        let foreground: Color
        let background: Color
        switch side {
        case .home:
            foreground = Brand.sport
            background = Brand.lime.opacity(0.22)
        case .away:
            foreground = Brand.statusInfo
            background = Brand.statusInfo.opacity(0.16)
        case nil:
            foreground = Brand.textSecondary
            background = Brand.hairline.opacity(0.5)
        }
        return Text(text)
            .font(.caption2.weight(.heavy))
            .foregroundStyle(foreground)
            .padding(.horizontal, Space.xs)
            .padding(.vertical, 2)
            .background(background, in: Capsule())
    }

    private var longRallyBadge: some View {
        Text("长回合")
            .font(.caption2.weight(.heavy))
            .foregroundStyle(Brand.textPrimary)
            .padding(.horizontal, Space.xs)
            .padding(.vertical, 2)
            .background(Brand.statusWarning.opacity(0.22), in: Capsule())
    }

    private func criticalTagBadge(_ tag: ReplayScoreCriticalTag) -> some View {
        Text(tag.label)
            .font(.caption2.weight(.heavy))
            .foregroundStyle(ReplayScoreTagStyle.foreground(for: tag.kind))
            .padding(.horizontal, Space.xs)
            .padding(.vertical, 2)
            .background(ReplayScoreTagStyle.background(for: tag.kind), in: Capsule())
    }
}
