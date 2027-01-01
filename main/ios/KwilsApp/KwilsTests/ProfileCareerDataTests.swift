import XCTest
@testable import Kwils

final class ProfileCareerDataTests: XCTestCase {

    func testTrainingSummaryUsesLocalCalendarWeekAndMonthAcrossNewYear() throws {
        var calendar = makeShanghaiCalendar()
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        let now = makeDate(2027, 1, 2, 12, 0, 0, calendar: calendar)

        func recording(_ date: Date, duration: TimeInterval, won: Bool) throws -> ProfileCareerSessionInput {
            let id = UUID()
            let analysis = try makeCompletedBO1MatchAnalysis(
                sessionID: id, preset: .points11, discipline: .singles,
                homePoints: won ? 11 : 8, awayPoints: won ? 8 : 11
            )
            return .init(id: id, title: "比赛录像", recordedAt: date, duration: duration, analysis: analysis)
        }

        let sessions = try [
            recording(makeDate(2026, 12, 27, 23, 59, 59, calendar: calendar), duration: 900, won: false),
            recording(makeDate(2026, 12, 28, 0, 0, 0, calendar: calendar), duration: 120, won: true),
            recording(makeDate(2026, 12, 31, 23, 59, 59, calendar: calendar), duration: 240, won: false),
            recording(makeDate(2027, 1, 1, 0, 0, 0, calendar: calendar), duration: 480, won: true),
            recording(now.addingTimeInterval(1), duration: 960, won: false)
        ]
        let snapshot = ProfileCareerAggregator.aggregate(sessions: sessions, referenceDate: now, calendar: calendar)
        let summary = ProfileTrainingSummary.aggregate(
            sessions: snapshot.completedTrainingSessions, referenceDate: now, calendar: calendar
        )

        XCTAssertEqual(summary.week.matchCount, 3)
        XCTAssertEqual(summary.week.wins, 2)
        XCTAssertEqual(summary.week.losses, 1)
        XCTAssertEqual(summary.week.knownDuration, 840)
        XCTAssertEqual(summary.month.matchCount, 1)
        XCTAssertEqual(summary.month.wins, 1)
        XCTAssertEqual(summary.month.losses, 0)
        XCTAssertEqual(summary.month.knownDuration, 480)
        XCTAssertEqual(
            TodayTrainingSummaryState(
                sessions: snapshot.completedTrainingSessions, referenceDate: now, calendar: calendar
            ),
            .completed(summary.week)
        )

        let nextWeekStart = makeDate(2027, 1, 4, 0, 0, 0, calendar: calendar)
        let nextWeek = ProfileTrainingSummary.aggregate(
            sessions: snapshot.completedTrainingSessions,
            referenceDate: nextWeekStart,
            calendar: calendar
        )
        XCTAssertEqual(nextWeek.week, ProfileTrainingPeriod())
        XCTAssertEqual(nextWeek.month.matchCount, 2)
        XCTAssertEqual(
            TodayTrainingSummaryState(
                sessions: snapshot.completedTrainingSessions, referenceDate: nextWeekStart, calendar: calendar
            ),
            .empty
        )
    }

