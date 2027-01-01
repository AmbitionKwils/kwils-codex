#if canImport(Charts)
import Charts
#endif
import Foundation
import SwiftUI

// ============================================================================
// M5 我的羽毛球生涯：生涯数据真实来源第一批
// ----------------------------------------------------------------------------
// 纯逻辑聚合层 + 我的页最小展示组件。
// 只读消费真实本地录像会话（AppStore.recordings / MediaStore.assets）与既有
// `<sessionDir>/metadata/analysis.json` 中的 `SessionEvent` / `SessionAnalysis`，
// 复用 `BWFScoreTimelineProjector` 消解 `point_undone` 撤销事件、区分完赛与未完赛、
// 支持同场重开多局段，并按自然日完成 7 / 30 / 90 天与全部窗口分桶。
// 对尚无已验证 AI 模型或球场物理标定证据的指标（杀球次数、移动距离）诚实标注
// 「测试版 · 暂无」，绝不生成 mock 数字。
// ============================================================================

enum ProfileCareerTrendMetric: String, CaseIterable, Identifiable, Sendable {
    case sessions
    case rallies
    case durationMinutes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sessions:
            return "场次"
        case .rallies:
            return "回合"
        case .durationMinutes:
            return "时长(分)"
        }
    }

    var unitSuffix: String {
        switch self {
        case .sessions:
            return "场"
        case .rallies:
            return "回合"
        case .durationMinutes:
            return "分钟"
        }
    }
}

enum ProfileCareerMetricAvailability: Equatable, Sendable {
    case verified(valueText: String, detailText: String)
    case unavailableBeta(badgeText: String, reasonText: String)

    var isVerified: Bool {
        if case .verified = self { return true }
        return false
    }

    var displayValueText: String {
        switch self {
        case .verified(let valueText, _):
            return valueText
        case .unavailableBeta:
            return "暂无"
        }
    }

    var badgeText: String? {
        switch self {
        case .verified:
            return nil
        case .unavailableBeta(let badgeText, _):
            return badgeText
        }
    }

    var detailText: String {
        switch self {
        case .verified(_, let detailText):
            return detailText
        case .unavailableBeta(_, let reasonText):
            return reasonText
        }
    }
}

enum ProfileCareerSessionOutcome: Equatable, Sendable {
    case won
    case lost
    case mixed(wins: Int, losses: Int, unfinished: Int)
    case unfinished
    case unscored

    var badgeText: String {
        switch self {
        case .won:
            return "胜"
        case .lost:
            return "负"
        case .mixed(let wins, let losses, let unfinished):
            var parts: [String] = []
            if wins > 0 || losses > 0 {
                parts.append("\(wins)胜\(losses)负")
            }
            if unfinished > 0 {
                parts.append("\(unfinished)未完赛")
            }
            return parts.isEmpty ? "已记分" : parts.joined(separator: "·")
        case .unfinished:
            return "未完赛"
        case .unscored:
            return "未记分"
        }
    }

    var hasCompletedDecision: Bool {
        switch self {
        case .won, .lost:
            return true
        case .mixed(let wins, let losses, _):
            return (wins + losses) > 0
        case .unfinished, .unscored:
            return false
        }
    }
}

struct ProfileCareerSessionInput: Identifiable, Equatable, Sendable {
    let id: UUID
    let sessionID: UUID?
    let title: String
    let courtName: String
    let recordedAt: Date
    let duration: TimeInterval
    let analysis: SessionAnalysis?
    let analysisCorrupted: Bool
    let legacyScoreline: String?

    init(
        id: UUID,
        sessionID: UUID? = nil,
        title: String,
        courtName: String = "",
        recordedAt: Date,
        duration: TimeInterval,
        analysis: SessionAnalysis? = nil,
        analysisCorrupted: Bool = false,
        legacyScoreline: String? = nil
    ) {
        self.id = id
        self.sessionID = sessionID
        self.title = title
        self.courtName = courtName
        self.recordedAt = recordedAt
        self.duration = duration
        self.analysis = analysis
        self.analysisCorrupted = analysisCorrupted
        self.legacyScoreline = legacyScoreline
    }
}

struct ProfileCareerSessionRecord: Identifiable, Equatable, Sendable {
    let id: UUID
    let sessionID: UUID?
    let title: String
    let courtName: String
    let recordedAt: Date
    let duration: TimeInterval
    let wins: Int
    let losses: Int
    let completedMatchesWithoutResult: Int
    let unfinishedMatches: Int
    let gamesWon: Int
    let gamesLost: Int
    let rallyCount: Int?
    let scoreline: String?
    let outcome: ProfileCareerSessionOutcome
    let analysisCorrupted: Bool

    var completedMatchCount: Int {
        wins + losses + completedMatchesWithoutResult
    }

    var hasScoreActivity: Bool {
        (wins + losses + unfinishedMatches) > 0 || (gamesWon + gamesLost) > 0
    }

    var displayTitle: String {
        let trimmedCourt = courtName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCourt.isEmpty, trimmedCourt != "未命名球场" {
            return trimmedCourt
        }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedTitle.isEmpty ? "羽毛球录像" : trimmedTitle
    }

    var durationText: String {
        ProfileCareerDurationFormatter.compactText(duration)
    }
}

struct ProfileCareerDayBucket: Identifiable, Equatable, Sendable {
    let id: String
    let dayStart: Date
    let dayEnd: Date
    let sessionCount: Int
    let wins: Int
    let losses: Int
    let unfinishedMatches: Int
    let gamesWon: Int
    let gamesLost: Int
    let rallyCount: Int
    let totalDuration: TimeInterval
}

struct ProfileCareerTrendBucket: Identifiable, Equatable, Sendable {
    let id: String
    let startDate: Date
    let endDate: Date
    let axisLabel: String
    let rangeLabel: String
    let sessionCount: Int
    let wins: Int
    let losses: Int
    let rallyCount: Int
    let totalDuration: TimeInterval

    var durationMinutes: Int {
        guard totalDuration > 0 else { return 0 }
        return max(1, Int((totalDuration / 60).rounded()))
    }

    func metricValue(for metric: ProfileCareerTrendMetric) -> Int {
        switch metric {
        case .sessions:
            return sessionCount
        case .rallies:
            return rallyCount
        case .durationMinutes:
            return totalDuration > 0 ? durationMinutes : 0
        }
    }

    func accessibilitySummary(for metric: ProfileCareerTrendMetric) -> String {
        let value = metricValue(for: metric)
        return "\(rangeLabel)，\(value) \(metric.unitSuffix)"
    }
}

struct ProfileCareerWindowSummary: Equatable, Sendable {
    let range: SportsAnalyticsRange
    let windowStart: Date?
    let windowEnd: Date?
    let sessionCount: Int
    let scoredSessionCount: Int
    let wins: Int
    let losses: Int
    let unfinishedMatchCount: Int
    let gamesWon: Int
    let gamesLost: Int
    let totalRallies: Int
    let sessionsWithRallyDataCount: Int
    let totalDuration: TimeInterval
    let activeDaysCount: Int
    let corruptedAnalysisCount: Int
    let dailyBuckets: [ProfileCareerDayBucket]
    let chartBuckets: [ProfileCareerTrendBucket]
    let recentSessions: [ProfileCareerSessionRecord]
    let smashCountMetric: ProfileCareerMetricAvailability
    let movementDistanceMetric: ProfileCareerMetricAvailability

