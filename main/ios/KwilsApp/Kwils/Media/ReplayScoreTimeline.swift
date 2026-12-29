import Foundation
import SwiftUI

// ============================================================================
// Replay Score Timeline — M4 回放分析第一批（记分事件时间轴接入回放）
// ----------------------------------------------------------------------------
// 纯值类型投影 + 关键分判定（局点 / 赛点 / 局胜分 / 赛胜分 / 平分 / 连续得分段）
// + 回放页可复用展示组件。不依赖 AI，不对缺失记分的旧录像生成任何 mock 数据。
// ============================================================================

enum ReplayScoreCriticalTagKind: String, Codable, Hashable, Sendable, CaseIterable {
    case matchPoint = "match_point"
    case gamePoint = "game_point"
    case matchWinningPoint = "match_winning_point"
    case gameWinningPoint = "game_winning_point"
    case deuce = "deuce"
    case scoringRun = "scoring_run"
}

struct ReplayScoreCriticalTag: Hashable, Sendable {
    let kind: ReplayScoreCriticalTagKind
    let label: String
    let side: MatchSide?
    let isBothSides: Bool
}

struct ReplayScoringRun: Identifiable, Hashable, Sendable {
    let id: UUID
    let gameNumber: Int
    let side: MatchSide
    let pointCount: Int
    let startTime: SessionTimelineTimestamp
    let endTime: SessionTimelineTimestamp
    let startScore: BWFGameScore
    let endScore: BWFGameScore
    let eventIDs: [UUID]

    var startSeconds: TimeInterval { startTime.seconds }
    var endSeconds: TimeInterval { endTime.seconds }

    var startTimestampText: String {
        ReplayScoreTimelineBuilder.formatTimestamp(startSeconds)
    }

    var summaryLabel: String {
        let sideName = ReplayScoreTimelineBuilder.sideDisplayName(side)
        return "\(sideName)连得 \(pointCount) 分"
    }

    var scoreRangeText: String {
        "\(startScore.formatted) → \(endScore.formatted)"
    }
}

struct ReplayScoreEventItem: Identifiable, Hashable, Sendable {
    let id: UUID
    let timestamp: SessionTimelineTimestamp
    let gameNumber: Int
    let score: BWFGameScore
    let gamesWon: BWFGameScore
    let isGameStartMarker: Bool
    let scoringSide: MatchSide?
    let servingSide: MatchSide?
    let serviceCourt: ServiceCourt?
    let server: MatchPlayerID?
    let discipline: BadmintonDiscipline?
    let matchPhase: String
    let rallyIndex: Int
    let consecutivePoints: Int
    let scoringRunID: UUID?
    let scoringRunTotalCount: Int?
    let criticalTags: [ReplayScoreCriticalTag]

    var timestampSeconds: TimeInterval { timestamp.seconds }

    var timestampText: String {
        ReplayScoreTimelineBuilder.formatTimestamp(timestampSeconds)
    }

    var isCritical: Bool {
        !criticalTags.isEmpty
    }

    var primaryCriticalTag: ReplayScoreCriticalTag? {
        criticalTags.first
    }

    var scoreText: String {
        "\(score.home) - \(score.away)"
    }

    var gamesWonText: String {
        "大局 \(gamesWon.home)-\(gamesWon.away)"
    }

    var actionSummaryText: String {
        if isGameStartMarker {
            if score == .zero {
                return "第 \(gameNumber) 局开球"
            }
            return "第 \(gameNumber) 局起始比分"
        }
        guard let scoringSide else {
            return "比分更新"
        }
        return "\(ReplayScoreTimelineBuilder.sideDisplayName(scoringSide))得分"
    }

    var serviceSummaryText: String {
        ReplayScoreTimelineBuilder.serviceSummary(
            servingSide: servingSide,
            serviceCourt: serviceCourt,
            server: server,
            discipline: discipline,
            matchPhase: matchPhase
        )
    }

    var accessibilityLabelText: String {
        var segments: [String] = [
            timestampText,
            "第 \(gameNumber) 局",
            "比分 \(score.home) 比 \(score.away)",
            actionSummaryText,
            serviceSummaryText
        ]
        if !criticalTags.isEmpty {
            segments.append("关键分：\(criticalTags.map(\.label).joined(separator: "、"))")
        }
        return segments.joined(separator: "，")
    }
}