    func testTodayTrainingSummaryDistinguishesLoadingFromNoLocalMatches() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        XCTAssertEqual(TodayTrainingSummaryState(sessions: nil, referenceDate: now), .loading)
        XCTAssertEqual(TodayTrainingSummaryState(sessions: [], referenceDate: now), .empty)
    }

    func testTrainingSummaryExcludesUnscoredRecordingsAndKeepsUnknownCompletionFields() throws {
        let calendar = makeShanghaiCalendar()
        let now = makeDate(2027, 1, 2, 12, 0, 0, calendar: calendar)
        let unscored = ProfileCareerSessionInput(id: UUID(), title: "未记分", recordedAt: now, duration: 900)
        let corrupt = ProfileCareerSessionInput(
            id: UUID(), title: "记分无法读取", recordedAt: now, duration: 600,
            analysisCorrupted: true, legacyScoreline: "11-8"
        )
        let emptySnapshot = ProfileCareerAggregator.aggregate(
            sessions: [unscored, corrupt], referenceDate: now, calendar: calendar
        )
        XCTAssertEqual(
            ProfileTrainingSummary.aggregate(sessions: [], referenceDate: now, calendar: calendar),
            ProfileTrainingSummary()
        )
        XCTAssertTrue(emptySnapshot.completedTrainingSessions.isEmpty)

        let id = UUID()
        var engine = BWFScoreEngine(
            configuration: .init(discipline: .singles, scoringPreset: .points11, gamesToWin: 1, initialServer: .home)
        )
        try engine.startMatch()
        let mutation = try engine.recordPoint(for: .home, at: SessionTimelineTimestamp(seconds: 5))
        let point = mutation.makeSessionEvent(sessionId: id, source: .scorekeeper)
        var metadata = point.metadata
        metadata[BWFScoreEventMetadataKey.manuallyCompleted] = "true"
        let earlyFinish = SessionEvent(
            sessionId: point.sessionId, eventId: point.eventId, timestamp: point.timestamp,
            type: point.type, source: point.source, confidence: point.confidence, metadata: metadata
        )
        let manual = ProfileCareerSessionInput(
            id: id, title: "提前完赛", recordedAt: now, duration: 0,
            analysis: makeAnalysis(sessionID: id, events: [earlyFinish], scoreline: "1-0", rallyCount: nil)
        )
        let snapshot = ProfileCareerAggregator.aggregate(
            sessions: [unscored, corrupt, manual], referenceDate: now, calendar: calendar
        )
        let summary = ProfileTrainingSummary.aggregate(
            sessions: snapshot.completedTrainingSessions, referenceDate: now, calendar: calendar
        )
        XCTAssertEqual(summary.month.matchCount, 1)
        XCTAssertEqual(summary.month.wins, 0)
        XCTAssertEqual(summary.month.losses, 0)
        XCTAssertEqual(summary.month.unknownResults, 1)
        XCTAssertEqual(summary.month.knownDuration, 0)
        XCTAssertTrue(summary.month.hasUnknownDuration)
        XCTAssertEqual(
            TodayTrainingSummaryState(
                sessions: emptySnapshot.completedTrainingSessions, referenceDate: now, calendar: calendar
            ),
            .empty
        )
        guard case .completed(let week) = TodayTrainingSummaryState(
            sessions: snapshot.completedTrainingSessions, referenceDate: now, calendar: calendar
        ) else {
            return XCTFail("已完赛但资料不完整的记录仍应出现在本周汇总")
        }
        XCTAssertEqual(week.matchCount, 1)
        XCTAssertEqual(week.durationText, "录像时长未知")
        XCTAssertEqual(week.resultText, "胜负未知")
    }

    // MARK: - 1. 空状态与不可得 AI 指标诚实披露

    func testEmptySessionsProduceHonestEmptyStateAndBetaUnavailableMetrics() {
        let calendar = makeShanghaiCalendar()
        let now = makeDate(2026, 12, 29, 15, 0, 0, calendar: calendar)

        let snapshot = ProfileCareerAggregator.aggregate(
            sessions: [],
            referenceDate: now,
            calendar: calendar
        )

        XCTAssertTrue(snapshot.isEmpty)
        for range in SportsAnalyticsRange.allCases {
            let summary = snapshot.summary(for: range)
            XCTAssertTrue(summary.isEmpty)
            XCTAssertEqual(summary.sessionCount, 0)
            XCTAssertEqual(summary.scoredSessionCount, 0)
            XCTAssertEqual(summary.wins, 0)
            XCTAssertEqual(summary.losses, 0)
            XCTAssertEqual(summary.unfinishedMatchCount, 0)
            XCTAssertNil(summary.winRate)
            XCTAssertEqual(summary.winRatePercentageText, "暂无")
            XCTAssertEqual(summary.gamesWon, 0)
            XCTAssertEqual(summary.gamesLost, 0)
            XCTAssertEqual(summary.gamesRecordText, "暂无")
            XCTAssertEqual(summary.totalRallies, 0)
            XCTAssertEqual(summary.sessionsWithRallyDataCount, 0)
            XCTAssertEqual(summary.totalRalliesText, "暂无")
            XCTAssertEqual(summary.totalDuration, 0)
            XCTAssertEqual(summary.activeDaysCount, 0)

            XCTAssertFalse(summary.smashCountMetric.isVerified)
            XCTAssertEqual(summary.smashCountMetric.displayValueText, "暂无")
            XCTAssertEqual(summary.smashCountMetric.badgeText, "测试版 · 暂无")

            XCTAssertFalse(summary.movementDistanceMetric.isVerified)
            XCTAssertEqual(summary.movementDistanceMetric.displayValueText, "暂无")
            XCTAssertEqual(summary.movementDistanceMetric.badgeText, "测试版 · 暂无")
        }
    }

    // MARK: - 2. 真实 BWF 完赛记分聚合（单打/双打、胜负、局分、总回合、视角切换）

    func testCompletedMatchesAggregateWinsLossesGamesRalliesAndDuration() throws {
        let calendar = makeShanghaiCalendar()
        let now = makeDate(2026, 12, 29, 20, 0, 0, calendar: calendar)

        // 第 1 场：21 分制三局两胜单打，我方 2-1 获胜（21-17, 18-21, 21-19 -> 38 + 39 + 40 = 117 回合）
        let session1ID = UUID()
        let match1Analysis = try makeCompletedBO3MatchAnalysis(
            sessionID: session1ID,
            preset: .points21,
            discipline: .singles,
            gameScores: [(21, 17), (18, 21), (21, 19)]
        )
        let input1 = ProfileCareerSessionInput(
            id: session1ID,
            sessionID: session1ID,
            title: "周日单打对抗",
            courtName: "羽羽中心 1号场",
            recordedAt: makeDate(2026, 12, 27, 19, 30, 0, calendar: calendar),
            duration: 3240,
            analysis: match1Analysis
        )

        // 第 2 场：15 分制一局决胜双打，我方 0-1 告负（13-15 -> 28 回合）
        let session2ID = UUID()
        let match2Analysis = try makeCompletedBO1MatchAnalysis(
            sessionID: session2ID,
            preset: .points15,
            discipline: .doubles,
            homePoints: 13,
            awayPoints: 15
        )
        let input2 = ProfileCareerSessionInput(
            id: session2ID,
            sessionID: session2ID,
            title: "周二双打约球",
            courtName: "市体育馆 3号场",
            recordedAt: makeDate(2026, 12, 28, 20, 15, 0, calendar: calendar),
            duration: 1320,
            analysis: match2Analysis
        )

        // 第 3 场：11 分制三局两胜，我方 2-0 获胜（11-7, 11-9 -> 18 + 20 = 38 回合）
        let session3ID = UUID()
        let match3Analysis = try makeCompletedBO3MatchAnalysis(
            sessionID: session3ID,
            preset: .points11,
            discipline: .singles,
            gameScores: [(11, 7), (11, 9)]
        )
        let input3 = ProfileCareerSessionInput(
            id: session3ID,
            sessionID: session3ID,
            title: "今晚速战",
            courtName: "羽羽中心 2号场",
            recordedAt: makeDate(2026, 12, 29, 18, 45, 0, calendar: calendar),
            duration: 1500,
            analysis: match3Analysis
        )

        let homeSnapshot = ProfileCareerAggregator.aggregate(
            sessions: [input1, input2, input3],
            referenceDate: now,
            calendar: calendar,
            perspectiveSide: .home
        )

        let summary = homeSnapshot.sevenDays
        XCTAssertEqual(summary.sessionCount, 3)
        XCTAssertEqual(summary.scoredSessionCount, 3)
        XCTAssertEqual(summary.wins, 2)
        XCTAssertEqual(summary.losses, 1)
        XCTAssertEqual(summary.unfinishedMatchCount, 0)
        let winRate = try XCTUnwrap(summary.winRate)
        XCTAssertEqual(winRate, 2.0 / 3.0, accuracy: 0.0001)
        XCTAssertEqual(summary.winRatePercentageText, "67%")
        XCTAssertEqual(summary.matchRecordDetailText, "2 胜 1 负")
        XCTAssertEqual(summary.gamesWon, 4)
        XCTAssertEqual(summary.gamesLost, 2)
        XCTAssertEqual(summary.gamesRecordText, "4 胜 2 负")
        XCTAssertEqual(summary.totalRallies, 183)
        XCTAssertEqual(summary.totalRalliesText, "183")
        XCTAssertEqual(summary.totalDuration, 6060, accuracy: 0.001)
        XCTAssertEqual(summary.activeDaysCount, 3)

        // 切换为客方视角时，胜负与局分完全对称翻转
        let awaySnapshot = ProfileCareerAggregator.aggregate(
            sessions: [input1, input2, input3],
            referenceDate: now,
            calendar: calendar,
            perspectiveSide: .away
        )
        XCTAssertEqual(awaySnapshot.sevenDays.wins, 1)
        XCTAssertEqual(awaySnapshot.sevenDays.losses, 2)
        XCTAssertEqual(awaySnapshot.sevenDays.gamesWon, 2)
        XCTAssertEqual(awaySnapshot.sevenDays.gamesLost, 4)
        XCTAssertEqual(awaySnapshot.sevenDays.winRatePercentageText, "33%")
    }

    // MARK: - 3. 撤销分边界（撤销赛胜分回未完赛、撤销全部误触回未记分、跨局撤销）

    func testUndoingMatchWinningPointRevertsSessionFromWinToUnfinishedAndCleansScoreline() throws {
        let sessionID = UUID()
        var engine = BWFScoreEngine(
            configuration: BWFMatchConfiguration(
                discipline: .singles,
                scoringPreset: .points11,
                gamesToWin: 1,
                initialServer: .home
            )
        )
        try engine.startMatch()

        var events: [SessionEvent] = []
        var elapsed: TimeInterval = 5

        // 先打到 10-8
        try awardInterleavedPoints(
            engine: &engine,
            sessionID: sessionID,
            homeTarget: 10,
            awayTarget: 8,
            events: &events,
            elapsed: &elapsed
        )
        // 误触第 11 分完赛（11-8 match_completed）
        let winningMutation = try engine.recordPoint(
            for: .home,
            at: SessionTimelineTimestamp(seconds: elapsed)
        )
        events.append(winningMutation.makeSessionEvent(sessionId: sessionID, source: .scorekeeper))
        elapsed += 3
        XCTAssertEqual(engine.snapshot.matchWinner, .home)

        // 立即撤销该赛胜分（回到 10-8 in_progress）
        let undoMutation = try engine.undoLastPoint(
            at: SessionTimelineTimestamp(seconds: elapsed)
        )
        events.append(undoMutation.makeSessionEvent(sessionId: sessionID, source: .scorekeeper))

        // 故意在 summary.scoreline 放入未刷新的旧值 "11-8"，验证聚合器按撤销后真实事件重建为 "10-8"
        let analysis = makeAnalysis(
            sessionID: sessionID,
            events: events,
            scoreline: "11-8",
            rallyCount: nil
        )
        let input = ProfileCareerSessionInput(
            id: sessionID,
            sessionID: sessionID,
            title: "撤销赛点测试",
            recordedAt: Date(timeIntervalSince1970: 1_767_000_000),
            duration: 600,
            analysis: analysis,
            legacyScoreline: "11-8"
        )
        let record = ProfileCareerAggregator.evaluateSession(input)

        XCTAssertEqual(record.wins, 0)
        XCTAssertEqual(record.losses, 0)
        XCTAssertEqual(record.unfinishedMatches, 1)
        XCTAssertEqual(record.gamesWon, 0)
        XCTAssertEqual(record.gamesLost, 0)
        XCTAssertEqual(record.rallyCount, 18)
        XCTAssertEqual(record.outcome, .unfinished)
        XCTAssertEqual(record.scoreline, "10-8")
        let snapshot = ProfileCareerAggregator.aggregate(sessions: [input], referenceDate: input.recordedAt)
        let training = ProfileTrainingSummary.aggregate(
            sessions: snapshot.completedTrainingSessions, referenceDate: input.recordedAt
        )
        XCTAssertEqual(training.week, ProfileTrainingPeriod())
        XCTAssertEqual(training.month, ProfileTrainingPeriod())
    }

    func testUndoingAllScoredPointsReturnsToHonestUnscoredSession() throws {
        let sessionID = UUID()
        var engine = BWFScoreEngine(
            configuration: BWFMatchConfiguration(
                discipline: .singles,
                scoringPreset: .points21,
                gamesToWin: 2,
                initialServer: .home
            )
        )
        try engine.startMatch()

        let point = try engine.recordPoint(
            for: .home,
            at: SessionTimelineTimestamp(seconds: 10)
        )
        let undo = try engine.undoLastPoint(
            at: SessionTimelineTimestamp(seconds: 12)
        )
        let events = [
            point.makeSessionEvent(sessionId: sessionID, source: .scorekeeper),
            undo.makeSessionEvent(sessionId: sessionID, source: .scorekeeper)
        ]

        let analysis = makeAnalysis(
            sessionID: sessionID,
            events: events,
            scoreline: "1-0",
            rallyCount: nil
        )
        let record = ProfileCareerAggregator.evaluateSession(
            ProfileCareerSessionInput(
                id: sessionID,
                sessionID: sessionID,
                title: "开场误触即撤销",
                recordedAt: Date(timeIntervalSince1970: 1_767_000_100),
                duration: 480,
                analysis: analysis,
                legacyScoreline: "待复盘"
            )
        )

        XCTAssertEqual(record.outcome, .unscored)
        XCTAssertEqual(record.wins, 0)
        XCTAssertEqual(record.losses, 0)
        XCTAssertEqual(record.unfinishedMatches, 0)
        XCTAssertNil(record.rallyCount)
        XCTAssertNil(record.scoreline)
    }

    func testCrossGameUndoCollapsesNextGameStartMarkerAndRevertsWonGame() throws {
        let sessionID = UUID()
        var engine = BWFScoreEngine(
            configuration: BWFMatchConfiguration(
                discipline: .singles,
                scoringPreset: .points11,
                gamesToWin: 2,
                initialServer: .home
            )
        )
        try engine.startMatch()

        var events: [SessionEvent] = []
        var elapsed: TimeInterval = 4
        try awardInterleavedPoints(
            engine: &engine,
            sessionID: sessionID,
            homeTarget: 11,
            awayTarget: 8,
            events: &events,
            elapsed: &elapsed
        )
        let nextGameMutation = try engine.startNextGame(
            at: SessionTimelineTimestamp(seconds: elapsed)
        )
        events.append(nextGameMutation.makeSessionEvent(sessionId: sessionID, source: .scorekeeper))
        elapsed += 2

        // 跨局撤销回到第 1 局 10-8
        let undoMutation = try engine.undoLastPoint(
            at: SessionTimelineTimestamp(seconds: elapsed)
        )
        events.append(undoMutation.makeSessionEvent(sessionId: sessionID, source: .scorekeeper))

        let record = ProfileCareerAggregator.evaluateSession(
            ProfileCareerSessionInput(
                id: sessionID,
                sessionID: sessionID,
                title: "跨局撤销测试",
                recordedAt: Date(timeIntervalSince1970: 1_767_000_200),
                duration: 900,
                analysis: makeAnalysis(sessionID: sessionID, events: events, scoreline: nil, rallyCount: nil)
            )
        )

        XCTAssertEqual(record.gamesWon, 0)
        XCTAssertEqual(record.gamesLost, 0)
        XCTAssertEqual(record.unfinishedMatches, 1)
        XCTAssertEqual(record.rallyCount, 18)
        XCTAssertEqual(record.scoreline, "10-8")
    }

    // MARK: - 4. 未完赛边界与同场重开多比赛段

    func testUnfinishedMatchesDoNotCountTowardWinRateButKeepCompletedGamesAndRallies() throws {
        let calendar = makeShanghaiCalendar()
        let now = makeDate(2026, 12, 29, 21, 0, 0, calendar: calendar)

        // 未完赛 A：三局两胜制，第 1 局 21-16 拿下，第 2 局打到 9-12 时间到停录
        let unfinishedID = UUID()
        var engine = BWFScoreEngine(
            configuration: BWFMatchConfiguration(
                discipline: .doubles,
                scoringPreset: .points21,
                gamesToWin: 2,
                initialServer: .home
            )
        )
        try engine.startMatch()
        var events: [SessionEvent] = []
        var elapsed: TimeInterval = 5
        try awardInterleavedPoints(
            engine: &engine,
            sessionID: unfinishedID,
            homeTarget: 21,
            awayTarget: 16,
            events: &events,
            elapsed: &elapsed
        )
        let g2Start = try engine.startNextGame(at: SessionTimelineTimestamp(seconds: elapsed))
        events.append(g2Start.makeSessionEvent(sessionId: unfinishedID, source: .scorekeeper))
        elapsed += 3
        try awardInterleavedPoints(
            engine: &engine,
            sessionID: unfinishedID,
            homeTarget: 9,
            awayTarget: 12,
            events: &events,
            elapsed: &elapsed
        )

        let unfinishedInput = ProfileCareerSessionInput(
            id: unfinishedID,
            sessionID: unfinishedID,
            title: "场地到点未打完",
            recordedAt: makeDate(2026, 12, 28, 21, 0, 0, calendar: calendar),
            duration: 2100,
            analysis: makeAnalysis(sessionID: unfinishedID, events: events, scoreline: "21-16, 9-12", rallyCount: nil)
        )

        let onlyUnfinished = ProfileCareerAggregator.aggregate(
            sessions: [unfinishedInput],
            referenceDate: now,
            calendar: calendar
        ).sevenDays

        XCTAssertEqual(onlyUnfinished.sessionCount, 1)
        XCTAssertEqual(onlyUnfinished.wins, 0)
        XCTAssertEqual(onlyUnfinished.losses, 0)
        XCTAssertEqual(onlyUnfinished.unfinishedMatchCount, 1)
        XCTAssertNil(onlyUnfinished.winRate)
        XCTAssertEqual(onlyUnfinished.winRatePercentageText, "暂无")
        XCTAssertEqual(onlyUnfinished.matchRecordDetailText, "1 场未完赛（不计入胜率）")
        XCTAssertEqual(onlyUnfinished.gamesWon, 1)
        XCTAssertEqual(onlyUnfinished.gamesLost, 0)
        XCTAssertEqual(onlyUnfinished.totalRallies, 58)

        // 再加入 1 场已完赛胜利后，胜率分母仅含已完赛的 1 场（100%），同时保留未完赛提示
        let completedID = UUID()
        let completedInput = ProfileCareerSessionInput(
            id: completedID,
            sessionID: completedID,
            title: "完赛单打",
            recordedAt: makeDate(2026, 12, 29, 19, 0, 0, calendar: calendar),
            duration: 1200,
            analysis: try makeCompletedBO1MatchAnalysis(
                sessionID: completedID,
                preset: .points21,
                discipline: .singles,
                homePoints: 21,
                awayPoints: 18
            )
        )

        let combined = ProfileCareerAggregator.aggregate(
            sessions: [unfinishedInput, completedInput],
            referenceDate: now,
            calendar: calendar
        ).sevenDays

        XCTAssertEqual(combined.sessionCount, 2)
        XCTAssertEqual(combined.wins, 1)
        XCTAssertEqual(combined.losses, 0)
        XCTAssertEqual(combined.unfinishedMatchCount, 1)
        let resolvedRate = try XCTUnwrap(combined.winRate)
        XCTAssertEqual(resolvedRate, 1.0, accuracy: 0.0001)
        XCTAssertEqual(combined.winRatePercentageText, "100%")
        XCTAssertEqual(combined.matchRecordDetailText, "1 胜 0 负 · 1 场未完赛")
        XCTAssertEqual(combined.gamesWon, 2)
        XCTAssertEqual(combined.gamesLost, 0)
        XCTAssertEqual(combined.totalRallies, 97)
    }

    func testMultiMatchRestartWithinSingleRecordingSessionAggregatesEveryMatchSegment() throws {
        let sessionID = UUID()
        var events: [SessionEvent] = []
        var elapsed: TimeInterval = 3

        // 同场第 1 局比赛：11-6 我方完赛获胜
        var match1 = BWFScoreEngine(
            configuration: BWFMatchConfiguration(discipline: .singles, scoringPreset: .points11, gamesToWin: 1)
        )
        try match1.startMatch()
        try awardInterleavedPoints(
            engine: &match1,
            sessionID: sessionID,
            homeTarget: 11,
            awayTarget: 6,
            events: &events,
            elapsed: &elapsed
        )

        // 同场重开第 2 局比赛：模拟 RecordScoreViewModel.resetToFreshMatch 发出 gameStarted(1)
        var match2 = BWFScoreEngine(
            configuration: BWFMatchConfiguration(discipline: .singles, scoringPreset: .points11, gamesToWin: 1)
        )
        try match2.startMatch()
        let restartMutation = BWFScoreMutation(
            eventId: UUID(),
            timestamp: SessionTimelineTimestamp(seconds: elapsed),
            action: .gameStarted(gameNumber: 1),
            snapshot: match2.snapshot,
            sessionEvent: nil
        )
        events.append(restartMutation.makeSessionEvent(sessionId: sessionID, source: .scorekeeper))
        elapsed += 2
        try awardInterleavedPoints(
            engine: &match2,
            sessionID: sessionID,
            homeTarget: 8,
            awayTarget: 11,
            events: &events,
            elapsed: &elapsed
        )

        let record = ProfileCareerAggregator.evaluateSession(
            ProfileCareerSessionInput(
                id: sessionID,
                sessionID: sessionID,
                title: "连续两场不关相机",
                recordedAt: Date(timeIntervalSince1970: 1_767_001_000),
                duration: 2400,
                analysis: makeAnalysis(sessionID: sessionID, events: events, scoreline: nil, rallyCount: nil)
            )
        )

        XCTAssertEqual(record.wins, 1)
        XCTAssertEqual(record.losses, 1)
        XCTAssertEqual(record.unfinishedMatches, 0)
        XCTAssertEqual(record.gamesWon, 1)
        XCTAssertEqual(record.gamesLost, 1)
        XCTAssertEqual(record.rallyCount, 36)
        XCTAssertEqual(record.outcome, .mixed(wins: 1, losses: 1, unfinished: 0))
        XCTAssertEqual(record.scoreline, "11-6 / 8-11")
        let training = ProfileTrainingSummary.aggregate(sessions: [record], referenceDate: record.recordedAt)
        XCTAssertEqual(training.week.matchCount, 2)
        XCTAssertEqual(training.week.wins, 1)
        XCTAssertEqual(training.week.losses, 1)
        XCTAssertEqual(training.week.knownDuration, 2400)
    }

    // MARK: - 5. 跨天零点切分与 7 / 30 / 90 天及全部窗口边界守恒

    func testCrossDayMidnightSplitAnd7And30And90DayWindowBoundaries() throws {
        let calendar = makeShanghaiCalendar()
        let referenceDate = makeDate(2026, 12, 29, 14, 30, 0, calendar: calendar)

        // 构造精确压在各自然日零点前后的真实场次：
        // S1: 12/29 00:00:02（今日零点刚过 2 秒 -> 属于 12/29 桶）
        // S2: 12/28 23:59:58（昨晚零点前 2 秒 -> 属于 12/28 桶，与 S1 仅隔 4 秒但跨天分桶）
        // S3: 12/23 00:00:00（7 天窗口起点边界，含）
        // S4: 12/22 23:59:59（7 天窗口外 1 秒 -> 不进 7d，进 30d）
        // S5: 11/30 00:00:00（30 天窗口起点边界，含）
        // S6: 11/29 23:59:59（30 天窗口外 1 秒 -> 不进 30d，进 90d）
        // S7: 10/01 00:00:00（90 天窗口起点边界，含）
        // S8: 09/30 23:59:59（90 天窗口外 1 秒 -> 不进 90d，进 all）
        let timestamps: [(String, Date, TimeInterval)] = [
            ("S1-today-after-midnight", makeDate(2026, 12, 29, 0, 0, 2, calendar: calendar), 600),
            ("S2-yesterday-before-midnight", makeDate(2026, 12, 28, 23, 59, 58, calendar: calendar), 720),
            ("S3-7d-start-inclusive", makeDate(2026, 12, 23, 0, 0, 0, calendar: calendar), 900),
            ("S4-before-7d", makeDate(2026, 12, 22, 23, 59, 59, calendar: calendar), 1000),
            ("S5-30d-start-inclusive", makeDate(2026, 11, 30, 0, 0, 0, calendar: calendar), 1100),
            ("S6-before-30d", makeDate(2026, 11, 29, 23, 59, 59, calendar: calendar), 1200),
            ("S7-90d-start-inclusive", makeDate(2026, 10, 1, 0, 0, 0, calendar: calendar), 1300),
            ("S8-before-90d", makeDate(2026, 9, 30, 23, 59, 59, calendar: calendar), 1400)
        ]

        let inputs: [ProfileCareerSessionInput] = try timestamps.map { label, date, duration in
            let id = UUID()
            return ProfileCareerSessionInput(
                id: id,
                sessionID: id,
                title: label,
                recordedAt: date,
                duration: duration,
                analysis: try makeCompletedBO1MatchAnalysis(
                    sessionID: id,
                    preset: .points11,
                    discipline: .singles,
                    homePoints: 11,
                    awayPoints: 9
                )
            )
        }

        let snapshot = ProfileCareerAggregator.aggregate(
            sessions: inputs,
            referenceDate: referenceDate,
            calendar: calendar
        )

        // 7 天窗口：包含 S1, S2, S3 共 3 场
        XCTAssertEqual(snapshot.sevenDays.sessionCount, 3)
        XCTAssertEqual(snapshot.sevenDays.dailyBuckets.count, 7)
        XCTAssertEqual(snapshot.sevenDays.chartBuckets.count, 7)
        XCTAssertEqual(snapshot.sevenDays.dailyBuckets.first?.id, "2026-12-23")
        XCTAssertEqual(snapshot.sevenDays.dailyBuckets.first?.sessionCount, 1)
        XCTAssertEqual(snapshot.sevenDays.dailyBuckets[5].id, "2026-12-28")
        XCTAssertEqual(snapshot.sevenDays.dailyBuckets[5].sessionCount, 1)
        XCTAssertEqual(snapshot.sevenDays.dailyBuckets[6].id, "2026-12-29")
        XCTAssertEqual(snapshot.sevenDays.dailyBuckets[6].sessionCount, 1)

        // 30 天窗口：包含 S1..S5 共 5 场
        XCTAssertEqual(snapshot.thirtyDays.sessionCount, 5)
        XCTAssertEqual(snapshot.thirtyDays.dailyBuckets.count, 30)
        XCTAssertEqual(snapshot.thirtyDays.chartBuckets.count, 6)
        XCTAssertEqual(snapshot.thirtyDays.dailyBuckets.first?.id, "2026-11-30")
        XCTAssertEqual(snapshot.thirtyDays.dailyBuckets.first?.sessionCount, 1)

        // 90 天窗口：包含 S1..S7 共 7 场
        XCTAssertEqual(snapshot.ninetyDays.sessionCount, 7)
        XCTAssertEqual(snapshot.ninetyDays.dailyBuckets.count, 90)
        XCTAssertEqual(snapshot.ninetyDays.chartBuckets.count, 9)
        XCTAssertEqual(snapshot.ninetyDays.dailyBuckets.first?.id, "2026-10-01")
        XCTAssertEqual(snapshot.ninetyDays.dailyBuckets.first?.sessionCount, 1)

        // 全部窗口：包含 S1..S8 共 8 场（横跨 9/10/11/12 四个月）
        XCTAssertEqual(snapshot.allTime.sessionCount, 8)
        XCTAssertEqual(snapshot.allTime.chartBuckets.count, 4)

        // 校验所有窗口的桶总和守恒与 X 轴标签唯一性（防止 Swift Charts 同名分类堆叠）
        for range in SportsAnalyticsRange.allCases {
            let summary = snapshot.summary(for: range)
            let dailySessions = summary.dailyBuckets.reduce(0) { $0 + $1.sessionCount }
            let chartSessions = summary.chartBuckets.reduce(0) { $0 + $1.sessionCount }
            let dailyRallies = summary.dailyBuckets.reduce(0) { $0 + $1.rallyCount }
            let chartRallies = summary.chartBuckets.reduce(0) { $0 + $1.rallyCount }
            let chartDuration = summary.chartBuckets.reduce(0.0) { $0 + $1.totalDuration }

            XCTAssertEqual(dailySessions, summary.sessionCount)
            XCTAssertEqual(chartSessions, summary.sessionCount)
            XCTAssertEqual(dailyRallies, summary.totalRallies)
            XCTAssertEqual(chartRallies, summary.totalRallies)
            XCTAssertEqual(chartDuration, summary.totalDuration, accuracy: 0.001)

            let axisLabels = summary.chartBuckets.map(\.axisLabel)
            XCTAssertEqual(Set(axisLabels).count, axisLabels.count, "Range \(range.rawValue) has duplicate chart axis labels")
        }
    }

    // MARK: - 6. 本地数据源去重与过滤（排除 demo、派生高光切片与 seedDemo 预览占位）

    func testInputCollectorFiltersDemoDerivedHighlightsAndPreviewSeedsAndDeduplicatesBridgedAssets() {
        let now = Date(timeIntervalSince1970: 1_767_002_000)
        let realID = UUID()
        let realPath = "/tmp/kwils-career-test/Sessions/\(realID.uuidString)/exports/primary.mov"

        let realRecording = Recording(
            id: realID,
            title: "真实双打录像",
            courtName: "奥体羽毛球馆",
            duration: 1800,
            createdAt: now,
            tags: ["本地"],
            source: .camera,
            localURLString: realPath,
            isHighlight: false,
            aiStatus: "本地已保存",
            scoreline: "21-19",
            reviewNotes: ""
        )

        let demoRecording = Recording(
            id: UUID(),
            title: "演示录像",
            courtName: "演示球馆",
            duration: 900,
            createdAt: now,
            tags: ["演示"],
            source: .demo,
            localURLString: "/tmp/demo.mov",
            isHighlight: false,
            aiStatus: "",
            scoreline: "21-15",
            reviewNotes: ""
        )

        let derivedHighlightRecording = Recording(
            id: UUID(),
            title: "真实双打录像 AI 高光",
            courtName: "奥体羽毛球馆",
            duration: 28,
            createdAt: now,
            tags: ["AI高光"],
            source: .importVideo,
            localURLString: "/tmp/ai-highlight.mp4",
            isHighlight: true,
            aiStatus: "已导出",
            scoreline: "待复盘",
            reviewNotes: "",
            sourceHighlightClipID: UUID()
        )

        let communityPlaybackID = UUID()
        let bridgedAsset = RecordingAsset(
            id: realID,
            sessionID: nil,
            title: realRecording.title,
            courtName: realRecording.courtName,
            kind: .video,
            duration: 1800,
            resolution: .p1080,
            localPath: realPath,
            remoteID: nil,
            checksum: nil,
            byteSize: 1024,
            coverFrame: nil,
            derived: [
                DerivedMediaAsset(
                    id: communityPlaybackID,
                    parentAssetID: realID,
                    role: .communityPlayback,
                    kind: .video,
                    localPath: "/tmp/community-playback.mp4",
                    remotePath: nil,
                    byteSize: 512,
                    createdAt: now
                )
            ],
            markers: [],
            segments: [],
            highlights: [],
            motionReportJSON: nil,
            uploadState: .pending,
            aiState: nil,
            createdAt: now,
            updatedAt: now
        )

        let derivedCommunityAsset = RecordingAsset(
            id: communityPlaybackID,
            sessionID: nil,
            title: "真实双打录像 · Community",
            courtName: "奥体羽毛球馆",
            kind: .video,
            duration: 28,
            resolution: .p720,
            captureMode: .highlight,
            localPath: "/tmp/community-playback.mp4",
            remoteID: nil,
            checksum: nil,
            byteSize: 512,
            coverFrame: nil,
            derived: [],
            markers: [],
            segments: [],
            highlights: [],
            motionReportJSON: nil,
            uploadState: .pending,
            aiState: nil,
            createdAt: now,
            updatedAt: now
        )

        // 模拟 MediaStore.seedDemo() 无本地文件、无远端 ID、无 sessionID 的预览种子
        let unbackedPreviewSeedAsset = RecordingAsset(
            id: UUID(),
            sessionID: nil,
            title: "周三双打训练回放",
            courtName: "青岛羽羽中心 · 3号场",
            kind: .video,
            duration: 426,
            resolution: .p1080,
            localPath: nil,
            remoteID: nil,
            checksum: nil,
            byteSize: 380 * 1024 * 1024,
            coverFrame: 12,
            derived: [],
            markers: [],
            segments: [],
            highlights: [],
            motionReportJSON: nil,
            uploadState: .completed,
            aiState: .completed,
            createdAt: now,
            updatedAt: now
        )

        let candidates = ProfileCareerInputCollector.collectCandidates(
            recordings: [realRecording, demoRecording, derivedHighlightRecording],
            assets: [bridgedAsset, derivedCommunityAsset, unbackedPreviewSeedAsset]
        )

        XCTAssertEqual(candidates.count, 1)
        XCTAssertEqual(candidates.first?.id, realID)
        XCTAssertEqual(candidates.first?.duration, 1800)
    }

    // MARK: - 7. 磁盘 analysis.json 读取集成（正常 / 缺失 / 损坏三态）

    func testLocalLoaderReadsAnalysisJSONAndHandlesMissingAndCorruptedPayloadsHonestly() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-career-loader-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let calendar = makeShanghaiCalendar()
        let now = makeDate(2026, 12, 29, 22, 0, 0, calendar: calendar)

        // 会话 1：写入真实 analysis.json（11-8 完赛获胜）
        let scoredID = UUID()
        let scoredSessionDir = tempRoot.appendingPathComponent(scoredID.uuidString, isDirectory: true)
        let scoredMetadataDir = scoredSessionDir.appendingPathComponent("metadata", isDirectory: true)
        let scoredExportsDir = scoredSessionDir.appendingPathComponent("exports", isDirectory: true)
        try FileManager.default.createDirectory(at: scoredMetadataDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: scoredExportsDir, withIntermediateDirectories: true)

        let scoredAnalysis = try makeCompletedBO1MatchAnalysis(
            sessionID: scoredID,
            preset: .points11,
            discipline: .singles,
            homePoints: 11,
            awayPoints: 8
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let encodedData = try encoder.encode(scoredAnalysis)
        try encodedData.write(to: scoredMetadataDir.appendingPathComponent("analysis.json"))

        // 会话 2：无 analysis.json（自由练习录制）
        let freePracticeID = UUID()
        let freeVideoURL = tempRoot
            .appendingPathComponent(freePracticeID.uuidString, isDirectory: true)
            .appendingPathComponent("exports", isDirectory: true)
            .appendingPathComponent("primary.mov")

        // 会话 3：analysis.json 损坏
        let corruptedID = UUID()
        let corruptedMetadataDir = tempRoot
            .appendingPathComponent(corruptedID.uuidString, isDirectory: true)
            .appendingPathComponent("metadata", isDirectory: true)
        try FileManager.default.createDirectory(at: corruptedMetadataDir, withIntermediateDirectories: true)
        try Data("not-valid-json-payload".utf8).write(to: corruptedMetadataDir.appendingPathComponent("analysis.json"))

        let candidates = [
            ProfileCareerSessionCandidate(
                id: scoredID,
                sessionID: nil,
                assetID: scoredID,
                title: "记分比赛",
                courtName: "1号馆",
                recordedAt: makeDate(2026, 12, 29, 19, 0, 0, calendar: calendar),
                duration: 1200,
                localVideoURL: scoredExportsDir.appendingPathComponent("primary.mov"),
                legacyScoreline: "11-8"
            ),
            ProfileCareerSessionCandidate(
                id: freePracticeID,
                sessionID: freePracticeID,
                assetID: freePracticeID,
                title: "自由拉球",
                courtName: "2号馆",
                recordedAt: makeDate(2026, 12, 28, 18, 0, 0, calendar: calendar),
                duration: 1800,
                localVideoURL: freeVideoURL,
                legacyScoreline: "待复盘"
            ),
            ProfileCareerSessionCandidate(
                id: corruptedID,
                sessionID: corruptedID,
                assetID: corruptedID,
                title: "损坏文件会话",
                courtName: "3号馆",
                recordedAt: makeDate(2026, 12, 27, 18, 0, 0, calendar: calendar),
                duration: 900,
                localVideoURL: nil,
                legacyScoreline: "待复盘"
            )
        ]

        let reader = LocalSessionAnalysisReader(sessionsRootURL: tempRoot)
        let loader = ProfileCareerLocalLoader(analysisReader: reader)
        let snapshot = await loader.loadSnapshot(
            candidates: candidates,
            referenceDate: now,
            calendar: calendar
        )

        let summary = snapshot.sevenDays
        XCTAssertEqual(summary.sessionCount, 3)
        XCTAssertEqual(summary.scoredSessionCount, 1)
        XCTAssertEqual(summary.wins, 1)
        XCTAssertEqual(summary.losses, 0)
        XCTAssertEqual(summary.winRatePercentageText, "100%")
        XCTAssertEqual(summary.totalRallies, 19)
        XCTAssertEqual(summary.totalDuration, 3900, accuracy: 0.001)
        XCTAssertEqual(summary.corruptedAnalysisCount, 1)
        let training = ProfileTrainingSummary.aggregate(
            sessions: snapshot.completedTrainingSessions, referenceDate: now, calendar: calendar
        )
        XCTAssertEqual(training.month.matchCount, 1)
        XCTAssertEqual(training.month.wins, 1)
        XCTAssertEqual(training.month.knownDuration, 1200)
    }

    // MARK: - Private Test Builders (Zero Force Unwraps)

    private func makeShanghaiCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        if let tz = TimeZone(secondsFromGMT: 8 * 3600) {
            calendar.timeZone = tz
        }
        return calendar
    }

    private func makeDate(
        _ year: Int,
        _ month: Int,
        _ day: Int,
        _ hour: Int,
        _ minute: Int,
        _ second: Int,
        calendar: Calendar
    ) -> Date {
        let components = DateComponents(
            calendar: calendar,
            timeZone: calendar.timeZone,
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute,
            second: second
        )
        return calendar.date(from: components) ?? Date(timeIntervalSince1970: 0)
    }

    private func makeCompletedBO1MatchAnalysis(
        sessionID: UUID,
        preset: BWFScoringPreset,
        discipline: BadmintonDiscipline,
        homePoints: Int,
        awayPoints: Int
    ) throws -> SessionAnalysis {
        var engine = BWFScoreEngine(
            configuration: BWFMatchConfiguration(
                discipline: discipline,
                scoringPreset: preset,
                gamesToWin: 1,
                initialServer: .home
            )
        )
        try engine.startMatch()
        var events: [SessionEvent] = []
        var elapsed: TimeInterval = 5
        try awardInterleavedPoints(
            engine: &engine,
            sessionID: sessionID,
            homeTarget: homePoints,
            awayTarget: awayPoints,
            events: &events,
            elapsed: &elapsed
        )
        return makeAnalysis(
            sessionID: sessionID,
            events: events,
            scoreline: engine.snapshot.formattedScoreline,
            rallyCount: nil
        )
    }

    private func makeCompletedBO3MatchAnalysis(
        sessionID: UUID,
        preset: BWFScoringPreset,
        discipline: BadmintonDiscipline,
        gameScores: [(Int, Int)]
    ) throws -> SessionAnalysis {
        var engine = BWFScoreEngine(
            configuration: BWFMatchConfiguration(
                discipline: discipline,
                scoringPreset: preset,
                gamesToWin: 2,
                initialServer: .home
            )
        )
        try engine.startMatch()
        var events: [SessionEvent] = []
        var elapsed: TimeInterval = 5

        for (index, target) in gameScores.enumerated() {
            if index > 0 {
                let startNext = try engine.startNextGame(
                    at: SessionTimelineTimestamp(seconds: elapsed)
                )
                events.append(startNext.makeSessionEvent(sessionId: sessionID, source: .scorekeeper))
                elapsed += 3
            }
            try awardInterleavedPoints(
                engine: &engine,
                sessionID: sessionID,
                homeTarget: target.0,
                awayTarget: target.1,
                events: &events,
                elapsed: &elapsed
            )
        }

        return makeAnalysis(
            sessionID: sessionID,
            events: events,
            scoreline: engine.snapshot.formattedScoreline,
            rallyCount: nil
        )
    }

    /// 交替推进双方比分，防止领先方在对手得分前提前完局。
    private func awardInterleavedPoints(
        engine: inout BWFScoreEngine,
        sessionID: UUID,
        homeTarget: Int,
        awayTarget: Int,
        events: inout [SessionEvent],
        elapsed: inout TimeInterval
    ) throws {
        var homeRemaining = homeTarget
        var awayRemaining = awayTarget

        while homeRemaining > 0 || awayRemaining > 0 {
            if case .midGameInterval = engine.snapshot.phase {
                try engine.resumeFromInterval()
            }

            let currentScore = engine.snapshot.displayGameScore
            let pickHome: Bool
            if homeRemaining > 0 && awayRemaining > 0 {
                if currentScore.home <= currentScore.away {
                    pickHome = true
                } else {
                    pickHome = false
                }
            } else {
                pickHome = homeRemaining > 0
            }

            let side: MatchSide = pickHome ? .home : .away
            let mutation = try engine.recordPoint(
                for: side,
                at: SessionTimelineTimestamp(seconds: elapsed)
            )
            events.append(mutation.makeSessionEvent(sessionId: sessionID, source: .scorekeeper))
            elapsed += 4

            if pickHome {
                homeRemaining -= 1
            } else {
                awayRemaining -= 1
            }
        }
    }

    private func makeAnalysis(
        sessionID: UUID,
        events: [SessionEvent],
        scoreline: String?,
        rallyCount: Int?
    ) -> SessionAnalysis {
        let lastSeconds = events.last?.timestamp.seconds ?? 0
        return SessionAnalysis(
            sessionId: sessionID,
            analysisVersion: "m5-career-test-v1",
            modelVersions: [:],
            status: .completed,
            startedAt: nil,
            completedAt: Date(timeIntervalSince1970: 1_767_000_000),
            summary: SessionAnalysisSummary(
                rallyCount: rallyCount,
                highlightCount: 0,
                scoreline: scoreline,
                notes: []
            ),
            events: events,
            highlights: [],
            playerMetrics: [],
            quality: AnalysisQuality(
                analyzedDuration: SessionTimelineTimestamp(seconds: lastSeconds),
                coverage: nil,
                calibrationConfidence: nil,
                warnings: []
            )
        )
    }
}