    var isEmpty: Bool {
        sessionCount == 0
    }

    var completedMatchCount: Int {
        wins + losses
    }

    /// 仅基于已完赛（`match_completed`）场次计算真实胜率；无完赛场次时返回 `nil`，绝不伪造 0% 或 100%。
    var winRate: Double? {
        guard completedMatchCount > 0 else { return nil }
        return Double(wins) / Double(completedMatchCount)
    }

    var winRatePercentageText: String {
        guard let winRate else { return "暂无" }
        let percent = Int((winRate * 100).rounded())
        return "\(percent)%"
    }

    var matchRecordDetailText: String {
        if completedMatchCount > 0 {
            if unfinishedMatchCount > 0 {
                return "\(wins) 胜 \(losses) 负 · \(unfinishedMatchCount) 场未完赛"
            }
            return "\(wins) 胜 \(losses) 负"
        }
        if unfinishedMatchCount > 0 {
            return "\(unfinishedMatchCount) 场未完赛（不计入胜率）"
        }
        return "暂无已完赛记分"
    }

    var gamesRecordText: String {
        guard (gamesWon + gamesLost) > 0 else { return "暂无" }
        return "\(gamesWon) 胜 \(gamesLost) 负"
    }

    var gamesRecordDetailText: String {
        guard (gamesWon + gamesLost) > 0 else { return "开启比赛记分后统计局分" }
        return "累计打完 \(gamesWon + gamesLost) 局"
    }

    var totalRalliesText: String {
        guard sessionsWithRallyDataCount > 0 else { return "暂无" }
        return "\(totalRallies)"
    }

    var totalRalliesDetailText: String {
        guard sessionsWithRallyDataCount > 0 else { return "开启记分后自动统计回合" }
        return "来自 \(sessionsWithRallyDataCount) 场真实记录"
    }

    var durationText: String {
        ProfileCareerDurationFormatter.fullText(totalDuration)
    }

    var compactDurationText: String {
        ProfileCareerDurationFormatter.compactText(totalDuration)
    }

    var defaultTrendMetric: ProfileCareerTrendMetric {
        sessionsWithRallyDataCount > 0 && totalRallies > 0 ? .rallies : .sessions
    }

    static func empty(for range: SportsAnalyticsRange) -> Self {
        Self(
            range: range,
            windowStart: nil,
            windowEnd: nil,
            sessionCount: 0,
            scoredSessionCount: 0,
            wins: 0,
            losses: 0,
            unfinishedMatchCount: 0,
            gamesWon: 0,
            gamesLost: 0,
            totalRallies: 0,
            sessionsWithRallyDataCount: 0,
            totalDuration: 0,
            activeDaysCount: 0,
            corruptedAnalysisCount: 0,
            dailyBuckets: [],
            chartBuckets: [],
            recentSessions: [],
            smashCountMetric: ProfileCareerAggregator.defaultSmashMetric,
            movementDistanceMetric: ProfileCareerAggregator.defaultMovementDistanceMetric
        )
    }
}

struct ProfileCareerSnapshot: Equatable, Sendable {
    let sevenDays: ProfileCareerWindowSummary
    let thirtyDays: ProfileCareerWindowSummary
    let ninetyDays: ProfileCareerWindowSummary
    let allTime: ProfileCareerWindowSummary
    let completedTrainingSessions: [ProfileCareerSessionRecord]

    var isEmpty: Bool {
        allTime.isEmpty
    }

    func summary(for range: SportsAnalyticsRange) -> ProfileCareerWindowSummary {
        switch range {
        case .sevenDays:
            return sevenDays
        case .thirtyDays:
            return thirtyDays
        case .ninetyDays:
            return ninetyDays
        case .all:
            return allTime
        }
    }

    static let empty = Self(
        sevenDays: .empty(for: .sevenDays),
        thirtyDays: .empty(for: .thirtyDays),
        ninetyDays: .empty(for: .ninetyDays),
        allTime: .empty(for: .all),
        completedTrainingSessions: []
    )
}

enum ProfileCareerDurationFormatter {
    static func fullText(_ duration: TimeInterval) -> String {
        let safeSeconds = Int(max(0, duration.isFinite ? duration : 0).rounded())
        if safeSeconds == 0 {
            return "0 分钟"
        }
        if safeSeconds < 60 {
            return "\(safeSeconds) 秒"
        }
        let minutes = safeSeconds / 60
        if minutes >= 60 {
            return "\(minutes / 60) 小时 \(minutes % 60) 分"
        }
        return "\(minutes) 分钟"
    }

    static func compactText(_ duration: TimeInterval) -> String {
        let safeSeconds = Int(max(0, duration.isFinite ? duration : 0).rounded())
        if safeSeconds == 0 {
            return "0分"
        }
        if safeSeconds < 60 {
            return "\(safeSeconds)秒"
        }
        let minutes = safeSeconds / 60
        if minutes >= 60 {
            return "\(minutes / 60)小时\(minutes % 60)分"
        }
        return "\(minutes)分"
    }
}

// MARK: - Pure Logic Career Aggregator

enum ProfileCareerAggregator {
    static let defaultSmashMetric = ProfileCareerMetricAvailability.unavailableBeta(
        badgeText: "测试版 · 暂无",
        reasonText: "需羽球检测与击球分类模型达标后统计，当前不生成估算假数字。"
    )

    static let defaultMovementDistanceMetric = ProfileCareerMetricAvailability.unavailableBeta(
        badgeText: "测试版 · 暂无",
        reasonText: "需完成球场 4 点标定后按物理场地坐标换算米数，不以画面框位移指数冒充。"
    )

    private static let placeholderScorelines: Set<String> = [
        "待复盘",
        "待补充",
        "--",
        "—",
        "暂无"
    ]

    static func sanitizeScoreline(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              !placeholderScorelines.contains(trimmed) else {
            return nil
        }
        return trimmed
    }

