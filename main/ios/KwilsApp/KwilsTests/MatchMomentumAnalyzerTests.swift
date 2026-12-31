import XCTest
@testable import Kwils

final class MatchMomentumAnalyzerTests: XCTestCase {
    func testLongestScoringRunsAndCurrentMomentum() {
        let points = [
            point(.home, game: 1), point(.home, game: 1), point(.away, game: 1),
            point(.away, game: 1), point(.away, game: 1), point(.home, game: 1)
        ]

        let result = MatchMomentumAnalyzer.analyze(points: points)

        XCTAssertEqual(result.longestScoringRun(for: .home), 2)
        XCTAssertEqual(result.longestScoringRun(for: .away), 3)
        XCTAssertEqual(result.currentMomentumSide, .home)
        XCTAssertEqual(result.currentRun?.pointCount, 1)
    }

    func testScoringRunTurningPointsPointToRunStartsAndResetByGame() {
        let points = [
            point(.home, game: 1), point(.home, game: 1), point(.away, game: 1),
            point(.away, game: 2), point(.away, game: 2), point(.away, game: 2)
        ]

        let result = MatchMomentumAnalyzer.analyze(points: points)

        XCTAssertEqual(result.turningPoints, [
            MatchMomentumTurningPoint(pointIndex: 0, gameNumber: 1, side: .home, runLength: 2),
            MatchMomentumTurningPoint(pointIndex: 3, gameNumber: 2, side: .away, runLength: 3)
        ])
        XCTAssertEqual(result.longestScoringRun(for: .away), 3)
    }

    func testLongRallyWinRatesIncludeSampleCountAndUseConfigurableThreshold() {
        let points = [
            point(.home, game: 1, duration: 18), point(.away, game: 1, duration: 20),
            point(.away, game: 1, duration: 24), point(.home, game: 1),
            point(.home, game: 1, duration: 9)
        ]
        let config = MatchMomentumConfiguration(longRallyThresholdSeconds: 20, minimumLongRallySamples: 2)

        let result = MatchMomentumAnalyzer.analyze(points: points, configuration: config)

        XCTAssertEqual(result.longRallies.sampleCount, 2)
        XCTAssertEqual(result.longRallies.winsBySide[.home], 0)
        XCTAssertEqual(result.longRallies.winsBySide[.away], 2)
        XCTAssertNotNil(result.longRallies.winRateBySide)
        XCTAssertEqual(result.longRallies.winRateBySide?[.home], Optional(0.0))
        XCTAssertEqual(result.longRallies.winRateBySide?[.away], Optional(1.0))
    }

    func testLongRallyRateRemainsUnavailableBelowMinimumSampleCount() {
        let result = MatchMomentumAnalyzer.analyze(
            points: [point(.home, game: 1, duration: 30), point(.away, game: 1, duration: 10)],
            configuration: MatchMomentumConfiguration(minimumLongRallySamples: 2)
        )

        XCTAssertEqual(result.longRallies.sampleCount, 1)
        XCTAssertNil(result.longRallies.winRateBySide)
    }

    func testEmptyInputReturnsExplicitEmptySummaryWithoutRatesOrMomentum() {
        let result = MatchMomentumAnalyzer.analyze(points: [])

        XCTAssertTrue(result.isEmpty)
        XCTAssertEqual(result.pointCount, 0)
        XCTAssertEqual(result.longestScoringRun(for: .home), 0)
        XCTAssertNil(result.currentRun)
        XCTAssertEqual(result.longRallies.sampleCount, 0)
        XCTAssertNil(result.longRallies.winRateBySide)
        XCTAssertTrue(result.turningPoints.isEmpty)
    }

    private func point(_ side: MatchSide, game: Int, duration: TimeInterval? = nil) -> MatchMomentumPoint {
        MatchMomentumPoint(winningSide: side, rallyDurationSeconds: duration, gameNumber: game)
    }
}
