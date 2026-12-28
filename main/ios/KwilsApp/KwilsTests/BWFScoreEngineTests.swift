import Foundation
import XCTest
@testable import Kwils

final class BWFScoreEngineTests: XCTestCase {
    // MARK: - 1. Straight Games (直落两局、局间/完赛状态、上一局胜者先发、换边)

    func testStraightGamesMatch21PointsAndLifecycleTransitions() throws {
        let config = BWFMatchConfiguration(
            discipline: .singles,
            scoringPreset: .points21,
            gamesToWin: 2,
            initialServer: .away,
            tracksMidGameInterval: true
        )
        var engine = BWFScoreEngine(configuration: config)

        XCTAssertEqual(engine.phase, .preMatch)
        XCTAssertEqual(engine.snapshot.displayGameNumber, 1)
        XCTAssertEqual(engine.snapshot.displayGameScore, .zero)
        XCTAssertEqual(engine.snapshot.scoreOverlay, ScoreOverlay(homeScore: 0, awayScore: 0))
        XCTAssertFalse(engine.snapshot.areCourtEndsSwapped)
        XCTAssertFalse(engine.canUndo)

        let initialService = try XCTUnwrap(engine.snapshot.service)
        XCTAssertEqual(initialService.servingSide, .away)
        XCTAssertEqual(initialService.serviceCourt, .right)
        XCTAssertEqual(initialService.server, MatchPlayerID(side: .away, slot: .first))
        XCTAssertEqual(initialService.receiver, MatchPlayerID(side: .home, slot: .first))

        try engine.startMatch()
        XCTAssertEqual(engine.phase, .inGame(gameNumber: 1))

        // Score to 7-10, then away hits 11 -> mid-game interval (no change of ends in Game 1)
        try scorePoints(&engine, home: 7, away: 10)
        let intervalMutation = try engine.recordPoint(for: .away)
        XCTAssertEqual(
            intervalMutation.snapshot.phase,
            .midGameInterval(gameNumber: 1, leadingSide: .away, requiresChangeOfEnds: false)
        )
        XCTAssertEqual(intervalMutation.snapshot.displayGameScore, BWFGameScore(home: 7, away: 11))
        XCTAssertFalse(intervalMutation.snapshot.areCourtEndsSwapped)

        try engine.resumeFromInterval()
        XCTAssertEqual(engine.phase, .inGame(gameNumber: 1))

        // Advance to 15-20: away holds game point (not match point yet)
        try scorePoints(&engine, home: 8, away: 9)
        XCTAssertEqual(engine.snapshot.displayGameScore, BWFGameScore(home: 15, away: 20))
        XCTAssertTrue(engine.snapshot.criticalPoint.isGamePoint)
        XCTAssertEqual(engine.snapshot.criticalPoint.gamePointSides, [.away])
        XCTAssertFalse(engine.snapshot.criticalPoint.isMatchPoint)

        // Away takes Game 1 (15-21) -> enters betweenGames, ends not swapped until Game 2 starts
        let game1Win = try engine.recordPoint(for: .away)
        XCTAssertEqual(
            game1Win.snapshot.phase,
            .betweenGames(completedGame: 1, nextGame: 2, lastGameWinner: .away)
        )
        XCTAssertEqual(game1Win.snapshot.displayGameScore, BWFGameScore(home: 15, away: 21))
        XCTAssertEqual(game1Win.snapshot.gamesWon, BWFGameScore(home: 0, away: 1))
        XCTAssertEqual(game1Win.snapshot.completedGames.count, 1)
        XCTAssertEqual(game1Win.snapshot.completedGamesScoreline, "15-21")

        // BWF §7.4: Winner of Game 1 (.away) serves first in Game 2 from right court
        let betweenService = try XCTUnwrap(engine.snapshot.service)
        XCTAssertEqual(betweenService.servingSide, .away)
        XCTAssertEqual(betweenService.serviceCourt, .right)

        let game2Start = try engine.startNextGame()
        XCTAssertEqual(game2Start.snapshot.phase, .inGame(gameNumber: 2))
        XCTAssertEqual(game2Start.snapshot.displayGameNumber, 2)
        XCTAssertEqual(game2Start.snapshot.displayGameScore, .zero)
        XCTAssertTrue(game2Start.snapshot.areCourtEndsSwapped)

        // Game 2: reach 18-20 (away holds both game point and match point)
        try scorePoints(&engine, home: 18, away: 20)
        XCTAssertEqual(engine.snapshot.criticalPoint.gamePointSides, [.away])
        XCTAssertEqual(engine.snapshot.criticalPoint.matchPointSides, [.away])

        // Away clinches match 2-0 (15-21, 18-21)
        let matchWin = try engine.recordPoint(for: .away)
        XCTAssertEqual(matchWin.snapshot.phase, .matchCompleted(winner: .away))
        XCTAssertEqual(matchWin.snapshot.matchWinner, .away)
        XCTAssertEqual(matchWin.snapshot.gamesWon, BWFGameScore(home: 0, away: 2))
        XCTAssertNil(matchWin.snapshot.service)
        XCTAssertEqual(matchWin.snapshot.formattedScoreline, "15-21, 18-21")

        XCTAssertThrowsError(try engine.recordPoint(for: .home)) { error in
            XCTAssertEqual(error as? BWFScoreEngineError, .matchAlreadyCompleted(winner: .away))
        }
    }