enum ReplayScoreFilter: String, CaseIterable, Identifiable, Hashable, Sendable {
    case all
    case critical

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all:
            return "全部比分"
        case .critical:
            return "仅看关键分"
        }
    }
}

enum ReplayScoreTimelineLoadState: Equatable, Sendable {
    case loading
    case loaded(ReplayScoreTimeline)
    case failed(String)
}

struct ReplayScoreTimeline: Equatable, Sendable {
    static let empty = ReplayScoreTimeline(items: [], scoringRuns: [])

    let items: [ReplayScoreEventItem]
    let scoringRuns: [ReplayScoringRun]

    var isEmpty: Bool { items.isEmpty }

    var availableGames: [Int] {
        Array(Set(items.map(\.gameNumber))).sorted()
    }

    var criticalEventCount: Int {
        items.filter(\.isCritical).count
    }

    var latestItem: ReplayScoreEventItem? {
        items.last
    }

    var latestScoreSummary: String? {
        guard let latest = latestItem else { return nil }
        if latest.gamesWon.home > 0 || latest.gamesWon.away > 0 || availableGames.count > 1 {
            return "大局 \(latest.gamesWon.home)-\(latest.gamesWon.away) · 第 \(latest.gameNumber) 局 \(latest.score.formatted)"
        }
        return "第 \(latest.gameNumber) 局 \(latest.score.formatted)"
    }

    func filteredItems(filter: ReplayScoreFilter, gameNumber: Int? = nil) -> [ReplayScoreEventItem] {
        items.filter { item in
            if let gameNumber, item.gameNumber != gameNumber {
                return false
            }
            switch filter {
            case .all:
                return true
            case .critical:
                return item.isCritical
            }
        }
    }

    func filteredScoringRuns(gameNumber: Int? = nil) -> [ReplayScoringRun] {
        guard let gameNumber else { return scoringRuns }
        return scoringRuns.filter { $0.gameNumber == gameNumber }
    }

    /// 返回给定播放时刻生效的最新一条记分事件；首条记分事件之前返回 `nil`。
    func activeItem(at seconds: TimeInterval, tolerance: TimeInterval = 0.05) -> ReplayScoreEventItem? {
        guard !items.isEmpty, seconds.isFinite else { return nil }
        let threshold = max(0, seconds) + max(0, tolerance)
        return items.last { $0.timestampSeconds <= threshold }
    }
}

enum ReplayScoreTimelineBuilder {
    static let defaultMinimumScoringRunLength = 3

    static func build(
        from analysis: SessionAnalysis,
        minimumScoringRunLength: Int = defaultMinimumScoringRunLength
    ) -> ReplayScoreTimeline {
        build(from: analysis.events, minimumScoringRunLength: minimumScoringRunLength)
    }