    /// 评估单场真实会话：消解 `point_undone` 撤销分，支持同场重开多比赛段，严格区分完赛胜负与未完赛。
    static func evaluateSession(
        _ input: ProfileCareerSessionInput,
        perspectiveSide: MatchSide = .home
    ) -> ProfileCareerSessionRecord {
        let cleanDuration = (input.duration.isFinite && input.duration > 0) ? input.duration : 0
        let events = input.analysis?.events ?? []
        let effectiveScoreEvents = BWFScoreTimelineProjector.effectiveScoreEvents(
            from: events,
            collapseUndonePoints: true
        )

        let matchSegments = splitActiveMatchSegments(from: effectiveScoreEvents)

        var wins = 0
        var losses = 0
        var completedMatchesWithoutResult = 0
        var unfinishedMatches = 0
        var gamesWon = 0
        var gamesLost = 0
        var reconstructedMatchScorelines: [String] = []

        for segment in matchSegments {
            guard let last = segment.last else { continue }
            let resolvedGames = resolveCompletedGames(for: last)
            let myGames = perspectiveSide == .home ? resolvedGames.home : resolvedGames.away
            let opponentGames = perspectiveSide == .home ? resolvedGames.away : resolvedGames.home
            gamesWon += myGames
            gamesLost += opponentGames

            if last.matchPhase == "match_completed" {
                if let winner = resolveMatchWinner(for: last, resolvedGames: resolvedGames) {
                    if winner == perspectiveSide {
                        wins += 1
                    } else {
                        losses += 1
                    }
                } else {
                    unfinishedMatches += 1
                    completedMatchesWithoutResult += 1
                }
            } else {
                unfinishedMatches += 1
                if last.manuallyCompleted == true {
                    completedMatchesWithoutResult += 1
                }
            }

            if let segmentScoreline = reconstructScoreline(for: segment) {
                reconstructedMatchScorelines.append(segmentScoreline)
            }
        }

        let scoredPointCount = effectiveScoreEvents.reduce(0) { partial, event in
            if case .pointScored = event.action {
                return partial + 1
            }
            return partial
        }
        let segmentedRallyCount = events.isEmpty
            ? 0
            : BWFScoreTimelineProjector.alignRalliesWithScores(in: events).count
        let summaryRallyCount = input.analysis?.summary.rallyCount.flatMap { $0 > 0 ? $0 : nil }

        let rallyCount: Int?
        if scoredPointCount > 0 || segmentedRallyCount > 0 {
            rallyCount = max(scoredPointCount, segmentedRallyCount)
        } else if let summaryRallyCount {
            rallyCount = summaryRallyCount
        } else {
            rallyCount = nil
        }

        let hasRawScoreEvents = events.contains { $0.type == .scoreChanged }
        let hasUndoScoreEvents = events.contains {
            $0.type == .scoreChanged && $0.metadata[BWFScoreEventMetadataKey.action] == "point_undone"
        }

        let resolvedScoreline: String?
        if hasRawScoreEvents {
            if matchSegments.isEmpty {
                // 若存在记分事件但全部被撤销回 0-0，绝不保留过期 summary/legacy 比分串。
                resolvedScoreline = nil
            } else if hasUndoScoreEvents, !reconstructedMatchScorelines.isEmpty {
                resolvedScoreline = reconstructedMatchScorelines.joined(separator: " / ")
            } else if let analysisScoreline = sanitizeScoreline(input.analysis?.summary.scoreline) {
                resolvedScoreline = analysisScoreline
            } else if !reconstructedMatchScorelines.isEmpty {
                resolvedScoreline = reconstructedMatchScorelines.joined(separator: " / ")
            } else {
                resolvedScoreline = nil
            }
        } else {
            resolvedScoreline = sanitizeScoreline(input.analysis?.summary.scoreline)
                ?? sanitizeScoreline(input.legacyScoreline)
        }

        let outcome: ProfileCareerSessionOutcome
        let totalDecisions = wins + losses
        if totalDecisions == 0 && unfinishedMatches == 0 {
            outcome = .unscored
        } else if totalDecisions == 1 && unfinishedMatches == 0 {
            outcome = wins == 1 ? .won : .lost
        } else if totalDecisions == 0 && unfinishedMatches > 0 {
            outcome = .unfinished
        } else {
            outcome = .mixed(wins: wins, losses: losses, unfinished: unfinishedMatches)
        }

        return ProfileCareerSessionRecord(
            id: input.id,
            sessionID: input.sessionID,
            title: input.title,
            courtName: input.courtName,
            recordedAt: input.recordedAt,
            duration: cleanDuration,
            wins: wins,
            losses: losses,
            completedMatchesWithoutResult: completedMatchesWithoutResult,
            unfinishedMatches: unfinishedMatches,
            gamesWon: gamesWon,
            gamesLost: gamesLost,
            rallyCount: rallyCount,
            scoreline: resolvedScoreline,
            outcome: outcome,
            analysisCorrupted: input.analysisCorrupted
        )
    }