    // MARK: - 2. Deuce, Comeback & Deciding Game (追平、20 平后领先 2 分、三局两胜、决胜局 11 分换边)

    func testComebackThreeGamesDeuceAndDecidingGameMidIntervalEndSwap() throws {
        var engine = BWFScoreEngine(
            configuration: BWFMatchConfiguration(
                discipline: .singles,
                scoringPreset: .points21,
                gamesToWin: 2,
                initialServer: .home,
                tracksMidGameInterval: true
            )
        )

        // Game 1: Away wins 19-21
        try scorePoints(&engine, home: 19, away: 20)
        _ = try engine.recordPoint(for: .away)
        XCTAssertEqual(engine.phase, .betweenGames(completedGame: 1, nextGame: 2, lastGameWinner: .away))

        // Game 2: Auto-advance from betweenGames via direct point tap, battle to 20-20 deuce
        try scorePoints(&engine, home: 20, away: 20)
        XCTAssertEqual(engine.snapshot.displayGameNumber, 2)
        XCTAssertTrue(engine.snapshot.areCourtEndsSwapped)
        XCTAssertTrue(engine.snapshot.criticalPoint.isDeuce)
        XCTAssertTrue(engine.snapshot.criticalPoint.isExtension)
        XCTAssertFalse(engine.snapshot.criticalPoint.isGamePoint)

        // 21-20: 1-point lead after 20-all does NOT win the game
        _ = try engine.recordPoint(for: .home)
        XCTAssertEqual(engine.phase, .inGame(gameNumber: 2))
        XCTAssertEqual(engine.snapshot.displayGameScore, BWFGameScore(home: 21, away: 20))
        XCTAssertFalse(engine.snapshot.criticalPoint.isDeuce)
        XCTAssertTrue(engine.snapshot.criticalPoint.isExtension)
        XCTAssertEqual(engine.snapshot.criticalPoint.gamePointSides, [.home])
        XCTAssertTrue(engine.snapshot.criticalPoint.matchPointSides.isEmpty)

        // 21-21 (deuce), then 21-22 (away match point), then 22-22, 23-22, 24-22 (home levels 1-1)
        _ = try engine.recordPoint(for: .away)
        XCTAssertTrue(engine.snapshot.criticalPoint.isDeuce)

        _ = try engine.recordPoint(for: .away)
        XCTAssertEqual(engine.snapshot.criticalPoint.gamePointSides, [.away])
        XCTAssertEqual(engine.snapshot.criticalPoint.matchPointSides, [.away])

        _ = try engine.recordPoint(for: .home)
        _ = try engine.recordPoint(for: .home)
        _ = try engine.recordPoint(for: .home)
        XCTAssertEqual(engine.phase, .betweenGames(completedGame: 2, nextGame: 3, lastGameWinner: .home))
        XCTAssertEqual(engine.snapshot.gamesWon, BWFGameScore(home: 1, away: 1))

        // Game 3 (deciding game): starts back on initial ends (2 swaps -> even), home serves first
        _ = try engine.startNextGame()
        XCTAssertFalse(engine.snapshot.areCourtEndsSwapped)
        let game3StartService = try XCTUnwrap(engine.snapshot.service)
        XCTAssertEqual(game3StartService.servingSide, .home)

        // BWF §8.1.3: First side to 11 in deciding game triggers mid-game interval WITH change of ends
        try scorePoints(&engine, home: 10, away: 9)
        let game3Interval = try engine.recordPoint(for: .home)
        XCTAssertEqual(
            game3Interval.snapshot.phase,
            .midGameInterval(gameNumber: 3, leadingSide: .home, requiresChangeOfEnds: true)
        )
        XCTAssertTrue(game3Interval.snapshot.areCourtEndsSwapped)

        // Finish Game 3: 21-17
        try scorePoints(&engine, home: 10, away: 8)
        XCTAssertEqual(engine.phase, .matchCompleted(winner: .home))
        XCTAssertEqual(engine.snapshot.formattedScoreline, "19-21, 24-22, 21-17")
    }