    static func build(
        from events: [SessionEvent],
        minimumScoringRunLength: Int = defaultMinimumScoringRunLength
    ) -> ReplayScoreTimeline {
        let runThreshold = max(2, minimumScoringRunLength)
        let effective = BWFScoreTimelineProjector.effectiveScoreEvents(
            from: events,
            collapseUndonePoints: true
        )
        guard !effective.isEmpty else {
            return .empty
        }

        var rawMetadataByEventID: [UUID: [String: String]] = [:]
        rawMetadataByEventID.reserveCapacity(events.count)
        for event in events where event.type == .scoreChanged {
            rawMetadataByEventID[event.eventId] = event.metadata
        }

        struct PendingRun {
            let gameNumber: Int
            let side: MatchSide
            let startScore: BWFGameScore
            var indices: [Int]
            var events: [BWFParsedScoreEvent]
        }

        var scoringSides: [MatchSide?] = Array(repeating: nil, count: effective.count)
        var streakCounts: [Int] = Array(repeating: 0, count: effective.count)
        var runIDByIndex: [Int: UUID] = [:]
        var runCountByIndex: [Int: Int] = [:]
        var scoringRuns: [ReplayScoringRun] = []

        var activeRun: PendingRun?

        func closeActiveRun() {
            guard let run = activeRun else { return }
            activeRun = nil
            guard run.events.count >= runThreshold,
                  let firstEvent = run.events.first,
                  let lastEvent = run.events.last else {
                return
            }
            let summary = ReplayScoringRun(
                id: firstEvent.eventId,
                gameNumber: run.gameNumber,
                side: run.side,
                pointCount: run.events.count,
                startTime: firstEvent.timestamp,
                endTime: lastEvent.timestamp,
                startScore: run.startScore,
                endScore: lastEvent.score,
                eventIDs: run.events.map(\.eventId)
            )
            scoringRuns.append(summary)
            for idx in run.indices {
                runIDByIndex[idx] = summary.id
                runCountByIndex[idx] = summary.pointCount
            }
        }

        var previousScoreInGame: BWFGameScore?
        var previousGameNumber: Int?

        for (index, parsed) in effective.enumerated() {
            if previousGameNumber != parsed.gameNumber {
                closeActiveRun()
                previousScoreInGame = nil
                previousGameNumber = parsed.gameNumber
            }

            let rawMetadata = rawMetadataByEventID[parsed.eventId] ?? [:]

            switch parsed.action {
            case .gameStarted:
                closeActiveRun()
                scoringSides[index] = nil
                streakCounts[index] = 0
                previousScoreInGame = parsed.score

            case .pointUndone:
                // 已由 `effectiveScoreEvents(collapseUndonePoints: true)` 消解；保守断开连得。
                closeActiveRun()
                scoringSides[index] = nil
                streakCounts[index] = 0
                previousScoreInGame = parsed.score

            case .pointScored:
                // 若原始 metadata 未显式携带 `scoring_side`，保持 nil 诚实呈现，不臆造得分方与连得段。
                let resolvedSide = rawMetadata[BWFScoreEventMetadataKey.scoringSide]
                    .flatMap(MatchSide.init(rawValue:))
                scoringSides[index] = resolvedSide

                if let side = resolvedSide {
                    if let current = activeRun,
                       current.gameNumber == parsed.gameNumber,
                       current.side == side {
                        var updated = current
                        updated.indices.append(index)
                        updated.events.append(parsed)
                        activeRun = updated
                        streakCounts[index] = updated.events.count
                    } else {
                        closeActiveRun()
                        let scoreBeforeRun = previousScoreInGame ?? inferredScoreBeforePoint(
                            after: parsed.score,
                            scoringSide: side
                        )
                        activeRun = PendingRun(
                            gameNumber: parsed.gameNumber,
                            side: side,
                            startScore: scoreBeforeRun,
                            indices: [index],
                            events: [parsed]
                        )
                        streakCounts[index] = 1
                    }
                } else {
                    closeActiveRun()
                    streakCounts[index] = 0
                }
                previousScoreInGame = parsed.score
                if parsed.matchPhase == "match_completed" {
                    closeActiveRun()
                    previousScoreInGame = nil
                }
            }
        }
        closeActiveRun()

        let items: [ReplayScoreEventItem] = effective.enumerated().map { index, parsed in
            let rawMetadata = rawMetadataByEventID[parsed.eventId] ?? [:]
            let isGameStartMarker: Bool
            if case .gameStarted = parsed.action {
                isGameStartMarker = true
            } else {
                isGameStartMarker = false
            }

            let scoringSide = scoringSides[index]
            let streak = streakCounts[index]
            let discipline = rawMetadata[BWFScoreEventMetadataKey.discipline]
                .flatMap(BadmintonDiscipline.init(rawValue:))
            let criticalPointForToken = rawMetadata[BWFScoreEventMetadataKey.criticalPointFor]

            let tags = classifyCriticalTags(
                parsed: parsed,
                isGameStartMarker: isGameStartMarker,
                scoringSide: scoringSide,
                criticalPointForToken: criticalPointForToken,
                consecutivePoints: streak,
                minimumScoringRunLength: runThreshold
            )

            return ReplayScoreEventItem(
                id: parsed.eventId,
                timestamp: parsed.timestamp,
                gameNumber: parsed.gameNumber,
                score: parsed.score,
                gamesWon: parsed.gamesWon,
                isGameStartMarker: isGameStartMarker,
                scoringSide: scoringSide,
                servingSide: parsed.servingSide,
                serviceCourt: parsed.serviceCourt,
                server: parsed.server,
                discipline: discipline,
                matchPhase: parsed.matchPhase,
                rallyIndex: parsed.rallyIndex,
                consecutivePoints: streak,
                scoringRunID: runIDByIndex[index],
                scoringRunTotalCount: runCountByIndex[index],
                criticalTags: tags
            )
        }

        return ReplayScoreTimeline(items: items, scoringRuns: scoringRuns)
    }

