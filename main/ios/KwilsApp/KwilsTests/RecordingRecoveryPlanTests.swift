import XCTest
@testable import Kwils

final class RecordingRecoveryPlanTests: XCTestCase {
    func testCompleteManifestKeepsAllSegmentsAndAllowsCompletePreview() {
        let plan = RecordingRecoveryPlan.make(
            segments: [segment(1, duration: 20), segment(2, duration: 20)],
            expectedDuration: 40
        )

        XCTAssertEqual(plan.actions, [.keep(sequence: 1, segmentIndex: 0), .keep(sequence: 2, segmentIndex: 1)])
        XCTAssertEqual(plan.previewStatus, .complete)
        XCTAssertTrue(plan.canGeneratePreview)
        XCTAssertFalse(plan.previewIsIncomplete)
        XCTAssertTrue(plan.userMessage.contains("完整预览"))
    }

    func testMissingSegmentAddsPlaceholderAndPreviewIsExplicitlyIncomplete() {
        let plan = RecordingRecoveryPlan.make(
            segments: [segment(1, duration: 20), segment(3, duration: 20)],
            expectedDuration: 40
        )

        XCTAssertTrue(plan.actions.contains(.missingPlaceholder(sequence: 2)))
        XCTAssertEqual(plan.previewStatus, .incomplete)
        XCTAssertTrue(plan.userMessage.contains("缺失分段"))
        XCTAssertTrue(plan.userMessage.contains("不完整"))
    }

    func testDuplicateKeepsFirstAndIsolatesLaterEntry() {
        let plan = RecordingRecoveryPlan.make(
            segments: [segment(1, duration: 10), segment(1, duration: 10), segment(2, duration: 10)],
            expectedDuration: 30
        )

        XCTAssertTrue(plan.actions.contains(.keep(sequence: 1, segmentIndex: 0)))
        XCTAssertTrue(plan.actions.contains(.isolateDuplicate(sequence: 1, segmentIndex: 1, keepSegmentIndex: 0)))
        XCTAssertTrue(plan.userMessage.contains("隔离"))
        XCTAssertTrue(plan.userMessage.contains("不会删除"))
    }

    func testAbnormalSegmentsAreFlaggedAndExcludedFromPreview() {
        let plan = RecordingRecoveryPlan.make(
            segments: [
                segment(1, duration: 0, fileSize: 0, isReadable: false),
                segment(2, duration: 10)
            ],
            expectedDuration: 10
        )

        XCTAssertTrue(plan.actions.contains(
            .review(sequence: 1, segmentIndex: 0, issues: [.zeroDuration, .zeroBytes, .unreadable])
        ))
        XCTAssertTrue(plan.actions.contains(.keep(sequence: 2, segmentIndex: 1)))
        XCTAssertEqual(plan.previewStatus, .incomplete)
        XCTAssertTrue(plan.userMessage.contains("暂不纳入预览"))
    }

    func testEmptyManifestHasNoPreviewAndExplainsNoDeletion() {
        let plan = RecordingRecoveryPlan.make(segments: [], expectedDuration: 40)

        XCTAssertEqual(plan.actions, [])
        XCTAssertEqual(plan.previewStatus, .unavailable)
        XCTAssertFalse(plan.canGeneratePreview)
        XCTAssertTrue(plan.userMessage.contains("无法生成预览"))
        XCTAssertTrue(plan.userMessage.contains("不会删除任何文件"))
    }

    func testRecoveryNoticeShowsCountsAndOffersKeepInSequenceOrder() {
        let plan = RecordingRecoveryPlan.make(
            segments: [segment(4, duration: 5), segment(1, duration: 10), segment(1, duration: 10),
                       segment(3, duration: 0, isReadable: false)],
            expectedDuration: 30
        )
        let notice = RecordingRecoveryNotice(sessionID: UUID(), createdAt: .now, plan: plan)

        XCTAssertEqual(notice.keptSegmentIndices, [1, 0])
        XCTAssertEqual(notice.reviewCount, 1)
        XCTAssertEqual(notice.duplicateCount, 1)
        XCTAssertEqual(notice.missingCount, 1)
        XCTAssertEqual(notice.actions, [.keep, .discard])
        XCTAssertTrue(notice.detail.contains("不完整"))
    }

    func testNoticeWithOnlyDamagedSegmentsOrEmptyManifestCannotKeep() {
        for segments in [[], [segment(1, duration: 0, fileSize: 0, isReadable: false)]] {
            let plan = RecordingRecoveryPlan.make(segments: segments, expectedDuration: 30)
            let notice = RecordingRecoveryNotice(sessionID: UUID(), createdAt: .now, plan: plan)

            XCTAssertEqual(notice.actions, [.discard])
            XCTAssertTrue(notice.keptSegmentIndices.isEmpty)
        }
    }

    private func segment(
        _ sequence: Int,
        duration: TimeInterval,
        fileSize: Int64 = 1_024,
        isReadable: Bool = true
    ) -> RecordingSegmentIntegrityInput {
        RecordingSegmentIntegrityInput(
            sequence: sequence,
            duration: duration,
            fileSize: fileSize,
            isReadable: isReadable
        )
    }
}