    /// 聚合全部时间窗（7天 / 30天 / 90天 / 全部）生涯快照。
    static func aggregate(
        sessions: [ProfileCareerSessionInput],
        referenceDate: Date = .now,
        calendar: Calendar = .autoupdatingCurrent,
        perspectiveSide: MatchSide = .home
    ) -> ProfileCareerSnapshot {
        var seenIDs = Set<UUID>()
        let deduplicated = sessions.filter { seenIDs.insert($0.id).inserted }
        let evaluated = deduplicated
            .map { evaluateSession($0, perspectiveSide: perspectiveSide) }
            .sorted { lhs, rhs in
                if lhs.recordedAt != rhs.recordedAt {
                    return lhs.recordedAt > rhs.recordedAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }

        return ProfileCareerSnapshot(
            sevenDays: buildFixedDayWindow(
                range: .sevenDays,
                dayCount: 7,
                chartSpanDays: 1,
                records: evaluated,
                referenceDate: referenceDate,
                calendar: calendar
            ),
            thirtyDays: buildFixedDayWindow(
                range: .thirtyDays,
                dayCount: 30,
                chartSpanDays: 5,
                records: evaluated,
                referenceDate: referenceDate,
                calendar: calendar
            ),
            ninetyDays: buildFixedDayWindow(
                range: .ninetyDays,
                dayCount: 90,
                chartSpanDays: 10,
                records: evaluated,
                referenceDate: referenceDate,
                calendar: calendar
            ),
            allTime: buildAllTimeWindow(
                records: evaluated,
                referenceDate: referenceDate,
                calendar: calendar
            ),
            completedTrainingSessions: evaluated.filter { $0.completedMatchCount > 0 }
        )
    }

    // MARK: - Private Match Segment Helpers

    private static func isPointScored(_ action: BWFScoreMutationAction) -> Bool {
        if case .pointScored = action { return true }
        return false
    }

    private static func hasMatchProgress(_ events: [BWFParsedScoreEvent]) -> Bool {
        events.contains { item in
            isPointScored(item.action) || item.score != .zero || item.gamesWon != .zero
        }
    }

    /// 提前完赛可以记录水平，但不改变生涯胜负统计。
    static func completedMatchLevels(from events: [SessionEvent]) -> [Int?] {
        let effective = BWFScoreTimelineProjector.effectiveScoreEvents(from: events)
        var levels: [Int?] = []
        for segment in splitActiveMatchSegments(from: effective) {
            guard let last = segment.last else { continue }
            let decided = last.matchPhase == "match_completed"
                && resolveMatchWinner(for: last, resolvedGames: resolveCompletedGames(for: last)) != nil
            if decided || last.manuallyCompleted == true {
                levels.append(last.matchLevel)
            }
        }
        return levels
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

    private static func resolveCompletedGames(for lastEvent: BWFParsedScoreEvent) -> BWFGameScore {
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

    private static func reconstructScoreline(for segment: [BWFParsedScoreEvent]) -> String? {
        var gameOrder: [Int] = []
        var latestScoreByGame: [Int: BWFGameScore] = [:]
        var hasNonZeroScore = false

        for event in segment {
            if latestScoreByGame[event.gameNumber] == nil {
                gameOrder.append(event.gameNumber)
            }
            latestScoreByGame[event.gameNumber] = event.score
            if event.score != .zero {
                hasNonZeroScore = true
            }
        }

        guard hasNonZeroScore else { return nil }
        let formattedGames = gameOrder.compactMap { game -> String? in
            guard let score = latestScoreByGame[game] else { return nil }
            if score == .zero && gameOrder.count > 1 && game == gameOrder.last {
                return nil
            }
            return score.formatted
        }
        return formattedGames.isEmpty ? nil : formattedGames.joined(separator: ", ")
    }

    // MARK: - Private Window & Calendar Bucketing Helpers

    private static func buildFixedDayWindow(
        range: SportsAnalyticsRange,
        dayCount: Int,
        chartSpanDays: Int,
        records: [ProfileCareerSessionRecord],
        referenceDate: Date,
        calendar: Calendar
    ) -> ProfileCareerWindowSummary {
        let todayStart = calendar.startOfDay(for: referenceDate)
        let windowStart = calendar.date(byAdding: .day, value: -(dayCount - 1), to: todayStart) ?? todayStart
        let windowEnd = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart.addingTimeInterval(86_400)

        let windowRecords = records.filter { record in
            record.recordedAt >= windowStart && record.recordedAt < windowEnd
        }

        var recordsByDayIndex: [Int: [ProfileCareerSessionRecord]] = [:]
        for record in windowRecords {
            let recordDayStart = calendar.startOfDay(for: record.recordedAt)
            if let dayOffset = calendar.dateComponents([.day], from: windowStart, to: recordDayStart).day,
               dayOffset >= 0,
               dayOffset < dayCount {
                recordsByDayIndex[dayOffset, default: []].append(record)
            }
        }

        var dailyBuckets: [ProfileCareerDayBucket] = []
        dailyBuckets.reserveCapacity(dayCount)
        for offset in 0..<dayCount {
            let dayStart = calendar.date(byAdding: .day, value: offset, to: windowStart) ?? windowStart
            let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
            let dayRecords = recordsByDayIndex[offset] ?? []
            dailyBuckets.append(makeDayBucket(dayStart: dayStart, dayEnd: dayEnd, records: dayRecords, calendar: calendar))
        }

        let span = max(1, chartSpanDays)
        var chartBuckets: [ProfileCareerTrendBucket] = []
        var index = 0
        while index < dailyBuckets.count {
            let sliceEnd = min(index + span, dailyBuckets.count)
            let slice = Array(dailyBuckets[index..<sliceEnd])
            if let first = slice.first, let last = slice.last {
                let axisLabel = monthDayText(last.dayStart, calendar: calendar)
                let rangeLabel = slice.count == 1
                    ? monthDayText(first.dayStart, calendar: calendar)
                    : "\(monthDayText(first.dayStart, calendar: calendar)) - \(monthDayText(last.dayStart, calendar: calendar))"
                chartBuckets.append(
                    ProfileCareerTrendBucket(
                        id: "\(range.rawValue)-\(index)",
                        startDate: first.dayStart,
                        endDate: last.dayEnd,
                        axisLabel: axisLabel,
                        rangeLabel: rangeLabel,
                        sessionCount: slice.reduce(0) { $0 + $1.sessionCount },
                        wins: slice.reduce(0) { $0 + $1.wins },
                        losses: slice.reduce(0) { $0 + $1.losses },
                        rallyCount: slice.reduce(0) { $0 + $1.rallyCount },
                        totalDuration: slice.reduce(0) { $0 + $1.totalDuration }
                    )
                )
            }
            index = sliceEnd
        }

        return summarizeWindow(
            range: range,
            windowStart: windowStart,
            windowEnd: windowEnd,
            records: windowRecords,
            dailyBuckets: dailyBuckets,
            chartBuckets: chartBuckets
        )
    }

    private static func buildAllTimeWindow(
        records: [ProfileCareerSessionRecord],
        referenceDate: Date,
        calendar: Calendar
    ) -> ProfileCareerWindowSummary {
        guard !records.isEmpty else {
            return .empty(for: .all)
        }

        var groupedByDay: [Date: [ProfileCareerSessionRecord]] = [:]
        for record in records {
            let dayStart = calendar.startOfDay(for: record.recordedAt)
            groupedByDay[dayStart, default: []].append(record)
        }

        let sortedDayStarts = groupedByDay.keys.sorted()
        let dailyBuckets: [ProfileCareerDayBucket] = sortedDayStarts.map { dayStart in
            let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
            return makeDayBucket(
                dayStart: dayStart,
                dayEnd: dayEnd,
                records: groupedByDay[dayStart] ?? [],
                calendar: calendar
            )
        }

        struct MonthKey: Hashable, Comparable {
            let year: Int
            let month: Int

            static func < (lhs: MonthKey, rhs: MonthKey) -> Bool {
                if lhs.year != rhs.year { return lhs.year < rhs.year }
                return lhs.month < rhs.month
            }
        }

        var groupedByMonth: [MonthKey: [ProfileCareerDayBucket]] = [:]
        for bucket in dailyBuckets {
            let comps = calendar.dateComponents([.year, .month], from: bucket.dayStart)
            let key = MonthKey(year: comps.year ?? 1970, month: comps.month ?? 1)
            groupedByMonth[key, default: []].append(bucket)
        }

        let sortedMonths = groupedByMonth.keys.sorted()
        let spansMultipleYears = Set(sortedMonths.map(\.year)).count > 1
        let chartBuckets: [ProfileCareerTrendBucket] = sortedMonths.compactMap { key in
            let buckets = groupedByMonth[key] ?? []
            guard let first = buckets.first, let last = buckets.last else { return nil }
            let shortYear = key.year % 100
            let axisLabel = spansMultipleYears
                ? String(format: "%02d/%d", shortYear, key.month)
                : "\(key.month)月"
            let rangeLabel = "\(key.year)年\(key.month)月"
            return ProfileCareerTrendBucket(
                id: String(format: "all-%04d-%02d", key.year, key.month),
                startDate: first.dayStart,
                endDate: last.dayEnd,
                axisLabel: axisLabel,
                rangeLabel: rangeLabel,
                sessionCount: buckets.reduce(0) { $0 + $1.sessionCount },
                wins: buckets.reduce(0) { $0 + $1.wins },
                losses: buckets.reduce(0) { $0 + $1.losses },
                rallyCount: buckets.reduce(0) { $0 + $1.rallyCount },
                totalDuration: buckets.reduce(0) { $0 + $1.totalDuration }
            )
        }

        let windowStart = sortedDayStarts.first
        let latestDayStart = sortedDayStarts.last ?? calendar.startOfDay(for: referenceDate)
        let windowEnd = calendar.date(byAdding: .day, value: 1, to: latestDayStart)

        return summarizeWindow(
            range: .all,
            windowStart: windowStart,
            windowEnd: windowEnd,
            records: records,
            dailyBuckets: dailyBuckets,
            chartBuckets: chartBuckets
        )
    }

    private static func makeDayBucket(
        dayStart: Date,
        dayEnd: Date,
        records: [ProfileCareerSessionRecord],
        calendar: Calendar
    ) -> ProfileCareerDayBucket {
        let comps = calendar.dateComponents([.year, .month, .day], from: dayStart)
        let id = String(
            format: "%04d-%02d-%02d",
            comps.year ?? 1970,
            comps.month ?? 1,
            comps.day ?? 1
        )
        return ProfileCareerDayBucket(
            id: id,
            dayStart: dayStart,
            dayEnd: dayEnd,
            sessionCount: records.count,
            wins: records.reduce(0) { $0 + $1.wins },
            losses: records.reduce(0) { $0 + $1.losses },
            unfinishedMatches: records.reduce(0) { $0 + $1.unfinishedMatches },
            gamesWon: records.reduce(0) { $0 + $1.gamesWon },
            gamesLost: records.reduce(0) { $0 + $1.gamesLost },
            rallyCount: records.reduce(0) { $0 + ($1.rallyCount ?? 0) },
            totalDuration: records.reduce(0) { $0 + $1.duration }
        )
    }

    private static func summarizeWindow(
        range: SportsAnalyticsRange,
        windowStart: Date?,
        windowEnd: Date?,
        records: [ProfileCareerSessionRecord],
        dailyBuckets: [ProfileCareerDayBucket],
        chartBuckets: [ProfileCareerTrendBucket]
    ) -> ProfileCareerWindowSummary {
        let activeDaysCount = dailyBuckets.reduce(0) { partial, bucket in
            partial + (bucket.sessionCount > 0 ? 1 : 0)
        }
        return ProfileCareerWindowSummary(
            range: range,
            windowStart: windowStart,
            windowEnd: windowEnd,
            sessionCount: records.count,
            scoredSessionCount: records.reduce(0) { $0 + ($1.hasScoreActivity ? 1 : 0) },
            wins: records.reduce(0) { $0 + $1.wins },
            losses: records.reduce(0) { $0 + $1.losses },
            unfinishedMatchCount: records.reduce(0) { $0 + $1.unfinishedMatches },
            gamesWon: records.reduce(0) { $0 + $1.gamesWon },
            gamesLost: records.reduce(0) { $0 + $1.gamesLost },
            totalRallies: records.reduce(0) { $0 + ($1.rallyCount ?? 0) },
            sessionsWithRallyDataCount: records.reduce(0) { $0 + ($1.rallyCount != nil ? 1 : 0) },
            totalDuration: records.reduce(0) { $0 + $1.duration },
            activeDaysCount: activeDaysCount,
            corruptedAnalysisCount: records.reduce(0) { $0 + ($1.analysisCorrupted ? 1 : 0) },
            dailyBuckets: dailyBuckets,
            chartBuckets: chartBuckets,
            recentSessions: Array(records.prefix(5)),
            smashCountMetric: defaultSmashMetric,
            movementDistanceMetric: defaultMovementDistanceMetric
        )
    }

    private static func monthDayText(_ date: Date, calendar: Calendar) -> String {
        let comps = calendar.dateComponents([.month, .day], from: date)
        return "\(comps.month ?? 1)/\(comps.day ?? 1)"
    }
}

// MARK: - Real Local Session Discovery & Analysis Loader

struct ProfileCareerSessionCandidate: Identifiable, Equatable, Sendable {
    let id: UUID
    let sessionID: UUID?
    let assetID: UUID
    let title: String
    let courtName: String
    let recordedAt: Date
    let duration: TimeInterval
    let localVideoURL: URL?
    let legacyScoreline: String?
}

struct ProfileCareerRefreshToken: Equatable, Sendable {
    struct Entry: Equatable, Sendable {
        let id: UUID
        let durationSeconds: Int
        let scoreline: String
    }

    let entries: [Entry]

    var hasLocalCandidates: Bool {
        !entries.isEmpty
    }

    static func make(recordings: [Recording], assets: [RecordingAsset]) -> Self {
        let candidates = ProfileCareerInputCollector.collectCandidates(
            recordings: recordings,
            assets: assets
        )
        return Self(
            entries: candidates.map { candidate in
                Entry(
                    id: candidate.id,
                    durationSeconds: Int(max(0, candidate.duration).rounded()),
                    scoreline: candidate.legacyScoreline ?? ""
                )
            }
        )
    }
}

enum ProfileCareerInputCollector {
    /// 收集并去重本机真实羽毛球录像会话：
    /// - 严格过滤 `RecordingSource.demo` 演示数据；
    /// - 严格过滤 `sourceHighlightClipID != nil` 与 `derived` 派生高光/社区转码切片，防止一场比赛被重复计数；
    /// - 严格过滤无本地文件、无远端 ID 且无 `sessionID` 的 `MediaStore.seedDemo()` 预览占位资产。
    static func collectCandidates(
        recordings: [Recording],
        assets: [RecordingAsset]
    ) -> [ProfileCareerSessionCandidate] {
        let derivedAssetIDs = Set(assets.flatMap { $0.derived.map(\.id) })
        let videoAssets = assets.filter { asset in
            guard asset.kind == .video,
                  !derivedAssetIDs.contains(asset.id) else {
                return false
            }
            let hasLocalPath = asset.localPath?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            let hasBackingEvidence = asset.sessionID != nil || hasLocalPath || asset.remoteID != nil
            guard hasBackingEvidence else {
                return false
            }
            if asset.captureMode == .highlight, asset.title.hasSuffix("· Community") {
                return false
            }
            return true
        }

        var assetsByID: [UUID: RecordingAsset] = [:]
        var assetsByPath: [String: RecordingAsset] = [:]
        for asset in videoAssets {
            assetsByID[asset.id] = asset
            if let normalizedPath = normalizedFilePath(asset.localURL) {
                assetsByPath[normalizedPath] = asset
            }
        }

        var seenIDs = Set<UUID>()
        var seenSessionIDs = Set<UUID>()
        var seenPaths = Set<String>()
        var candidates: [ProfileCareerSessionCandidate] = []

        for recording in recordings {
            guard recording.source != .demo,
                  recording.sourceHighlightClipID == nil else {
                continue
            }
            let hasLocalPath = recording.localURLString?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            guard hasLocalPath || recording.remoteID != nil else {
                continue
            }
            guard seenIDs.insert(recording.id).inserted else {
                continue
            }

            let recordingPath = normalizedFilePath(recording.localURL)
            if let recordingPath, !seenPaths.insert(recordingPath).inserted {
                continue
            }

            let matchedAsset = assetsByID[recording.id] ?? recordingPath.flatMap { assetsByPath[$0] }
            if let matchedAsset {
                seenIDs.insert(matchedAsset.id)
                if let sessionID = matchedAsset.sessionID {
                    seenSessionIDs.insert(sessionID)
                }
                if let assetPath = normalizedFilePath(matchedAsset.localURL) {
                    seenPaths.insert(assetPath)
                }
            }

            let resolvedDuration = recording.duration > 0
                ? recording.duration
                : (matchedAsset?.duration ?? 0)

            candidates.append(
                ProfileCareerSessionCandidate(
                    id: recording.id,
                    sessionID: matchedAsset?.sessionID,
                    assetID: matchedAsset?.id ?? recording.id,
                    title: recording.title,
                    courtName: recording.courtName,
                    recordedAt: recording.createdAt,
                    duration: resolvedDuration,
                    localVideoURL: recording.localURL ?? matchedAsset?.localURL,
                    legacyScoreline: recording.scoreline
                )
            )
        }

        for asset in videoAssets {
            guard !seenIDs.contains(asset.id) else { continue }
            if let sessionID = asset.sessionID, seenSessionIDs.contains(sessionID) {
                continue
            }
            let assetPath = normalizedFilePath(asset.localURL)
            if let assetPath, seenPaths.contains(assetPath) {
                continue
            }

            seenIDs.insert(asset.id)
            if let sessionID = asset.sessionID {
                seenSessionIDs.insert(sessionID)
            }
            if let assetPath {
                seenPaths.insert(assetPath)
            }

            candidates.append(
                ProfileCareerSessionCandidate(
                    id: asset.id,
                    sessionID: asset.sessionID,
                    assetID: asset.id,
                    title: asset.title,
                    courtName: asset.courtName,
                    recordedAt: asset.createdAt,
                    duration: asset.duration,
                    localVideoURL: asset.localURL,
                    legacyScoreline: nil
                )
            )
        }

        return candidates
    }

    private static func normalizedFilePath(_ url: URL?) -> String? {
        guard let url, url.isFileURL else { return nil }
        let path = url.standardizedFileURL.path
        return path.isEmpty ? nil : path
    }
}

struct ProfileCareerLocalLoader: Sendable {
    let analysisReader: any SessionAnalysisReading

    init(analysisReader: any SessionAnalysisReading = LocalSessionAnalysisReader()) {
        self.analysisReader = analysisReader
    }

    func loadSnapshot(
        candidates: [ProfileCareerSessionCandidate],
        referenceDate: Date = .now,
        calendar: Calendar = .autoupdatingCurrent,
        perspectiveSide: MatchSide = .home
    ) async -> ProfileCareerSnapshot {
        guard !candidates.isEmpty else {
            return .empty
        }

        var inputs: [ProfileCareerSessionInput] = []
        inputs.reserveCapacity(candidates.count)

        for candidate in candidates {
            let lookup = await analysisReader.loadAnalysis(
                sessionID: candidate.sessionID,
                assetID: candidate.assetID,
                localVideoURL: candidate.localVideoURL
            )
            let analysis: SessionAnalysis?
            let corrupted: Bool
            switch lookup {
            case .loaded(let loaded, _):
                analysis = loaded
                corrupted = false
            case .missing:
                analysis = nil
                corrupted = false
            case .failed:
                analysis = nil
                corrupted = true
            }

            inputs.append(
                ProfileCareerSessionInput(
                    id: candidate.id,
                    sessionID: candidate.sessionID,
                    title: candidate.title,
                    courtName: candidate.courtName,
                    recordedAt: candidate.recordedAt,
                    duration: candidate.duration,
                    analysis: analysis,
                    analysisCorrupted: corrupted,
                    legacyScoreline: candidate.legacyScoreline
                )
            )
        }

        return ProfileCareerAggregator.aggregate(
            sessions: inputs,
            referenceDate: referenceDate,
            calendar: calendar,
            perspectiveSide: perspectiveSide
        )
    }
}

// MARK: - Profile Career UI Components (Semantic Tokens + Dynamic Type + Swift Charts)

struct ProfileCareerEntryCardContent: View {
    let careerSnapshot: ProfileCareerSnapshot
    let remoteSummary: UserSportsSummary?
    let isAuthenticated: Bool
    let isLoading: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        ReferenceCard {
            if !careerSnapshot.isEmpty {
                populatedBody
            } else {
                compactHeaderOnlyBody
            }
        }
    }

    private var compactHeaderOnlyBody: some View {
        HStack(spacing: Space.md) {
            iconBadge
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text("羽毛球生涯")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(ReferenceDesign.ink)
                    if isLoading {
                        ProgressView()
                            .controlSize(.mini)
                    }
                }
                Text(compactSubtitleText)
                    .font(.caption)
                    .foregroundStyle(ReferenceDesign.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.bold))
                .foregroundStyle(ReferenceDesign.tertiary)
        }
        .padding(15)
        .frame(minHeight: 44)
    }

