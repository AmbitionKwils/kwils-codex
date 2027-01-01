import Combine
import Foundation
import SwiftUI
import UIKit

// MARK: - Haptic Feedback Encapsulation (Master Directive §4)

enum RecordScoreHapticEvent: Equatable, Sendable {
    /// 加分（Master Directive §4：加分 `.medium`）
    case pointScored
    /// 切换规则 / 撤销 / 展开收起（Master Directive §4：切换 `.selection`）
    case selectionChanged
    /// 局胜 / 场胜 / 新开一局确认（Master Directive §4：成功 `.success`）
    case milestoneSuccess
    /// 已完赛或不可操作提示（Master Directive §4：失败 `.error`）
    case actionRejected
}

@MainActor
protocol RecordScoreHapticFeedbackProviding {
    func trigger(_ event: RecordScoreHapticEvent)
}

@MainActor
struct UIKitRecordScoreHaptics: RecordScoreHapticFeedbackProviding {
    func trigger(_ event: RecordScoreHapticEvent) {
        switch event {
        case .pointScored:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .selectionChanged:
            UISelectionFeedbackGenerator().selectionChanged()
        case .milestoneSuccess:
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .actionRejected:
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}

// MARK: - Pure Presentation & Accessibility Models

struct RecordScoreTeamNames: Codable, Equatable, Hashable, Sendable {
    var home: String
    var away: String

    init(home: String = "我方", away: String = "对方") {
        self.home = home
        self.away = away
    }

    func name(for side: MatchSide) -> String {
        let raw = side == .home ? home : away
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        return side == .home ? "我方" : "对方"
    }
}

enum RecordScoreCriticalKind: String, Codable, Equatable, Hashable, Sendable {
    case matchPoint
    case suddenDeathMatchPoint
    case gamePoint
    case suddenDeathGamePoint
    case deuce

    var isMatchLevel: Bool {
        switch self {
        case .matchPoint, .suddenDeathMatchPoint:
            return true
        case .gamePoint, .suddenDeathGamePoint, .deuce:
            return false
        }
    }
}

struct RecordScoreCriticalBadge: Equatable, Hashable, Sendable {
    let kind: RecordScoreCriticalKind
    let side: MatchSide?
    let text: String
    let iconName: String
}

struct RecordScoreServiceSummary: Equatable, Hashable, Sendable {
    let servingSide: MatchSide
    let serviceCourt: ServiceCourt
    let serverSlot: BadmintonPlayerSlot
    let receiverSlot: BadmintonPlayerSlot
    let courtText: String
    let compactCourtText: String
    let serverLabel: String
    let receiverLabel: String
    let summaryText: String
    let sidePillText: String
}

struct RecordScoreSidePresentation: Equatable, Hashable, Sendable {
    let side: MatchSide
    let teamName: String
    let points: Int
    let gamesWon: Int
    let isServing: Bool
    let servicePillText: String?
    let criticalTagText: String?
    let isMatchPointHolder: Bool
    let isGamePointHolder: Bool
    let canIncrementDirectly: Bool
    let requiresNextGameConfirmationOnTap: Bool
    let actionCaption: String
    let accessibilityLabel: String
    let accessibilityValue: String
    let accessibilityHint: String
}

struct RecordScorePresentation: Equatable, Hashable, Sendable {
    let gameTitle: String
    let rulesSummaryText: String
    let compactRulesText: String
    let phaseStatusText: String
    let gamesScoreText: String
    let currentScoreText: String
    let completedGamesChips: [String]
    let formattedScoreline: String
    let service: RecordScoreServiceSummary?
    let criticalBadge: RecordScoreCriticalBadge?
    let intervalBannerText: String?
    let isMidGameInterval: Bool
    let isBetweenGames: Bool
    let isMatchCompleted: Bool
    let isCourtEndsSwapped: Bool
    let home: RecordScoreSidePresentation
    let away: RecordScoreSidePresentation
    let canUndo: Bool
    let undoAccessibilityLabel: String
    let nextGameNumberToConfirm: Int?
    let nextGameButtonTitle: String?
    let betweenGamesSummaryText: String?
    let completionSummaryText: String?
    let canFinishMatchManually: Bool
    let canAdjustDoublesFormation: Bool
    let scoreboardAccessibilityLabel: String

    func side(_ matchSide: MatchSide) -> RecordScoreSidePresentation {
        matchSide == .home ? home : away
    }

    static func build(
        snapshot: BWFScoreSnapshot,
        teamNames: RecordScoreTeamNames = RecordScoreTeamNames(),
        isManuallyCompleted: Bool = false
    ) -> RecordScorePresentation {
        let homeName = teamNames.name(for: .home)
        let awayName = teamNames.name(for: .away)
        let config = snapshot.configuration

        let disciplineText = config.discipline == .singles ? "单打" : "双打"
        let presetText = "\(config.scoringPreset.targetPoints)分制"
        let bestOfText = config.gamesToWin == 1 ? "一局决胜" : "\(config.maxGames)局\(config.gamesToWin)胜"
        let rulesSummaryText = "\(disciplineText) · \(presetText) · \(bestOfText)"
        let compactRulesText = "\(disciplineText) \(config.scoringPreset.targetPoints)分"

        let isDecidingGame = config.gamesToWin > 1 && snapshot.displayGameNumber == config.maxGames
        let gameTitle = isDecidingGame ? "决胜局" : "第 \(snapshot.displayGameNumber) 局"

        let isEngineCompleted = snapshot.matchWinner != nil
        let isMatchCompleted = isEngineCompleted || isManuallyCompleted

        let isBetweenGames: Bool
        let nextGameNumber: Int?
        let nextGameButtonTitle: String?
        let betweenGamesSummaryText: String?

        if !isManuallyCompleted,
           case .betweenGames(let completedGame, let nextGame, let lastWinner) = snapshot.phase {
            isBetweenGames = true
            nextGameNumber = nextGame
            nextGameButtonTitle = "新开第 \(nextGame) 局"
            betweenGamesSummaryText = "第 \(completedGame) 局结束（\(snapshot.displayGameScore.formatted)）· \(teamNames.name(for: lastWinner))获胜"
        } else {
            isBetweenGames = false
            nextGameNumber = nil
            nextGameButtonTitle = nil
            betweenGamesSummaryText = nil
        }

        let isMidGameInterval: Bool
        let intervalBannerText: String?
        if !isManuallyCompleted,
           case .midGameInterval(_, let leader, let requiresSwap) = snapshot.phase {
            isMidGameInterval = true
            let leaderName = teamNames.name(for: leader)
            intervalBannerText = requiresSwap
                ? "局中暂停 · \(leaderName)率先到 \(config.scoringPreset.midGameIntervalPoints) 分 · 交换场地"
                : "局中暂停 · \(leaderName)率先到 \(config.scoringPreset.midGameIntervalPoints) 分"
        } else {
            isMidGameInterval = false
            intervalBannerText = nil
        }

        let serviceSummary: RecordScoreServiceSummary?
        if isMatchCompleted {
            serviceSummary = nil
        } else if let service = snapshot.service {
            let servingTeam = teamNames.name(for: service.servingSide)
            let receivingTeam = teamNames.name(for: service.servingSide.opponent)
            let courtText = service.serviceCourt == .right ? "右发球区" : "左发球区"
            let compactCourtText = service.serviceCourt == .right ? "右区" : "左区"

            let serverLabel: String
            let receiverLabel: String
            let summaryText: String
            let sidePillText: String

            switch config.discipline {
            case .singles:
                serverLabel = servingTeam
                receiverLabel = receivingTeam
                summaryText = "\(servingTeam)发球 · \(courtText)"
                sidePillText = "发球 · \(compactCourtText)"
            case .doubles:
                serverLabel = "\(servingTeam)\(service.server.slot.rawValue)号"
                receiverLabel = "\(receivingTeam)\(service.receiver.slot.rawValue)号"
                summaryText = "\(serverLabel)发球 · \(courtText)"
                sidePillText = "发球 · \(compactCourtText)\(service.server.slot.rawValue)号"
            }

            serviceSummary = RecordScoreServiceSummary(
                servingSide: service.servingSide,
                serviceCourt: service.serviceCourt,
                serverSlot: service.server.slot,
                receiverSlot: service.receiver.slot,
                courtText: courtText,
                compactCourtText: compactCourtText,
                serverLabel: serverLabel,
                receiverLabel: receiverLabel,
                summaryText: summaryText,
                sidePillText: sidePillText
            )
        } else {
            serviceSummary = nil
        }

        let criticalBadge: RecordScoreCriticalBadge?
        if isMatchCompleted || isBetweenGames {
            criticalBadge = nil
        } else {
            criticalBadge = makeCriticalBadge(
                critical: snapshot.criticalPoint,
                teamNames: teamNames
            )
        }

        let completionSummaryText: String?
        if let winner = snapshot.matchWinner {
            let winnerName = teamNames.name(for: winner)
            completionSummaryText = "全场比赛结束 · \(winnerName) \(snapshot.gamesWon.home)-\(snapshot.gamesWon.away) 获胜（\(snapshot.formattedScoreline)）"
        } else if isManuallyCompleted {
            completionSummaryText = "本场记分已结束 · 比分 \(snapshot.formattedScoreline)"
        } else {
            completionSummaryText = nil
        }

        let phaseStatusText: String
        if isManuallyCompleted {
            phaseStatusText = "本场已结束"
        } else {
            switch snapshot.phase {
            case .preMatch:
                phaseStatusText = "待开球"
            case .inGame:
                phaseStatusText = "记分中"
            case .midGameInterval(_, _, let swap):
                phaseStatusText = swap ? "局中换边" : "局中暂停"
            case .betweenGames(let completed, _, _):
                phaseStatusText = "第 \(completed) 局完赛"
            case .matchCompleted(let winner):
                phaseStatusText = "\(teamNames.name(for: winner))获胜"
            }
        }

        let completedGamesChips = snapshot.completedGames.map { game in
            "第\(game.gameNumber)局 \(game.score.formatted)"
        }

        let homePresentation = makeSidePresentation(
            side: .home,
            snapshot: snapshot,
            teamNames: teamNames,
            gameTitle: gameTitle,
            service: serviceSummary,
            criticalBadge: criticalBadge,
            isBetweenGames: isBetweenGames,
            isMatchCompleted: isMatchCompleted
        )
        let awayPresentation = makeSidePresentation(
            side: .away,
            snapshot: snapshot,
            teamNames: teamNames,
            gameTitle: gameTitle,
            service: serviceSummary,
            criticalBadge: criticalBadge,
            isBetweenGames: isBetweenGames,
            isMatchCompleted: isMatchCompleted
        )

        let gamesScoreText = "\(snapshot.gamesWon.home) - \(snapshot.gamesWon.away)"
        let currentScoreText = "\(snapshot.displayGameScore.home) - \(snapshot.displayGameScore.away)"

        let canUndo = snapshot.canUndo || isManuallyCompleted
        let undoAccessibilityLabel: String
        if isManuallyCompleted && !snapshot.canUndo {
            undoAccessibilityLabel = "恢复记分，当前比分 \(homeName) \(snapshot.displayGameScore.home) 比 \(snapshot.displayGameScore.away) \(awayName)"
        } else if snapshot.canUndo {
            undoAccessibilityLabel = "撤销上一分，当前比分 \(homeName) \(snapshot.displayGameScore.home) 比 \(snapshot.displayGameScore.away) \(awayName)，局分 \(snapshot.gamesWon.home) 比 \(snapshot.gamesWon.away)"
        } else {
            undoAccessibilityLabel = "撤销上一分，当前没有可撤销得分，当前比分 \(homeName) \(snapshot.displayGameScore.home) 比 \(snapshot.displayGameScore.away) \(awayName)"
        }

        var boardParts: [String] = [
            "\(gameTitle)，\(phaseStatusText)",
            "当前比分 \(homeName) \(snapshot.displayGameScore.home) 比 \(snapshot.displayGameScore.away) \(awayName)",
            "局分 \(snapshot.gamesWon.home) 比 \(snapshot.gamesWon.away)"
        ]
        if let serviceSummary {
            boardParts.append(serviceSummary.summaryText)
        }
        if let criticalBadge {
            boardParts.append(criticalBadge.text)
        }
        if snapshot.areCourtEndsSwapped {
            boardParts.append("已交换场地")
        }

        let canAdjustDoublesFormation: Bool = {
            guard config.discipline == .doubles, !isMatchCompleted else { return false }
            switch snapshot.phase {
            case .preMatch, .betweenGames:
                return true
            case .inGame where snapshot.currentGameRallies == 0:
                return true
            default:
                return false
            }
        }()

        return RecordScorePresentation(
            gameTitle: gameTitle,
            rulesSummaryText: rulesSummaryText,
            compactRulesText: compactRulesText,
            phaseStatusText: phaseStatusText,
            gamesScoreText: gamesScoreText,
            currentScoreText: currentScoreText,
            completedGamesChips: completedGamesChips,
            formattedScoreline: snapshot.formattedScoreline,
            service: serviceSummary,
            criticalBadge: criticalBadge,
            intervalBannerText: intervalBannerText,
            isMidGameInterval: isMidGameInterval,
            isBetweenGames: isBetweenGames,
            isMatchCompleted: isMatchCompleted,
            isCourtEndsSwapped: snapshot.areCourtEndsSwapped,
            home: homePresentation,
            away: awayPresentation,
            canUndo: canUndo,
            undoAccessibilityLabel: undoAccessibilityLabel,
            nextGameNumberToConfirm: nextGameNumber,
            nextGameButtonTitle: nextGameButtonTitle,
            betweenGamesSummaryText: betweenGamesSummaryText,
            completionSummaryText: completionSummaryText,
            canFinishMatchManually: snapshot.totalRallies > 0 && !isMatchCompleted,
            canAdjustDoublesFormation: canAdjustDoublesFormation,
            scoreboardAccessibilityLabel: boardParts.joined(separator: "，")
        )
    }

    private static func makeCriticalBadge(
        critical: BWFCriticalPointState,
        teamNames: RecordScoreTeamNames
    ) -> RecordScoreCriticalBadge? {
        if critical.isSuddenDeathCapPoint {
            if critical.isMatchPoint {
                return RecordScoreCriticalBadge(
                    kind: .suddenDeathMatchPoint,
                    side: nil,
                    text: "双赛点 · 金球封顶",
                    iconName: "flame.fill"
                )
            }
            return RecordScoreCriticalBadge(
                kind: .suddenDeathGamePoint,
                side: nil,
                text: "双局点 · 金球封顶",
                iconName: "bolt.fill"
            )
        }

        if critical.isMatchPoint, let holder = critical.matchPointSides.first {
            return RecordScoreCriticalBadge(
                kind: .matchPoint,
                side: holder,
                text: "\(teamNames.name(for: holder))赛点",
                iconName: "flame.fill"
            )
        }

        if critical.isGamePoint, let holder = critical.gamePointSides.first {
            return RecordScoreCriticalBadge(
                kind: .gamePoint,
                side: holder,
                text: "\(teamNames.name(for: holder))局点",
                iconName: "flag.checkered"
            )
        }

        if critical.isDeuce {
            return RecordScoreCriticalBadge(
                kind: .deuce,
                side: nil,
                text: "平分延分 · 需领先2分",
                iconName: "equal.circle.fill"
            )
        }

        return nil
    }

    private static func makeSidePresentation(
        side: MatchSide,
        snapshot: BWFScoreSnapshot,
        teamNames: RecordScoreTeamNames,
        gameTitle: String,
        service: RecordScoreServiceSummary?,
        criticalBadge: RecordScoreCriticalBadge?,
        isBetweenGames: Bool,
        isMatchCompleted: Bool
    ) -> RecordScoreSidePresentation {
        let sideName = teamNames.name(for: side)
        let homeName = teamNames.name(for: .home)
        let awayName = teamNames.name(for: .away)
        let points = snapshot.displayGameScore.score(for: side)
        let gamesWon = snapshot.gamesWon.score(for: side)
        let isServing = service?.servingSide == side
        let servicePillText = isServing ? service?.sidePillText : nil

        let isMatchPointHolder = !isMatchCompleted && !isBetweenGames && snapshot.criticalPoint.matchPointSides.contains(side)
        let isGamePointHolder = !isMatchCompleted && !isBetweenGames && snapshot.criticalPoint.gamePointSides.contains(side)

        let criticalTagText: String?
        if isMatchPointHolder {
            criticalTagText = snapshot.criticalPoint.isSuddenDeathCapPoint ? "金球赛点" : "赛点"
        } else if isGamePointHolder {
            criticalTagText = snapshot.criticalPoint.isSuddenDeathCapPoint ? "金球局点" : "局点"
        } else {
            criticalTagText = nil
        }

        let canIncrementDirectly = !isMatchCompleted && !isBetweenGames
        let requiresNextGameConfirmationOnTap = !isMatchCompleted && isBetweenGames

        let actionCaption: String
        if isMatchCompleted {
            actionCaption = "已完赛"
        } else if isBetweenGames {
            actionCaption = "待开新局"
        } else {
            actionCaption = "点按 +1"
        }

        var accessibilityParts: [String] = [
            "\(sideName)加一分",
            "当前比分 \(homeName) \(snapshot.displayGameScore.home) 比 \(snapshot.displayGameScore.away) \(awayName)",
            "局分 \(snapshot.gamesWon.home) 比 \(snapshot.gamesWon.away)",
            gameTitle
        ]
        if let criticalTagText {
            accessibilityParts.append("\(sideName)\(criticalTagText)")
        } else if let criticalBadge {
            accessibilityParts.append(criticalBadge.text)
        }
        if let service {
            accessibilityParts.append(service.summaryText)
        }

        let accessibilityHint: String
        if isMatchCompleted {
            accessibilityHint = "本场比赛已完赛，可点击撤销上一分或新开一场"
        } else if isBetweenGames {
            accessibilityHint = "本局已结束，双击确认开启下一局"
        } else {
            accessibilityHint = "双击为\(sideName)记录一分"
        }

        return RecordScoreSidePresentation(
            side: side,
            teamName: sideName,
            points: points,
            gamesWon: gamesWon,
            isServing: isServing,
            servicePillText: servicePillText,
            criticalTagText: criticalTagText,
            isMatchPointHolder: isMatchPointHolder,
            isGamePointHolder: isGamePointHolder,
            canIncrementDirectly: canIncrementDirectly,
            requiresNextGameConfirmationOnTap: requiresNextGameConfirmationOnTap,
            actionCaption: actionCaption,
            accessibilityLabel: accessibilityParts.joined(separator: "，"),
            accessibilityValue: "\(points) 分",
            accessibilityHint: accessibilityHint
        )
    }
}

// MARK: - Confirmation Dialog Contract (完赛 / 新开一局明确入口与确认)

enum RecordScoreConfirmation: Identifiable, Equatable, Sendable {
    case startNextGame(completedGame: Int, completedScore: String, nextGame: Int, nextServerName: String)
    case finishMatch(currentScoreline: String)
    case recordMatchLevel

    var offersMatchLevel: Bool {
        switch self {
        case .finishMatch, .recordMatchLevel: return true
        default: return false
        }
    }
    case startNewMatch(pendingConfiguration: BWFMatchConfiguration?)

    var id: String {
        switch self {
        case .startNextGame(let completed, _, let next, _):
            return "next-game-\(completed)-\(next)"
        case .finishMatch:
            return "finish-match"
        case .recordMatchLevel:
            return "record-match-level"
        case .startNewMatch(let config):
            if let config {
                return "new-match-\(config.discipline.rawValue)-\(config.scoringPreset.rawValue)-\(config.gamesToWin)"
            }
            return "new-match-reset"
        }
    }

    var title: String {
        switch self {
        case .startNextGame(_, _, let nextGame, _):
            return "确认开启第 \(nextGame) 局？"
        case .finishMatch:
            return "确认结束本场记分？"
        case .recordMatchLevel:
            return "已完赛 · 记录本场水平？"
        case .startNewMatch(let config):
            return config == nil ? "确认新开一场记分？" : "确认切换赛制并新开一场？"
        }
    }

    var message: String {
        switch self {
        case .startNextGame(let completedGame, let completedScore, let nextGame, let nextServerName):
            return "第 \(completedGame) 局比分 \(completedScore) 将归档。第 \(nextGame) 局小分重置为 0-0，按 BWF 规则交换场地并由\(nextServerName)从右发球区先发球。"
        case .finishMatch(let currentScoreline):
            return "当前比分（\(currentScoreline)）。选择本场水平或跳过即可确认完赛，仍可撤销或继续记分。"
        case .recordMatchLevel:
            return "根据本场对抗选择水平，用于 Arena 约球推荐。跳过则保留未知。"
        case .startNewMatch(let config):
            if let config {
                let disciplineText = config.discipline == .singles ? "单打" : "双打"
                return "将切换为\(disciplineText) \(config.scoringPreset.targetPoints) 分制并从第 1 局 0-0 开始记分；录像中已写入时间轴的历史比分事件仍安全保留。"
            }
            return "记分牌将重置为第 1 局 0-0；录像中已写入时间轴的历史比分事件仍安全保留。"
        }
    }

    var confirmButtonTitle: String {
        switch self {
        case .startNextGame(_, _, let nextGame, _):
            return "开启第 \(nextGame) 局"
        case .finishMatch:
            return "确认完赛并跳过水平"
        case .recordMatchLevel:
            return "跳过"
        case .startNewMatch(let config):
            return config == nil ? "新开一场" : "切换并新开"
        }
    }

    var cancelButtonTitle: String {
        "取消"
    }

    var isDestructive: Bool {
        switch self {
        case .startNextGame, .finishMatch, .recordMatchLevel:
            return false
        case .startNewMatch:
            return true
        }
    }
}

// MARK: - Monotonic Recording Session Clock

struct RecordScoreSessionClock: Equatable, Sendable {
    private(set) var isSessionBound = false
    private(set) var isRunning = false
    private(set) var accumulatedSeconds: TimeInterval = 0
    private(set) var segmentStartUptime: TimeInterval?
    private(set) var lastEmittedMicroseconds: Int64 = 0

    mutating func begin(at uptime: TimeInterval) {
        isSessionBound = true
        isRunning = true
        accumulatedSeconds = 0
        segmentStartUptime = uptime
        lastEmittedMicroseconds = 0
    }

    mutating func pause(at uptime: TimeInterval) {
        guard isSessionBound, isRunning else { return }
        if let start = segmentStartUptime, uptime.isFinite, start.isFinite {
            accumulatedSeconds += max(0, uptime - start)
        }
        segmentStartUptime = nil
        isRunning = false
    }

    mutating func resume(at uptime: TimeInterval) {
        guard isSessionBound, !isRunning else { return }
        segmentStartUptime = uptime
        isRunning = true
    }

    mutating func stop(at uptime: TimeInterval) {
        pause(at: uptime)
        isSessionBound = false
    }

    mutating func reset() {
        isSessionBound = false
        isRunning = false
        accumulatedSeconds = 0
        segmentStartUptime = nil
        lastEmittedMicroseconds = 0
    }

    mutating func nextTimestamp(
        now uptime: TimeInterval,
        fallbackElapsedSeconds: Int
    ) -> SessionTimelineTimestamp {
        guard isSessionBound else {
            return .zero
        }
        var totalSeconds = accumulatedSeconds
        if isRunning, let start = segmentStartUptime, uptime.isFinite, start.isFinite {
            totalSeconds += max(0, uptime - start)
        }
        let fallback = TimeInterval(max(0, fallbackElapsedSeconds))
        let resolvedSeconds = max(totalSeconds, fallback)
        let candidate = SessionTimelineTimestamp(seconds: resolvedSeconds)
        let monotonicMicroseconds = max(candidate.microseconds, lastEmittedMicroseconds)
        lastEmittedMicroseconds = monotonicMicroseconds
        return SessionTimelineTimestamp(microseconds: monotonicMicroseconds)
    }
}

// MARK: - Existing SessionEvent & SessionAnalysis Channel Merger

enum RecordScoreSessionEventMerger {
    /// 将记分产出的 `SessionEvent(type: .scoreChanged)` 合并进既有 `SessionAnalysis` 会话事件通道，不另造平行存储。
    static func merge(
        baseAnalysis: SessionAnalysis?,
        sessionID: UUID,
        duration: SessionTimelineTimestamp,
        scoreEvents: [SessionEvent],
        scoreline: String?
    ) -> SessionAnalysis? {
        let normalizedScoreEvents = deduplicatedScoreEvents(scoreEvents, for: sessionID)
        let trimmedScoreline = scoreline?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveScoreline = (trimmedScoreline?.isEmpty == false) ? trimmedScoreline : nil

        guard !normalizedScoreEvents.isEmpty || effectiveScoreline != nil else {
            return baseAnalysis
        }

        if let baseAnalysis {
            let mergedEvents = mergeTimelineEvents(
                existing: baseAnalysis.events,
                scoreEvents: normalizedScoreEvents,
                sessionID: baseAnalysis.sessionId,
                duration: duration
            )
            let updatedSummary = SessionAnalysisSummary(
                rallyCount: baseAnalysis.summary.rallyCount,
                highlightCount: baseAnalysis.summary.highlightCount,
                scoreline: effectiveScoreline ?? baseAnalysis.summary.scoreline,
                notes: baseAnalysis.summary.notes
            )
            return SessionAnalysis(
                sessionId: baseAnalysis.sessionId,
                analysisVersion: baseAnalysis.analysisVersion,
                modelVersions: baseAnalysis.modelVersions,
                status: baseAnalysis.status,
                startedAt: baseAnalysis.startedAt,
                completedAt: baseAnalysis.completedAt,
                summary: updatedSummary,
                events: mergedEvents,
                highlights: baseAnalysis.highlights,
                playerMetrics: baseAnalysis.playerMetrics,
                quality: baseAnalysis.quality
            )
        }

        let fallbackEvents = mergeTimelineEvents(
            existing: [
                SessionEvent(
                    sessionId: sessionID,
                    timestamp: .zero,
                    type: .sessionStarted,
                    source: .capture
                ),
                SessionEvent(
                    sessionId: sessionID,
                    timestamp: duration,
                    type: .sessionEnded,
                    source: .capture
                )
            ],
            scoreEvents: normalizedScoreEvents,
            sessionID: sessionID,
            duration: duration
        )

        return SessionAnalysis(
            sessionId: sessionID,
            analysisVersion: PerceptionCoordinator.analysisVersion,
            modelVersions: [:],
            status: .completed,
            startedAt: nil,
            completedAt: Date(),
            summary: SessionAnalysisSummary(
                rallyCount: nil,
                highlightCount: 0,
                scoreline: effectiveScoreline,
                notes: []
            ),
            events: fallbackEvents,
            highlights: [],
            playerMetrics: [],
            quality: AnalysisQuality(
                analyzedDuration: duration,
                coverage: nil,
                calibrationConfidence: nil,
                warnings: []
            )
        )
    }

    /// 录制过程中实时落盘检查点，保证异常中断前每次加分/撤销已进入会话 `analysis.json`。
    static func makeLiveCheckpoint(
        sessionID: UUID,
        elapsed: SessionTimelineTimestamp,
        scoreEvents: [SessionEvent],
        scoreline: String?
    ) -> SessionAnalysis {
        let normalizedScoreEvents = deduplicatedScoreEvents(scoreEvents, for: sessionID)
        let trimmedScoreline = scoreline?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveScoreline = (trimmedScoreline?.isEmpty == false) ? trimmedScoreline : nil
        let startEvent = SessionEvent(
            sessionId: sessionID,
            timestamp: .zero,
            type: .sessionStarted,
            source: .capture
        )
        let orderedMiddle = normalizedScoreEvents.enumerated().sorted { lhs, rhs in
            if lhs.element.timestamp != rhs.element.timestamp {
                return lhs.element.timestamp < rhs.element.timestamp
            }
            return lhs.offset < rhs.offset
        }.map(\.element)

        return SessionAnalysis(
            sessionId: sessionID,
            analysisVersion: PerceptionCoordinator.analysisVersion,
            modelVersions: [:],
            status: .processing,
            startedAt: nil,
            completedAt: nil,
            summary: SessionAnalysisSummary(
                rallyCount: nil,
                highlightCount: 0,
                scoreline: effectiveScoreline,
                notes: []
            ),
            events: [startEvent] + orderedMiddle,
            highlights: [],
            playerMetrics: [],
            quality: AnalysisQuality(
                analyzedDuration: elapsed,
                coverage: nil,
                calibrationConfidence: nil,
                warnings: []
            )
        )
    }

    private static func deduplicatedScoreEvents(
        _ events: [SessionEvent],
        for sessionID: UUID
    ) -> [SessionEvent] {
        var seen = Set<UUID>()
        var output: [SessionEvent] = []
        for event in events {
            guard seen.insert(event.eventId).inserted else { continue }
            if event.sessionId == sessionID {
                output.append(event)
            } else {
                output.append(SessionEvent(
                    sessionId: sessionID,
                    eventId: event.eventId,
                    timestamp: event.timestamp,
                    type: event.type,
                    source: event.source,
                    confidence: event.confidence,
                    metadata: event.metadata
                ))
            }
        }
        return output
    }

    private static func mergeTimelineEvents(
        existing: [SessionEvent],
        scoreEvents: [SessionEvent],
        sessionID: UUID,
        duration: SessionTimelineTimestamp
    ) -> [SessionEvent] {
        var seenIDs = Set<UUID>()
        var sessionStartedEvents: [SessionEvent] = []
        var sessionEndedEvents: [SessionEvent] = []
        var bodyEvents: [SessionEvent] = []

        // 完赛补录及恢复记分会更新同一事件，最终记分优先于旧检查点。
        let scoreIDs = Set(scoreEvents.map(\.eventId))
        for event in existing where !scoreIDs.contains(event.eventId) && seenIDs.insert(event.eventId).inserted {
            switch event.type {
            case .sessionStarted:
                sessionStartedEvents.append(event)
            case .sessionEnded:
                sessionEndedEvents.append(event)
            default:
                bodyEvents.append(event)
            }
        }

        for event in scoreEvents where seenIDs.insert(event.eventId).inserted {
            bodyEvents.append(event)
        }

        let sortedBody = bodyEvents.enumerated().sorted { lhs, rhs in
            if lhs.element.timestamp != rhs.element.timestamp {
                return lhs.element.timestamp < rhs.element.timestamp
            }
            return lhs.offset < rhs.offset
        }.map(\.element)

        if sessionStartedEvents.isEmpty {
            sessionStartedEvents.append(SessionEvent(
                sessionId: sessionID,
                timestamp: .zero,
                type: .sessionStarted,
                source: .capture
            ))
        }

        if let maxBodyTime = sortedBody.last?.timestamp,
           let lastEnded = sessionEndedEvents.last,
           maxBodyTime > lastEnded.timestamp {
            let adjustedEnd = max(duration, maxBodyTime)
            sessionEndedEvents[sessionEndedEvents.count - 1] = SessionEvent(
                sessionId: lastEnded.sessionId,
                eventId: lastEnded.eventId,
                timestamp: adjustedEnd,
                type: .sessionEnded,
                source: lastEnded.source,
                confidence: lastEnded.confidence,
                metadata: lastEnded.metadata
            )
        }

        return sessionStartedEvents + sortedBody + sessionEndedEvents
    }
}

// MARK: - Record Score ViewModel

@MainActor
final class RecordScoreViewModel: ObservableObject {
    @Published private(set) var snapshot: BWFScoreSnapshot
    @Published var teamNames: RecordScoreTeamNames {
        didSet {
            if teamNames != oldValue {
                rebuildPresentation()
            }
        }
    }
    @Published var isScorePadExpanded = true
    @Published var isRulesSheetPresented = false
    @Published private(set) var pendingConfirmation: RecordScoreConfirmation?
    @Published private(set) var isManuallyCompleted = false
    @Published private(set) var statusNotice: String?
    @Published private(set) var presentation: RecordScorePresentation
    @Published private(set) var activeSessionID: UUID?
    @Published private(set) var emittedSessionEvents: [SessionEvent] = []

    /// 每当会话内产出新的 `SessionEvent(type: .scoreChanged)` 或更新完赛比分串时回调既有会话通道。
    var onSessionEventsUpdated: ((UUID, [SessionEvent], String?, SessionTimelineTimestamp) -> Void)?

    private var engine: BWFScoreEngine
    private var preSessionMatchLevel: Int?
    private var preSessionMutations: [BWFScoreMutation] = []
    private var pendingSessionBaselineSnapshot: BWFScoreSnapshot?
    private var archivedMatchScorelinesInSession: [String] = []
    private var sessionClock = RecordScoreSessionClock()
    private var noticeResetTask: Task<Void, Never>?
    private let haptics: any RecordScoreHapticFeedbackProviding
    private let uptimeProvider: () -> TimeInterval

    init(
        configuration: BWFMatchConfiguration = BWFMatchConfiguration(),
        teamNames: RecordScoreTeamNames = RecordScoreTeamNames(),
        haptics: (any RecordScoreHapticFeedbackProviding)? = nil,
        uptimeProvider: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        let initialEngine = BWFScoreEngine(configuration: configuration)
        let initialSnapshot = initialEngine.snapshot
        self.engine = initialEngine
        self.snapshot = initialSnapshot
        self.teamNames = teamNames
        self.haptics = haptics ?? UIKitRecordScoreHaptics()
        self.uptimeProvider = uptimeProvider
        self.presentation = RecordScorePresentation.build(
            snapshot: initialSnapshot,
            teamNames: teamNames,
            isManuallyCompleted: false
        )
    }

    var configuration: BWFMatchConfiguration {
        engine.configuration
    }

    var hasActiveMatchProgress: Bool {
        snapshot.totalRallies > 0 || !snapshot.completedGames.isEmpty || !archivedMatchScorelinesInSession.isEmpty
    }

    /// 供 `SessionAnalysisSummary.scoreline` 与 `Recording.scoreline` 使用的真实比赛比分串；未计分时返回 `nil`。
    var effectiveScorelineForSession: String? {
        var parts = archivedMatchScorelinesInSession
        if snapshot.totalRallies > 0 || !snapshot.completedGames.isEmpty {
            parts.append(snapshot.formattedScoreline)
        }
        guard !parts.isEmpty else {
            return nil
        }
        return parts.joined(separator: " / ")
    }

    // MARK: Courtside Scoring & Undo

    @discardableResult
    func tapScore(for side: MatchSide, fallbackElapsedSeconds: Int = 0) -> BWFScoreMutation? {
        if isManuallyCompleted || snapshot.matchWinner != nil {
            haptics.trigger(.actionRejected)
            presentStatusNotice("本场比赛已完赛，如需改分请点撤销，或点新开一场。")
            return nil
        }

        if case .betweenGames = engine.phase {
            requestStartNextGame()
            return nil
        }

        let timestamp = sessionClock.nextTimestamp(
            now: uptimeProvider(),
            fallbackElapsedSeconds: fallbackElapsedSeconds
        )

        do {
            let mutation = try engine.recordPoint(
                for: side,
                at: timestamp,
                sessionId: activeSessionID,
                source: .scorekeeper
            )
            clearStatusNotice()
            syncFromEngine()
            recordMutation(mutation, at: timestamp)

            switch mutation.snapshot.phase {
            case .matchCompleted:
                pendingConfirmation = .recordMatchLevel
                haptics.trigger(.milestoneSuccess)
            case .betweenGames:
                haptics.trigger(.milestoneSuccess)
            default:
                haptics.trigger(.pointScored)
            }
            return mutation
        } catch {
            haptics.trigger(.actionRejected)
            presentStatusNotice(error.localizedDescription)
            return nil
        }
    }

    @discardableResult
    func undoLastPoint(fallbackElapsedSeconds: Int = 0) -> BWFScoreMutation? {
        if pendingConfirmation == .recordMatchLevel { pendingConfirmation = nil }
        if isManuallyCompleted || snapshot.matchWinner != nil {
            updateCompletion(level: nil, manual: false)
        }
        if isManuallyCompleted && !engine.canUndo {
            isManuallyCompleted = false
            rebuildPresentation()
            haptics.trigger(.selectionChanged)
            notifyActiveSessionChannel(
                at: sessionClock.nextTimestamp(now: uptimeProvider(), fallbackElapsedSeconds: fallbackElapsedSeconds)
            )
            return nil
        }

        guard engine.canUndo else {
            haptics.trigger(.actionRejected)
            presentStatusNotice(BWFScoreEngineError.nothingToUndo.localizedDescription)
            return nil
        }

        let timestamp = sessionClock.nextTimestamp(
            now: uptimeProvider(),
            fallbackElapsedSeconds: fallbackElapsedSeconds
        )

        do {
            if isManuallyCompleted {
                isManuallyCompleted = false
            }
            let mutation = try engine.undoLastPoint(
                at: timestamp,
                sessionId: activeSessionID,
                source: .scorekeeper
            )
            clearStatusNotice()
            syncFromEngine()
            if activeSessionID == nil && !engine.canUndo && snapshot.totalRallies == 0 && snapshot.completedGames.isEmpty {
                preSessionMutations.removeAll()
            } else {
                recordMutation(mutation, at: timestamp)
            }
            haptics.trigger(.selectionChanged)
            return mutation
        } catch {
            haptics.trigger(.actionRejected)
            presentStatusNotice(error.localizedDescription)
            return nil
        }
    }

    func resumeFromMidGameInterval() {
        guard case .midGameInterval = engine.phase else { return }
        try? engine.resumeFromInterval()
        syncFromEngine()
        haptics.trigger(.selectionChanged)
    }

    func toggleScorePadExpanded() {
        isScorePadExpanded.toggle()
        haptics.trigger(.selectionChanged)
    }

    // MARK: Explicit Entry & Confirmation for Next Game / Match Completion / New Match

    func requestStartNextGame() {
        guard !isManuallyCompleted,
              case .betweenGames(let completed, let next, let winner) = engine.phase else {
            return
        }
        pendingConfirmation = .startNextGame(
            completedGame: completed,
            completedScore: snapshot.displayGameScore.formatted,
            nextGame: next,
            nextServerName: teamNames.name(for: winner)
        )
        haptics.trigger(.selectionChanged)
    }

    func requestFinishMatch() {
        guard presentation.canFinishMatchManually else { return }
        pendingConfirmation = .finishMatch(currentScoreline: snapshot.formattedScoreline)
        haptics.trigger(.selectionChanged)
    }

    func requestStartNewMatch(with newConfiguration: BWFMatchConfiguration? = nil) {
        let targetConfig = newConfiguration
        let hasCurrentMatchPoints = snapshot.totalRallies > 0 || !snapshot.completedGames.isEmpty || isManuallyCompleted
        guard hasCurrentMatchPoints else {
            resetToFreshMatch(configuration: targetConfig ?? engine.configuration, fallbackElapsedSeconds: 0)
            haptics.trigger(.selectionChanged)
            return
        }
        pendingConfirmation = .startNewMatch(pendingConfiguration: targetConfig)
        haptics.trigger(.selectionChanged)
    }

    func confirmPendingAction(fallbackElapsedSeconds: Int = 0, matchLevel: Int? = nil) {
        guard let confirmation = pendingConfirmation else { return }
        pendingConfirmation = nil

        switch confirmation {
        case .startNextGame:
            let timestamp = sessionClock.nextTimestamp(
                now: uptimeProvider(),
                fallbackElapsedSeconds: fallbackElapsedSeconds
            )
            do {
                let mutation = try engine.startNextGame(
                    at: timestamp,
                    sessionId: activeSessionID,
                    source: .scorekeeper
                )
                clearStatusNotice()
                syncFromEngine()
                recordMutation(mutation, at: timestamp)
                haptics.trigger(.milestoneSuccess)
            } catch {
                haptics.trigger(.actionRejected)
                presentStatusNotice(error.localizedDescription)
            }

        case .finishMatch, .recordMatchLevel:
            guard presentation.canFinishMatchManually || snapshot.matchWinner != nil else { return }
            isManuallyCompleted = snapshot.matchWinner == nil
            updateCompletion(level: matchLevel, manual: isManuallyCompleted)
            clearStatusNotice()
            rebuildPresentation()
            let timestamp = sessionClock.nextTimestamp(
                now: uptimeProvider(),
                fallbackElapsedSeconds: fallbackElapsedSeconds
            )
            notifyActiveSessionChannel(at: timestamp)
            haptics.trigger(.milestoneSuccess)

        case .startNewMatch(let pendingConfig):
            resetToFreshMatch(
                configuration: pendingConfig ?? engine.configuration,
                fallbackElapsedSeconds: fallbackElapsedSeconds
            )
            haptics.trigger(.selectionChanged)
        }
    }

    func cancelPendingAction() {
        pendingConfirmation = nil
    }

    func resumeManuallyCompletedMatch(fallbackElapsedSeconds: Int = 0) {
        guard isManuallyCompleted else { return }
        updateCompletion(level: nil, manual: false)
        isManuallyCompleted = false
        rebuildPresentation()
        let timestamp = sessionClock.nextTimestamp(
            now: uptimeProvider(),
            fallbackElapsedSeconds: fallbackElapsedSeconds
        )
        notifyActiveSessionChannel(at: timestamp)
        haptics.trigger(.selectionChanged)
    }

    // MARK: Match Rules & Doubles Formation

    func applyConfiguration(_ newConfiguration: BWFMatchConfiguration) {
        guard newConfiguration != engine.configuration else { return }
        requestStartNewMatch(with: newConfiguration)
    }

    func setDoublesRightCourtPlayer(_ slot: BadmintonPlayerSlot, for side: MatchSide) {
        do {
            try engine.setDoublesRightCourtPlayer(slot, for: side)
            syncFromEngine()
            haptics.trigger(.selectionChanged)
        } catch {
            haptics.trigger(.actionRejected)
            presentStatusNotice(error.localizedDescription)
        }
    }

    // MARK: Recording Session Lifecycle Binding

    func bindRecordingSession(sessionID: UUID) {
        if (isManuallyCompleted || snapshot.matchWinner != nil) && preSessionMutations.isEmpty {
            engine = BWFScoreEngine(configuration: engine.configuration)
            isManuallyCompleted = false
            syncFromEngine()
        }

        activeSessionID = sessionID
        archivedMatchScorelinesInSession = []
        sessionClock.begin(at: uptimeProvider())

        if preSessionMutations.isEmpty {
            emittedSessionEvents = []
            let hasOngoingProgress = snapshot.totalRallies > 0 || !snapshot.completedGames.isEmpty
            pendingSessionBaselineSnapshot = hasOngoingProgress ? snapshot : nil
        } else {
            pendingSessionBaselineSnapshot = nil
            emittedSessionEvents = preSessionMutations.map { mutation in
                mutation.makeSessionEvent(sessionId: sessionID, source: .scorekeeper)
            }
            preSessionMutations = []
            if isManuallyCompleted || snapshot.matchWinner != nil {
                updateCompletion(level: preSessionMatchLevel, manual: isManuallyCompleted)
                preSessionMatchLevel = nil
            }
            notifyActiveSessionChannel(at: .zero)
        }
    }

    func pauseRecordingSession() {
        sessionClock.pause(at: uptimeProvider())
    }

    func resumeRecordingSession() {
        sessionClock.resume(at: uptimeProvider())
    }

    func finalizeRecordingSession() -> (events: [SessionEvent], scoreline: String?) {
        pendingConfirmation = nil
        preSessionMatchLevel = nil
        sessionClock.stop(at: uptimeProvider())
        let capturedEvents = emittedSessionEvents
        let capturedScoreline = resolvePersistedScoreline(for: capturedEvents)
        activeSessionID = nil
        emittedSessionEvents = []
        preSessionMutations = []
        pendingSessionBaselineSnapshot = nil
        archivedMatchScorelinesInSession = []
        return (capturedEvents, capturedScoreline)
    }

    func abandonRecordingSession() {
        pendingConfirmation = nil
        preSessionMatchLevel = nil
        sessionClock.reset()
        activeSessionID = nil
        emittedSessionEvents = []
        preSessionMutations = []
        pendingSessionBaselineSnapshot = nil
        archivedMatchScorelinesInSession = []
    }

    // MARK: Private Helpers

    /// 标注最后一条生效记分，避免撤销事件被投影消解后丢失水平。
    private func updateCompletion(level: Int?, manual: Bool) {
        let validLevel = level.flatMap { BWFScoreEventMetadataKey.matchLevelRange.contains($0) ? $0 : nil }
        guard activeSessionID != nil else {
            preSessionMatchLevel = validLevel
            return
        }
        guard let last = BWFScoreTimelineProjector.effectiveScoreEvents(from: emittedSessionEvents).last,
              let index = emittedSessionEvents.lastIndex(where: { $0.eventId == last.eventId }) else { return }
        let event = emittedSessionEvents[index]
        var metadata = event.metadata
        metadata[BWFScoreEventMetadataKey.matchLevel] = validLevel.map { String($0) }
        metadata[BWFScoreEventMetadataKey.manuallyCompleted] = manual ? "true" : nil
        emittedSessionEvents[index] = SessionEvent(
            sessionId: event.sessionId, eventId: event.eventId, timestamp: event.timestamp,
            type: event.type, source: event.source, confidence: event.confidence, metadata: metadata
        )
    }

    private func resetToFreshMatch(
        configuration: BWFMatchConfiguration,
        fallbackElapsedSeconds: Int
    ) {
        preSessionMatchLevel = nil
        let hadScoredInCurrentMatch = snapshot.totalRallies > 0 || !snapshot.completedGames.isEmpty
        if activeSessionID != nil, hadScoredInCurrentMatch {
            archivedMatchScorelinesInSession.append(snapshot.formattedScoreline)
        }

        isManuallyCompleted = false
        clearStatusNotice()
        pendingSessionBaselineSnapshot = nil
        engine = BWFScoreEngine(configuration: configuration)

        if let sessionID = activeSessionID, !emittedSessionEvents.isEmpty {
            try? engine.startMatch()
            syncFromEngine()
            let timestamp = sessionClock.nextTimestamp(
                now: uptimeProvider(),
                fallbackElapsedSeconds: fallbackElapsedSeconds
            )
            let baseMutation = BWFScoreMutation(
                eventId: UUID(),
                timestamp: timestamp,
                action: .gameStarted(gameNumber: 1),
                snapshot: engine.snapshot,
                sessionEvent: nil
            )
            let event = baseMutation.makeSessionEvent(sessionId: sessionID, source: .scorekeeper)
            emittedSessionEvents.append(event)
            notifyActiveSessionChannel(at: timestamp)
        } else {
            preSessionMutations = []
            syncFromEngine()
        }
    }

    private func recordMutation(_ mutation: BWFScoreMutation, at timestamp: SessionTimelineTimestamp) {
        if let sessionID = activeSessionID {
            if let baseline = pendingSessionBaselineSnapshot {
                pendingSessionBaselineSnapshot = nil
                let baselineMutation = BWFScoreMutation(
                    eventId: UUID(),
                    timestamp: .zero,
                    action: .gameStarted(gameNumber: baseline.displayGameNumber),
                    snapshot: baseline,
                    sessionEvent: nil
                )
                emittedSessionEvents.append(
                    baselineMutation.makeSessionEvent(sessionId: sessionID, source: .scorekeeper)
                )
            }
            let event = mutation.sessionEvent ?? mutation.makeSessionEvent(sessionId: sessionID, source: .scorekeeper)
            emittedSessionEvents.append(event)
            notifyActiveSessionChannel(at: timestamp)
        } else {
            preSessionMutations.append(mutation)
        }
    }

    private func notifyActiveSessionChannel(at timestamp: SessionTimelineTimestamp) {
        guard let sessionID = activeSessionID else { return }
        let persistedScoreline = resolvePersistedScoreline(for: emittedSessionEvents)
        onSessionEventsUpdated?(sessionID, emittedSessionEvents, persistedScoreline, timestamp)
    }

    private func resolvePersistedScoreline(for events: [SessionEvent]) -> String? {
        let effectiveEvents = BWFScoreTimelineProjector.effectiveScoreEvents(
            from: events,
            collapseUndonePoints: true
        )
        let hasEffectivePoints = effectiveEvents.contains { item in
            if case .pointScored = item.action {
                return true
            }
            return false
        }
        guard hasEffectivePoints || !archivedMatchScorelinesInSession.isEmpty || !snapshot.completedGames.isEmpty else {
            return nil
        }
        return effectiveScorelineForSession
    }

    private func syncFromEngine() {
        snapshot = engine.snapshot
        rebuildPresentation()
    }

    private func rebuildPresentation() {
        presentation = RecordScorePresentation.build(
            snapshot: snapshot,
            teamNames: teamNames,
            isManuallyCompleted: isManuallyCompleted
        )
    }

    private func clearStatusNotice() {
        noticeResetTask?.cancel()
        noticeResetTask = nil
        statusNotice = nil
    }

    private func presentStatusNotice(_ message: String) {
        statusNotice = message
        noticeResetTask?.cancel()
        noticeResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            self?.statusNotice = nil
        }
    }
}

// MARK: - SwiftUI Courtside Scoreboard & Thumb-Reachable Scoring Pads

struct RecordScoreOverlayView: View {
    @ObservedObject var viewModel: RecordScoreViewModel
    let elapsedSeconds: Int
    let isRecordingActive: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var activeConfirmationBinding: Binding<Bool> {
        Binding(
            get: { viewModel.pendingConfirmation != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.cancelPendingAction()
                }
            }
        )
    }

