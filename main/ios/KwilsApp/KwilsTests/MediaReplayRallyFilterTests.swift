import XCTest
@testable import Kwils

final class MediaReplayRallyFilterTests: XCTestCase {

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
            title: "羽毛球回合筛选测试",
            courtName: "测试球馆 2 号场",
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

    private func makeSyntheticRally(
        id: UUID = UUID(),
        rallyNumber: Int = 1,
        gameNumber: Int = 1,
        rallyNumberInGame: Int = 1,
        scoringSide: MatchSide?,
        startSeconds: TimeInterval? = nil,
        endSeconds: TimeInterval,
        durationSeconds: TimeInterval?,
        durationSource: ReplayRallyDurationSource = .scoreInterval,
        isLongRally: Bool = false
    ) -> ReplayRallyItem {
        ReplayRallyItem(
            id: id,
            rallyNumber: rallyNumber,
            gameNumber: gameNumber,
            rallyNumberInGame: rallyNumberInGame,
            scoreBefore: BWFGameScore(home: 0, away: 0),
            scoreAfter: BWFGameScore(
                home: scoringSide == .home ? 1 : 0,
                away: scoringSide == .away ? 1 : 0
            ),
            gamesWon: .zero,
            scoringSide: scoringSide,
            startTime: startSeconds.map(SessionTimelineTimestamp.init(seconds:)),
            endTime: SessionTimelineTimestamp(seconds: endSeconds),
            scoreEventTime: SessionTimelineTimestamp(seconds: endSeconds),
            durationSeconds: durationSeconds,
            durationSource: durationSource,
            isLongRally: isLongRally,
            serviceSummaryText: "我方发球 · 右区",
            criticalTags: [],
            shotCount: nil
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

    // MARK: - 1. Empty & No-Score-Event Honest Empty States

    func testEmptyAndNoScoreEventsReturnHonestEmptyState() throws {
        let sessionID = UUID()

        // Completely empty inputs
        XCTAssertTrue(ReplayRallyListBuilder.build(from: [SessionEvent]()).isEmpty)
        XCTAssertTrue(ReplayRallyListBuilder.build(from: ReplayScoreTimeline.empty).isEmpty)
        XCTAssertTrue(ReplayRallyListBuilder.build(from: makeAnalysis(sessionID: sessionID, events: [])).isEmpty)

        // Pure filter engine on empty input
        for filter in ReplayRallyFilter.allCases {
            XCTAssertTrue(ReplayRallyFilterEngine.filter([], by: filter).isEmpty)
        }
        XCTAssertEqual(ReplayRallyFilterEngine.counts(for: []), .zero)

        // Non-score events only (even if rallyStarted/rallyEnded exist without any scoreChanged)
        let nonScoreEvents: [SessionEvent] = [
            SessionEvent(sessionId: sessionID, timestamp: .zero, type: .sessionStarted, source: .capture),
            SessionEvent(sessionId: sessionID, timestamp: SessionTimelineTimestamp(seconds: 5), type: .rallyStarted, source: .system),
            SessionEvent(sessionId: sessionID, timestamp: SessionTimelineTimestamp(seconds: 22), type: .rallyEnded, source: .system),
            SessionEvent(sessionId: sessionID, timestamp: SessionTimelineTimestamp(seconds: 25), type: .manualHighlight, source: .user),
            SessionEvent(sessionId: sessionID, timestamp: SessionTimelineTimestamp(seconds: 60), type: .sessionEnded, source: .capture)
        ]
        XCTAssertTrue(ReplayRallyListBuilder.build(from: nonScoreEvents).isEmpty)

        // Only a game_started marker with zero scored points -> honest empty rally list
        let initialEngine = BWFScoreEngine()
        let startMarker = BWFScoreMutation(
            eventId: UUID(),
            timestamp: .zero,
            action: .gameStarted(gameNumber: 1),
            snapshot: initialEngine.snapshot,
            sessionEvent: nil
        ).makeSessionEvent(sessionId: sessionID, source: .scorekeeper)
        XCTAssertTrue(ReplayRallyListBuilder.build(from: [startMarker]).isEmpty)

        // Single scored point subsequently undone -> honest empty rally list
        var undoEngine = BWFScoreEngine()
        var undoneEvents: [SessionEvent] = []
        _ = try record(.home, in: &undoEngine, sessionID: sessionID, at: 10, into: &undoneEvents)
        let undo = try undoEngine.undoLastPoint(at: SessionTimelineTimestamp(seconds: 11), sessionId: sessionID)
        undoneEvents.append(try XCTUnwrap(undo.sessionEvent))
        XCTAssertTrue(ReplayRallyListBuilder.build(from: undoneEvents).isEmpty)
    }

    // MARK: - 2. Single-Sided Matches, Perspective & Missing Scoring Side

    func testSingleSidedMatchesFilterHonestlyWithoutFabricatingSides() throws {
        let sessionID = UUID()

        // Home-only sweep (5-0)
        var homeEngine = BWFScoreEngine(configuration: BWFMatchConfiguration(
            discipline: .singles,
            scoringPreset: .points11,
            gamesToWin: 1,
            initialServer: .home
        ))
        var homeEvents: [SessionEvent] = []
        let homeTimes: [TimeInterval] = [10, 18, 34, 42, 62]
        for t in homeTimes {
            _ = try record(.home, in: &homeEngine, sessionID: sessionID, at: t, into: &homeEvents)
        }

        let homeList = ReplayRallyListBuilder.build(from: homeEvents)
        XCTAssertEqual(homeList.rallies.count, 5)
        XCTAssertEqual(homeList.filteredRallies(filter: .all).count, 5)
        XCTAssertEqual(homeList.filteredRallies(filter: .myPoints).count, 5)
        XCTAssertTrue(homeList.filteredRallies(filter: .opponentPoints).isEmpty)

        let homeCounts = homeList.filterCounts()
        XCTAssertEqual(homeCounts.all, 5)
        XCTAssertEqual(homeCounts.myPoints, 5)
        XCTAssertEqual(homeCounts.opponentPoints, 0)

        // Flipping perspective to .away flips myPoints / opponentPoints cleanly
        XCTAssertTrue(homeList.filteredRallies(filter: .myPoints, perspectiveSide: .away).isEmpty)
        XCTAssertEqual(homeList.filteredRallies(filter: .opponentPoints, perspectiveSide: .away).count, 5)

        // Away-only sweep (0-4)
        var awayEngine = BWFScoreEngine(configuration: BWFMatchConfiguration(
            discipline: .singles,
            scoringPreset: .points11,
            gamesToWin: 1,
            initialServer: .away
        ))
        var awayEvents: [SessionEvent] = []
        for t in [12.0, 22.0, 40.0, 50.0] {
            _ = try record(.away, in: &awayEngine, sessionID: sessionID, at: t, into: &awayEvents)
        }

        let awayList = ReplayRallyListBuilder.build(from: awayEvents)
        XCTAssertEqual(awayList.rallies.count, 4)
        XCTAssertTrue(awayList.filteredRallies(filter: .myPoints).isEmpty)
        XCTAssertEqual(awayList.filteredRallies(filter: .opponentPoints).count, 4)
        XCTAssertEqual(awayList.filterCounts().myPoints, 0)
        XCTAssertEqual(awayList.filterCounts().opponentPoints, 4)

        // Minimal legacy score events without `scoring_side` metadata: included in .all, excluded from side filters
        let legacyEvents: [SessionEvent] = [
            SessionEvent(
                sessionId: sessionID,
                timestamp: SessionTimelineTimestamp(seconds: 10),
                type: .scoreChanged,
                source: .scorekeeper,
                metadata: [
                    BWFScoreEventMetadataKey.homeScore: "1",
                    BWFScoreEventMetadataKey.awayScore: "0"
                ]
            ),
            SessionEvent(
                sessionId: sessionID,
                timestamp: SessionTimelineTimestamp(seconds: 30),
                type: .scoreChanged,
                source: .scorekeeper,
                metadata: [
                    BWFScoreEventMetadataKey.homeScore: "1",
                    BWFScoreEventMetadataKey.awayScore: "1"
                ]
            )
        ]
        let legacyList = ReplayRallyListBuilder.build(from: legacyEvents)
        XCTAssertEqual(legacyList.rallies.count, 2)
        XCTAssertTrue(legacyList.rallies.allSatisfy { $0.scoringSide == nil })
        XCTAssertEqual(legacyList.filteredRallies(filter: .all).count, 2)
        XCTAssertTrue(legacyList.filteredRallies(filter: .myPoints).isEmpty)
        XCTAssertTrue(legacyList.filteredRallies(filter: .opponentPoints).isEmpty)
        XCTAssertEqual(legacyList.filteredRallies(filter: .longRallies).count, 1)
        XCTAssertEqual(legacyList.rallies[0].scoringSideBadgeText, "得分方未记录")
    }

    // MARK: - 3. Long-Rally Threshold Policies & Exact Boundaries

    func testMedianCalculationAndLongRallyThresholdPolicies() throws {
        // Median pure logic
        XCTAssertNil(ReplayRallyFilterEngine.median(of: []))
        XCTAssertNil(ReplayRallyFilterEngine.median(of: [0, -4, .nan, .infinity, -.infinity]))
        XCTAssertEqual(try XCTUnwrap(ReplayRallyFilterEngine.median(of: [14])), 14, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(ReplayRallyFilterEngine.median(of: [30, 8, 16])), 16, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(ReplayRallyFilterEngine.median(of: [30, 10, 18, 14])), 16, accuracy: 0.0001)
        XCTAssertEqual(try XCTUnwrap(ReplayRallyFilterEngine.median(of: [30, 10, 17, 16, 0, .nan])), 16.5, accuracy: 0.0001)

        // Default policy (.matchMedianWithFloor(12, minSamples: 3)):
        // 0 samples -> fallback constant 12s
        let zeroThreshold = ReplayRallyFilterEngine.resolveLongRallyThreshold(for: [])
        XCTAssertEqual(zeroThreshold.seconds, 12.0, accuracy: 0.0001)
        XCTAssertEqual(zeroThreshold.basis, .fallbackConstant(sampleCount: 0))
        XCTAssertNil(zeroThreshold.medianSeconds)

        // 2 samples (< 3) -> fallback constant 12s (even though median of [8, 20] is 14)
        let twoSampleThreshold = ReplayRallyFilterEngine.resolveLongRallyThreshold(for: [8, 20])
        XCTAssertEqual(twoSampleThreshold.seconds, 12.0, accuracy: 0.0001)
        XCTAssertEqual(twoSampleThreshold.basis, .fallbackConstant(sampleCount: 2))
        XCTAssertEqual(try XCTUnwrap(twoSampleThreshold.medianSeconds), 14.0, accuracy: 0.0001)

        // 3 short samples [5, 7, 9] -> median 7 < floor 12 -> minimumFloor 12s
        let shortMatchThreshold = ReplayRallyFilterEngine.resolveLongRallyThreshold(for: [5, 7, 9])
        XCTAssertEqual(shortMatchThreshold.seconds, 12.0, accuracy: 0.0001)
        XCTAssertEqual(shortMatchThreshold.basis, .minimumFloor(medianSeconds: 7.0, sampleCount: 3))

        // 5 standard samples [10, 14, 18, 22, 30] -> median 18 >= floor 12 -> matchMedian 18s
        let oddMatchThreshold = ReplayRallyFilterEngine.resolveLongRallyThreshold(for: [30, 10, 18, 22, 14])
        XCTAssertEqual(oddMatchThreshold.seconds, 18.0, accuracy: 0.0001)
        XCTAssertEqual(oddMatchThreshold.basis, .matchMedian(sampleCount: 5))
        XCTAssertEqual(oddMatchThreshold.summaryText, "≥ 18 秒（本场中位数）")

        // 4 even samples [10, 15, 19, 30] -> median 17 >= floor 12 -> matchMedian 17s
        let evenMatchThreshold = ReplayRallyFilterEngine.resolveLongRallyThreshold(for: [10, 15, 19, 30])
        XCTAssertEqual(evenMatchThreshold.seconds, 17.0, accuracy: 0.0001)
        XCTAssertEqual(evenMatchThreshold.basis, .matchMedian(sampleCount: 4))

        // Pure matchMedian policy (no floor clamp)
        let pureMedian = ReplayRallyFilterEngine.resolveLongRallyThreshold(
            for: [4, 6, 8],
            policy: .matchMedian(fallbackSeconds: 10)
        )
        XCTAssertEqual(pureMedian.seconds, 6.0, accuracy: 0.0001)
        XCTAssertEqual(pureMedian.basis, .matchMedian(sampleCount: 3))

        let pureMedianEmpty = ReplayRallyFilterEngine.resolveLongRallyThreshold(
            for: [],
            policy: .matchMedian(fallbackSeconds: 10)
        )
        XCTAssertEqual(pureMedianEmpty.seconds, 10.0, accuracy: 0.0001)
        XCTAssertEqual(pureMedianEmpty.basis, .fallbackConstant(sampleCount: 0))

        // Fixed constant policy + invalid constant sanitization
        let fixedThreshold = ReplayRallyFilterEngine.resolveLongRallyThreshold(
            for: [5, 10, 25],
            policy: .fixedSeconds(15)
        )
        XCTAssertEqual(fixedThreshold.seconds, 15.0, accuracy: 0.0001)
        XCTAssertEqual(fixedThreshold.basis, .fixedConstant)

        let sanitizedNegative = ReplayRallyFilterEngine.resolveLongRallyThreshold(
            for: [5, 25],
            policy: .fixedSeconds(-5)
        )
        XCTAssertEqual(sanitizedNegative.seconds, ReplayRallyFilterDefaults.longRallyMinimumFloorSeconds, accuracy: 0.0001)

        let sanitizedNaN = ReplayRallyFilterEngine.resolveLongRallyThreshold(
            for: [5, 25],
            policy: .fixedSeconds(.nan)
        )
        XCTAssertEqual(sanitizedNaN.seconds, ReplayRallyFilterDefaults.longRallyMinimumFloorSeconds, accuracy: 0.0001)
    }

    func testLongRallyFilterBoundaryValuesAndFloatingPointTolerance() {
        // Exact boundary checks around fixed threshold 15.0s
        let rNil = makeSyntheticRally(rallyNumber: 1, scoringSide: .home, endSeconds: 5, durationSeconds: nil, durationSource: .unavailable)
        let rZero = makeSyntheticRally(rallyNumber: 2, scoringSide: .home, endSeconds: 5, durationSeconds: 0)
        let rNegative = makeSyntheticRally(rallyNumber: 3, scoringSide: .away, endSeconds: 5, durationSeconds: -2)
        let rNaN = makeSyntheticRally(rallyNumber: 4, scoringSide: .away, endSeconds: 5, durationSeconds: .nan)
        let rBelow = makeSyntheticRally(rallyNumber: 5, scoringSide: .home, startSeconds: 10, endSeconds: 24.999, durationSeconds: 14.999)
        let rExact = makeSyntheticRally(rallyNumber: 6, scoringSide: .away, startSeconds: 25, endSeconds: 40, durationSeconds: 15.0)
        let rAbove = makeSyntheticRally(rallyNumber: 7, scoringSide: .home, startSeconds: 40, endSeconds: 55.001, durationSeconds: 15.001)

        let all = [rNil, rZero, rNegative, rNaN, rBelow, rExact, rAbove]
        let longFixed = ReplayRallyFilterEngine.filter(
            all,
            by: .longRallies,
            policy: .fixedSeconds(15.0)
        )
        XCTAssertEqual(longFixed.map(\.id), [rExact.id, rAbove.id])

        // Floating-point representation tolerance (`10.3 - 0.1` vs `10.2`)
        XCTAssertTrue(ReplayRallyFilterEngine.isLongRally(durationSeconds: 10.3 - 0.1, thresholdSeconds: 10.2))
        XCTAssertFalse(ReplayRallyFilterEngine.isLongRally(durationSeconds: 10.199, thresholdSeconds: 10.2))
        XCTAssertFalse(ReplayRallyFilterEngine.isLongRally(durationSeconds: 15.0, thresholdSeconds: 0))
        XCTAssertFalse(ReplayRallyFilterEngine.isLongRally(durationSeconds: 15.0, thresholdSeconds: .nan))

        // Short-rally-only match (all below 12s floor) -> 0 long rallies under default policy
        let shortRallies = [
            makeSyntheticRally(rallyNumber: 1, scoringSide: .home, startSeconds: 0, endSeconds: 5, durationSeconds: 5),
            makeSyntheticRally(rallyNumber: 2, scoringSide: .away, startSeconds: 5, endSeconds: 12, durationSeconds: 7),
            makeSyntheticRally(rallyNumber: 3, scoringSide: .home, startSeconds: 12, endSeconds: 21, durationSeconds: 9),
            makeSyntheticRally(rallyNumber: 4, scoringSide: .away, startSeconds: 21, endSeconds: 32.99, durationSeconds: 11.99)
        ]
        XCTAssertTrue(ReplayRallyFilterEngine.filter(shortRallies, by: .longRallies).isEmpty)

        // All-nil durations -> 0 long rallies
        let unmeasured = [
            makeSyntheticRally(rallyNumber: 1, scoringSide: .home, endSeconds: 10, durationSeconds: nil, durationSource: .unavailable)
        ]
        XCTAssertTrue(ReplayRallyFilterEngine.filter(unmeasured, by: .longRallies).isEmpty)
    }

    // MARK: - 4. Score-Timeline Derivation, Multi-Game Boundaries, Restart & Undo

    func testScoreTimelineDerivationRespectsGameBoundariesMatchRestartAndUndo() throws {
        let sessionID = UUID()
        var engine = BWFScoreEngine(configuration: BWFMatchConfiguration(
            discipline: .singles,
            scoringPreset: .points11,
            gamesToWin: 2,
            initialServer: .home
        ))
        var events: [SessionEvent] = []

        // Game 1 without explicit game_started marker:
        // Point 1 at t=25s (warm-up before first point -> duration must remain nil, NOT 25s!)
        let g1p1 = try record(.home, in: &engine, sessionID: sessionID, at: 25, into: &events) // 1-0
        // Point 2 at t=35s (delta 10s)
        let g1p2 = try record(.away, in: &engine, sessionID: sessionID, at: 35, into: &events) // 1-1
        // Mistaken Point 3 at t=40s, immediately undone at t=41s
        let mistaken = try record(.home, in: &engine, sessionID: sessionID, at: 40, into: &events)
        let undo = try engine.undoLastPoint(at: SessionTimelineTimestamp(seconds: 41), sessionId: sessionID)
        events.append(try XCTUnwrap(undo.sessionEvent))
        // Real Point 3 at t=65s (anchored to Point 2 at t=35s -> delta 30s)
        let g1p3 = try record(.home, in: &engine, sessionID: sessionID, at: 65, into: &events) // 2-1
        // Duplicate-timestamp tap at t=65s (delta 0s -> unavailable duration, does not skew median)
        let g1p4 = try record(.away, in: &engine, sessionID: sessionID, at: 65, into: &events) // 2-2

        // Finish Game 1 rapidly to 11-2 with 12s intervals
        var clock: TimeInterval = 77
        while engine.snapshot.displayGameScore.home < 11 {
            _ = try record(.home, in: &engine, sessionID: sessionID, at: clock, into: &events)
            clock += 12
        }
        // Game 1 ended at clock - 12 = 173s (between_games).
        // Game 2 WITH explicit game_started marker at t=300s, first point at t=324s -> delta 24s!
        let g2Start = try engine.startNextGame(at: SessionTimelineTimestamp(seconds: 300), sessionId: sessionID)
        events.append(try XCTUnwrap(g2Start.sessionEvent))
        let g2p1 = try record(.away, in: &engine, sessionID: sessionID, at: 324, into: &events) // 0-1 (delta 24s)
        // Finish Game 2 for Away (0-11) with 14s intervals
        var g2Clock: TimeInterval = 338
        while engine.snapshot.displayGameScore.away < 11 {
            _ = try record(.away, in: &engine, sessionID: sessionID, at: g2Clock, into: &events)
            g2Clock += 14
        }
        // Game 3 WITHOUT explicit game_started marker (players take a 150s break and tap directly at t=628s)
        let g3p1 = try record(.home, in: &engine, sessionID: sessionID, at: 628, into: &events) // 1-0 (unanchored!)
        let g3p2 = try record(.home, in: &engine, sessionID: sessionID, at: 650, into: &events) // 2-0 (delta 22s)

        let list = ReplayRallyListBuilder.build(from: events)
        XCTAssertEqual(list.availableGames, [1, 2, 3])
        XCTAssertEqual(list.longRallyThreshold.seconds, 14, accuracy: 0.001)
        XCTAssertEqual(list.longRallyThreshold.basis, .matchMedian(sampleCount: 23))
        XCTAssertFalse(list.rallies.contains { $0.id == mistaken.eventId })
        XCTAssertFalse(list.rallies.contains { $0.id == g2Start.eventId })

        let byID = Dictionary(uniqueKeysWithValues: list.rallies.map { ($0.id, $0) })

        // Game 1 Point 1: unanchored -> nil duration, seeks to scoreEventTime (25s)
        let itemG1P1 = try XCTUnwrap(byID[g1p1.eventId])
        XCTAssertNil(itemG1P1.durationSeconds)
        XCTAssertEqual(itemG1P1.durationSource, .unavailable)
        XCTAssertFalse(itemG1P1.isLongRally)
        XCTAssertEqual(itemG1P1.playbackSeekSeconds, 25, accuracy: 0.001)
        XCTAssertEqual(itemG1P1.scoreBefore, BWFGameScore(home: 0, away: 0))

        // Game 1 Point 2: 10s interval from Point 1
        let itemG1P2 = try XCTUnwrap(byID[g1p2.eventId])
        XCTAssertEqual(try XCTUnwrap(itemG1P2.durationSeconds), 10, accuracy: 0.001)
        XCTAssertEqual(itemG1P2.durationSource, .scoreInterval)
        XCTAssertEqual(itemG1P2.playbackSeekSeconds, 25, accuracy: 0.001)

        // Game 1 Point 3: anchored to Point 2 (undone point collapsed) -> 30s long rally
        let itemG1P3 = try XCTUnwrap(byID[g1p3.eventId])
        XCTAssertEqual(try XCTUnwrap(itemG1P3.durationSeconds), 30, accuracy: 0.001)
        XCTAssertTrue(itemG1P3.isLongRally)
        XCTAssertEqual(itemG1P3.playbackSeekSeconds, 35, accuracy: 0.001)

        // Game 1 Point 4: zero-delta double-tap -> unavailable
        let itemG1P4 = try XCTUnwrap(byID[g1p4.eventId])
        XCTAssertNil(itemG1P4.durationSeconds)
        XCTAssertEqual(itemG1P4.durationSource, .unavailable)

        // Game 2 Point 1: anchored to explicit game_started (300s) -> 24s long rally
        let itemG2P1 = try XCTUnwrap(byID[g2p1.eventId])
        XCTAssertEqual(itemG2P1.gameNumber, 2)
        XCTAssertEqual(itemG2P1.rallyNumberInGame, 1)
        XCTAssertEqual(try XCTUnwrap(itemG2P1.durationSeconds), 24, accuracy: 0.001)
        XCTAssertEqual(itemG2P1.playbackSeekSeconds, 300, accuracy: 0.001)
        XCTAssertTrue(itemG2P1.isLongRally)

        // Game 3 Point 1: NO game_started marker after between_games -> must NOT include 150s break!
        let itemG3P1 = try XCTUnwrap(byID[g3p1.eventId])
        XCTAssertEqual(itemG3P1.gameNumber, 3)
        XCTAssertEqual(itemG3P1.rallyNumberInGame, 1)
        XCTAssertNil(itemG3P1.durationSeconds)
        XCTAssertEqual(itemG3P1.durationSource, .unavailable)
        XCTAssertFalse(itemG3P1.isLongRally)

        // Game 3 Point 2: anchored to Game 3 Point 1 -> 22s long rally
        let itemG3P2 = try XCTUnwrap(byID[g3p2.eventId])
        XCTAssertEqual(try XCTUnwrap(itemG3P2.durationSeconds), 22, accuracy: 0.001)
        XCTAssertTrue(itemG3P2.isLongRally)

        // Game-scoped filter uses match-level threshold consistently
        let g3Long = list.filteredRallies(filter: .longRallies, gameNumber: 3)
        XCTAssertEqual(g3Long.map(\.id), [g3p2.eventId])
        let g3Counts = list.filterCounts(gameNumber: 3)
        XCTAssertEqual(g3Counts, ReplayRallyFilterCounts(all: 2, myPoints: 2, opponentPoints: 0, longRallies: 1))
    }

    func testMidRecordingMatchRestartAndNonZeroBaselineGameStart() throws {
        let sessionID = UUID()
        var events: [SessionEvent] = []

        // Match 1 (11-pt single game): Home wins 11-0 at t=110s (`match_completed`)
        var match1 = BWFScoreEngine(configuration: BWFMatchConfiguration(
            discipline: .singles,
            scoringPreset: .points11,
            gamesToWin: 1,
            initialServer: .home
        ))
        for i in 1...11 {
            _ = try record(.home, in: &match1, sessionID: sessionID, at: TimeInterval(i * 10), into: &events)
        }

        // Match 2 starts in same recording after 120s break without game_started
        var match2 = BWFScoreEngine(configuration: BWFMatchConfiguration(
            discipline: .singles,
            scoringPreset: .points11,
            gamesToWin: 1,
            initialServer: .away
        ))
        let m2p1 = try record(.away, in: &match2, sessionID: sessionID, at: 230, into: &events) // 0-1
        let m2p2 = try record(.away, in: &match2, sessionID: sessionID, at: 248, into: &events) // 0-2 (18s)

        let list = ReplayRallyListBuilder.build(from: events)
        let byID = Dictionary(uniqueKeysWithValues: list.rallies.map { ($0.id, $0) })

        let m2Item1 = try XCTUnwrap(byID[m2p1.eventId])
        XCTAssertEqual(m2Item1.rallyNumberInGame, 1)
        XCTAssertEqual(m2Item1.scoreBefore, BWFGameScore(home: 0, away: 0))
        XCTAssertNil(m2Item1.durationSeconds)
        XCTAssertEqual(m2Item1.durationSource, .unavailable)

        let m2Item2 = try XCTUnwrap(byID[m2p2.eventId])
        XCTAssertEqual(m2Item2.rallyNumberInGame, 2)
        XCTAssertEqual(try XCTUnwrap(m2Item2.durationSeconds), 18, accuracy: 0.001)
        XCTAssertEqual(m2Item2.durationSource, .scoreInterval)

        // Non-zero baseline game_started marker at t=0 (2-1) -> first point at t=16s gets 16s duration
        var resumed = BWFScoreEngine()
        _ = try resumed.recordPoint(for: .home)
        _ = try resumed.recordPoint(for: .away)
        _ = try resumed.recordPoint(for: .home) // 2-1
        let baseline = BWFScoreMutation(
            eventId: UUID(),
            timestamp: .zero,
            action: .gameStarted(gameNumber: 1),
            snapshot: resumed.snapshot,
            sessionEvent: nil
        ).makeSessionEvent(sessionId: sessionID, source: .scorekeeper)
        var resumedEvents = [baseline]
        let p1 = try record(.home, in: &resumed, sessionID: sessionID, at: 16, into: &resumedEvents) // 3-1

        let resumedList = ReplayRallyListBuilder.build(from: resumedEvents)
        XCTAssertEqual(resumedList.rallies.count, 1)
        let firstResumed = try XCTUnwrap(resumedList.rallies.first)
        XCTAssertEqual(firstResumed.id, p1.eventId)
        XCTAssertEqual(firstResumed.scoreBefore, BWFGameScore(home: 2, away: 1))
        XCTAssertEqual(try XCTUnwrap(firstResumed.durationSeconds), 16, accuracy: 0.001)
        XCTAssertEqual(firstResumed.durationSource, .scoreInterval)
        XCTAssertEqual(firstResumed.playbackSeekSeconds, 0, accuracy: 0.001)
        XCTAssertTrue(firstResumed.isLongRally)
    }

    // MARK: - 5. Explicit Rally Window Alignment Precedence

    func testAlignedRallyWindowsTakePrecedenceOverScoreIntervals() throws {
        let sessionID = UUID()
        var engine = BWFScoreEngine()
        var events: [SessionEvent] = []

        // Rally 1 window [4s, 19s] (15s exact) -> scored at t=21s
        let firstStart = SessionEvent(sessionId: sessionID, timestamp: SessionTimelineTimestamp(seconds: 4), type: .rallyStarted, source: .system)
        events.append(firstStart)
        events.append(SessionEvent(sessionId: sessionID, timestamp: SessionTimelineTimestamp(seconds: 19), type: .rallyEnded, source: .system))
        let p1 = try record(.home, in: &engine, sessionID: sessionID, at: 21, into: &events)

        // Rally 2 window [28s, 36s] (8s exact) -> scored at t=38s
        events.append(SessionEvent(sessionId: sessionID, timestamp: SessionTimelineTimestamp(seconds: 28), type: .rallyStarted, source: .system))
        events.append(SessionEvent(sessionId: sessionID, timestamp: SessionTimelineTimestamp(seconds: 36), type: .rallyEnded, source: .system))
        let p2 = try record(.away, in: &engine, sessionID: sessionID, at: 38, into: &events)

        // Rally 3 degenerate 0s window [45s, 45s] -> falls back to scoreInterval (58 - 38 = 20s)
        events.append(SessionEvent(sessionId: sessionID, timestamp: SessionTimelineTimestamp(seconds: 45), type: .rallyStarted, source: .system))
        events.append(SessionEvent(sessionId: sessionID, timestamp: SessionTimelineTimestamp(seconds: 45), type: .rallyEnded, source: .system))
        let p3 = try record(.home, in: &engine, sessionID: sessionID, at: 58, into: &events)

        let statistics = ReplayRallyStatistics.summarize(
            sessionID: sessionID,
            events: events,
            shotCountsByRallyID: [firstStart.id: 12, p2.eventId: 99]
        )
        let list = ReplayRallyListBuilder.build(
            from: ReplayScoreTimelineBuilder.build(from: events),
            events: events,
            statistics: statistics
        )
        XCTAssertEqual(statistics.rallies.count, 2)
        XCTAssertEqual(list.rallies.count, 3)
        XCTAssertTrue(list.usesExactRallyWindows)
        XCTAssertTrue(list.usesScoreIntervalDurations)

        // Durations are [15, 8, 20] -> sorted [8, 15, 20] -> median = 15s -> p1 (15s) and p3 (20s) are long!
        XCTAssertEqual(list.longRallyThreshold.seconds, 15, accuracy: 0.001)
        XCTAssertEqual(list.longRallyThreshold.basis, ReplayLongRallyThresholdBasis.matchMedian(sampleCount: 3))

        let item1 = list.rallies[0]
        XCTAssertEqual(item1.id, p1.eventId)
        XCTAssertEqual(item1.durationSource, ReplayRallyDurationSource.rallyWindow)
        XCTAssertEqual(try XCTUnwrap(item1.durationSeconds), 15, accuracy: 0.001)
        XCTAssertEqual(item1.playbackSeekSeconds, 4, accuracy: 0.001)
        XCTAssertTrue(item1.isLongRally)
        XCTAssertEqual(item1.shotCount, 12)

        let item2 = list.rallies[1]
        XCTAssertEqual(item2.id, p2.eventId)
        XCTAssertEqual(item2.durationSource, ReplayRallyDurationSource.rallyWindow)
        XCTAssertEqual(try XCTUnwrap(item2.durationSeconds), 8, accuracy: 0.001)
        XCTAssertEqual(item2.playbackSeekSeconds, 28, accuracy: 0.001)
        XCTAssertFalse(item2.isLongRally)
        XCTAssertNil(item2.shotCount)
        XCTAssertTrue(item2.accessibilityLabelText.contains("拍数未知"))

        let item3 = list.rallies[2]
        XCTAssertEqual(item3.id, p3.eventId)
        XCTAssertEqual(item3.durationSource, ReplayRallyDurationSource.scoreInterval)
        XCTAssertEqual(try XCTUnwrap(item3.durationSeconds), 20, accuracy: 0.001)
        XCTAssertEqual(item3.playbackSeekSeconds, 38, accuracy: 0.001)
        XCTAssertTrue(item3.isLongRally)
        XCTAssertNil(item3.shotCount)

        let longRallyIDs = list.filteredRallies(filter: ReplayRallyFilter.longRallies).map(\.id)
        XCTAssertEqual(longRallyIDs, [p1.eventId, p3.eventId])
    }

    func testCandidateWindowUsesInferredStartAndKeepsConfirmedScore() throws {
        let sessionID = UUID()
        var engine = BWFScoreEngine()
        var events = [
            SessionEvent(sessionId: sessionID, timestamp: .init(seconds: 13), type: .rallyEnded,
                         source: .system, metadata: ["candidate": "true"]),
            SessionEvent(sessionId: sessionID, timestamp: .init(seconds: 2.25), type: .rallyStarted,
                         source: .system, metadata: ["candidate": "true"])
        ]
        _ = try record(.away, in: &engine, sessionID: sessionID, at: 15, into: &events)
        let list = ReplayRallyListBuilder.build(from: events)
        let rally = try XCTUnwrap(list.rallies.first)
        XCTAssertFalse(list.usesExactRallyWindows)
        XCTAssertEqual(rally.durationSource, .candidateWindow)
        XCTAssertEqual(rally.playbackSeekSeconds, 2.25)
        XCTAssertEqual(rally.durationSeconds, 10.75)
        XCTAssertEqual(rally.scoreAfter, BWFGameScore(home: 0, away: 1))
        XCTAssertTrue(rally.accessibilityLabelText.contains("AI 推断 · 测试版"))
    }

    func testForeignEventsCannotSupplyRallyOrAnchorForFirstPoint() throws {
        let sessionID = UUID()
        let foreignID = UUID()
        var foreignEngine = BWFScoreEngine()
        var events = [
            SessionEvent(sessionId: foreignID, timestamp: .init(seconds: 2), type: .rallyStarted, source: .system),
            SessionEvent(sessionId: foreignID, timestamp: .init(seconds: 8), type: .rallyEnded, source: .system)
        ]
        _ = try record(.away, in: &foreignEngine, sessionID: foreignID, at: 9, into: &events)
        let empty = ReplayRallyListBuilder.build(from: makeAnalysis(sessionID: sessionID, events: events))
        XCTAssertTrue(empty.isEmpty)
        XCTAssertNil(empty.activeRally(at: 9))

        var engine = BWFScoreEngine()
        _ = try record(.home, in: &engine, sessionID: sessionID, at: 16, into: &events)
        let analysis = makeAnalysis(sessionID: sessionID, events: events)
        XCTAssertTrue(analysis.replayEvents(for: foreignID).isEmpty)
        let list = ReplayRallyListBuilder.build(from: analysis)
        XCTAssertEqual(list.rallies.count, 1)
        let rally = try XCTUnwrap(list.rallies.first)
        XCTAssertNil(rally.startTime)
        XCTAssertNil(rally.durationSeconds)
        XCTAssertEqual(rally.playbackSeekSeconds, 16)
        XCTAssertTrue(rally.seekLabel.contains("记分"))
        XCTAssertTrue(rally.durationText.contains("时长未知"))
    }

    // MARK: - 6. Active Rally Lookup & Chinese Duration Formatting

    func testActiveRallyLookupAndChineseDurationFormatting() throws {
        let sessionID = UUID()
        var engine = BWFScoreEngine()
        var events: [SessionEvent] = []
        let r1 = try record(.home, in: &engine, sessionID: sessionID, at: 12, into: &events)
        let r2 = try record(.away, in: &engine, sessionID: sessionID, at: 26, into: &events) // [12, 26]
        let r3 = try record(.home, in: &engine, sessionID: sessionID, at: 50, into: &events) // [26, 50]

        let list = ReplayRallyListBuilder.build(from: events)

        let singleRallyList = ReplayRallyListBuilder.build(from: Array(events.prefix(1)))
        XCTAssertNil(singleRallyList.activeRally(at: 11.5))
        XCTAssertEqual(singleRallyList.activeRally(at: 12.0)?.id, r1.eventId)

        XCTAssertNil(list.activeRally(at: 0))
        XCTAssertNil(list.activeRally(at: 11.5))
        XCTAssertEqual(list.activeRally(at: 12.0)?.id, r2.eventId)
        XCTAssertEqual(list.activeRally(at: 20.0)?.id, r2.eventId)
        XCTAssertEqual(list.activeRally(at: 26.0)?.id, r3.eventId)
        XCTAssertEqual(list.activeRally(at: 49.5)?.id, r3.eventId)
        XCTAssertEqual(list.activeRally(at: 50.0)?.id, r3.eventId)
        XCTAssertEqual(list.activeRally(at: 90.0)?.id, r3.eventId)
        XCTAssertNil(list.activeRally(at: .nan))

        XCTAssertEqual(ReplayRallyFilterEngine.formatDurationSeconds(0), "0 秒")
        XCTAssertEqual(ReplayRallyFilterEngine.formatDurationSeconds(-3), "0 秒")
        XCTAssertEqual(ReplayRallyFilterEngine.formatDurationSeconds(.nan), "0 秒")
        XCTAssertEqual(ReplayRallyFilterEngine.formatDurationSeconds(9.0), "9 秒")
        XCTAssertEqual(ReplayRallyFilterEngine.formatDurationSeconds(16.5), "16.5 秒")
        XCTAssertEqual(ReplayRallyFilterEngine.formatDurationSeconds(60.0), "1 分")
        XCTAssertEqual(ReplayRallyFilterEngine.formatDurationSeconds(75.0), "1 分 15 秒")
    }

    // MARK: - 7. KwilsPlayerModel Integration (Load, Filter, Jump, Empty & Error)

    @MainActor
    func testKwilsPlayerModelLoadsRallyListJumpsToRallyAndHandlesEmptyAndErrorStates() async throws {
        let sessionID = UUID()
        var engine = BWFScoreEngine()
        var events: [SessionEvent] = []
        _ = try record(.home, in: &engine, sessionID: sessionID, at: 10, into: &events)
        _ = try record(.away, in: &engine, sessionID: sessionID, at: 19, into: &events) // 9s
        let longHome = try record(.home, in: &engine, sessionID: sessionID, at: 47, into: &events) // 28s
        events.append(SessionEvent(sessionId: sessionID, timestamp: .init(seconds: 48), type: .rallyStarted, source: .system))
        _ = try record(.away, in: &engine, sessionID: sessionID, at: 63, into: &events)
        events.append(SessionEvent(sessionId: sessionID, timestamp: .init(seconds: 64), type: .rallyEnded, source: .system))
        let analysis = makeAnalysis(sessionID: sessionID, events: events, scoreline: "2-2")
        let dummySourceURL = URL(fileURLWithPath: "/tmp/analysis.json")
        let asset = makeAsset(duration: 120, localPath: nil)

        let populatedModel = KwilsPlayerModel(
            asset: asset,
            sources: [],
            analysisReader: RallyFilterStubAnalysisReader(result: .loaded(analysis, sourceURL: dummySourceURL))
        )
        defer { populatedModel.teardown() }

        XCTAssertEqual(populatedModel.rallyStatisticsState, .loading)
        await populatedModel.loadScoreTimeline()
        if case .loaded(let statistics) = populatedModel.rallyStatisticsState {
            XCTAssertEqual(statistics.rallies.count, 1)
            XCTAssertEqual(statistics.averageDurationSeconds, 16)
            XCTAssertNil(statistics.averageShotCount)
        } else {
            XCTFail("Expected statistics from the completed rally window")
        }

        let rallyList = try XCTUnwrap(populatedModel.rallyList)
        XCTAssertEqual(rallyList.rallies.count, 4)
        // Durations: [9, 28, 16] -> median = 16s -> long rallies: 28s and 16s
        XCTAssertEqual(rallyList.longRallyThreshold.seconds, 16, accuracy: 0.001)
        XCTAssertEqual(rallyList.filteredRallies(filter: .myPoints).count, 2)
        XCTAssertEqual(rallyList.filteredRallies(filter: .opponentPoints).count, 2)
        XCTAssertEqual(rallyList.filteredRallies(filter: .longRallies).count, 2)

        let targetLongRally = try XCTUnwrap(rallyList.rallies.first { $0.id == longHome.eventId })
        populatedModel.loopA = 10
        populatedModel.loopB = 19
        populatedModel.jumpToRally(targetLongRally)
        XCTAssertNil(populatedModel.loopA)
        XCTAssertNil(populatedModel.loopB)
        populatedModel.loopA = 19
        populatedModel.loopB = 47
        populatedModel.jumpToRally(targetLongRally)
        XCTAssertEqual(populatedModel.loopA, 19)
        XCTAssertEqual(populatedModel.loopB, 47)
        // Jumps to rally start anchor (t=19s) so the user watches the entire 28s rally
        XCTAssertEqual(populatedModel.current, 19, accuracy: 0.001)
        XCTAssertEqual(populatedModel.activeRally?.id, longHome.eventId)

        // Missing analysis -> honest empty rally list
        let emptyModel = KwilsPlayerModel(
            asset: asset,
            sources: [],
            analysisReader: RallyFilterStubAnalysisReader(result: .missing)
        )
        defer { emptyModel.teardown() }
        await emptyModel.loadScoreTimeline()
        XCTAssertEqual(emptyModel.rallyListState, .loaded(.empty))
        XCTAssertEqual(emptyModel.rallyStatisticsState, .empty)
        XCTAssertNil(emptyModel.rallyList)
        XCTAssertNil(emptyModel.activeRally)

        // Corrupted analysis -> honest error state
        let failedModel = KwilsPlayerModel(
            asset: asset,
            sources: [],
            analysisReader: RallyFilterStubAnalysisReader(result: .failed(.corruptedPayload("corrupt")))
        )
        defer { failedModel.teardown() }
        await failedModel.loadScoreTimeline()
        XCTAssertEqual(failedModel.rallyStatisticsState, .failed)
        if case .failed(let message) = failedModel.rallyListState {
            XCTAssertFalse(message.isEmpty)
        } else {
            XCTFail("Expected .failed rallyListState, got \(failedModel.rallyListState)")
        }
        XCTAssertNil(failedModel.rallyList)
    }
}

private struct RallyFilterStubAnalysisReader: SessionAnalysisReading {
    let result: SessionAnalysisLookupResult

    func loadAnalysis(
        sessionID: UUID?,
        assetID: UUID?,
        localVideoURL: URL?
    ) async -> SessionAnalysisLookupResult {
        result
    }
}