    static func classifyCriticalTags(
        parsed: BWFParsedScoreEvent,
        isGameStartMarker: Bool,
        scoringSide: MatchSide?,
        criticalPointForToken: String?,
        consecutivePoints: Int,
        minimumScoringRunLength: Int = defaultMinimumScoringRunLength
    ) -> [ReplayScoreCriticalTag] {
        guard !isGameStartMarker else { return [] }

        var tags: [ReplayScoreCriticalTag] = []
        let isBothSides = criticalPointForToken == "both"
        let criticalSide = criticalPointForToken.flatMap(MatchSide.init(rawValue:))

        if parsed.matchPhase == "match_completed" {
            tags.append(
                ReplayScoreCriticalTag(
                    kind: .matchWinningPoint,
                    label: "赛胜分",
                    side: scoringSide,
                    isBothSides: false
                )
            )
        } else if parsed.matchPhase == "between_games" {
            tags.append(
                ReplayScoreCriticalTag(
                    kind: .gameWinningPoint,
                    label: "局胜分",
                    side: scoringSide,
                    isBothSides: false
                )
            )
        }

        if parsed.isMatchPoint {
            let label: String
            if isBothSides {
                label = parsed.isDeuce ? "双赛点·封顶" : "双赛点"
            } else if let criticalSide {
                label = "\(sideDisplayName(criticalSide))赛点"
            } else {
                label = "赛点"
            }
            tags.append(
                ReplayScoreCriticalTag(
                    kind: .matchPoint,
                    label: label,
                    side: isBothSides ? nil : criticalSide,
                    isBothSides: isBothSides
                )
            )
        } else if parsed.isGamePoint {
            let label: String
            if isBothSides {
                label = parsed.isDeuce ? "双局点·封顶" : "双局点"
            } else if let criticalSide {
                label = "\(sideDisplayName(criticalSide))局点"
            } else {
                label = "局点"
            }
            tags.append(
                ReplayScoreCriticalTag(
                    kind: .gamePoint,
                    label: label,
                    side: isBothSides ? nil : criticalSide,
                    isBothSides: isBothSides
                )
            )
        } else if parsed.isDeuce {
            tags.append(
                ReplayScoreCriticalTag(
                    kind: .deuce,
                    label: "平分",
                    side: nil,
                    isBothSides: false
                )
            )
        }

        if consecutivePoints >= max(2, minimumScoringRunLength), let scoringSide {
            tags.append(
                ReplayScoreCriticalTag(
                    kind: .scoringRun,
                    label: "连得 \(consecutivePoints) 分",
                    side: scoringSide,
                    isBothSides: false
                )
            )
        }

        return tags
    }

    static func sideDisplayName(_ side: MatchSide) -> String {
        switch side {
        case .home:
            return "我方"
        case .away:
            return "对手"
        }
    }

    static func serviceSummary(
        servingSide: MatchSide?,
        serviceCourt: ServiceCourt?,
        server: MatchPlayerID?,
        discipline: BadmintonDiscipline?,
        matchPhase: String
    ) -> String {
        if matchPhase == "match_completed" {
            return "比赛结束"
        }
        guard let servingSide else {
            return "发球方未记录"
        }
        let sideName = sideDisplayName(servingSide)
        let prefix = matchPhase == "between_games" ? "下局" : ""
        let serverPart: String
        if discipline == .doubles, let server {
            serverPart = "\(prefix)\(sideName) \(server.slot.rawValue) 号发球"
        } else {
            serverPart = "\(prefix)\(sideName)发球"
        }
        guard let serviceCourt else {
            return serverPart
        }
        let courtLabel = serviceCourt == .right ? "右区" : "左区"
        return "\(serverPart) · \(courtLabel)"
    }

    static func clampedSeekTime(for seconds: TimeInterval, duration: TimeInterval) -> TimeInterval {
        let safeSeconds = seconds.isFinite ? max(0, seconds) : 0
        guard duration.isFinite, duration > 0 else {
            return safeSeconds
        }
        return min(safeSeconds, duration)
    }

    static func markerProgress(for seconds: TimeInterval, duration: TimeInterval) -> Double? {
        guard seconds.isFinite, duration.isFinite, duration > 0 else {
            return nil
        }
        return min(max(0, seconds / duration), 1)
    }