    var body: some View {
        VStack(spacing: Space.xs) {
            if viewModel.isScorePadExpanded {
                expandedScoreContent
                    .transition(
                        reduceMotion
                            ? .identity
                            : .opacity.combined(with: .scale(scale: 0.96, anchor: .bottom))
                    )
            } else {
                collapsedScoreBar
                    .transition(
                        reduceMotion
                            ? .identity
                            : .opacity.combined(with: .scale(scale: 0.96, anchor: .bottom))
                    )
            }
        }
        .animation(
            KwilsMotion.resolve(KwilsMotion.springLayout, reduceMotion: reduceMotion),
            value: viewModel.isScorePadExpanded
        )
        .animation(
            KwilsMotion.resolve(KwilsMotion.springLayout, reduceMotion: reduceMotion),
            value: viewModel.presentation.criticalBadge
        )
        .animation(
            KwilsMotion.resolve(KwilsMotion.springLayout, reduceMotion: reduceMotion),
            value: viewModel.presentation.intervalBannerText
        )
        .animation(
            KwilsMotion.resolve(KwilsMotion.springLayout, reduceMotion: reduceMotion),
            value: viewModel.presentation.isBetweenGames
        )
        .animation(
            KwilsMotion.resolve(KwilsMotion.springLayout, reduceMotion: reduceMotion),
            value: viewModel.presentation.isMatchCompleted
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("kwils.capture.score.container")
        .sheet(isPresented: $viewModel.isRulesSheetPresented) {
            RecordScoreRulesSheet(
                viewModel: viewModel,
                elapsedSeconds: elapsedSeconds
            )
        }
        .confirmationDialog(
            viewModel.pendingConfirmation?.title ?? "确认记分操作",
            isPresented: activeConfirmationBinding,
            titleVisibility: .visible,
            presenting: viewModel.pendingConfirmation
        ) { confirmation in
            if confirmation.offersMatchLevel {
                ForEach(BWFScoreEventMetadataKey.matchLevelRange, id: \.self) { level in
                    Button("本场 \(level) 级") {
                        viewModel.confirmPendingAction(fallbackElapsedSeconds: elapsedSeconds, matchLevel: level)
                    }
                }
            }
            Button(
                confirmation.confirmButtonTitle,
                role: confirmation.isDestructive ? .destructive : nil
            ) {
                viewModel.confirmPendingAction(fallbackElapsedSeconds: elapsedSeconds)
            }
            if confirmation != .recordMatchLevel {
                Button(confirmation.cancelButtonTitle, role: .cancel) {
                    viewModel.cancelPendingAction()
                }
            }
        } message: { confirmation in
            Text(confirmation.message)
        }
    }

    @ViewBuilder
    private var expandedScoreContent: some View {
        if dynamicTypeSize.isAccessibilitySize {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: Space.xs) {
                    scoreboardHeaderCard
                    criticalAndLifecycleBar
                    VStack(spacing: Space.xs) {
                        scoringPadButton(for: .home, minHeight: 88)
                        scoringPadButton(for: .away, minHeight: 88)
                    }
                }
            }
            .frame(maxHeight: 280)
        } else {
            ViewThatFits(in: .vertical) {
                VStack(spacing: Space.xs) {
                    scoreboardHeaderCard
                    criticalAndLifecycleBar
                    HStack(spacing: Space.sm) {
                        scoringPadButton(for: .home, minHeight: 106)
                        scoringPadButton(for: .away, minHeight: 106)
                    }
                }

                VStack(spacing: Space.xs) {
                    scoreboardHeaderCard
                    criticalAndLifecycleBar
                    HStack(spacing: Space.xs) {
                        scoringPadButton(for: .home, minHeight: 74)
                        scoringPadButton(for: .away, minHeight: 74)
                    }
                }

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: Space.xs) {
                        scoreboardHeaderCard
                        criticalAndLifecycleBar
                        HStack(spacing: Space.xs) {
                            scoringPadButton(for: .home, minHeight: 68)
                            scoringPadButton(for: .away, minHeight: 68)
                        }
                    }
                }
                .frame(maxHeight: 210)
            }
        }
    }

    private var collapsedScoreBar: some View {
        let state = viewModel.presentation

        return HStack(spacing: Space.sm) {
            Button {
                KwilsMotion.perform(KwilsMotion.springLayout, reduceMotion: reduceMotion) {
                    viewModel.toggleScorePadExpanded()
                }
            } label: {
                Group {
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: Space.xs) {
                                Image(systemName: "sportscourt.fill")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(Brand.primary)
                                collapsedScoreHeadline(state: state)
                            }
                            HStack(spacing: Space.xs) {
                                collapsedGamesScoreLabel(state: state)
                                if let badge = state.criticalBadge {
                                    RecordScoreCriticalPill(badge: badge)
                                }
                                Text("展开记分")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Brand.primary)
                            }
                        }
                        .padding(.horizontal, Space.md)
                        .padding(.vertical, Space.xs)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .kwilsLiquidGlass(
                            cornerRadius: Radius.md,
                            style: .darkMediaOverlay,
                            interactive: true
                        )
                    } else {
                        HStack(spacing: Space.xs) {
                            Image(systemName: "sportscourt.fill")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Brand.primary)
                            collapsedScoreHeadline(state: state)
                            collapsedGamesScoreLabel(state: state)
                            if let badge = state.criticalBadge {
                                RecordScoreCriticalPill(badge: badge)
                            }
                            Text("展开记分")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Brand.primary)
                        }
                        .padding(.horizontal, Space.md)
                        .frame(minHeight: 44)
                        .kwilsLiquidGlassCapsule(
                            style: .darkMediaOverlay,
                            interactive: true
                        )
                    }
                }
            }
            .buttonStyle(RecordScorePadButtonStyle())
            .accessibilityLabel("展开记分面板，\(state.scoreboardAccessibilityLabel)")
            .accessibilityIdentifier("kwils.capture.score.toggle")

            Spacer(minLength: 0)
        }
    }

    private func collapsedScoreHeadline(state: RecordScorePresentation) -> some View {
        HStack(spacing: 4) {
            Text(state.home.teamName)
            KwilsRollingNumberText(value: state.home.points)
            Text(":")
            KwilsRollingNumberText(value: state.away.points)
            Text(state.away.teamName)
        }
        .font(.subheadline.weight(.black))
        .fontDesign(.rounded)
        .foregroundStyle(Brand.onMedia)
    }

    private func collapsedGamesScoreLabel(state: RecordScorePresentation) -> some View {
        HStack(spacing: 3) {
            Text("局分")
            KwilsRollingNumberText(value: state.home.gamesWon)
            Text("-")
            KwilsRollingNumberText(value: state.away.gamesWon)
        }
        .font(.caption.weight(.bold))
        .foregroundStyle(Brand.onMedia.opacity(0.78))
    }

    // MARK: Scoreboard Header Card

    private var scoreboardHeaderCard: some View {
        let state = viewModel.presentation

        return VStack(alignment: .leading, spacing: Space.xs) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack(spacing: Space.xs) {
                        rulesSheetButton(state: state)
                        Spacer(minLength: Space.xs)
                        collapseScorePadButton(state: state)
                    }
                    HStack(spacing: Space.xs) {
                        gamesScorePill(state: state)
                        Spacer(minLength: Space.xs)
                        undoScoreButton(state: state)
                    }
                }
            } else {
                HStack(spacing: Space.xs) {
                    rulesSheetButton(state: state)
                    Spacer(minLength: Space.xs)
                    gamesScorePill(state: state)
                    Spacer(minLength: Space.xs)
                    undoScoreButton(state: state)
                    collapseScorePadButton(state: state)
                }
            }

            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    serviceAndEndSwapStatus(state: state)
                    criticalOrReadyHint(state: state)
                }
            } else {
                HStack(spacing: Space.xs) {
                    serviceAndEndSwapStatus(state: state)
                    Spacer(minLength: 0)
                    criticalOrReadyHint(state: state)
                }
            }

            if !state.completedGamesChips.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Space.xs) {
                        ForEach(state.completedGamesChips, id: \.self) { chip in
                            Text(chip)
                                .font(.caption2.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(Brand.onMedia.opacity(0.86))
                                .padding(.horizontal, Space.xs)
                                .padding(.vertical, 3)
                                .background(Brand.onMedia.opacity(0.1), in: Capsule())
                        }

                        if state.canFinishMatchManually {
                            Button {
                                viewModel.requestFinishMatch()
                            } label: {
                                Text("提前完赛")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(Brand.statusWarning)
                                    .padding(.horizontal, Space.sm)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .background(Brand.statusWarning.opacity(0.16), in: Capsule())
                            }
                            .buttonStyle(RecordScorePadButtonStyle())
                            .accessibilityIdentifier("kwils.capture.score.finish-match")
                        }
                    }
                }
            }
        }
        .padding(.horizontal, Space.md)
        .padding(.vertical, Space.xs)
        .kwilsLiquidGlass(
            cornerRadius: Radius.md,
            style: .darkMediaOverlay,
            tintStroke: state.criticalBadge == nil ? nil : headerBorderColor(for: state),
            lineWidth: state.criticalBadge == nil ? 1 : 1.5
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("kwils.capture.score.board")
    }

    private func rulesSheetButton(state: RecordScorePresentation) -> some View {
        Button {
            viewModel.isRulesSheetPresented = true
        } label: {
            HStack(spacing: Space.xs) {
                Text(state.gameTitle)
                    .font(.caption.weight(.black))
                    .foregroundStyle(Brand.onAccent)
                    .padding(.horizontal, Space.xs)
                    .padding(.vertical, 3)
                    .background(Brand.primary, in: Capsule())
                Text(state.compactRulesText)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Brand.onMedia)
                Image(systemName: "slider.horizontal.3")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Brand.onMedia.opacity(0.82))
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("比赛规则与局数操作，当前为\(state.rulesSummaryText)")
        .accessibilityHint("双击调整单双打、分制、发球方或完赛新开一局")
        .accessibilityIdentifier("kwils.capture.score.rules")
    }

    private func gamesScorePill(state: RecordScorePresentation) -> some View {
        HStack(spacing: Space.xs) {
            Text("局分")
                .font(.caption2.weight(.bold))
                .foregroundStyle(Brand.onMedia.opacity(0.74))
            HStack(spacing: 3) {
                KwilsRollingNumberText(value: state.home.gamesWon)
                Text("-")
                KwilsRollingNumberText(value: state.away.gamesWon)
            }
            .font(.subheadline.weight(.black))
            .fontDesign(.rounded)
            .foregroundStyle(Brand.primary)
        }
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.xs)
        .background(Brand.onMedia.opacity(0.1), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "大局分 \(state.home.teamName) \(state.home.gamesWon) 比 \(state.away.gamesWon) \(state.away.teamName)，当前比分 \(state.home.points) 比 \(state.away.points)"
        )
        .accessibilityIdentifier("kwils.capture.score.games")
    }

    private func undoScoreButton(state: RecordScorePresentation) -> some View {
        Button {
            viewModel.undoLastPoint(fallbackElapsedSeconds: elapsedSeconds)
        } label: {
            Label("撤销", systemImage: "arrow.uturn.backward")
                .font(.caption.weight(.bold))
                .foregroundStyle(state.canUndo ? Brand.onMedia : Brand.onMedia.opacity(0.42))
                .padding(.horizontal, Space.sm)
                .frame(minWidth: 44, minHeight: 44)
                .background(
                    Brand.onMedia.opacity(state.canUndo ? 0.16 : 0.06),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
        .disabled(!state.canUndo)
        .accessibilityLabel(state.undoAccessibilityLabel)
        .accessibilityIdentifier("kwils.capture.score.undo")
    }

    private func collapseScorePadButton(state: RecordScorePresentation) -> some View {
        Button {
            KwilsMotion.perform(KwilsMotion.springLayout, reduceMotion: reduceMotion) {
                viewModel.toggleScorePadExpanded()
            }
        } label: {
            Image(systemName: "chevron.down.circle.fill")
                .font(.headline)
                .foregroundStyle(Brand.onMedia.opacity(0.78))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(RecordScorePadButtonStyle())
        .accessibilityLabel("收起大加分区，当前比分 \(state.home.teamName) \(state.home.points) 比 \(state.away.points) \(state.away.teamName)")
        .accessibilityIdentifier("kwils.capture.score.toggle")
    }

    @ViewBuilder
    private func serviceAndEndSwapStatus(state: RecordScorePresentation) -> some View {
        HStack(spacing: Space.xs) {
            if let service = state.service {
                Label(service.summaryText, systemImage: "arrow.up.right.circle.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Brand.primary)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    .accessibilityIdentifier("kwils.capture.score.service")
            } else {
                Label(state.phaseStatusText, systemImage: "flag.checkered")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Brand.onMedia.opacity(0.86))
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
            }

            if state.isCourtEndsSwapped {
                Text("已换边")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(Brand.onMedia)
                    .padding(.horizontal, Space.xs)
                    .padding(.vertical, 2)
                    .background(Brand.statusInfo, in: Capsule())
            }
        }
    }

    @ViewBuilder
    private func criticalOrReadyHint(state: RecordScorePresentation) -> some View {
        if let criticalBadge = state.criticalBadge {
            RecordScoreCriticalPill(badge: criticalBadge)
        } else if !isRecordingActive {
            Text("待录可预记分")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Brand.onMedia.opacity(0.66))
        }
    }

    // MARK: Lifecycle / Interval / Notice Action Bar

    @ViewBuilder
    private var criticalAndLifecycleBar: some View {
        let state = viewModel.presentation

        if let betweenSummary = state.betweenGamesSummaryText,
           let nextGameTitle = state.nextGameButtonTitle {
            HStack(spacing: Space.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(betweenSummary)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Brand.onMedia)
                    Text("核对比分无误后开启下一局，误触可点撤销")
                        .font(.caption2)
                        .foregroundStyle(Brand.onMedia.opacity(0.72))
                }
                Spacer(minLength: 0)
                Button {
                    viewModel.requestStartNextGame()
                } label: {
                    Text(nextGameTitle)
                        .font(.caption.weight(.black))
                        .foregroundStyle(Brand.onAccent)
                        .padding(.horizontal, Space.md)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(Brand.primary, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("kwils.capture.score.next-game")
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.xs)
            .kwilsLiquidGlass(
                cornerRadius: Radius.md,
                style: .darkMediaOverlay,
                tintStroke: Brand.primary.opacity(0.75),
                lineWidth: 1.5
            )
            .transition(reduceMotion ? .identity : .opacity.combined(with: .move(edge: .bottom)))
        } else if let completionText = state.completionSummaryText {
            HStack(spacing: Space.sm) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(completionText)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Brand.onMedia)
                    Text("比分已进入会话事件时间轴")
                        .font(.caption2)
                        .foregroundStyle(Brand.onMedia.opacity(0.72))
                }
                Spacer(minLength: 0)
                if viewModel.isManuallyCompleted {
                    Button {
                        viewModel.resumeManuallyCompletedMatch(fallbackElapsedSeconds: elapsedSeconds)
                    } label: {
                        Text("继续记分")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Brand.onMedia)
                            .padding(.horizontal, Space.sm)
                            .frame(minWidth: 44, minHeight: 44)
                            .background(Brand.onMedia.opacity(0.16), in: Capsule())
                    }
                    .buttonStyle(RecordScorePadButtonStyle())
                }
                Button {
                    viewModel.requestStartNewMatch()
                } label: {
                    Text("新开一场")
                        .font(.caption.weight(.black))
                        .foregroundStyle(Brand.onAccent)
                        .padding(.horizontal, Space.md)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(Brand.primary, in: Capsule())
                }
                .buttonStyle(RecordScorePadButtonStyle())
                .accessibilityIdentifier("kwils.capture.score.new-match")
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.xs)
            .kwilsLiquidGlass(
                cornerRadius: Radius.md,
                style: .darkMediaOverlay,
                tintStroke: Brand.statusSuccess.opacity(0.85),
                lineWidth: 1.5
            )
            .transition(reduceMotion ? .identity : .opacity.combined(with: .move(edge: .bottom)))
        } else if let intervalText = state.intervalBannerText {
            HStack(spacing: Space.sm) {
                Label(intervalText, systemImage: "pause.circle.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Brand.statusWarning)
                Spacer(minLength: 0)
                Button {
                    viewModel.resumeFromMidGameInterval()
                } label: {
                    Text("继续比赛")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Brand.onAccent)
                        .padding(.horizontal, Space.sm)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(Brand.statusWarning, in: Capsule())
                }
                .buttonStyle(RecordScorePadButtonStyle())
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.xs)
            .kwilsLiquidGlass(
                cornerRadius: Radius.md,
                style: .darkMediaOverlay,
                tintStroke: Brand.statusWarning.opacity(0.68),
                lineWidth: 1
            )
            .transition(reduceMotion ? .identity : .opacity.combined(with: .move(edge: .bottom)))
        } else if let notice = viewModel.statusNotice {
            Text(notice)
                .font(.caption.weight(.bold))
                .foregroundStyle(Brand.onAccent)
                .padding(.horizontal, Space.md)
                .padding(.vertical, Space.xs)
                .background(Brand.statusWarning, in: Capsule())
        }
    }

    // MARK: Large Thumb-Reachable +1 Scoring Pad

    private func scoringPadButton(for side: MatchSide, minHeight: CGFloat) -> some View {
        let sideState = viewModel.presentation.side(side)
        let accentColor = side == .home ? Brand.primary : Brand.statusInfo
        let borderColor = padBorderColor(for: sideState, defaultAccent: accentColor)

        return Button {
            viewModel.tapScore(for: side, fallbackElapsedSeconds: elapsedSeconds)
        } label: {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(spacing: Space.xs) {
                    Text(sideState.teamName)
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(Brand.onMedia)
                        .lineLimit(1)

                    Spacer(minLength: 0)

                    if let servicePillText = sideState.servicePillText {
                        Text(servicePillText)
                            .font(.caption2.weight(.black))
                            .foregroundStyle(Brand.onAccent)
                            .padding(.horizontal, Space.xs)
                            .padding(.vertical, 3)
                            .background(Brand.primary, in: Capsule())
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    KwilsRollingNumberText(value: sideState.points)
                        .font(.largeTitle.weight(.black))
                        .fontDesign(.rounded)
                        .foregroundStyle(Brand.onMedia)
                        .minimumScaleFactor(0.7)

                    Spacer(minLength: 0)

                    if let criticalTag = sideState.criticalTagText {
                        Text(criticalTag)
                            .font(.caption.weight(.black))
                            .foregroundStyle(sideState.isMatchPointHolder ? Brand.onMedia : Brand.onAccent)
                            .padding(.horizontal, Space.sm)
                            .padding(.vertical, 4)
                            .background(
                                sideState.isMatchPointHolder ? Brand.statusCritical : Brand.statusWarning,
                                in: Capsule()
                            )
                    } else if sideState.canIncrementDirectly {
                        Text(sideState.actionCaption)
                            .font(.caption.weight(.black))
                            .foregroundStyle(side == .home ? Brand.onAccent : Brand.onMedia)
                            .padding(.horizontal, Space.sm)
                            .padding(.vertical, 4)
                            .background(
                                accentColor.opacity(0.92),
                                in: Capsule()
                            )
                    } else {
                        Text(sideState.actionCaption)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Brand.onMedia.opacity(0.82))
                            .padding(.horizontal, Space.sm)
                            .padding(.vertical, 4)
                            .background(
                                Brand.onMedia.opacity(0.14),
                                in: Capsule()
                            )
                    }
                }
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
            .frame(maxWidth: .infinity, minHeight: max(44, minHeight), alignment: .leading)
            .background(
                Brand.graphite.opacity(sideState.canIncrementDirectly ? 0.72 : 0.5),
                in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                    .stroke(
                        borderColor,
                        lineWidth: (sideState.isMatchPointHolder || sideState.isGamePointHolder || sideState.isServing) ? 2 : 1
                    )
            }
            .contentShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        }
        .buttonStyle(RecordScorePadButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sideState.accessibilityLabel)
        .accessibilityValue(sideState.accessibilityValue)
        .accessibilityHint(sideState.accessibilityHint)
        .accessibilityIdentifier(
            side == .home
                ? "kwils.capture.score.home.increment"
                : "kwils.capture.score.away.increment"
        )
    }

    private func headerBorderColor(for state: RecordScorePresentation) -> Color {
        guard let badge = state.criticalBadge else {
            return Brand.onMedia.opacity(0.18)
        }
        return badge.kind.isMatchLevel ? Brand.statusCritical : Brand.statusWarning
    }

    private func padBorderColor(for sideState: RecordScoreSidePresentation, defaultAccent: Color) -> Color {
        if sideState.isMatchPointHolder {
            return Brand.statusCritical
        }
        if sideState.isGamePointHolder {
            return Brand.statusWarning
        }
        if sideState.isServing {
            return defaultAccent.opacity(0.9)
        }
        return Brand.onMedia.opacity(0.2)
    }
}

