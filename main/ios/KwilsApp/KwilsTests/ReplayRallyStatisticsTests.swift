import XCTest
@testable import Kwils

final class ReplayRallyStatisticsTests: XCTestCase {
    private let sessionID = UUID()

    func testReportsChronologicalRalliesAndSeparateLongestMetrics() {
        let first = event(.rallyStarted, at: 0)
        let second = event(.rallyStarted, at: 6)
        let third = event(.rallyStarted, at: 20)
        let result = ReplayRallyStatistics.summarize(
            sessionID: sessionID,
            events: [
                event(.rallyEnded, at: 24), second, event(.rallyEnded, at: 16),
                event(.rallyEnded, at: 3), third, first
            ],
            shotCountsByRallyID: [first.id: 15, third.id: 8]
        )

        XCTAssertEqual(result.rallies.map(\.id), [first.id, second.id, third.id])
        XCTAssertEqual(result.rallies.map(\.durationSeconds), [3, 10, 4])
        XCTAssertEqual(result.rallies.map(\.shotCount), [15, nil, 8])
        XCTAssertEqual(result.ralliesWithKnownShotCount, 2)
        XCTAssertEqual(result.averageShotCount, 11.5)
        XCTAssertEqual(result.averageDurationSeconds, 17.0 / 3.0)
        XCTAssertEqual(result.longestByShotCount?.id, first.id)
        XCTAssertEqual(result.longestByDuration?.id, second.id)
    }

    func testReturnsUnknownMetricsForEmptySession() {
        let result = ReplayRallyStatistics.summarize(sessionID: sessionID, events: [])

        XCTAssertTrue(result.rallies.isEmpty)
        XCTAssertEqual(result.ralliesWithKnownShotCount, 0)
        XCTAssertNil(result.averageShotCount)
        XCTAssertNil(result.averageDurationSeconds)
        XCTAssertNil(result.longestByShotCount)
        XCTAssertNil(result.longestByDuration)
    }

    func testKeepsDurationWhenShotCountsAreMissingOrInvalid() {
        let first = event(.rallyStarted, at: 0)
        let second = event(.rallyStarted, at: 4)
        let third = event(.rallyStarted, at: 8)
        let smash = event(.smashCandidate, at: 1)
        let result = ReplayRallyStatistics.summarize(
            sessionID: sessionID,
            events: [
                first, smash, event(.shuttleDetected, at: 2), event(.rallyEnded, at: 3),
                second, event(.rallyEnded, at: 7), third, event(.rallyEnded, at: 10)
            ],
            shotCountsByRallyID: [first.id: 0, second.id: -4, smash.id: 1]
        )

        XCTAssertEqual(result.rallies.map(\.shotCount), [nil, nil, nil])
        XCTAssertEqual(result.ralliesWithKnownShotCount, 0)
        XCTAssertNil(result.averageShotCount)
        XCTAssertNil(result.longestByShotCount)
        XCTAssertEqual(result.averageDurationSeconds, 8.0 / 3.0)
    }

    func testDoesNotInventWindowsFromUnpairedEventsOrScoreChanges() throws {
        let open = event(.rallyStarted, at: 6)
        var scoreEngine = BWFScoreEngine(configuration: BWFMatchConfiguration(
            discipline: .singles,
            scoringPreset: .points21,
            gamesToWin: 2,
            initialServer: .home,
            tracksMidGameInterval: true
        ))
        let point = try scoreEngine.recordPoint(
            for: .home,
            at: SessionTimelineTimestamp(seconds: 10),
            sessionId: sessionID
        )
        let score = try XCTUnwrap(point.sessionEvent)
        let result = ReplayRallyStatistics.summarize(
            sessionID: sessionID,
            events: [event(.rallyEnded, at: 2), open, score],
            shotCountsByRallyID: [open.id: 4, score.id: 5]
        )

        XCTAssertTrue(result.rallies.isEmpty)
        XCTAssertNil(result.averageDurationSeconds)
        XCTAssertNil(result.averageShotCount)
    }

    func testIgnoresZeroDurationAndDoesNotPairAcrossSessions() {
        let zeroDuration = event(.rallyStarted, at: 1.5)
        let open = event(.rallyStarted, at: 3)
        let result = ReplayRallyStatistics.summarize(
            sessionID: sessionID,
            events: [
                zeroDuration, event(.rallyEnded, at: 1.5), open,
                event(.rallyEnded, at: 4, sessionID: UUID())
            ],
            shotCountsByRallyID: [zeroDuration.id: 1, open.id: 2]
        )

        XCTAssertTrue(result.rallies.isEmpty)
        XCTAssertNil(result.longestByDuration)
        XCTAssertNil(result.longestByShotCount)
    }

    func testUsesEarliestRallyWhenMetricsTieAtFractionalDuration() {
        let first = event(.rallyStarted, at: 0.125)
        let second = event(.rallyStarted, at: 2)
        let result = ReplayRallyStatistics.summarize(
            sessionID: sessionID,
            events: [second, event(.rallyEnded, at: 2.5), event(.rallyEnded, at: 0.625), first],
            shotCountsByRallyID: [first.id: 1, second.id: 1]
        )

        XCTAssertEqual(result.averageDurationSeconds, 0.5)
        XCTAssertEqual(result.averageShotCount, 1)
        XCTAssertEqual(result.longestByDuration?.id, first.id)
        XCTAssertEqual(result.longestByShotCount?.id, first.id)
    }

    private func event(_ type: SessionEventType, at seconds: TimeInterval, sessionID: UUID? = nil) -> SessionEvent {
        SessionEvent(
            sessionId: sessionID ?? self.sessionID,
            timestamp: SessionTimelineTimestamp(seconds: seconds),
            type: type,
            source: .system
        )
    }
}