    static func formatTimestamp(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite else { return "00:00" }
        let totalSeconds = max(0, Int(seconds.rounded()))
        let hours = totalSeconds / 3600
        let minutes = (totalSeconds % 3600) / 60
        let remainder = totalSeconds % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainder)
        }
        return String(format: "%02d:%02d", minutes, remainder)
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

// MARK: - Live Score HUD (Player Overlay)

struct ReplayScoreLiveHUDView: View {
    let timeline: ReplayScoreTimeline
    let activeItem: ReplayScoreEventItem?

    var body: some View {
        HStack(spacing: Space.xs) {
            if let item = activeItem {
                Text("第 \(item.gameNumber) 局")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Brand.onMedia.opacity(0.82))
                Text(item.scoreText)
                    .font(.subheadline.monospacedDigit().weight(.heavy))
                    .foregroundStyle(Brand.onMedia)
                if item.gamesWon.home > 0 || item.gamesWon.away > 0 || timeline.availableGames.count > 1 {
                    Text(item.gamesWonText)
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Brand.lime)
                }
                if let tag = item.primaryCriticalTag {
                    Text(tag.label)
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(ReplayScoreTagStyle.badgeForeground(for: tag.kind))
                        .padding(.horizontal, Space.xs)
                        .padding(.vertical, 2)
                        .background(ReplayScoreTagStyle.color(for: tag.kind), in: Capsule())
                }
            } else {
                Text("第 \(timeline.availableGames.first ?? 1) 局")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Brand.onMedia.opacity(0.82))
                Text("0 - 0")
                    .font(.subheadline.monospacedDigit().weight(.heavy))
                    .foregroundStyle(Brand.onMedia)
                Text("开球前")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Brand.onMedia.opacity(0.75))
            }
        }
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.xs)
        .background(Brand.graphite.opacity(0.78), in: Capsule())
        .overlay {
            Capsule().stroke(Brand.onMedia.opacity(0.18), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("kwils.replay.score-hud")
    }
}

// MARK: - Reusable Score Timeline Section

struct ReplayScoreTimelineSectionView: View {
    let state: ReplayScoreTimelineLoadState
    let activeEventID: UUID?
    let initialVisibleLimit: Int?
    let onSelectEvent: (ReplayScoreEventItem) -> Void
    let onSelectRun: (ReplayScoringRun) -> Void
    let onRetry: () -> Void

    @State private var selectedFilter: ReplayScoreFilter = .all
    @State private var selectedGame: Int?
    @State private var isExpanded = false

    init(
        state: ReplayScoreTimelineLoadState,
        activeEventID: UUID? = nil,
        initialVisibleLimit: Int? = nil,
        onSelectEvent: @escaping (ReplayScoreEventItem) -> Void,
        onSelectRun: @escaping (ReplayScoringRun) -> Void,
        onRetry: @escaping () -> Void
    ) {
        self.state = state
        self.activeEventID = activeEventID
        self.initialVisibleLimit = initialVisibleLimit
        self.onSelectEvent = onSelectEvent
        self.onSelectRun = onSelectRun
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
        .accessibilityIdentifier("kwils.replay.score-timeline")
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
        Label("比分事件时间轴", systemImage: "sportscourt.fill")
            .font(.subheadline.weight(.heavy))
            .foregroundStyle(Brand.textPrimary)
    }

    @ViewBuilder
    private var headerBadge: some View {
        if case .loaded(let timeline) = state, !timeline.isEmpty {
            Text(timeline.latestScoreSummary ?? "\(timeline.items.count) 条记录")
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
        case .loaded(let timeline):
            if timeline.isEmpty {
                emptyView
            } else {
                populatedView(timeline)
            }
        }
    }

    private var loadingView: some View {
        HStack(spacing: Space.sm) {
            ProgressView()
                .controlSize(.small)
            Text("正在读取本场记分事件…")
                .font(.caption)
                .foregroundStyle(Brand.textSecondary)
            Spacer(minLength: 0)
        }
        .padding(Space.sm)
        .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
        .accessibilityIdentifier("kwils.replay.score-timeline.loading")
    }