    private var populatedBody: some View {
        let allTime = careerSnapshot.allTime
        let thirtyDays = careerSnapshot.thirtyDays
        return VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                iconBadge
                VStack(alignment: .leading, spacing: 2) {
                    Text("羽毛球生涯")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(ReferenceDesign.ink)
                    Text("近 30 天 \(thirtyDays.sessionCount) 场 · 局分 \(allTime.gamesRecordText)")
                        .font(.caption)
                        .foregroundStyle(ReferenceDesign.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 4)
                HStack(spacing: 4) {
                    Text("趋势")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ReferenceDesign.secondary)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(ReferenceDesign.tertiary)
                }
            }

            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    entryInlineStat("总场次", "\(allTime.sessionCount) 场")
                    entryInlineStat("胜率", allTime.winRatePercentageText)
                    entryInlineStat("总回合", allTime.totalRalliesText)
                    entryInlineStat("总时长", allTime.compactDurationText)
                }
            } else {
                HStack(spacing: 8) {
                    entryStatPill(title: "总场次", value: "\(allTime.sessionCount)")
                    entryStatPill(title: "胜率", value: allTime.winRatePercentageText)
                    entryStatPill(title: "总回合", value: allTime.totalRalliesText)
                    entryStatPill(title: "时长", value: allTime.compactDurationText)
                }
            }
        }
        .padding(15)
        .frame(minHeight: 44)
    }

    private var compactSubtitleText: String {
        if let remoteSummary, !remoteSummary.isEmpty {
            return "云端同步 \(remoteSummary.sessionCount) 场 · \(ProfileCareerDurationFormatter.fullText(remoteSummary.totalDuration))"
        }
        if isLoading {
            return "正在读取本机录像与记分记录…"
        }
        return isAuthenticated
            ? "暂无真实录像与记分数据 · 录完第一场自动统计"
            : "本机录像与记分完赛后自动统计场次、胜率与趋势"
    }

    private var iconBadge: some View {
        Image(systemName: "figure.badminton")
            .font(.title3.weight(.bold))
            .foregroundStyle(ReferenceDesign.ink)
            .frame(width: 46, height: 46)
            .background(ReferenceDesign.lime.opacity(0.2), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }

    private func entryStatPill(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(ReferenceDesign.secondary)
                .lineLimit(1)
            Text(value)
                .font(.subheadline.weight(.bold))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(ReferenceDesign.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func entryInlineStat(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(ReferenceDesign.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(ReferenceDesign.ink)
        }
    }
}

struct ProfileCareerDashboardSection: View {
    let careerSnapshot: ProfileCareerSnapshot
    let selectedRange: SportsAnalyticsRange
    let remoteSummary: UserSportsSummary?
    let sportProfile: UserSportProfile?
    let isAuthenticated: Bool
    let isLoading: Bool
    let errorMessage: String?
    let onSelectRange: (SportsAnalyticsRange) -> Void
    let onRetry: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selectedTrendMetric: ProfileCareerTrendMetric?

    private var windowSummary: ProfileCareerWindowSummary {
        careerSnapshot.summary(for: selectedRange)
    }

    private var activeTrendMetric: ProfileCareerTrendMetric {
        selectedTrendMetric ?? windowSummary.defaultTrendMetric
    }

    private var metricColumns: [GridItem] {
        if dynamicTypeSize.isAccessibilitySize {
            return [GridItem(.flexible())]
        }
        return [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            rangePicker
            sourceStatusBanner

            if isLoading && careerSnapshot.isEmpty && (remoteSummary?.isEmpty ?? true) {
                loadingCard
            } else if !careerSnapshot.isEmpty {
                localCareerContent
            } else if let remoteSummary, !remoteSummary.isEmpty {
                remoteFallbackCard(remoteSummary)
                unavailableBetaMetricsCard(
                    smashMetric: ProfileCareerAggregator.defaultSmashMetric,
                    movementMetric: ProfileCareerAggregator.defaultMovementDistanceMetric
                )
            } else {
                EmptyStateCard(
                    icon: "figure.badminton",
                    title: "还没有运动数据",
                    message: "完成真实录像（比赛模式开启记分可统计胜率、局分与回合）后，这里会自动聚合场次与 7 / 30 / 90 天趋势，不使用模拟数字。",
                    action: nil,
                    actionTitle: ""
                )
                unavailableBetaMetricsCard(
                    smashMetric: ProfileCareerAggregator.defaultSmashMetric,
                    movementMetric: ProfileCareerAggregator.defaultMovementDistanceMetric
                )
            }

            if let errorMessage, isAuthenticated {
                errorRecoveryBanner(errorMessage)
            }

            if let sportProfile {
                sportProfileCard(sportProfile)
            }
        }
    }

    private var rangePicker: some View {
        Picker(
            "时间范围",
            selection: Binding(
                get: { selectedRange },
                set: { onSelectRange($0) }
            )
        ) {
            ForEach(SportsAnalyticsRange.allCases, id: \.self) { range in
                Text(range.title).tag(range)
            }
        }
        .pickerStyle(.segmented)
        .frame(minHeight: 44)
        .accessibilityIdentifier("kwils.profile.career.range")
    }

    private var sourceStatusBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: isAuthenticated ? "checkmark.shield.fill" : "internaldrive.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(ReferenceDesign.limeDark)
            Text(
                isAuthenticated
                    ? "数据来自真实录像与 BWF 记分事件，离线也可查看本机生涯。"
                    : "本机实测数据 · 离线与游客模式均真实统计，不依赖云端假数据。"
            )
            .font(.caption)
            .foregroundStyle(ReferenceDesign.secondary)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var loadingCard: some View {
        ReferenceCard {
            HStack(spacing: 12) {
                ProgressView()
                Text("正在聚合真实录像与记分事件…")
                    .font(.subheadline)
                    .foregroundStyle(ReferenceDesign.secondary)
                Spacer()
            }
            .padding(16)
        }
    }

    @ViewBuilder
    private var localCareerContent: some View {
        if windowSummary.corruptedAnalysisCount > 0 {
            corruptedFileWarningBanner(count: windowSummary.corruptedAnalysisCount)
        }

        if windowSummary.isEmpty {
            ReferenceCard {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(selectedRange.title)内暂无新场次")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(ReferenceDesign.ink)
                    Text("历史累计已有 \(careerSnapshot.allTime.sessionCount) 场录像记录，可切换至更长时间范围查看。")
                        .font(.footnote)
                        .foregroundStyle(ReferenceDesign.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(15)
            }
        }

        coreMetricsGrid
        trendChartCard
        unavailableBetaMetricsCard(
            smashMetric: windowSummary.smashCountMetric,
            movementMetric: windowSummary.movementDistanceMetric
        )

        if !windowSummary.recentSessions.isEmpty {
            recentSessionsCard(windowSummary.recentSessions)
        }
    }

    private var coreMetricsGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: metricColumns, spacing: 10) {
                careerMetricTile(
                    title: "总场次",
                    value: "\(windowSummary.sessionCount)",
                    unit: "场",
                    detail: windowSummary.scoredSessionCount > 0
                        ? "含 \(windowSummary.scoredSessionCount) 场记分"
                        : "自由录制 · 未开记分",
                    identifier: "kwils.profile.career.sessions"
                )
                careerMetricTile(
                    title: "比赛胜率",
                    value: windowSummary.winRatePercentageText,
                    unit: nil,
                    detail: windowSummary.matchRecordDetailText,
                    identifier: "kwils.profile.career.winrate"
                )
                careerMetricTile(
                    title: "总回合",
                    value: windowSummary.totalRalliesText,
                    unit: windowSummary.sessionsWithRallyDataCount > 0 ? "拍/分" : nil,
                    detail: windowSummary.totalRalliesDetailText,
                    identifier: "kwils.profile.career.rallies"
                )
                careerMetricTile(
                    title: "运动时长",
                    value: windowSummary.compactDurationText,
                    unit: nil,
                    detail: "活跃 \(windowSummary.activeDaysCount) 天 · 局分 \(windowSummary.gamesRecordText)",
                    identifier: "kwils.profile.career.duration"
                )
            }
        }
    }

    private func careerMetricTile(
        title: String,
        value: String,
        unit: String?,
        detail: String,
        identifier: String
    ) -> some View {
        ReferenceCard {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ReferenceDesign.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value)
                        .font(.title2.weight(.bold))
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .foregroundStyle(ReferenceDesign.ink)
                    if let unit {
                        Text(unit)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ReferenceDesign.secondary)
                    }
                }
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(ReferenceDesign.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    private var trendChartCard: some View {
        ReferenceCard {
            VStack(alignment: .leading, spacing: 12) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center) {
                        trendHeaderTitle
                        Spacer(minLength: 8)
                        trendMetricSelector
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        trendHeaderTitle
                        trendMetricSelector
                    }
                }

                if windowSummary.chartBuckets.isEmpty || windowSummary.isEmpty {
                    Text("当前时间窗暂无可绘制的真实趋势记录。")
                        .font(.footnote)
                        .foregroundStyle(ReferenceDesign.secondary)
                        .padding(.vertical, 12)
                } else if activeTrendMetric == .rallies && windowSummary.sessionsWithRallyDataCount == 0 {
                    Text("当前时间窗内的录像未开启记分，暂无回合趋势；可切换查看「场次」或「时长(分)」。")
                        .font(.footnote)
                        .foregroundStyle(ReferenceDesign.secondary)
                        .padding(.vertical, 12)
                } else {
                    ProfileCareerTrendChartView(
                        buckets: windowSummary.chartBuckets,
                        metric: activeTrendMetric
                    )
                }
            }
            .padding(15)
        }
        .accessibilityIdentifier("kwils.profile.career.trend")
    }

    private var trendHeaderTitle: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(selectedRange.title)趋势")
                .font(.headline.weight(.bold))
                .foregroundStyle(ReferenceDesign.ink)
            Text("按自然日分桶聚合，跨零点场次严格归入各自日期")
                .font(.caption2)
                .foregroundStyle(ReferenceDesign.secondary)
        }
    }

    private var trendMetricSelector: some View {
        HStack(spacing: 6) {
            ForEach(ProfileCareerTrendMetric.allCases) { metric in
                let isSelected = activeTrendMetric == metric
                Button {
                    selectedTrendMetric = metric
                } label: {
                    Text(metric.title)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(isSelected ? ReferenceDesign.onAccent : ReferenceDesign.secondary)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 44)
                        .background(
                            isSelected ? ReferenceDesign.lime : ReferenceDesign.canvas,
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func unavailableBetaMetricsCard(
        smashMetric: ProfileCareerMetricAvailability,
        movementMetric: ProfileCareerMetricAvailability
    ) -> some View {
        ReferenceCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("AI 进阶技术指标")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(ReferenceDesign.ink)
                    Spacer()
                    Text("测试版诚实披露")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(ReferenceDesign.statusWarning)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(ReferenceDesign.statusWarning.opacity(0.14), in: Capsule())
                }

                unavailableMetricRow(
                    icon: "bolt.horizontal.fill",
                    title: "杀球次数",
                    metric: smashMetric
                )
                Divider()
                    .overlay(ReferenceDesign.line)
                unavailableMetricRow(
                    icon: "figure.run",
                    title: "移动距离",
                    metric: movementMetric
                )
            }
            .padding(15)
        }
        .accessibilityIdentifier("kwils.profile.career.beta-metrics")
    }

    private func unavailableMetricRow(
        icon: String,
        title: String,
        metric: ProfileCareerMetricAvailability
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ReferenceDesign.secondary)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ReferenceDesign.ink)
                Spacer()
                if let badge = metric.badgeText {
                    Text(badge)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(ReferenceDesign.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(ReferenceDesign.canvas, in: Capsule())
                } else {
                    Text(metric.displayValueText)
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(ReferenceDesign.ink)
                }
            }
            Text(metric.detailText)
                .font(.caption)
                .foregroundStyle(ReferenceDesign.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func recentSessionsCard(_ sessions: [ProfileCareerSessionRecord]) -> some View {
        ReferenceCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("最近真实场次")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(ReferenceDesign.ink)

                ForEach(Array(sessions.enumerated()), id: \.element.id) { index, session in
                    if index > 0 {
                        Divider().overlay(ReferenceDesign.line)
                    }
                    recentSessionRow(session)
                }
            }
            .padding(15)
        }
    }

    private func recentSessionRow(_ session: ProfileCareerSessionRecord) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(session.displayTitle)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(ReferenceDesign.ink)
                    .lineLimit(2)
                Spacer(minLength: 6)
                outcomeBadge(session.outcome)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    sessionMetaItems(session)
                }
                VStack(alignment: .leading, spacing: 4) {
                    sessionMetaItems(session)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func sessionMetaItems(_ session: ProfileCareerSessionRecord) -> some View {
        Text(session.recordedAt.formatted(.dateTime.month().day().hour().minute()))
            .font(.caption)
            .foregroundStyle(ReferenceDesign.secondary)
        Text("时长 \(session.durationText)")
            .font(.caption)
            .foregroundStyle(ReferenceDesign.secondary)
        if let scoreline = session.scoreline {
            Text("比分 \(scoreline)")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(ReferenceDesign.ink)
        }
        if let rallies = session.rallyCount {
            Text("\(rallies) 回合")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(ReferenceDesign.secondary)
        }
    }

    private func outcomeBadge(_ outcome: ProfileCareerSessionOutcome) -> some View {
        let foreground: Color
        let background: Color
        switch outcome {
        case .won:
            foreground = ReferenceDesign.statusSuccess
            background = ReferenceDesign.statusSuccess.opacity(0.14)
        case .lost:
            foreground = ReferenceDesign.statusCritical
            background = ReferenceDesign.statusCritical.opacity(0.14)
        case .mixed:
            foreground = ReferenceDesign.statusInfo
            background = ReferenceDesign.statusInfo.opacity(0.14)
        case .unfinished:
            foreground = ReferenceDesign.statusWarning
            background = ReferenceDesign.statusWarning.opacity(0.16)
        case .unscored:
            foreground = ReferenceDesign.secondary
            background = ReferenceDesign.canvas
        }
        return Text(outcome.badgeText)
            .font(.caption2.weight(.bold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(background, in: Capsule())
    }

    private func remoteFallbackCard(_ summary: UserSportsSummary) -> some View {
        ReferenceCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("云端已同步运动概览")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(ReferenceDesign.ink)
                remoteMetricRow("训练场次", "\(summary.sessionCount) 场")
                remoteMetricRow("录像时长", ProfileCareerDurationFormatter.fullText(summary.totalDuration))
                remoteMetricRow("高光片段", "\(summary.highlightCount) 个")
                remoteMetricRow("活跃天数", summary.trend.isEmpty ? "暂无" : "\(summary.trend.count) 天")
                Text("当前设备尚无本机比赛记分文件（analysis.json），胜率、局分与回合明细将在本机录制记分后展示。")
                    .font(.caption)
                    .foregroundStyle(ReferenceDesign.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(15)
        }
    }

    private func remoteMetricRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(ReferenceDesign.secondary)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(ReferenceDesign.ink)
        }
    }

    private func corruptedFileWarningBanner(count: Int) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(ReferenceDesign.statusWarning)
            Text("有 \(count) 场会话的记分分析文件格式异常，已仅计入场次与录像时长，未伪造比分。")
                .font(.caption)
                .foregroundStyle(ReferenceDesign.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("重读", action: onRetry)
                .font(.caption.weight(.bold))
                .foregroundStyle(ReferenceDesign.ink)
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .background(ReferenceDesign.lime, in: Capsule())
                .buttonStyle(.plain)
        }
        .padding(12)
        .background(ReferenceDesign.statusWarning.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func errorRecoveryBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
                .foregroundStyle(ReferenceDesign.statusWarning)
            Text("云端运动摘要刷新失败：\(message)")
                .font(.caption)
                .foregroundStyle(ReferenceDesign.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("重试", action: onRetry)
                .font(.caption.weight(.bold))
                .foregroundStyle(ReferenceDesign.ink)
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .background(ReferenceDesign.canvas, in: Capsule())
                .buttonStyle(.plain)
        }
        .padding(12)
        .background(ReferenceDesign.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(ReferenceDesign.line, lineWidth: 0.8)
        }
    }

    private func sportProfileCard(_ profile: UserSportProfile) -> some View {
        ReferenceCard {
            VStack(alignment: .leading, spacing: 9) {
                Text("球员运动档案")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(ReferenceDesign.ink)
                remoteMetricRow("主运动", profile.primarySport == "badminton" ? "羽毛球" : profile.primarySport)
                remoteMetricRow("持拍手", profile.preferredHand ?? "未填写")
                remoteMetricRow("水平自评", profile.skillLevel ?? "未填写")
                remoteMetricRow("常驻城市", profile.homeCity ?? "未填写")
                remoteMetricRow("训练重点", profile.trainingGoal ?? "未填写")
            }
            .padding(15)
        }
    }
}