    // MARK: - 3. Cap / Sudden Death (29 平封顶先到 30 胜 & 30-28 封顶前两分胜)

    func testTwentyNineAllCapAwardsGameOnThirtiethPoint() throws {
        var engine = BWFScoreEngine()
        // Win Game 1 for both sides (1-1) so Game 3 at 29-29 is sudden-death match point for both sides
        try scorePoints(&engine, home: 21, away: 10)
        try scorePoints(&engine, home: 10, away: 21)

        // Game 3: alternate points to reach 29-29 without anyone leading by 2 after 20-20
        try scorePoints(&engine, home: 20, away: 20)
        for _ in 0..<9 {
            _ = try engine.recordPoint(for: .home)
            _ = try engine.recordPoint(for: .away)
        }

        XCTAssertEqual(engine.snapshot.displayGameScore, BWFGameScore(home: 29, away: 29))
        XCTAssertEqual(engine.phase, .inGame(gameNumber: 3))
        XCTAssertTrue(engine.snapshot.criticalPoint.isDeuce)
        XCTAssertTrue(engine.snapshot.criticalPoint.isSuddenDeathCapPoint)
        XCTAssertEqual(engine.snapshot.criticalPoint.gamePointSides, [.home, .away])
        XCTAssertEqual(engine.snapshot.criticalPoint.matchPointSides, [.home, .away])
        XCTAssertEqual(engine.snapshot.criticalPoint.criticalPointMetadataToken, "both")

        // 30th point wins immediately by 1-point margin (29-30)
        let capWin = try engine.recordPoint(for: .away)
        XCTAssertEqual(capWin.snapshot.phase, .matchCompleted(winner: .away))
        XCTAssertEqual(capWin.snapshot.displayGameScore, BWFGameScore(home: 29, away: 30))

        // Undo 29-30 -> 29-29, then undo 29-29 -> 29-28, and home scores 30-28 (2-point lead at 30)
        _ = try engine.undoLastPoint()
        _ = try engine.undoLastPoint()
        XCTAssertEqual(engine.snapshot.displayGameScore, BWFGameScore(home: 29, away: 28))
        let thirtyTwentyEight = try engine.recordPoint(for: .home)
        XCTAssertEqual(thirtyTwentyEight.snapshot.phase, .matchCompleted(winner: .home))
        XCTAssertEqual(thirtyTwentyEight.snapshot.displayGameScore, BWFGameScore(home: 30, away: 28))
    }

    // MARK: - 4. Scaled 15-Point & 11-Point Modes (15 / 11 分制缩放规则)

