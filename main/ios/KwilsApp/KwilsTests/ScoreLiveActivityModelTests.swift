import XCTest
@testable import Kwils

final class ScoreLiveActivityModelTests: XCTestCase {
    func testServingSideFollowsEngineServiceChanges() throws {
        var engine = BWFScoreEngine(configuration: BWFMatchConfiguration(initialServer: .home))
        XCTAssertEqual(ScoreLiveActivityModel(snapshot: engine.snapshot).servingSide, .home)

        _ = try engine.recordPoint(for: .away)
        XCTAssertEqual(ScoreLiveActivityModel(snapshot: engine.snapshot).servingSide, .away)

        _ = try engine.recordPoint(for: .home)
        XCTAssertEqual(ScoreLiveActivityModel(snapshot: engine.snapshot).servingSide, .home)
    }

    func testGamePointAndMatchPointFlagsComeFromEngineCriticalPoint() throws {
        var engine = newElevenPointMatch()
        try score(&engine, home: 10, away: 9)

        let model = ScoreLiveActivityModel(snapshot: engine.snapshot)
        XCTAssertEqual(model.currentGameScore, BWFGameScore(home: 10, away: 9))
        XCTAssertTrue(model.isGamePoint)
        XCTAssertFalse(model.isMatchPoint)
    }

    func testDecidingGameCanShowBothGamePointAndMatchPoint() throws {
        var engine = newElevenPointMatch()
        try score(&engine, home: 11, away: 0)
        try score(&engine, home: 0, away: 11)
        try score(&engine, home: 10, away: 10)

        // 10-10 is deuce in the 11-point preset: the next point only makes
        // it 11-10, and BWF scoring requires a two-point lead after deuce,
        // so neither side holds game point (or match point) yet.
        let deuceModel = ScoreLiveActivityModel(snapshot: engine.snapshot)
        XCTAssertEqual(deuceModel.gameNumber, 3)
        XCTAssertEqual(deuceModel.gamesWon, BWFGameScore(home: 1, away: 1))
        XCTAssertEqual(deuceModel.currentGameScore, BWFGameScore(home: 10, away: 10))
        XCTAssertFalse(deuceModel.isGamePoint)
        XCTAssertFalse(deuceModel.isMatchPoint)
        XCTAssertFalse(deuceModel.isMatchCompleted)

        // 11-10: one more home point wins the deciding game 12-10 and with
        // it the match, so game point and match point hold together.
        try score(&engine, home: 1, away: 0)

        let model = ScoreLiveActivityModel(snapshot: engine.snapshot)
        XCTAssertEqual(model.gameNumber, 3)
        XCTAssertEqual(model.gamesWon, BWFGameScore(home: 1, away: 1))
        XCTAssertEqual(model.currentGameScore, BWFGameScore(home: 11, away: 10))
        XCTAssertTrue(model.isGamePoint)
        XCTAssertTrue(model.isMatchPoint)
        XCTAssertFalse(model.isMatchCompleted)
    }

    func testCompletedMatchHasWinnerAndNoServingSide() throws {
        var engine = newElevenPointMatch()
        try score(&engine, home: 11, away: 0)
        try score(&engine, home: 11, away: 0)

        let model = ScoreLiveActivityModel(snapshot: engine.snapshot)
        XCTAssertEqual(model.gamesWon, BWFGameScore(home: 2, away: 0))
        XCTAssertEqual(model.currentGameScore, BWFGameScore(home: 11, away: 0))
        XCTAssertNil(model.servingSide)
        XCTAssertFalse(model.isGamePoint)
        XCTAssertFalse(model.isMatchPoint)
        XCTAssertTrue(model.isMatchCompleted)
        XCTAssertEqual(model.matchWinner, .home)
    }

    private func newElevenPointMatch() -> BWFScoreEngine {
        BWFScoreEngine(
            configuration: BWFMatchConfiguration(
                scoringPreset: .points11,
                gamesToWin: 2,
                initialServer: .home,
                tracksMidGameInterval: false
            )
        )
    }

    private func score(_ engine: inout BWFScoreEngine, home: Int, away: Int) throws {
        for _ in 0..<home {
            _ = try engine.recordPoint(for: .home)
        }
        for _ in 0..<away {
            _ = try engine.recordPoint(for: .away)
        }
    }
}