struct ProfileCareerTrendChartView: View {
    let buckets: [ProfileCareerTrendBucket]
    let metric: ProfileCareerTrendMetric

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            #if canImport(Charts)
            Chart(buckets) { bucket in
                BarMark(
                    x: .value("时间段", bucket.axisLabel),
                    y: .value(metric.title, bucket.metricValue(for: metric))
                )
                .foregroundStyle(
                    bucket.metricValue(for: metric) > 0
                        ? ReferenceDesign.limeDark
                        : ReferenceDesign.line
                )
                .cornerRadius(4)
                .accessibilityLabel(bucket.rangeLabel)
                .accessibilityValue("\(bucket.metricValue(for: metric)) \(metric.unitSuffix)")
            }
            .chartYAxis {
                AxisMarks(position: .leading)
            }
            .frame(height: 164)
            #else
            semanticFallbackBars
            #endif
        }
    }

    private var semanticFallbackBars: some View {
        let maxValue = max(1, buckets.map { $0.metricValue(for: metric) }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(buckets) { bucket in
                let value = bucket.metricValue(for: metric)
                HStack(spacing: 10) {
                    Text(bucket.axisLabel)
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(ReferenceDesign.secondary)
                        .frame(width: 44, alignment: .leading)
                    GeometryReader { proxy in
                        let ratio = CGFloat(value) / CGFloat(maxValue)
                        ZStack(alignment: .leading) {
                            Capsule().fill(ReferenceDesign.canvas)
                            Capsule()
                                .fill(value > 0 ? ReferenceDesign.limeDark : ReferenceDesign.line)
                                .frame(width: max(value > 0 ? 8 : 2, proxy.size.width * ratio))
                        }
                    }
                    .frame(height: 10)
                    Text("\(value)")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(ReferenceDesign.ink)
                        .frame(minWidth: 32, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(bucket.accessibilitySummary(for: metric))
            }
        }
    }
}
