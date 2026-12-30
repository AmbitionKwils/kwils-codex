import Foundation

struct RecordingSegmentIntegrityInput: Equatable, Sendable {
    let sequence: Int
    let duration: TimeInterval
    let fileSize: Int64
    let isReadable: Bool

    init(sequence: Int, duration: TimeInterval, fileSize: Int64, isReadable: Bool) {
        self.sequence = sequence
        self.duration = duration
        self.fileSize = fileSize
        self.isReadable = isReadable
    }
}

struct RecordingIntegrityReport: Equatable, Sendable {
    enum Issue: Equatable, Sendable {
        case emptyManifest
        case missingSegments([Int])
        case duplicateSegments([Int])
        case zeroDurationSegments([Int])
        case zeroByteSegments([Int])
        case unreadableSegments([Int])
        case invalidSequenceSegments([Int])
        case durationDeviation(actual: TimeInterval, expected: TimeInterval, allowed: TimeInterval)
    }

    let issues: [Issue]
    let actualDuration: TimeInterval
    let expectedDuration: TimeInterval

    var isComplete: Bool { issues.isEmpty }

    var userMessage: String {
        guard !issues.isEmpty else {
            return "录像分段完整，时长与预期一致。"
        }

        return issues.map { issue in
            switch issue {
            case .emptyManifest:
                return "没有找到录像分段清单。请先尝试恢复录像记录；如果仍为空，请检查本地存储空间。"
            case .missingSegments(let sequences):
                return "缺少第\(formatSequences(sequences))段。请尝试恢复中断的录像，并确认录制期间设备没有断电或存储空间不足。"
            case .duplicateSegments(let sequences):
                return "第\(formatSequences(sequences))段出现重复记录。请重新扫描录像清单，再保留一份有效分段。"
            case .zeroDurationSegments(let sequences):
                return "第\(formatSequences(sequences))段时长为零或无效。请尝试重新恢复该分段；无法恢复时可保留其他有效分段。"
            case .zeroByteSegments(let sequences):
                return "第\(formatSequences(sequences))段没有有效数据。请检查本地存储，并尝试从恢复记录中重新取得该分段。"
            case .unreadableSegments(let sequences):
                return "第\(formatSequences(sequences))段当前无法读取。请稍后重试恢复，并避免清理 Kwils 的本地录像数据。"
            case .invalidSequenceSegments(let sequences):
                return "分段序号\(formatSequences(sequences))无效。请重新扫描录像清单后再试。"
            case .durationDeviation(let actual, let expected, _):
                return "录像总时长与预期不符（当前\(formatDuration(actual))，预期\(formatDuration(expected))）。请检查是否有分段未完成或未恢复。"
            }
        }.joined(separator: "\n")
    }

    private func formatSequences(_ sequences: [Int]) -> String {
        sequences.map(String.init).joined(separator: "、")
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        guard duration.isFinite, duration >= 0 else { return "时长无效" }
        return "\(Int(duration.rounded()))秒"
    }
}

enum RecordingIntegrityChecker {
    static func check(
        segments: [RecordingSegmentIntegrityInput],
        expectedDuration: TimeInterval,
        allowedDurationDeviation: TimeInterval = 1,
        expectedSegmentCount: Int? = nil
    ) -> RecordingIntegrityReport {
        guard !segments.isEmpty else {
            return RecordingIntegrityReport(
                issues: [.emptyManifest],
                actualDuration: 0,
                expectedDuration: expectedDuration
            )
        }

        let groupedSequences = Dictionary(grouping: segments, by: \.sequence)
        let validSequences = groupedSequences.keys.filter { $0 > 0 }
        let lastExpectedSequence = max(expectedSegmentCount ?? 0, validSequences.max() ?? 0)
        let missingSequences = lastExpectedSequence > 0
            ? (1...lastExpectedSequence).filter { groupedSequences[$0] == nil }
            : []
        let duplicateSequences = groupedSequences
            .filter { $0.value.count > 1 }
            .map(\.key)
            .sorted()
        let invalidSequenceNumbers = groupedSequences.keys.filter { $0 <= 0 }.sorted()
        let zeroDurationSequences = segments
            .filter { !$0.duration.isFinite || $0.duration <= 0 }
            .map(\.sequence)
            .sorted()
        let zeroByteSequences = segments
            .filter { $0.fileSize <= 0 }
            .map(\.sequence)
            .sorted()
        let unreadableSequences = segments
            .filter { !$0.isReadable }
            .map(\.sequence)
            .sorted()
        let actualDuration = segments.reduce(0) { total, segment in
            guard segment.duration.isFinite, segment.duration > 0 else { return total }
            return total + segment.duration
        }

        var issues: [RecordingIntegrityReport.Issue] = []
        if !missingSequences.isEmpty { issues.append(.missingSegments(missingSequences)) }
        if !duplicateSequences.isEmpty { issues.append(.duplicateSegments(duplicateSequences)) }
        if !zeroDurationSequences.isEmpty { issues.append(.zeroDurationSegments(zeroDurationSequences)) }
        if !zeroByteSequences.isEmpty { issues.append(.zeroByteSegments(zeroByteSequences)) }
        if !unreadableSequences.isEmpty { issues.append(.unreadableSegments(unreadableSequences)) }
        if !invalidSequenceNumbers.isEmpty { issues.append(.invalidSequenceSegments(invalidSequenceNumbers)) }

        let allowedDeviation = max(0, allowedDurationDeviation)
        if expectedDuration.isFinite,
           expectedDuration >= 0,
           abs(actualDuration - expectedDuration) > allowedDeviation {
            issues.append(
                .durationDeviation(
                    actual: actualDuration,
                    expected: expectedDuration,
                    allowed: allowedDeviation
                )
            )
        }

        return RecordingIntegrityReport(
            issues: issues,
            actualDuration: actualDuration,
            expectedDuration: expectedDuration
        )
    }
}
