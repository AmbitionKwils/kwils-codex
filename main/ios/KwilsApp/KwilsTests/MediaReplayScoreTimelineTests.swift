import XCTest
@testable import Kwils

final class MediaReplayScoreTimelineTests: XCTestCase {

    // MARK: - Helpers

    private func makeAnalysis(
        sessionID: UUID = UUID(),
        events: [SessionEvent],
        scoreline: String? = nil
    ) -> SessionAnalysis {
        SessionAnalysis(
            sessionId: sessionID,
            analysisVersion: "3.0.0",
            modelVersions: [:],
            status: .completed,
            startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            completedAt: Date(timeIntervalSince1970: 1_700_001_200),
            summary: SessionAnalysisSummary(
                rallyCount: nil,
                highlightCount: 0,
                scoreline: scoreline,
                notes: []
            ),
            events: events,
            highlights: [],
            playerMetrics: [],
            quality: AnalysisQuality(
                analyzedDuration: SessionTimelineTimestamp(seconds: 1200),
                coverage: nil,
                calibrationConfidence: nil,
                warnings: []
            )
        )
    }

    private func makeAsset(
        id: UUID = UUID(),
        sessionID: UUID? = nil,
        duration: TimeInterval = 600,
        localPath: String? = nil
    ) -> RecordingAsset {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        return RecordingAsset(
            id: id,
            sessionID: sessionID,
            title: "羽毛球单打测试",
            courtName: "测试球馆 1 号场",
            kind: .video,
            duration: duration,
            resolution: .p1080,
            frameRate: 60,
            sessionState: .localSaved,
            cameraSlotIDs: nil,
            activeSlotID: nil,
            captureMode: .match,
            failureReason: nil,
            localPath: localPath,
            remoteID: nil,
            checksum: nil,
            byteSize: 0,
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
    }

    private func record(
        _ side: MatchSide,
        in engine: inout BWFScoreEngine,
        sessionID: UUID,
        at seconds: TimeInterval,
        into events: inout [SessionEvent]
    ) throws -> BWFScoreMutation {
        let mutation = try engine.recordPoint(
            for: side,
            at: SessionTimelineTimestamp(seconds: seconds),
            sessionId: sessionID
        )
        let event = try XCTUnwrap(mutation.sessionEvent)
        events.append(event)
        return mutation
    }

    private func makeTempDirectory(prefix: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    // MARK: - Pure Logic: Critical Points & Multi-Game Match

    func testThreeGameSinglesMatchExtractsCriticalPointsDeuceSuddenDeathCapAndWinningPoints() throws {
        let sessionID = UUID()
        var engine = BWFScoreEngine(configuration: BWFMatchConfiguration(
            discipline: .singles,
            scoringPreset: .points21,
            gamesToWin: 2,
            initialServer: .home
        ))
        var events: [SessionEvent] = []
        var clock: TimeInterval = 5

        // Game 1: alternating to 18-18, then Home wins 21-18
        for _ in 0..<18 {
            _ = try record(.home, in: &engine, sessionID: sessionID, at: clock, into: &events)
            clock += 5
            _ = try record(.away, in: &engine, sessionID: sessionID, at: clock, into: &events)
            clock += 5
        }
        _ = try record(.home, in: &engine, sessionID: sessionID, at: clock, into: &events); clock += 5 // 19-18
        let g1GamePoint = try record(.home, in: &engine, sessionID: sessionID, at: clock, into: &events); clock += 5 // 20-18
        let g1Win = try record(.home, in: &engine, sessionID: sessionID, at: clock, into: &events); clock += 15 // 21-18

        // Start Game 2
        let g2Start = try engine.startNextGame(at: SessionTimelineTimestamp(seconds: clock), sessionId: sessionID)
        events.append(try XCTUnwrap(g2Start.sessionEvent))
        clock += 10

        // Game 2: alternating to 19-19, Away reaches 19-20 (game point) and wins 19-21
        for _ in 0..<19 {
            _ = try record(.home, in: &engine, sessionID: sessionID, at: clock, into: &events); clock += 5
            _ = try record(.away, in: &engine, sessionID: sessionID, at: clock, into: &events); clock += 5
        }
        let g2AwayGamePoint = try record(.away, in: &engine, sessionID: sessionID, at: clock, into: &events); clock += 5 // 19-20
        let g2Win = try record(.away, in: &engine, sessionID: sessionID, at: clock, into: &events); clock += 15 // 19-21

        // Start Game 3 (deciding game)
        let g3Start = try engine.startNextGame(at: SessionTimelineTimestamp(seconds: clock), sessionId: sessionID)
        events.append(try XCTUnwrap(g3Start.sessionEvent))
        clock += 10

        // Game 3: alternating to 19-19
        for _ in 0..<19 {
            _ = try record(.home, in: &engine, sessionID: sessionID, at: clock, into: &events); clock += 5
            _ = try record(.away, in: &engine, sessionID: sessionID, at: clock, into: &events); clock += 5
        }
        let g3MatchPoint = try record(.home, in: &engine, sessionID: sessionID, at: clock, into: &events); clock += 5 // 20-19
        let g3Deuce = try record(.away, in: &engine, sessionID: sessionID, at: clock, into: &events); clock += 5 // 20-20

        // Climb to 29-29 sudden-death cap
        for _ in 0..<9 {
            _ = try record(.home, in: &engine, sessionID: sessionID, at: clock, into: &events); clock += 5
            _ = try record(.away, in: &engine, sessionID: sessionID, at: clock, into: &events); clock += 5
        }
        let g3SuddenDeathEventID = try XCTUnwrap(events.last?.eventId)
        let g3MatchWin = try record(.home, in: &engine, sessionID: sessionID, at: clock, into: &events) // 30-29

        let timeline = ReplayScoreTimelineBuilder.build(from: events)
        XCTAssertEqual(timeline.availableGames, [1, 2, 3])
        XCTAssertEqual(timeline.latestScoreSummary, "大局 2-1 · 第 3 局 30-29")

        let itemByID = Dictionary(uniqueKeysWithValues: timeline.items.map { ($0.id, $0) })

        // Game 1 20-18: Home game point (and 2nd consecutive point so NOT a 3-point run yet)
        let g1GPItem = try XCTUnwrap(itemByID[g1GamePoint.eventId])
        XCTAssertEqual(g1GPItem.score, BWFGameScore(home: 20, away: 18))
        XCTAssertTrue(g1GPItem.criticalTags.contains { $0.kind == .gamePoint && $0.label == "我方局点" })
        XCTAssertEqual(g1GPItem.serviceSummaryText, "我方发球 · 右区")

        // Game 1 21-18: Game winning point + 3-point scoring run
        let g1WinItem = try XCTUnwrap(itemByID[g1Win.eventId])
        XCTAssertTrue(g1WinItem.criticalTags.contains { $0.kind == .gameWinningPoint && $0.label == "局胜分" })
        XCTAssertTrue(g1WinItem.criticalTags.contains { $0.kind == .scoringRun && $0.label == "连得 3 分" })
        XCTAssertEqual(g1WinItem.gamesWon, BWFGameScore(home: 1, away: 0))
        XCTAssertEqual(g1WinItem.serviceSummaryText, "下局我方发球 · 右区")

        // Game 2 start marker
        let g2StartItem = try XCTUnwrap(itemByID[g2Start.eventId])
        XCTAssertTrue(g2StartItem.isGameStartMarker)
        XCTAssertFalse(g2StartItem.isCritical)
        XCTAssertEqual(g2StartItem.actionSummaryText, "第 2 局开球")

        // Game 2 Away game point and win
        let g2GPItem = try XCTUnwrap(itemByID[g2AwayGamePoint.eventId])
        XCTAssertTrue(g2GPItem.criticalTags.contains { $0.kind == .gamePoint && $0.label == "对手局点" })
        let g2WinItem = try XCTUnwrap(itemByID[g2Win.eventId])
        XCTAssertTrue(g2WinItem.criticalTags.contains { $0.kind == .gameWinningPoint && $0.side == .away })

        // Game 3 20-19 Match point (not duplicated as gamePoint)
        let g3MPItem = try XCTUnwrap(itemByID[g3MatchPoint.eventId])
        XCTAssertTrue(g3MPItem.criticalTags.contains { $0.kind == .matchPoint && $0.label == "我方赛点" })
        XCTAssertFalse(g3MPItem.criticalTags.contains { $0.kind == .gamePoint })

        // Game 3 20-20 Deuce
        let g3DeuceItem = try XCTUnwrap(itemByID[g3Deuce.eventId])
        XCTAssertTrue(g3DeuceItem.criticalTags.contains { $0.kind == .deuce && $0.label == "平分" })

        // Game 3 29-29 Sudden-death dual match point
        let g3CapItem = try XCTUnwrap(itemByID[g3SuddenDeathEventID])
        XCTAssertEqual(g3CapItem.score, BWFGameScore(home: 29, away: 29))
        XCTAssertTrue(g3CapItem.criticalTags.contains {
            $0.kind == .matchPoint && $0.isBothSides && $0.label == "双赛点·封顶"
        })

        // Game 3 30-29 Match winning point
        let g3WinItem = try XCTUnwrap(itemByID[g3MatchWin.eventId])
        XCTAssertTrue(g3WinItem.criticalTags.contains { $0.kind == .matchWinningPoint && $0.label == "赛胜分" })
        XCTAssertEqual(g3WinItem.serviceSummaryText, "比赛结束")

        // Critical filter scoped to Game 3
        let g3Critical = timeline.filteredItems(filter: .critical, gameNumber: 3)
        XCTAssertTrue(g3Critical.allSatisfy { $0.gameNumber == 3 && $0.isCritical })
        XCTAssertTrue(g3Critical.contains { $0.id == g3MatchPoint.eventId })
        XCTAssertTrue(g3Critical.contains { $0.id == g3Deuce.eventId })
        XCTAssertTrue(g3Critical.contains { $0.id == g3SuddenDeathEventID })
        XCTAssertTrue(g3Critical.contains { $0.id == g3MatchWin.eventId })
    }

    func testDoublesMatchFormatsPlayerSlotServiceAndCourtLabels() throws {
        let sessionID = UUID()
        var engine = BWFScoreEngine(configuration: BWFMatchConfiguration(
            discipline: .doubles,
            scoringPreset: .points11,
            gamesToWin: 1,
            initialServer: .home
        ))
        var events: [SessionEvent] = []

        // 1-0: Home p1 served from right, won point -> swaps to left, still serves (odd -> left)
        let p1 = try record(.home, in: &engine, sessionID: sessionID, at: 10, into: &events)
        // 1-1: Away wins rally (side-out) -> Away score is 1 (odd -> left court -> Away p2)
        let p2 = try record(.away, in: &engine, sessionID: sessionID, at: 22, into: &events)
        // 1-2: Away p2 wins point -> swaps to right, serves from right (even)
        let p3 = try record(.away, in: &engine, sessionID: sessionID, at: 35, into: &events)

        let timeline = ReplayScoreTimelineBuilder.build(from: events)
        XCTAssertEqual(timeline.items.count, 3)

        let item1 = try XCTUnwrap(timeline.items.first { $0.id == p1.eventId })
        XCTAssertEqual(item1.serviceSummaryText, "我方 1 号发球 · 左区")
        XCTAssertEqual(item1.actionSummaryText, "我方得分")

        let item2 = try XCTUnwrap(timeline.items.first { $0.id == p2.eventId })
        XCTAssertEqual(item2.serviceSummaryText, "对手 2 号发球 · 左区")
        XCTAssertEqual(item2.actionSummaryText, "对手得分")

        let item3 = try XCTUnwrap(timeline.items.first { $0.id == p3.eventId })
        XCTAssertEqual(item3.serviceSummaryText, "对手 2 号发球 · 右区")
    }

    // MARK: - Pure Logic: Consecutive Scoring Runs

    func testScoringRunDetectionRespectsThresholdGameBoundariesAndGameStartMarkers() throws {
        let sessionID = UUID()
        var engine = BWFScoreEngine(configuration: BWFMatchConfiguration(
            discipline: .singles,
            scoringPreset: .points11,
            gamesToWin: 2,
            initialServer: .home
        ))
        var events: [SessionEvent] = []

        // Home scores 2 (2-0) -> NOT a run
        _ = try record(.home, in: &engine, sessionID: sessionID, at: 10, into: &events)
        _ = try record(.home, in: &engine, sessionID: sessionID, at: 20, into: &events)

        // Away scores 3 (2-1, 2-2, 2-3) -> Run #1 (length 3)
        let awayRunStart = try record(.away, in: &engine, sessionID: sessionID, at: 30, into: &events)
        _ = try record(.away, in: &engine, sessionID: sessionID, at: 40, into: &events)
        let awayRunEnd = try record(.away, in: &engine, sessionID: sessionID, at: 50, into: &events)

        // Home scores 4 (3-3, 4-3, 5-3, 6-3) -> Run #2 (length 4)
        let homeRunStart = try record(.home, in: &engine, sessionID: sessionID, at: 60, into: &events)
        _ = try record(.home, in: &engine, sessionID: sessionID, at: 70, into: &events)
        let homeRunThird = try record(.home, in: &engine, sessionID: sessionID, at: 80, into: &events)
        let homeRunEnd = try record(.home, in: &engine, sessionID: sessionID, at: 90, into: &events)

        // Alternate to 9-7, then Home wins last 2 points of Game 1 (10-7, 11-7)
        _ = try record(.away, in: &engine, sessionID: sessionID, at: 100, into: &events) // 6-4
        _ = try record(.home, in: &engine, sessionID: sessionID, at: 110, into: &events) // 7-4
        _ = try record(.away, in: &engine, sessionID: sessionID, at: 120, into: &events) // 7-5
        _ = try record(.home, in: &engine, sessionID: sessionID, at: 130, into: &events) // 8-5
        _ = try record(.away, in: &engine, sessionID: sessionID, at: 140, into: &events) // 8-6
        _ = try record(.home, in: &engine, sessionID: sessionID, at: 150, into: &events) // 9-6
        _ = try record(.away, in: &engine, sessionID: sessionID, at: 160, into: &events) // 9-7
        _ = try record(.home, in: &engine, sessionID: sessionID, at: 170, into: &events) // 10-7 (streak 1)
        _ = try record(.home, in: &engine, sessionID: sessionID, at: 180, into: &events) // 11-7 (streak 2, wins Game 1)

        // Start Game 2 and Home scores 2 -> must NOT merge with end of Game 1
        let g2Start = try engine.startNextGame(at: SessionTimelineTimestamp(seconds: 210), sessionId: sessionID)
        events.append(try XCTUnwrap(g2Start.sessionEvent))
        _ = try record(.home, in: &engine, sessionID: sessionID, at: 220, into: &events) // 1-0
        _ = try record(.home, in: &engine, sessionID: sessionID, at: 230, into: &events) // 2-0

        let timeline = ReplayScoreTimelineBuilder.build(from: events)
        XCTAssertEqual(timeline.scoringRuns.count, 2)

        let firstRun = try XCTUnwrap(timeline.scoringRuns.first)
        XCTAssertEqual(firstRun.id, awayRunStart.eventId)
        XCTAssertEqual(firstRun.gameNumber, 1)
        XCTAssertEqual(firstRun.side, .away)
        XCTAssertEqual(firstRun.pointCount, 3)
        XCTAssertEqual(firstRun.startSeconds, 30, accuracy: 0.001)
        XCTAssertEqual(firstRun.endSeconds, 50, accuracy: 0.001)
        XCTAssertEqual(firstRun.startScore, BWFGameScore(home: 2, away: 0))
        XCTAssertEqual(firstRun.endScore, BWFGameScore(home: 2, away: 3))
        XCTAssertEqual(firstRun.eventIDs.count, 3)
        XCTAssertEqual(firstRun.eventIDs.last, awayRunEnd.eventId)
        XCTAssertEqual(firstRun.summaryLabel, "对手连得 3 分")
        XCTAssertEqual(firstRun.scoreRangeText, "2-0 → 2-3")

        let secondRun = try XCTUnwrap(timeline.scoringRuns.last)
        XCTAssertEqual(secondRun.id, homeRunStart.eventId)
        XCTAssertEqual(secondRun.side, .home)
        XCTAssertEqual(secondRun.pointCount, 4)
        XCTAssertEqual(secondRun.startScore, BWFGameScore(home: 2, away: 3))
        XCTAssertEqual(secondRun.endScore, BWFGameScore(home: 6, away: 3))

        let itemByID = Dictionary(uniqueKeysWithValues: timeline.items.map { ($0.id, $0) })
        let runStartItem = try XCTUnwrap(itemByID[homeRunStart.eventId])
        XCTAssertEqual(runStartItem.consecutivePoints, 1)
        XCTAssertEqual(runStartItem.scoringRunID, secondRun.id)
        XCTAssertEqual(runStartItem.scoringRunTotalCount, 4)
        XCTAssertFalse(runStartItem.criticalTags.contains { $0.kind == .scoringRun })

        let runThirdItem = try XCTUnwrap(itemByID[homeRunThird.eventId])
        XCTAssertEqual(runThirdItem.consecutivePoints, 3)
        XCTAssertTrue(runThirdItem.criticalTags.contains { $0.kind == .scoringRun && $0.label == "连得 3 分" })

        let runEndItem = try XCTUnwrap(itemByID[homeRunEnd.eventId])
        XCTAssertEqual(runEndItem.consecutivePoints, 4)
        XCTAssertTrue(runEndItem.criticalTags.contains { $0.kind == .scoringRun && $0.label == "连得 4 分" })

        XCTAssertTrue(timeline.filteredScoringRuns(gameNumber: 2).isEmpty)
        XCTAssertEqual(timeline.filteredScoringRuns(gameNumber: 1).count, 2)
    }

    // MARK: - Pure Logic: Undo Collapse & Resilience

    func testUndonePointsAndCrossGameUndoDoNotLeakIntoTimelineOrCreatePhantomRuns() throws {
        let sessionID = UUID()
        var engine = BWFScoreEngine(configuration: BWFMatchConfiguration(
            discipline: .singles,
            scoringPreset: .points11,
            gamesToWin: 2,
            initialServer: .home
        ))
        var events: [SessionEvent] = []

        // Home 1-0, 2-0, 3-0 then undo 3-0 -> Away 2-1 (must NOT produce 3-point run)
        _ = try record(.home, in: &engine, sessionID: sessionID, at: 10, into: &events)
        _ = try record(.home, in: &engine, sessionID: sessionID, at: 20, into: &events)
        let mistakenThird = try record(.home, in: &engine, sessionID: sessionID, at: 25, into: &events)
        let undoThird = try engine.undoLastPoint(at: SessionTimelineTimestamp(seconds: 26), sessionId: sessionID)
        events.append(try XCTUnwrap(undoThird.sessionEvent))
        _ = try record(.away, in: &engine, sessionID: sessionID, at: 30, into: &events)

        let midTimeline = ReplayScoreTimelineBuilder.build(from: events)
        XCTAssertEqual(midTimeline.items.count, 3)
        XCTAssertFalse(midTimeline.items.contains { $0.id == mistakenThird.eventId })
        XCTAssertTrue(midTimeline.scoringRuns.isEmpty)

        // Advance to 10-8, accidentally win 11-8 and start Game 2, then undo back to 10-8
        var t: TimeInterval = 40
        while engine.snapshot.displayGameScore.home < 10 {
            _ = try record(.home, in: &engine, sessionID: sessionID, at: t, into: &events); t += 5
            if engine.snapshot.displayGameScore.away < 8 {
                _ = try record(.away, in: &engine, sessionID: sessionID, at: t, into: &events); t += 5
            }
        }
        let accidentalWin = try record(.home, in: &engine, sessionID: sessionID, at: t, into: &events); t += 5
        let accidentalG2 = try engine.startNextGame(at: SessionTimelineTimestamp(seconds: t), sessionId: sessionID); t += 5
        events.append(try XCTUnwrap(accidentalG2.sessionEvent))
        let undoGameWin = try engine.undoLastPoint(at: SessionTimelineTimestamp(seconds: t), sessionId: sessionID)
        events.append(try XCTUnwrap(undoGameWin.sessionEvent))

        let timelineAfterCrossGameUndo = ReplayScoreTimelineBuilder.build(from: events)
        XCTAssertEqual(timelineAfterCrossGameUndo.availableGames, [1])
        XCTAssertFalse(timelineAfterCrossGameUndo.items.contains { $0.id == accidentalWin.eventId })
        XCTAssertFalse(timelineAfterCrossGameUndo.items.contains { $0.id == accidentalG2.eventId })
        let last = try XCTUnwrap(timelineAfterCrossGameUndo.latestItem)
        XCTAssertEqual(last.score, BWFGameScore(home: 10, away: 8))
        XCTAssertTrue(last.criticalTags.contains { $0.kind == .gamePoint && $0.label == "我方局点" })

        // Single point followed by undo -> completely empty timeline
        var emptyEngine = BWFScoreEngine()
        var singleEvents: [SessionEvent] = []
        _ = try record(.home, in: &emptyEngine, sessionID: sessionID, at: 5, into: &singleEvents)
        let undoSingle = try emptyEngine.undoLastPoint(at: SessionTimelineTimestamp(seconds: 6), sessionId: sessionID)
        singleEvents.append(try XCTUnwrap(undoSingle.sessionEvent))
        XCTAssertTrue(ReplayScoreTimelineBuilder.build(from: singleEvents).isEmpty)
    }

    func testMixedSessionEventsOutOfOrderAndMinimalMetadataAreHandledHonestly() throws {
        let sessionID = UUID()
        let lateEvent = SessionEvent(
            sessionId: sessionID,
            timestamp: SessionTimelineTimestamp(seconds: 42),
            type: .scoreChanged,
            source: .scorekeeper,
            metadata: [
                BWFScoreEventMetadataKey.homeScore: "2",
                BWFScoreEventMetadataKey.awayScore: "1"
            ]
        )
        let earlyEvent = SessionEvent(
            sessionId: sessionID,
            timestamp: SessionTimelineTimestamp(seconds: 12),
            type: .scoreChanged,
            source: .scorekeeper,
            metadata: [
                BWFScoreEventMetadataKey.homeScore: "1",
                BWFScoreEventMetadataKey.awayScore: "0"
            ]
        )
        let malformedEvent = SessionEvent(
            sessionId: sessionID,
            timestamp: SessionTimelineTimestamp(seconds: 20),
            type: .scoreChanged,
            source: .scorekeeper,
            metadata: [BWFScoreEventMetadataKey.homeScore: "1"]
        )
        let noiseEvents: [SessionEvent] = [
            SessionEvent(sessionId: sessionID, timestamp: .zero, type: .sessionStarted, source: .capture),
            SessionEvent(sessionId: sessionID, timestamp: SessionTimelineTimestamp(seconds: 8), type: .rallyStarted, source: .poseProvider),
            SessionEvent(sessionId: sessionID, timestamp: SessionTimelineTimestamp(seconds: 15), type: .manualHighlight, source: .user),
            SessionEvent(sessionId: sessionID, timestamp: SessionTimelineTimestamp(seconds: 60), type: .sessionEnded, source: .capture)
        ]

        let timeline = ReplayScoreTimelineBuilder.build(from: noiseEvents + [lateEvent, malformedEvent, earlyEvent])
        XCTAssertEqual(timeline.items.count, 2)
        XCTAssertEqual(timeline.items[0].id, earlyEvent.eventId)
        XCTAssertEqual(timeline.items[1].id, lateEvent.eventId)
        XCTAssertEqual(timeline.items[0].actionSummaryText, "比分更新")
        XCTAssertEqual(timeline.items[0].serviceSummaryText, "发球方未记录")
        XCTAssertNil(timeline.items[0].scoringSide)
        XCTAssertTrue(timeline.scoringRuns.isEmpty)
    }

    // MARK: - Pure Logic: Active Lookup, Seek Clamping & Formatting

    func testActiveItemLookupSeekClampingMarkerProgressAndTimestampFormatting() throws {
        let sessionID = UUID()
        var engine = BWFScoreEngine()
        var events: [SessionEvent] = []
        let first = try record(.home, in: &engine, sessionID: sessionID, at: 15, into: &events)
        let second = try record(.away, in: &engine, sessionID: sessionID, at: 40, into: &events)
        let timeline = ReplayScoreTimelineBuilder.build(from: events)

        XCTAssertNil(timeline.activeItem(at: 0))
        XCTAssertNil(timeline.activeItem(at: 14.5))
        XCTAssertEqual(timeline.activeItem(at: 14.97)?.id, first.eventId)
        XCTAssertEqual(timeline.activeItem(at: 15.0)?.id, first.eventId)
        XCTAssertEqual(timeline.activeItem(at: 39.5)?.id, first.eventId)
        XCTAssertEqual(timeline.activeItem(at: 40.0)?.id, second.eventId)
        XCTAssertEqual(timeline.activeItem(at: 120.0)?.id, second.eventId)
        XCTAssertNil(timeline.activeItem(at: .nan))

        XCTAssertEqual(ReplayScoreTimelineBuilder.clampedSeekTime(for: 45, duration: 100), 45, accuracy: 0.001)
        XCTAssertEqual(ReplayScoreTimelineBuilder.clampedSeekTime(for: 140, duration: 100), 100, accuracy: 0.001)
        XCTAssertEqual(ReplayScoreTimelineBuilder.clampedSeekTime(for: -5, duration: 100), 0, accuracy: 0.001)
        XCTAssertEqual(ReplayScoreTimelineBuilder.clampedSeekTime(for: .nan, duration: 100), 0, accuracy: 0.001)
        XCTAssertEqual(ReplayScoreTimelineBuilder.clampedSeekTime(for: 45, duration: 0), 45, accuracy: 0.001)

        XCTAssertEqual(try XCTUnwrap(ReplayScoreTimelineBuilder.markerProgress(for: 25, duration: 100)), 0.25, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(ReplayScoreTimelineBuilder.markerProgress(for: 150, duration: 100)), 1.0, accuracy: 0.0001)
        XCTAssertNil(ReplayScoreTimelineBuilder.markerProgress(for: 25, duration: 0))

        XCTAssertEqual(ReplayScoreTimelineBuilder.formatTimestamp(0), "00:00")
        XCTAssertEqual(ReplayScoreTimelineBuilder.formatTimestamp(65), "01:05")
        XCTAssertEqual(ReplayScoreTimelineBuilder.formatTimestamp(3661), "1:01:01")
        XCTAssertEqual(ReplayScoreTimelineBuilder.formatTimestamp(-10), "00:00")
        XCTAssertEqual(ReplayScoreTimelineBuilder.formatTimestamp(.nan), "00:00")
    }

    // MARK: - SessionAnalysis Read-Only Disk Consumer

    func testLocalSessionAnalysisReaderResolvesExportPathSegmentPathSessionIDAndHonestEmptyAndErrorStates() async throws {
        let root = try makeTempDirectory(prefix: "replay-analysis-reader")
        defer { try? FileManager.default.removeItem(at: root) }

        let sessionID = UUID()
        var engine = BWFScoreEngine()
        var events: [SessionEvent] = []
        _ = try record(.home, in: &engine, sessionID: sessionID, at: 18, into: &events)
        let analysis = makeAnalysis(sessionID: sessionID, events: events, scoreline: "1-0")

        let sessionDir = root.appendingPathComponent(sessionID.uuidString, isDirectory: true)
        let exportsDir = sessionDir.appendingPathComponent("exports", isDirectory: true)
        let cameraDir = sessionDir.appendingPathComponent("camera-primary", isDirectory: true)
        let metadataDir = sessionDir.appendingPathComponent("metadata", isDirectory: true)
        try FileManager.default.createDirectory(at: exportsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cameraDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: metadataDir, withIntermediateDirectories: true)

        let exportVideoURL = exportsDir.appendingPathComponent("primary.mov")
        let segmentVideoURL = cameraDir.appendingPathComponent("segment-0001.mov")
        let analysisURL = metadataDir.appendingPathComponent("analysis.json")
        try Data([0x01]).write(to: exportVideoURL)
        try Data([0x01]).write(to: segmentVideoURL)

        let isoEncoder = JSONEncoder()
        isoEncoder.dateEncodingStrategy = .iso8601
        isoEncoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try isoEncoder.encode(analysis).write(to: analysisURL, options: .atomic)

        let reader = LocalSessionAnalysisReader(sessionsRootURL: root)

        // Case 1: RecordView -> MediaStore.bridgeRecordings layout (`sessionID == nil`, `localPath = .../exports/primary.mov`)
        let bridgedAsset = makeAsset(id: UUID(), sessionID: nil, localPath: exportVideoURL.path)
        let exportOutcome = await reader.loadAnalysis(for: bridgedAsset)
        if case .loaded(let loaded, let sourceURL) = exportOutcome {
            XCTAssertEqual(loaded.sessionId, sessionID)
            XCTAssertEqual(loaded.events.count, 1)
            XCTAssertEqual(sourceURL.standardizedFileURL.path, analysisURL.standardizedFileURL.path)
        } else {
            XCTFail("Expected .loaded from exports sibling metadata/analysis.json, got \(exportOutcome)")
        }

        // Case 2: Raw segment URL (`camera-primary/segment-0001.mov`)
        let segmentOutcome = await reader.loadAnalysis(sessionID: nil, assetID: UUID(), localVideoURL: segmentVideoURL)
        if case .loaded(let loaded, _) = segmentOutcome {
            XCTAssertEqual(loaded.sessionId, sessionID)
        } else {
            XCTFail("Expected .loaded from camera segment sibling metadata/analysis.json, got \(segmentOutcome)")
        }

        // Case 3: Explicit sessionID without local video
        let sessionIDOutcome = await reader.loadAnalysis(sessionID: sessionID, assetID: UUID(), localVideoURL: nil)
        if case .loaded(let loaded, _) = sessionIDOutcome {
            XCTAssertEqual(loaded.sessionId, sessionID)
        } else {
            XCTFail("Expected .loaded via explicit sessionID, got \(sessionIDOutcome)")
        }

        // Case 4: Fallback assetID matching session directory
        let assetIDOutcome = await reader.loadAnalysis(sessionID: nil, assetID: sessionID, localVideoURL: nil)
        if case .loaded(let loaded, _) = assetIDOutcome {
            XCTAssertEqual(loaded.sessionId, sessionID)
        } else {
            XCTFail("Expected .loaded via assetID fallback, got \(assetIDOutcome)")
        }

        // Case 5: Old recording without analysis.json -> honest .missing
        let missingAsset = makeAsset(id: UUID(), sessionID: nil, localPath: root.appendingPathComponent("legacy.mov").path)
        let missingOutcome = await reader.loadAnalysis(for: missingAsset)
        XCTAssertEqual(missingOutcome, .missing)

        // Case 6: Default Foundation JSON date encoding fallback compatibility
        let fallbackSessionID = UUID()
        let fallbackDir = root
            .appendingPathComponent(fallbackSessionID.uuidString, isDirectory: true)
            .appendingPathComponent("metadata", isDirectory: true)
        try FileManager.default.createDirectory(at: fallbackDir, withIntermediateDirectories: true)
        let defaultEncodedAnalysis = makeAnalysis(sessionID: fallbackSessionID, events: events)
        try JSONEncoder().encode(defaultEncodedAnalysis)
            .write(to: fallbackDir.appendingPathComponent("analysis.json"), options: .atomic)
        let fallbackOutcome = await reader.loadAnalysis(sessionID: fallbackSessionID, assetID: nil, localVideoURL: nil)
        if case .loaded(let loaded, _) = fallbackOutcome {
            XCTAssertEqual(loaded.sessionId, fallbackSessionID)
        } else {
            XCTFail("Expected default date decoding fallback to succeed, got \(fallbackOutcome)")
        }

        // Case 7: Corrupted JSON -> honest .failed(.corruptedPayload)
        let brokenSessionID = UUID()
        let brokenDir = root
            .appendingPathComponent(brokenSessionID.uuidString, isDirectory: true)
            .appendingPathComponent("metadata", isDirectory: true)
        try FileManager.default.createDirectory(at: brokenDir, withIntermediateDirectories: true)
        try Data("{ invalid json".utf8).write(to: brokenDir.appendingPathComponent("analysis.json"), options: .atomic)
        let brokenOutcome = await reader.loadAnalysis(sessionID: brokenSessionID, assetID: nil, localVideoURL: nil)
        if case .failed(.corruptedPayload) = brokenOutcome {
            // Expected honest error
        } else {
            XCTFail("Expected .failed(.corruptedPayload), got \(brokenOutcome)")
        }

        // Case 8: Directory accidentally named analysis.json is skipped cleanly -> .missing
        let dirTrapSessionID = UUID()
        let dirTrapURL = root
            .appendingPathComponent(dirTrapSessionID.uuidString, isDirectory: true)
            .appendingPathComponent("metadata", isDirectory: true)
            .appendingPathComponent("analysis.json", isDirectory: true)
        try FileManager.default.createDirectory(at: dirTrapURL, withIntermediateDirectories: true)
        let dirTrapOutcome = await reader.loadAnalysis(sessionID: dirTrapSessionID, assetID: nil, localVideoURL: nil)
        XCTAssertEqual(dirTrapOutcome, .missing)
    }

    func testMidRecordingMatchRestartAndNonZeroBaselineGameStartIsolateScoringRuns() throws {
        let sessionID = UUID()
        var events: [SessionEvent] = []

        // Match 1 (11-point single game): alternate to 9-9, then Home scores 2 to win 11-9 (NOT a 3-point run)
        var match1 = BWFScoreEngine(configuration: BWFMatchConfiguration(
            discipline: .singles,
            scoringPreset: .points11,
            gamesToWin: 1,
            initialServer: .home
        ))
        var clock: TimeInterval = 5
        for _ in 0..<9 {
            _ = try record(.home, in: &match1, sessionID: sessionID, at: clock, into: &events); clock += 5
            _ = try record(.away, in: &match1, sessionID: sessionID, at: clock, into: &events); clock += 5
        }
        _ = try record(.home, in: &match1, sessionID: sessionID, at: clock, into: &events); clock += 5 // 10-9
        let match1Win = try record(.home, in: &match1, sessionID: sessionID, at: clock, into: &events); clock += 20 // 11-9 (match_completed)

        // Match 2 starts in same recording with NO gameStarted marker, Home scores 2 (1-0, 2-0)
        // Must NOT merge with Match 1's closing 2-point streak into a 4-point run!
        var match2 = BWFScoreEngine(configuration: BWFMatchConfiguration(
            discipline: .singles,
            scoringPreset: .points11,
            gamesToWin: 1,
            initialServer: .home
        ))
        let match2Point1 = try record(.home, in: &match2, sessionID: sessionID, at: clock, into: &events); clock += 5
        _ = try record(.home, in: &match2, sessionID: sessionID, at: clock, into: &events); clock += 5

        let timeline = ReplayScoreTimelineBuilder.build(from: events)
        XCTAssertTrue(timeline.scoringRuns.isEmpty)
        let itemByID = Dictionary(uniqueKeysWithValues: timeline.items.map { ($0.id, $0) })
        let m1WinItem = try XCTUnwrap(itemByID[match1Win.eventId])
        XCTAssertTrue(m1WinItem.criticalTags.contains { $0.kind == .matchWinningPoint })
        let m2P1Item = try XCTUnwrap(itemByID[match2Point1.eventId])
        XCTAssertEqual(m2P1Item.consecutivePoints, 1)
        XCTAssertEqual(m2P1Item.score, BWFGameScore(home: 1, away: 0))

        // Non-zero baseline gameStarted marker (PR #9 mid-match recording resume)
        var resumedEngine = BWFScoreEngine(configuration: BWFMatchConfiguration(
            discipline: .singles,
            scoringPreset: .points21,
            gamesToWin: 2,
            initialServer: .home
        ))
        _ = try resumedEngine.recordPoint(for: .home)
        _ = try resumedEngine.recordPoint(for: .away)
        _ = try resumedEngine.recordPoint(for: .home) // 2-1
        let baselineMutation = BWFScoreMutation(
            eventId: UUID(),
            timestamp: .zero,
            action: .gameStarted(gameNumber: 1),
            snapshot: resumedEngine.snapshot,
            sessionEvent: nil
        )
        let baselineEvent = baselineMutation.makeSessionEvent(sessionId: sessionID, source: .scorekeeper)
        var resumedEvents = [baselineEvent]
        _ = try record(.home, in: &resumedEngine, sessionID: sessionID, at: 15, into: &resumedEvents) // 3-1
        _ = try record(.home, in: &resumedEngine, sessionID: sessionID, at: 25, into: &resumedEvents) // 4-1
        _ = try record(.home, in: &resumedEngine, sessionID: sessionID, at: 35, into: &resumedEvents) // 5-1 (3-point run from 2-1 -> 5-1)

        let resumedTimeline = ReplayScoreTimelineBuilder.build(from: resumedEvents)
        XCTAssertEqual(resumedTimeline.items.first?.isGameStartMarker, true)
        XCTAssertEqual(resumedTimeline.items.first?.actionSummaryText, "第 1 局起始比分")
        XCTAssertEqual(resumedTimeline.items.first?.score, BWFGameScore(home: 2, away: 1))
        XCTAssertEqual(resumedTimeline.activeItem(at: 0)?.id, baselineEvent.eventId)
        let resumedRun = try XCTUnwrap(resumedTimeline.scoringRuns.first)
        XCTAssertEqual(resumedRun.startScore, BWFGameScore(home: 2, away: 1))
        XCTAssertEqual(resumedRun.endScore, BWFGameScore(home: 5, away: 1))
        XCTAssertEqual(resumedRun.pointCount, 3)
    }

    // MARK: - Player Model Integration

    @MainActor
    func testKwilsPlayerModelLoadsScoreTimelineSeeksOnJumpAndHandlesEmptyAndFailureStates() async throws {
        let sessionID = UUID()
        var engine = BWFScoreEngine(configuration: BWFMatchConfiguration(
            discipline: .singles,
            scoringPreset: .points11,
            gamesToWin: 1,
            initialServer: .home
        ))
        var events: [SessionEvent] = []
        let runPoint1 = try record(.home, in: &engine, sessionID: sessionID, at: 12, into: &events)
        _ = try record(.home, in: &engine, sessionID: sessionID, at: 24, into: &events)
        let runPoint3 = try record(.home, in: &engine, sessionID: sessionID, at: 36, into: &events)
        let analysis = makeAnalysis(sessionID: sessionID, events: events, scoreline: "3-0")
        let dummySourceURL = URL(fileURLWithPath: "/tmp/analysis.json")

        let asset = makeAsset(duration: 120, localPath: nil)
        let populatedModel = KwilsPlayerModel(
            asset: asset,
            sources: [],
            initialSeekTime: 25,
            analysisReader: StubSessionAnalysisReader(result: .loaded(analysis, sourceURL: dummySourceURL))
        )
        defer { populatedModel.teardown() }

        XCTAssertEqual(populatedModel.current, 25, accuracy: 0.001)
        await populatedModel.loadScoreTimeline()

        let timeline = try XCTUnwrap(populatedModel.scoreTimeline)
        XCTAssertEqual(timeline.items.count, 3)
        XCTAssertEqual(populatedModel.activeScoreItem?.score, BWFGameScore(home: 2, away: 0))

        // Jump to 3rd score event
        let targetItem = try XCTUnwrap(timeline.items.first { $0.id == runPoint3.eventId })
        populatedModel.jumpToScoreEvent(targetItem)
        XCTAssertEqual(populatedModel.current, 36, accuracy: 0.001)
        XCTAssertEqual(populatedModel.activeScoreItem?.id, runPoint3.eventId)

        // Jump to start of scoring run
        let run = try XCTUnwrap(timeline.scoringRuns.first)
        populatedModel.jumpToScoringRun(run)
        XCTAssertEqual(populatedModel.current, 12, accuracy: 0.001)
        XCTAssertEqual(populatedModel.activeScoreItem?.id, runPoint1.eventId)

        // Missing analysis -> honest empty state (no mock)
        let emptyModel = KwilsPlayerModel(
            asset: asset,
            sources: [],
            analysisReader: StubSessionAnalysisReader(result: .missing)
        )
        defer { emptyModel.teardown() }
        await emptyModel.loadScoreTimeline()
        XCTAssertEqual(emptyModel.scoreTimelineState, .loaded(.empty))
        XCTAssertNil(emptyModel.scoreTimeline)
        XCTAssertNil(emptyModel.activeScoreItem)

        // Failed analysis -> honest error state
        let failedModel = KwilsPlayerModel(
            asset: asset,
            sources: [],
            analysisReader: StubSessionAnalysisReader(result: .failed(.corruptedPayload("bad json")))
        )
        defer { failedModel.teardown() }
        await failedModel.loadScoreTimeline()
        if case .failed(let message) = failedModel.scoreTimelineState {
            XCTAssertFalse(message.isEmpty)
        } else {
            XCTFail("Expected .failed state, got \(failedModel.scoreTimelineState)")
        }
        XCTAssertNil(failedModel.scoreTimeline)

        // NaN initial seek time safely clamps to 0
        let nanSeekModel = KwilsPlayerModel(
            asset: asset,
            sources: [],
            initialSeekTime: .nan,
            analysisReader: StubSessionAnalysisReader(result: .missing)
        )
        defer { nanSeekModel.teardown() }
        XCTAssertEqual(nanSeekModel.current, 0, accuracy: 0.001)
    }
}

private struct StubSessionAnalysisReader: SessionAnalysisReading {
    let result: SessionAnalysisLookupResult

    func loadAnalysis(
        sessionID: UUID?,
        assetID: UUID?,
        localVideoURL: URL?
    ) async -> SessionAnalysisLookupResult {
        result
    }
}
