import XCTest
@testable import Kwils

final class ReplayMomentumTests: XCTestCase {
    private let sessionID = UUID()

    private func events(_ sides: [MatchSide]) throws -> [SessionEvent] {
        var engine = BWFScoreEngine()
        return try sides.enumerated().map { index, side in
            let mutation = try engine.recordPoint(
                for: side, at: .init(seconds: Double(index + 1) * 5), sessionId: sessionID
            )
            return try XCTUnwrap(mutation.sessionEvent)
        }
    }

    private func games(_ events: [SessionEvent]) -> [ReplayMomentumGame] {
        ReplayMomentumGame.project(ReplayScoreTimelineBuilder.build(from: events))
    }

    func testTurnTargetsFirstEffectivePointAndIncludesWholeScoreRange() throws {
        let scores = try events([.home, .away, .away, .home, .home, .home])
        let game = try XCTUnwrap(games(scores.reversed()).first)
        guard case .analyzed(let analysis, let turns) = game.summary else {
            return XCTFail("Expected two scoring runs")
        }
        XCTAssertEqual(analysis.longestScoringRun(for: .home), 3)
        XCTAssertEqual(analysis.longestScoringRun(for: .away), 2)
        XCTAssertEqual(turns.map(\.id), [scores[1].id, scores[3].id])
        XCTAssertEqual(turns.map(\.target.timestampSeconds), [10, 20])
        let first = try XCTUnwrap(turns.first)
        XCTAssertEqual(first.before, BWFGameScore(home: 1, away: 0))
        XCTAssertEqual(first.after, BWFGameScore(home: 1, away: 2))
        XCTAssertTrue(first.canSeek(duration: 11))
        XCTAssertFalse(first.canSeek(duration: 10))
        XCTAssertFalse(first.canSeek(duration: .nan))
    }

    func testGameMarkerAndUndoDoNotShiftTargetOrJoinGames() throws {
        var engine = BWFScoreEngine(configuration: BWFMatchConfiguration(
            discipline: .singles, scoringPreset: .points11, gamesToWin: 2, initialServer: .home
        ))
        var scores: [SessionEvent] = []
        for second in 1...11 {
            let point = try engine.recordPoint(for: .home, at: .init(seconds: Double(second)), sessionId: sessionID)
            scores.append(try XCTUnwrap(point.sessionEvent))
        }
        let start = try engine.startNextGame(at: .init(seconds: 12), sessionId: sessionID)
        scores.append(try XCTUnwrap(start.sessionEvent))
        let error = try engine.recordPoint(for: .away, at: .init(seconds: 13), sessionId: sessionID)
        scores.append(try XCTUnwrap(error.sessionEvent))
        let undo = try engine.undoLastPoint(at: .init(seconds: 14), sessionId: sessionID)
        scores.append(try XCTUnwrap(undo.sessionEvent))
        for second in 15...16 {
            let point = try engine.recordPoint(for: .home, at: .init(seconds: Double(second)), sessionId: sessionID)
            scores.append(try XCTUnwrap(point.sessionEvent))
        }
        let result = games(scores)
        XCTAssertEqual(result.map(\.id), [1, 2])
        let second = try XCTUnwrap(result.last)
        guard case .analyzed(let analysis, let turns) = second.summary else {
            return XCTFail("Expected second game")
        }
        XCTAssertEqual(analysis.pointCount, 2)
        XCTAssertEqual(turns.map(\.target.timestampSeconds), [15])
        XCTAssertEqual(turns.first?.before, .zero)
    }

    func testMissingSparseAndAlternatingScores() throws {
        XCTAssertTrue(games([]).isEmpty)
        XCTAssertEqual(games(try events([.away])).first?.summary, .insufficient)
        let game = try XCTUnwrap(games(events([.home, .away, .home])).first)
        guard case .analyzed(_, let turns) = game.summary else {
            return XCTFail("Alternating points are valid observations")
        }
        XCTAssertTrue(turns.isEmpty)
    }

    func testGapOrMissingSideCannotCreateRun() throws {
        let scores = try events([.home, .away, .home])
        XCTAssertEqual(games([scores[0], scores[2]]).first?.summary, .incomplete)
        var metadata = scores[1].metadata
        metadata.removeValue(forKey: BWFScoreEventMetadataKey.scoringSide)
        let unknown = SessionEvent(
            sessionId: sessionID, timestamp: scores[1].timestamp,
            type: .scoreChanged, source: .scorekeeper, metadata: metadata
        )
        XCTAssertEqual(games([scores[0], unknown, scores[2]]).first?.summary, .incomplete)
    }
}