private struct RecordScoreCriticalPill: View {
    let badge: RecordScoreCriticalBadge

    var body: some View {
        Label(badge.text, systemImage: badge.iconName)
            .font(.caption2.weight(.black))
            .foregroundStyle(badge.kind.isMatchLevel ? Brand.onMedia : Brand.onAccent)
            .padding(.horizontal, Space.sm)
            .padding(.vertical, 3)
            .background(
                badge.kind.isMatchLevel ? Brand.statusCritical : Brand.statusWarning,
                in: Capsule()
            )
            .accessibilityIdentifier("kwils.capture.score.critical")
    }
}

private struct RecordScorePadButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PadBody(configuration: configuration)
    }

    private struct PadBody: View {
        let configuration: Configuration
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .scaleEffect((!reduceMotion && configuration.isPressed) ? 0.975 : 1)
                .opacity(configuration.isPressed ? 0.9 : 1)
                .animation(
                    KwilsMotion.resolve(KwilsMotion.springPress, reduceMotion: reduceMotion),
                    value: configuration.isPressed
                )
        }
    }
}

// MARK: - Match Rules & Match Lifecycle Sheet

private struct RecordScoreRulesSheet: View {
    @ObservedObject var viewModel: RecordScoreViewModel
    let elapsedSeconds: Int