    func testFifteenPointModeDeuceAt14CapAt21AndIntervalAt8() throws {
        var engine = BWFScoreEngine(
            configuration: BWFMatchConfiguration(scoringPreset: .points15)
        )

        // Game 1: mid-game interval at 8
        try scorePoints(&engine, home: 7, away: 5)
        let interval = try engine.recordPoint(for: .home)
        XCTAssertEqual(
            interval.snapshot.phase,
            .midGameInterval(gameNumber: 1, leadingSide: .home, requiresChangeOfEnds: false)
        )

        // Reach 14-14: 15-14 does NOT win; 16-14 wins Game 1
        try scorePoints(&engine, home: 6, away: 9)
        XCTAssertEqual(engine.snapshot.displayGameScore, BWFGameScore(home: 14, away: 14))
        XCTAssertTrue(engine.snapshot.criticalPoint.isDeuce)

        _ = try engine.recordPoint(for: .home)
        XCTAssertEqual(engine.phase, .inGame(gameNumber: 1))
        XCTAssertEqual(engine.snapshot.displayGameScore, BWFGameScore(home: 15, away: 14))

        _ = try engine.recordPoint(for: .home)
        XCTAssertEqual(engine.phase, .betweenGames(completedGame: 1, nextGame: 2, lastGameWinner: .home))
        XCTAssertEqual(engine.snapshot.displayGameScore, BWFGameScore(home: 16, away: 14))

        // Game 2: battle from 14-14 to 20-20 sudden-death cap, then 21-20 wins
        try scorePoints(&engine, home: 14, away: 14)
        for _ in 0..<6 {
            _ = try engine.recordPoint(for: .home)
            _ = try engine.recordPoint(for: .away)
        }
        XCTAssertEqual(engine.snapshot.displayGameScore, BWFGameScore(home: 20, away: 20))
        XCTAssertTrue(engine.snapshot.criticalPoint.isSuddenDeathCapPoint)
        XCTAssertEqual(engine.snapshot.criticalPoint.gamePointSides, [.home, .away])
        XCTAssertEqual(engine.snapshot.criticalPoint.matchPointSides, [.home])

        _ = try engine.recordPoint(for: .home)
        XCTAssertEqual(engine.phase, .matchCompleted(winner: .home))
        XCTAssertEqual(engine.snapshot.formattedScoreline, "16-14, 21-20")
    }

    func testElevenPointModeDeuceAt10CapAt15AndIntervalAt6() throws {
        var engine = BWFScoreEngine(
            configuration: BWFMatchConfiguration(scoringPreset: .points11)
        )

        // Game 1: mid-game interval at 6
        try scorePoints(&engine, home: 5, away: 3)
        let interval = try engine.recordPoint(for: .home)
        XCTAssertEqual(
            interval.snapshot.phase,
            .midGameInterval(gameNumber: 1, leadingSide: .home, requiresChangeOfEnds: false)
        )

        // Reach 10-10: 10-11 does NOT win; 10-12 wins Game 1 for away
        try scorePoints(&engine, home: 4, away: 7)
        XCTAssertEqual(engine.snapshot.displayGameScore, BWFGameScore(home: 10, away: 10))
        XCTAssertTrue(engine.snapshot.criticalPoint.isDeuce)

        _ = try engine.recordPoint(for: .away)
        XCTAssertEqual(engine.phase, .inGame(gameNumber: 1))
        _ = try engine.recordPoint(for: .away)
        XCTAssertEqual(engine.phase, .betweenGames(completedGame: 1, nextGame: 2, lastGameWinner: .away))

        // Game 2: reach 14-14 sudden-death cap, 14-15 clinches match for away
        try scorePoints(&engine, home: 10, away: 10)
        for _ in 0..<4 {
            _ = try engine.recordPoint(for: .home)
            _ = try engine.recordPoint(for: .away)
        }
        XCTAssertEqual(engine.snapshot.displayGameScore, BWFGameScore(home: 14, away: 14))
        XCTAssertTrue(engine.snapshot.criticalPoint.isSuddenDeathCapPoint)

        _ = try engine.recordPoint(for: .away)
        XCTAssertEqual(engine.phase, .matchCompleted(winner: .away))
        XCTAssertEqual(engine.snapshot.formattedScoreline, "10-12, 14-15")
    }

    // MARK: - 5. Singles & Doubles Service Courts (单双打发球轮换与左右发球区)

    func testSinglesServiceCourtFollowsServerScoreParity() throws {
        var engine = BWFScoreEngine(
            configuration: BWFMatchConfiguration(discipline: .singles, initialServer: .home)
        )

        // 0-0: home even -> right
        try assertService(engine, side: .home, court: .right, server: "home_p1", receiver: "away_p1")

        // 1-0: home odd -> left
        _ = try engine.recordPoint(for: .home)
        try assertService(engine, side: .home, court: .left, server: "home_p1", receiver: "away_p1")

        // 1-1: away breaks, away score 1 (odd) -> left
        _ = try engine.recordPoint(for: .away)
        try assertService(engine, side: .away, court: .left, server: "away_p1", receiver: "home_p1")

        // 1-2: away holds, away score 2 (even) -> right
        _ = try engine.recordPoint(for: .away)
        try assertService(engine, side: .away, court: .right, server: "away_p1", receiver: "home_p1")

        // 2-2: home breaks, home score 2 (even) -> right
        _ = try engine.recordPoint(for: .home)
        try assertService(engine, side: .home, court: .right, server: "home_p1", receiver: "away_p1")

        // 2-3: away breaks, away score 3 (odd) -> left
        _ = try engine.recordPoint(for: .away)
        try assertService(engine, side: .away, court: .left, server: "away_p1", receiver: "home_p1")
    }

