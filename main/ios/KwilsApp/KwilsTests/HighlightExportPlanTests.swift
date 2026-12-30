import XCTest
@testable import Kwils

final class HighlightExportPlanTests: XCTestCase {
    func testSortsRalliesByStartTime() {
        let plan = HighlightExportPlanner.makePlan(from: [
            rally(20, 24, label: "final"),
            rally(2, 5, label: "opening"),
            rally(10, 12, label: "middle")
        ])

        XCTAssertEqual(plan.segments.map(\.startSeconds), [2, 10, 20])
        XCTAssertEqual(plan.totalDurationSeconds, 9)
    }

    func testMergesOverlappingAndAdjacentRalliesAndCombinesContext() {
        let plan = HighlightExportPlanner.makePlan(from: [
            rally(10, 16, label: "long rally", side: .home),
            rally(15, 19, label: "match point", side: .away),
            rally(19, 22, label: "match point", side: .home),
            rally(25, 28, label: "separate")
        ])

        XCTAssertEqual(plan.segments.count, 2)
        XCTAssertEqual(plan.segments[0].startSeconds, 10)
        XCTAssertEqual(plan.segments[0].endSeconds, 22)
        XCTAssertEqual(plan.segments[0].labels, ["long rally", "match point"])
        XCTAssertEqual(plan.segments[0].scoringSides, [.home, .away])
        XCTAssertEqual(plan.segments[1].startSeconds, 25)
    }

    func testUsesConfigurableMergeGap() {
        let plan = HighlightExportPlanner.makePlan(
            from: [rally(1, 4), rally(6, 8)],
            configuration: .init(mergeGapSeconds: 2)
        )

        XCTAssertEqual(plan.segments.count, 1)
        XCTAssertEqual(plan.segments[0].durationSeconds, 7)
    }

    func testFiltersShortAndInvalidRallies() {
        let plan = HighlightExportPlanner.makePlan(
            from: [
                rally(0, 1.9, label: "short"),
                rally(3, 6, label: "kept"),
                rally(8, 8),
                rally(-2, 1),
                rally(10, .infinity)
            ],
            configuration: .init(minimumRallyDurationSeconds: 2)
        )

        XCTAssertEqual(plan.segments.count, 1)
        XCTAssertEqual(plan.segments[0].labels, ["kept"])
        XCTAssertEqual(plan.totalDurationSeconds, 3)
    }

    func testCapsTotalDurationAndCountsShortenedAndOmittedSegments() {
        let plan = HighlightExportPlanner.makePlan(
            from: [rally(0, 5), rally(10, 14), rally(20, 25)],
            configuration: .init(maximumTotalDurationSeconds: 7)
        )

        XCTAssertEqual(plan.segments.count, 2)
        XCTAssertEqual(plan.segments[0].durationSeconds, 5)
        XCTAssertEqual(plan.segments[1].startSeconds, 10)
        XCTAssertEqual(plan.segments[1].endSeconds, 12)
        XCTAssertEqual(plan.totalDurationSeconds, 7)
        XCTAssertEqual(plan.truncatedSegmentCount, 2)
    }

    func testEmptyInputReturnsHonestEmptyPlan() {
        let plan = HighlightExportPlanner.makePlan(from: [])

        XCTAssertTrue(plan.isEmpty)
        XCTAssertEqual(plan.totalDurationSeconds, 0)
        XCTAssertEqual(plan.truncatedSegmentCount, 0)
    }

    private func rally(
        _ start: TimeInterval,
        _ end: TimeInterval,
        label: String? = nil,
        side: MatchSide? = nil
    ) -> HighlightRallyInterval {
        HighlightRallyInterval(
            startSeconds: start,
            endSeconds: end,
            labels: label.map { [$0] } ?? [],
            scoringSide: side
        )
    }
}