    @Environment(\.dismiss) private var dismiss
    @State private var selectedDiscipline: BadmintonDiscipline
    @State private var selectedPreset: BWFScoringPreset
    @State private var selectedGamesToWin: Int
    @State private var selectedInitialServer: MatchSide
    @State private var homeNameText: String
    @State private var awayNameText: String
    @State private var deferredPostDismissAction: (() -> Void)?

    init(viewModel: RecordScoreViewModel, elapsedSeconds: Int) {
        self.viewModel = viewModel
        self.elapsedSeconds = elapsedSeconds
        let current = viewModel.configuration
        _selectedDiscipline = State(initialValue: current.discipline)
        _selectedPreset = State(initialValue: current.scoringPreset)
        _selectedGamesToWin = State(initialValue: current.gamesToWin)
        _selectedInitialServer = State(initialValue: current.initialServer)
        _homeNameText = State(initialValue: viewModel.teamNames.home)
        _awayNameText = State(initialValue: viewModel.teamNames.away)
    }

    private var draftTeamNames: RecordScoreTeamNames {
        RecordScoreTeamNames(home: homeNameText, away: awayNameText)
    }

    private var draftConfiguration: BWFMatchConfiguration {
        BWFMatchConfiguration(
            discipline: selectedDiscipline,
            scoringPreset: selectedPreset,
            gamesToWin: selectedGamesToWin,
            initialServer: selectedInitialServer,
            tracksMidGameInterval: true
        )
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("阵营名称") {
                    TextField("我方名称", text: $homeNameText)
                    TextField("对方名称", text: $awayNameText)
                }

                Section("BWF 比赛赛制") {
                    Picker("项目", selection: $selectedDiscipline) {
                        Text("单打").tag(BadmintonDiscipline.singles)
                        Text("双打").tag(BadmintonDiscipline.doubles)
                    }
                    .pickerStyle(.segmented)

                    Picker("单局分制", selection: $selectedPreset) {
                        Text("21 分制").tag(BWFScoringPreset.points21)
                        Text("15 分制").tag(BWFScoringPreset.points15)
                        Text("11 分制").tag(BWFScoringPreset.points11)
                    }
                    .pickerStyle(.segmented)

                    Picker("局数赛制", selection: $selectedGamesToWin) {
                        Text("三局两胜").tag(2)
                        Text("一局决胜").tag(1)
                    }
                    .pickerStyle(.segmented)

                    Picker("首局先发球", selection: $selectedInitialServer) {
                        Text(draftTeamNames.name(for: .home)).tag(MatchSide.home)
                        Text(draftTeamNames.name(for: .away)).tag(MatchSide.away)
                    }
                    .pickerStyle(.segmented)
                }

                if viewModel.presentation.canAdjustDoublesFormation,
                   let service = viewModel.snapshot.service {
                    Section("双打本局初始右发球区球员（0:0 开球前可调）") {
                        doublesFormationRow(
                            title: draftTeamNames.name(for: .home),
                            currentSlot: service.homeFormation.rightCourtSlot,
                            side: .home
                        )
                        doublesFormationRow(
                            title: draftTeamNames.name(for: .away),
                            currentSlot: service.awayFormation.rightCourtSlot,
                            side: .away
                        )
                    }
                }

                Section("当前局与整场操作") {
                    if let nextGameTitle = viewModel.presentation.nextGameButtonTitle {
                        Button(nextGameTitle) {
                            saveTeamNames()
                            deferredPostDismissAction = { [weak viewModel] in
                                viewModel?.requestStartNextGame()
                            }
                            dismiss()
                        }
                    }

                    if viewModel.presentation.canFinishMatchManually {
                        Button("提前结束本场记分") {
                            saveTeamNames()
                            deferredPostDismissAction = { [weak viewModel] in
                                viewModel?.requestFinishMatch()
                            }
                            dismiss()
                        }
                        .foregroundStyle(Brand.statusWarning)
                    }

                    Button("重置并新开一场", role: .destructive) {
                        saveTeamNames()
                        let configToApply = draftConfiguration != viewModel.configuration ? draftConfiguration : nil
                        deferredPostDismissAction = { [weak viewModel] in
                            viewModel?.requestStartNewMatch(with: configToApply)
                        }
                        dismiss()
                    }
                }

                Section {
                    Label("本地记分离线可用，每次加分与撤销实时写入录像时间轴事件通道。", systemImage: "checkmark.shield")
                        .font(.footnote)
                        .foregroundStyle(Brand.textSecondary)
                }
            }
            .navigationTitle("羽毛球记分设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        saveTeamNames()
                        let targetConfig = draftConfiguration
                        if targetConfig != viewModel.configuration {
                            deferredPostDismissAction = { [weak viewModel] in
                                viewModel?.applyConfiguration(targetConfig)
                            }
                        }
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
            .onDisappear {
                let action = deferredPostDismissAction
                deferredPostDismissAction = nil
                action?()
            }
        }
    }

    private func doublesFormationRow(
        title: String,
        currentSlot: BadmintonPlayerSlot,
        side: MatchSide
    ) -> some View {
        HStack {
            Text("\(title)右发球区")
            Spacer()
            Button(currentSlot == .first ? "1号球员（点按切2号）" : "2号球员（点按切1号）") {
                viewModel.setDoublesRightCourtPlayer(currentSlot.partner, for: side)
            }
            .frame(minHeight: 44)
        }
    }

    private func saveTeamNames() {
        viewModel.teamNames = RecordScoreTeamNames(home: homeNameText, away: awayNameText)
    }
}