    func testDoublesServiceRotationSwapsOnlyWhenServingSideScores() throws {
        var engine = BWFScoreEngine(
            configuration: BWFMatchConfiguration(discipline: .doubles, initialServer: .home)
        )

        // 0-0: Home(R:p1, L:p2), Away(R:p1, L:p2) -> home_p1 serves from right to away_p1
        try assertService(engine, side: .home, court: .right, server: "home_p1", receiver: "away_p1")

        // 1-0 (home holds): Home swaps (R:p2, L:p1), Away unchanged -> home_p1 serves from left to away_p2
        _ = try engine.recordPoint(for: .home)
        try assertService(engine, side: .home, court: .left, server: "home_p1", receiver: "away_p2")

        // 1-1 (away breaks): Neither side swaps! Away score 1 (odd -> left) -> away_p2 serves from left to home_p1
        _ = try engine.recordPoint(for: .away)
        try assertService(engine, side: .away, court: .left, server: "away_p2", receiver: "home_p1")

        // 1-2 (away holds): Away swaps (R:p2, L:p1), Home unchanged -> away_p2 continues serving from right to home_p2
        _ = try engine.recordPoint(for: .away)
        try assertService(engine, side: .away, court: .right, server: "away_p2", receiver: "home_p2")

        // 2-2 (home breaks): Neither side swaps! Home score 2 (even -> right) -> partner home_p2 now serves to away_p2
        _ = try engine.recordPoint(for: .home)
        try assertService(engine, side: .home, court: .right, server: "home_p2", receiver: "away_p2")

        // Changing formation mid-game is rejected
        XCTAssertThrowsError(try engine.setDoublesRightCourtPlayer(.first, for: .home)) { error in
            XCTAssertEqual(error as? BWFScoreEngineError, .cannotChangeFormationAfterGameStarted)
        }

        // Finish Game 1 for home (21-2), then customize Game 2 right-court player during betweenGames
        try scorePoints(&engine, home: 19, away: 0)
        XCTAssertEqual(engine.phase, .betweenGames(completedGame: 1, nextGame: 2, lastGameWinner: .home))

        try engine.setDoublesRightCourtPlayer(.second, for: .home)
        try engine.setDoublesRightCourtPlayer(.second, for: .away)
        XCTAssertEqual(engine.phase, .betweenGames(completedGame: 1, nextGame: 2, lastGameWinner: .home))
        try assertService(engine, side: .home, court: .right, server: "home_p2", receiver: "away_p2")

        // Explicit startNextGame preserves the configured Game 2 formations
        _ = try engine.startNextGame()
        XCTAssertEqual(engine.phase, .inGame(gameNumber: 2))
        try assertService(engine, side: .home, court: .right, server: "home_p2", receiver: "away_p2")
    }

    // MARK: - 6. Undo Across Intervals, Games & Match Completion (撤销上一分与跨局回退)

