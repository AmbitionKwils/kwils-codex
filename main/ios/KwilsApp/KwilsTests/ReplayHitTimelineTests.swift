import XCTest
@testable import Kwils

final class ReplayHitTimelineTests: XCTestCase {
    func testProjectsCandidatesChronologicallyWithStableTiesAndProvenance() {
        let later = candidate(at: 4, confidence: 0.8)
        let first = candidate(at: 1.25, confidence: 0.35)
        let tied = candidate(at: 1.25, confidence: 0.9, source: "alternate_detector")

        let items = ReplayHitTimelineBuilder.build(from: [later, first, tied], playbackDuration: 5)

        XCTAssertEqual(items.map(\.id), [first.id, tied.id, later.id])
        XCTAssertEqual(items.map(\.playbackSeekSeconds), [1.25, 1.25, 4])
        XCTAssertEqual(items.map(\.source), [first.source, tied.source, later.source])
        XCTAssertEqual(items.map(\.confidence), [0.35, 0.9, 0.8])
        XCTAssertEqual(items.map(\.title), Array(repeating: "击球候选（测试版）", count: 3))
    }

    func testDropsOutOfBoundsAndNonFiniteTimesWithoutClamping() {
        let start = candidate(at: 0)
        let end = candidate(at: 5)
        let invalid: [TimeInterval] = [-0.0000001, 5.0000001, .nan, .infinity, -.infinity]
        let candidates = invalid.map { candidate(at: $0) } + [end, start]

        let items = ReplayHitTimelineBuilder.build(from: candidates, playbackDuration: 5)

        XCTAssertEqual(items.map(\.id), [start.id, end.id])
        XCTAssertEqual(items.map(\.playbackSeekSeconds), [0, 5])
    }

    func testSubMicrosecondTimeStaysInPlaybackBounds() throws {
        let duration = 2.0000009
        let items = ReplayHitTimelineBuilder.build(from: [candidate(at: duration)], playbackDuration: duration)
        let item = try XCTUnwrap(items.first)
        XCTAssertEqual(item.timestamp.microseconds, 2_000_000)
        XCTAssertLessThanOrEqual(item.playbackSeekSeconds, duration)
    }

    func testFiniteTimeTooLargeForSessionTimestampIsSkipped() {
        let hugeTime = Double.greatestFiniteMagnitude
        let items = ReplayHitTimelineBuilder.build(from: [candidate(at: hugeTime)], playbackDuration: hugeTime)
        XCTAssertTrue(items.isEmpty)
    }

    func testUnknownConfidenceDoesNotDiscardCandidatesOrBecomeZero() {
        let scores: [Double?] = [nil, -0.01, 1.01, .nan, .infinity, -.infinity, 0, 1]
        let candidates = scores.map { candidate(at: 2, confidence: $0) }

        let items = ReplayHitTimelineBuilder.build(from: candidates, playbackDuration: 5)

        XCTAssertEqual(items.map(\.id), candidates.map(\.id))
        XCTAssertEqual(items.map(\.confidence), [nil, nil, nil, nil, nil, nil, 0, 1])
    }

    func testRecordedRallyWindowKeepsOnlyCandidatesFromStartUntilEnd() {
        let start = candidate(at: 1.000001)
        let inside = candidate(at: 2.5)
        let window = SessionTimelineTimestamp(microseconds: 1_000_001)..<SessionTimelineTimestamp(seconds: 3)
        let items = ReplayHitTimelineBuilder.build(
            from: [candidate(at: 1.0000009), start, inside, candidate(at: 3), candidate(at: 3.1)],
            playbackDuration: 5,
            rallyWindow: window
        )

        XCTAssertEqual(items.map(\.id), [start.id, inside.id])
        XCTAssertEqual(items.map(\.playbackSeekSeconds), [1.000001, 2.5])
    }

    func testMissingCandidatesOrInvalidPlaybackDurationProduceNoItems() {
        XCTAssertTrue(ReplayHitTimelineBuilder.build(from: [], playbackDuration: 5).isEmpty)
        let candidates = [candidate(at: 0)]
        let invalidDurations: [TimeInterval] = [0, -1, .nan, .infinity]
        for duration in invalidDurations {
            XCTAssertTrue(ReplayHitTimelineBuilder.build(from: candidates, playbackDuration: duration).isEmpty)
        }
    }

    private func candidate(
        at seconds: TimeInterval,
        confidence: Double? = nil,
        source: String = "shuttle_trajectory"
    ) -> ReplayHitCandidate {
        ReplayHitCandidate(id: UUID(), sessionSeconds: seconds, confidence: confidence, source: source)
    }
}
