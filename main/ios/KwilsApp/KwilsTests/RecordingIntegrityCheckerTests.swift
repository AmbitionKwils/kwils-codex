import XCTest
@testable import Kwils

final class RecordingIntegrityCheckerTests: XCTestCase {
    func testCompleteManifestMatchesExpectedDuration() {
        let report = RecordingIntegrityChecker.check(
            segments: [segment(1, duration: 30), segment(2, duration: 30)],
            expectedDuration: 60
        )

        XCTAssertTrue(report.isComplete)
        XCTAssertEqual(report.actualDuration, 60)
        XCTAssertEqual(report.userMessage, "录像分段完整，时长与预期一致。")
    }

    func testMissingSegmentsAreListedAndExplainRecovery() {
        let report = RecordingIntegrityChecker.check(
            segments: [segment(1, duration: 20), segment(3, duration: 20)],
            expectedDuration: 40
        )

        XCTAssertFalse(report.isComplete)
        XCTAssertTrue(report.issues.contains(.missingSegments([2])))
        XCTAssertTrue(report.userMessage.contains("缺少第2段"))
        XCTAssertTrue(report.userMessage.contains("恢复"))
    }

    func testDuplicateSequenceIsReported() {
        let report = RecordingIntegrityChecker.check(
            segments: [segment(1, duration: 10), segment(1, duration: 10)],
            expectedDuration: 20
        )

        XCTAssertTrue(report.issues.contains(.duplicateSegments([1])))
        XCTAssertTrue(report.userMessage.contains("重复"))
    }

    func testZeroDurationZeroBytesUnreadableAndDurationDeviationAreReportedTogether() {
        let report = RecordingIntegrityChecker.check(
            segments: [
                segment(1, duration: 0, fileSize: 0, isReadable: false),
                segment(2, duration: 10)
            ],
            expectedDuration: 30,
            allowedDurationDeviation: 2
        )

        XCTAssertTrue(report.issues.contains(.zeroDurationSegments([1])))
        XCTAssertTrue(report.issues.contains(.zeroByteSegments([1])))
        XCTAssertTrue(report.issues.contains(.unreadableSegments([1])))
        XCTAssertTrue(report.issues.contains(.durationDeviation(actual: 10, expected: 30, allowed: 2)))
        XCTAssertTrue(report.userMessage.contains("无法读取"))
        XCTAssertTrue(report.userMessage.contains("总时长"))
    }

    func testEmptyManifestReportsMissingRecoveryData() {
        let report = RecordingIntegrityChecker.check(segments: [], expectedDuration: 60)

        XCTAssertFalse(report.isComplete)
        XCTAssertEqual(report.issues, [.emptyManifest])
        XCTAssertTrue(report.userMessage.contains("没有找到录像分段清单"))
    }

    func testExpectedSegmentCountDetectsMissingTrailingSegment() {
        let report = RecordingIntegrityChecker.check(
            segments: [segment(1, duration: 10), segment(2, duration: 10)],
            expectedDuration: 20,
            expectedSegmentCount: 3
        )

        XCTAssertTrue(report.issues.contains(.missingSegments([3])))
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