    func testUndoRevertsAcrossMidGameIntervalCrossGameBoundaryAndMatchCompletion() throws {
        var engine = BWFScoreEngine(
            configuration: BWFMatchConfiguration(
                discipline: .doubles,
                scoringPreset: .points11,
                gamesToWin: 2,
                initialServer: .home,
                tracksMidGameInterval: true
            )
        )

        XCTAssertThrowsError(try engine.undoLastPoint()) { error in
            XCTAssertEqual(error as? BWFScoreEngineError, .nothingToUndo)
        }

        // Game 1 -> Away wins 4-11
        try scorePoints(&engine, home: 4, away: 10)
        let snapshotBeforeGame1End = engine.snapshot
        _ = try engine.recordPoint(for: .away)
        XCTAssertEqual(engine.phase, .betweenGames(completedGame: 1, nextGame: 2, lastGameWinner: .away))

        // Start Game 2 explicitly and score 1-0 for home, then undo twice back into Game 1 (4-10)
        _ = try engine.startNextGame()
        _ = try engine.recordPoint(for: .home)
        XCTAssertEqual(engine.snapshot.displayGameNumber, 2)
        XCTAssertEqual(engine.snapshot.displayGameScore, BWFGameScore(home: 1, away: 0))

        // First undo: back to Game 2 0-0
        _ = try engine.undoLastPoint()
        XCTAssertEqual(engine.snapshot.displayGameNumber, 2)
        XCTAssertEqual(engine.snapshot.displayGameScore, .zero)
        XCTAssertEqual(engine.snapshot.gamesWon, BWFGameScore(home: 0, away: 1))

        // Second undo: crosses back into Game 1 at 4-10, restoring completedGames, ends, and doubles formations
        _ = try engine.undoLastPoint()
        XCTAssertEqual(engine.snapshot, snapshotBeforeGame1End)

        // Re-finish Game 1 for away (4-11), win Game 2 for home (11-5) -> Game 3 deciding game
        _ = try engine.recordPoint(for: .away)
        try scorePoints(&engine, home: 11, away: 5)
        XCTAssertEqual(engine.phase, .betweenGames(completedGame: 2, nextGame: 3, lastGameWinner: .home))

        // Game 3: reach 5-4, score 6th point (triggers deciding-game interval + change of ends), then undo
        try scorePoints(&engine, home: 5, away: 4)
        XCTAssertFalse(engine.snapshot.areCourtEndsSwapped)
        _ = try engine.recordPoint(for: .home)
        XCTAssertEqual(
            engine.phase,
            .midGameInterval(gameNumber: 3, leadingSide: .home, requiresChangeOfEnds: true)
        )
        XCTAssertTrue(engine.snapshot.areCourtEndsSwapped)

        _ = try engine.undoLastPoint()
        XCTAssertEqual(engine.phase, .inGame(gameNumber: 3))
        XCTAssertEqual(engine.snapshot.displayGameScore, BWFGameScore(home: 5, away: 4))
        XCTAssertFalse(engine.snapshot.areCourtEndsSwapped)

        // Re-score 6th point -> confirms midGameIntervalTriggered was also rolled back cleanly
        _ = try engine.recordPoint(for: .home)
        XCTAssertEqual(
            engine.phase,
            .midGameInterval(gameNumber: 3, leadingSide: .home, requiresChangeOfEnds: true)
        )
        XCTAssertTrue(engine.snapshot.areCourtEndsSwapped)

        // Finish Game 3 (11-4) -> matchCompleted, then undo accidental match-winning tap!
        try scorePoints(&engine, home: 5, away: 0)
        XCTAssertEqual(engine.phase, .matchCompleted(winner: .home))

        _ = try engine.undoLastPoint()
        XCTAssertEqual(engine.phase, .inGame(gameNumber: 3))
        XCTAssertEqual(engine.snapshot.displayGameScore, BWFGameScore(home: 10, away: 4))
        XCTAssertEqual(engine.snapshot.gamesWon, BWFGameScore(home: 1, away: 1))
        XCTAssertNotNil(engine.snapshot.service)
    }

    // MARK: - 7. Value Semantics & Codable Round-Trip (纯值类型隔离与持久化编解码)

    func testValueTypeCopyIsolationAndCodableRoundTripPreserveUndoHistory() throws {
        var original = BWFScoreEngine(
            configuration: BWFMatchConfiguration(discipline: .doubles, scoringPreset: .points21)
        )
        _ = try original.recordPoint(for: .home)
        _ = try original.recordPoint(for: .away)

        var branched = original
        _ = try branched.recordPoint(for: .home)
        XCTAssertEqual(original.snapshot.displayGameScore, BWFGameScore(home: 1, away: 1))
        XCTAssertEqual(branched.snapshot.displayGameScore, BWFGameScore(home: 2, away: 1))

        let encoded = try JSONEncoder().encode(branched)
        var decoded = try JSONDecoder().decode(BWFScoreEngine.self, from: encoded)
        XCTAssertEqual(decoded, branched)

        _ = try decoded.undoLastPoint()
        XCTAssertEqual(decoded.snapshot, original.snapshot)

        // Malformed DoublesSideFormation JSON with identical right/left slots normalizes safely
        let malformedJSON = Data("{\"rightCourtSlot\":2,\"leftCourtSlot\":2}".utf8)
        let normalizedFormation = try JSONDecoder().decode(DoublesSideFormation.self, from: malformedJSON)
        XCTAssertEqual(normalizedFormation.rightCourtSlot, .second)
        XCTAssertEqual(normalizedFormation.leftCourtSlot, .first)
    }