    private var emptyView: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Label("本段录像暂无记分事件", systemImage: "list.bullet.rectangle")
                .font(.caption.weight(.bold))
                .foregroundStyle(Brand.textSecondary)
            Text("录制时使用比赛记分并写入会话时间轴后，这里会展示每分时间点、发球方与关键分标记，支持一键跳播。旧录像不会生成模拟比分。")
                .font(.caption2)
                .foregroundStyle(Brand.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.sm)
        .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
        .accessibilityIdentifier("kwils.replay.score-timeline.empty")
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
            .accessibilityIdentifier("kwils.replay.score-timeline.retry")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.sm)
        .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
        .accessibilityIdentifier("kwils.replay.score-timeline.error")
    }

    @ViewBuilder
    private func populatedView(_ timeline: ReplayScoreTimeline) -> some View {
        let activeSelectedGame = selectedGame.flatMap { game in
            timeline.availableGames.contains(game) ? game : nil
        }
        let filteredItems = timeline.filteredItems(filter: selectedFilter, gameNumber: activeSelectedGame)
        let filteredRuns = timeline.filteredScoringRuns(gameNumber: activeSelectedGame)
        let visibleItems: [ReplayScoreEventItem] = {
            guard !isExpanded, let limit = initialVisibleLimit, filteredItems.count > limit else {
                return filteredItems
            }
            return Array(filteredItems.prefix(limit))
        }()

        VStack(alignment: .leading, spacing: Space.sm) {
            summaryAndFilters(timeline, activeSelectedGame: activeSelectedGame)

            if !filteredRuns.isEmpty {
                scoringRunsStrip(filteredRuns)
            }

            if visibleItems.isEmpty {
                Text("当前筛选下暂无关键分，可切换为「全部比分」查看整场记录。")
                    .font(.caption)
                    .foregroundStyle(Brand.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Space.sm)
                    .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
            } else {
                VStack(spacing: Space.xs) {
                    ForEach(visibleItems) { item in
                        scoreRow(item, isActive: activeEventID == item.id, showGamesWon: timeline.availableGames.count > 1 || item.gamesWon.home > 0 || item.gamesWon.away > 0)
                    }
                }
            }

            if let limit = initialVisibleLimit, filteredItems.count > limit {
                Button {
                    isExpanded.toggle()
                } label: {
                    HStack(spacing: Space.xs) {
                        Text(isExpanded ? "收起比分列表" : "展开全部 \(filteredItems.count) 条比分")
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    }
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Brand.sport)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("kwils.replay.score-timeline.toggle-expand")
            }
        }
    }

    private func summaryAndFilters(_ timeline: ReplayScoreTimeline, activeSelectedGame: Int?) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.xs) {
                filterChip(
                    title: "全部 (\(timeline.items.count))",
                    isSelected: selectedFilter == .all,
                    identifier: "kwils.replay.score-filter.all"
                ) {
                    selectedFilter = .all
                }
                filterChip(
                    title: "关键分 (\(timeline.criticalEventCount))",
                    isSelected: selectedFilter == .critical,
                    identifier: "kwils.replay.score-filter.critical"
                ) {
                    selectedFilter = .critical
                }

                if timeline.availableGames.count > 1 {
                    filterChip(
                        title: "全部局",
                        isSelected: activeSelectedGame == nil,
                        identifier: "kwils.replay.score-game.all"
                    ) {
                        selectedGame = nil
                    }
                    ForEach(timeline.availableGames, id: \.self) { game in
                        filterChip(
                            title: "第 \(game) 局",
                            isSelected: activeSelectedGame == game,
                            identifier: "kwils.replay.score-game.\(game)"
                        ) {
                            selectedGame = game
                        }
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
        .accessibilityIdentifier(identifier)
    }

    private func scoringRunsStrip(_ runs: [ReplayScoringRun]) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("连续得分段（点击跳到起势分）")
                .font(.caption2.weight(.bold))
                .foregroundStyle(Brand.textSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.xs) {
                    ForEach(runs) { run in
                        Button {
                            onSelectRun(run)
                        } label: {
                            HStack(spacing: Space.xs) {
                                Image(systemName: "flame.fill")
                                    .font(.caption2)
                                    .foregroundStyle(Brand.statusWarning)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("第 \(run.gameNumber) 局 · \(run.summaryLabel)")
                                        .font(.caption2.weight(.heavy))
                                        .foregroundStyle(Brand.textPrimary)
                                    Text("\(run.scoreRangeText) · \(run.startTimestampText)")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(Brand.textSecondary)
                                }
                            }
                            .padding(.horizontal, Space.sm)
                            .padding(.vertical, Space.xs)
                            .frame(minHeight: 44)
                            .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                                    .stroke(Brand.statusWarning.opacity(0.4), lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("第 \(run.gameNumber) 局，\(run.summaryLabel)，比分 \(run.scoreRangeText)，起点 \(run.startTimestampText)")
                        .accessibilityHint("双击跳转到该连续得分段的起始时间点")
                        .accessibilityIdentifier("kwils.replay.score-run.\(run.id.uuidString.lowercased())")
                    }
                }
            }
        }
    }

    private func scoreRow(
        _ item: ReplayScoreEventItem,
        isActive: Bool,
        showGamesWon: Bool
    ) -> some View {
        Button {
            onSelectEvent(item)
        } label: {
            HStack(alignment: .center, spacing: Space.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.timestampText)
                        .font(.caption.monospacedDigit().weight(.heavy))
                        .foregroundStyle(isActive ? Brand.sport : Brand.textPrimary)
                    Text("第 \(item.gameNumber) 局")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Brand.textTertiary)
                }
                .frame(minWidth: 56, alignment: .leading)

                VStack(alignment: .leading, spacing: 4) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Space.xs) {
                            scoreLine(item, showGamesWon: showGamesWon)
                            criticalTagGroup(item.criticalTags)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            scoreLine(item, showGamesWon: showGamesWon)
                            if !item.criticalTags.isEmpty {
                                criticalTagGroup(item.criticalTags)
                            }
                        }
                    }

                    Text("\(item.actionSummaryText) · \(item.serviceSummaryText)")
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
                            : (item.isCritical ? ReplayScoreTagStyle.borderColor(for: item.primaryCriticalTag?.kind) : Brand.hairline),
                        lineWidth: isActive ? 1.5 : 1
                    )
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.accessibilityLabelText)
        .accessibilityHint("双击跳转到该比分时刻播放")
        .accessibilityIdentifier("kwils.replay.score-event.\(item.id.uuidString.lowercased())")
    }

    private func scoreLine(_ item: ReplayScoreEventItem, showGamesWon: Bool) -> some View {
        HStack(spacing: Space.xs) {
            Text(item.scoreText)
                .font(.subheadline.monospacedDigit().weight(.black))
                .foregroundStyle(Brand.textPrimary)
            if showGamesWon {
                Text(item.gamesWonText)
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(Brand.textSecondary)
            }
        }
    }

    private func criticalTagGroup(_ tags: [ReplayScoreCriticalTag]) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                ForEach(tags, id: \.self) { tag in
                    criticalTagPill(tag)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(tags, id: \.self) { tag in
                    criticalTagPill(tag)
                }
            }
        }
    }

    private func criticalTagPill(_ tag: ReplayScoreCriticalTag) -> some View {
        Text(tag.label)
            .font(.caption2.weight(.heavy))
            .foregroundStyle(ReplayScoreTagStyle.foreground(for: tag.kind))
            .padding(.horizontal, Space.xs)
            .padding(.vertical, 2)
            .background(ReplayScoreTagStyle.background(for: tag.kind), in: Capsule())
    }
}