    // MARK: - 8. SessionEvent, ScoreOverlay & Rally Alignment Contract (对接既有事件与时间线)

    func testSessionEventProjectionCollapsesUndoneTapsAndAlignsRalliesAcrossGames() throws {
        let sessionId = UUID()
        var engine = BWFScoreEngine(
            configuration: BWFMatchConfiguration(
                discipline: .singles,
                scoringPreset: .points11,
                gamesToWin: 2,
                initialServer: .home,
                tracksMidGameInterval: false
            )
        )
        var events: [SessionEvent] = []

        // Pre-seed Game 1 to 9-9 before tracked rallies
        for step in 0..<9 {
            let t1 = SessionTimelineTimestamp(seconds: Double(step * 4 + 1))
            let t2 = SessionTimelineTimestamp(seconds: Double(step * 4 + 2))
            if let ev1 = try engine.recordPoint(for: .home, at: t1, sessionId: sessionId).sessionEvent {
                events.append(ev1)
            }
            if let ev2 = try engine.recordPoint(for: .away, at: t2, sessionId: sessionId).sessionEvent {
                events.append(ev2)
            }
        }

        // Rally A (100s..108s): Home scores to 10-9 (reaches game point)
        events.append(SessionEvent(sessionId: sessionId, timestamp: SessionTimelineTimestamp(seconds: 100), type: .rallyStarted, source: .system))
        events.append(SessionEvent(sessionId: sessionId, timestamp: SessionTimelineTimestamp(seconds: 108), type: .rallyEnded, source: .system))
        let point10 = try engine.recordPoint(for: .home, at: SessionTimelineTimestamp(seconds: 109), sessionId: sessionId)
        let point10Event = try XCTUnwrap(point10.sessionEvent)
        events.append(point10Event)

        XCTAssertEqual(point10Event.type, .scoreChanged)
        XCTAssertEqual(point10Event.source, .scorekeeper)
        XCTAssertEqual(point10.scoreOverlay, ScoreOverlay(homeScore: 10, awayScore: 9))
        XCTAssertEqual(
            point10.makeScoreOverlayEvent(confidence: 0.95),
            ScoreOverlayEvent(timestamp: SessionTimelineTimestamp(seconds: 109), homeScore: 10, awayScore: 9, confidence: 0.95)
        )

        // HighlightScorer directly consumes the emitted SessionEvent.scoreChanged
        let highlightScore = HighlightScorer().score(events: [point10Event])
        XCTAssertTrue(highlightScore.reasons.contains(.scoreChange))
        XCTAssertGreaterThan(highlightScore.score, 0)

        // Accidental tap for away at 112s (10-10), undone at 113s -> should vanish from effective replay timeline
        if let accidental = try engine.recordPoint(for: .away, at: SessionTimelineTimestamp(seconds: 112), sessionId: sessionId).sessionEvent {
            events.append(accidental)
        }
        if let undoEvent = try engine.undoLastPoint(at: SessionTimelineTimestamp(seconds: 113), sessionId: sessionId).sessionEvent {
            events.append(undoEvent)
        }

        // Rally B (120s..129s, played on game point!): Home wins Game 1 (11-9) at 130s
        events.append(SessionEvent(sessionId: sessionId, timestamp: SessionTimelineTimestamp(seconds: 120), type: .rallyStarted, source: .system))
        events.append(SessionEvent(sessionId: sessionId, timestamp: SessionTimelineTimestamp(seconds: 129), type: .rallyEnded, source: .system))
        if let gameWin = try engine.recordPoint(for: .home, at: SessionTimelineTimestamp(seconds: 130), sessionId: sessionId).sessionEvent {
            events.append(gameWin)
        }

        // Rally C (200s..208s): First rally of Game 2 (hands-free scoring without explicit startNextGame event)
        events.append(SessionEvent(sessionId: sessionId, timestamp: SessionTimelineTimestamp(seconds: 200), type: .rallyStarted, source: .system))
        events.append(SessionEvent(sessionId: sessionId, timestamp: SessionTimelineTimestamp(seconds: 208), type: .rallyEnded, source: .system))
        if let game2FirstPoint = try engine.recordPoint(for: .away, at: SessionTimelineTimestamp(seconds: 209), sessionId: sessionId).sessionEvent {
            events.append(game2FirstPoint)
        }

        // Verify accidental 10-10 point at 112.5s is collapsed out of replay scoreboard
        XCTAssertEqual(
            BWFScoreTimelineProjector.scoreOverlay(at: SessionTimelineTimestamp(seconds: 112.5), in: events),
            ScoreOverlay(homeScore: 10, awayScore: 9)
        )
        // During Game 1->2 break (150s), scoreboard still displays Game 1 final 11-9
        XCTAssertEqual(
            BWFScoreTimelineProjector.scoreOverlay(at: SessionTimelineTimestamp(seconds: 150), in: events),
            ScoreOverlay(homeScore: 11, awayScore: 9)
        )
        // Once Game 2 Rally C starts (204s), scoreboard automatically resets to 0-0 before first point is tapped
        XCTAssertEqual(
            BWFScoreTimelineProjector.scoreOverlay(at: SessionTimelineTimestamp(seconds: 204), in: events),
            ScoreOverlay(homeScore: 0, awayScore: 0)
        )
        XCTAssertEqual(
            BWFScoreTimelineProjector.scoreOverlay(at: SessionTimelineTimestamp(seconds: 210), in: events),
            ScoreOverlay(homeScore: 0, awayScore: 1)
        )

        let aligned = BWFScoreTimelineProjector.alignRalliesWithScores(in: events)
        XCTAssertEqual(aligned.count, 3)

        XCTAssertEqual(aligned[0].gameNumber, 1)
        XCTAssertEqual(aligned[0].scoreBefore, BWFGameScore(home: 9, away: 9))
        XCTAssertEqual(aligned[0].scoreAfter, BWFGameScore(home: 10, away: 9))
        XCTAssertEqual(aligned[0].scoringSide, .home)
        XCTAssertFalse(aligned[0].wasGamePointRally)

        XCTAssertEqual(aligned[1].gameNumber, 1)
        XCTAssertEqual(aligned[1].scoreBefore, BWFGameScore(home: 10, away: 9))
        XCTAssertEqual(aligned[1].scoreAfter, BWFGameScore(home: 11, away: 9))
        XCTAssertEqual(aligned[1].scoringSide, .home)
        XCTAssertTrue(aligned[1].wasGamePointRally)

        XCTAssertEqual(aligned[2].gameNumber, 2)
        XCTAssertEqual(aligned[2].scoreBefore, .zero)
        XCTAssertEqual(aligned[2].scoreAfter, BWFGameScore(home: 0, away: 1))
        XCTAssertEqual(aligned[2].scoringSide, .away)
        XCTAssertFalse(aligned[2].wasGamePointRally)
    }

    // MARK: - Helpers

    private func scorePoints(
        _ engine: inout BWFScoreEngine,
        home: Int,
        away: Int
    ) throws {
        // Interleave points up to min(home, away) so neither side prematurely triggers a 21-point game win
        let paired = min(home, away)
        for _ in 0..<paired {
            _ = try engine.recordPoint(for: .home)
            _ = try engine.recordPoint(for: .away)
        }
        if home > paired {
            for _ in 0..<(home - paired) {
                _ = try engine.recordPoint(for: .home)
            }
        }
        if away > paired {
            for _ in 0..<(away - paired) {
                _ = try engine.recordPoint(for: .away)
            }
        }
    }

    private func assertService(
        _ engine: BWFScoreEngine,
        side: MatchSide,
        court: ServiceCourt,
        server: String,
        receiver: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let service = try XCTUnwrap(engine.snapshot.service, file: file, line: line)
        XCTAssertEqual(service.servingSide, side, file: file, line: line)
        XCTAssertEqual(service.serviceCourt, court, file: file, line: line)
        XCTAssertEqual(service.server.metadataToken, server, file: file, line: line)
        XCTAssertEqual(service.receiver.metadataToken, receiver, file: file, line: line)
    }
}