enum ReplayScoreTagStyle {
    static func color(for kind: ReplayScoreCriticalTagKind) -> Color {
        switch kind {
        case .matchPoint, .matchWinningPoint:
            return Brand.statusCritical
        case .gamePoint, .gameWinningPoint:
            return Brand.statusWarning
        case .deuce:
            return Brand.statusInfo
        case .scoringRun:
            return Brand.sport
        }
    }

    static func background(for kind: ReplayScoreCriticalTagKind) -> Color {
        color(for: kind).opacity(0.16)
    }

    static func foreground(for kind: ReplayScoreCriticalTagKind) -> Color {
        switch kind {
        case .matchPoint, .matchWinningPoint:
            return Brand.statusCritical
        case .gamePoint, .gameWinningPoint:
            return Brand.textPrimary
        case .deuce:
            return Brand.statusInfo
        case .scoringRun:
            return Brand.sport
        }
    }

    static func badgeForeground(for kind: ReplayScoreCriticalTagKind) -> Color {
        switch kind {
        case .gamePoint, .gameWinningPoint:
            return Brand.onAccent
        case .matchPoint, .matchWinningPoint, .deuce, .scoringRun:
            return Brand.onMedia
        }
    }

    static func borderColor(for kind: ReplayScoreCriticalTagKind?) -> Color {
        guard let kind else { return Brand.hairline }
        return color(for: kind).opacity(0.45)
    }
}
