import Foundation

struct RecordingRecoveryPlan: Equatable, Sendable {
    enum SegmentIssue: Equatable, Sendable {
        case zeroDuration
        case zeroBytes
        case unreadable
        case invalidSequence
    }

    enum SegmentAction: Equatable, Sendable {
        case keep(sequence: Int, segmentIndex: Int)
        case isolateDuplicate(sequence: Int, segmentIndex: Int, keepSegmentIndex: Int)
        case review(sequence: Int, segmentIndex: Int, issues: [SegmentIssue])
        case missingPlaceholder(sequence: Int)
    }

    enum PreviewStatus: Equatable, Sendable {
        case unavailable
        case complete
        case incomplete
    }

    let actions: [SegmentAction]
    let previewStatus: PreviewStatus
    let integrityReport: RecordingIntegrityReport
    let userMessage: String

    var canGeneratePreview: Bool { previewStatus != .unavailable }
    var previewIsIncomplete: Bool { previewStatus == .incomplete }

    static func make(
        segments: [RecordingSegmentIntegrityInput],
        expectedDuration: TimeInterval,
        allowedDurationDeviation: TimeInterval = 1,
        expectedSegmentCount: Int? = nil
    ) -> RecordingRecoveryPlan {
        let report = RecordingIntegrityChecker.check(
            segments: segments,
            expectedDuration: expectedDuration,
            allowedDurationDeviation: allowedDurationDeviation,
            expectedSegmentCount: expectedSegmentCount
        )
        let missingSequences = report.issues.reduce(into: Set<Int>()) { result, issue in
            if case .missingSegments(let sequences) = issue {
                result.formUnion(sequences)
            }
        }
        let duplicateSequences = report.issues.reduce(into: Set<Int>()) { result, issue in
            if case .duplicateSegments(let sequences) = issue {
                result.formUnion(sequences)
            }
        }
        let zeroDurationSequences = issueSequences(in: report) { issue in
            if case .zeroDurationSegments(let values) = issue { return values }
            return nil
        }
        let zeroByteSequences = issueSequences(in: report) { issue in
            if case .zeroByteSegments(let values) = issue { return values }
            return nil
        }
        let unreadableSequences = issueSequences(in: report) { issue in
            if case .unreadableSegments(let values) = issue { return values }
            return nil
        }
        let invalidSequences = issueSequences(in: report) { issue in
            if case .invalidSequenceSegments(let values) = issue { return values }
            return nil
        }
        let firstIndexBySequence = Dictionary(segments.enumerated().map { ($0.element.sequence, $0.offset) }, uniquingKeysWith: min)

        var actions = segments.enumerated().map { index, segment -> SegmentAction in
            var issues: [SegmentIssue] = []
            if zeroDurationSequences.contains(segment.sequence) { issues.append(.zeroDuration) }
            if zeroByteSequences.contains(segment.sequence) { issues.append(.zeroBytes) }
            if unreadableSequences.contains(segment.sequence) { issues.append(.unreadable) }
            if invalidSequences.contains(segment.sequence) { issues.append(.invalidSequence) }

            if duplicateSequences.contains(segment.sequence),
               let retainedIndex = firstIndexBySequence[segment.sequence],
               retainedIndex != index {
                return .isolateDuplicate(
                    sequence: segment.sequence,
                    segmentIndex: index,
                    keepSegmentIndex: retainedIndex
                )
            }
            if !issues.isEmpty {
                return .review(sequence: segment.sequence, segmentIndex: index, issues: issues)
            }
            return .keep(sequence: segment.sequence, segmentIndex: index)
        }
        actions.append(contentsOf: missingSequences.sorted().map(SegmentAction.missingPlaceholder))

        let hasPreviewSegment = actions.contains { action in
            if case .keep = action { return true }
            return false
        }
        let previewStatus: PreviewStatus
        if !hasPreviewSegment {
            previewStatus = .unavailable
        } else if report.isComplete {
            previewStatus = .complete
        } else {
            previewStatus = .incomplete
        }

        let message = makeUserMessage(
            report: report,
            actions: actions,
            previewStatus: previewStatus
        )
        return RecordingRecoveryPlan(
            actions: actions,
            previewStatus: previewStatus,
            integrityReport: report,
            userMessage: message
        )
    }

    private static func issueSequences(
        in report: RecordingIntegrityReport,
        matching extract: (RecordingIntegrityReport.Issue) -> [Int]?
    ) -> Set<Int> {
        report.issues.reduce(into: Set<Int>()) { result, issue in
            if let sequences = extract(issue) { result.formUnion(sequences) }
        }
    }

    private static func makeUserMessage(
        report: RecordingIntegrityReport,
        actions: [SegmentAction],
        previewStatus: PreviewStatus
    ) -> String {
        if report.issues == [.emptyManifest] {
            return "没有找到录像分段清单，暂时无法生成预览。请检查本地录像记录；恢复计划不会删除任何文件。"
        }

        var lines: [String] = []
        let keptCount = actions.reduce(into: 0) { count, action in
            if case .keep = action { count += 1 }
        }
        if keptCount > 0 {
            lines.append("恢复计划保留(keptCount)个可用分段。")
        }
        if actions.contains(where: { if case .isolateDuplicate = $0 { return true }; return false }) {
            lines.append("重复分段会单独隔离核对，不会删除。")
        }
        if actions.contains(where: { if case .review = $0 { return true }; return false }) {
            lines.append("零时长、无数据、不可读或序号无效的分段建议先检查并保留原文件，暂不纳入预览。")
        }
        if actions.contains(where: { if case .missingPlaceholder = $0 { return true }; return false }) {
            lines.append("计划已为缺失分段保留占位说明，录像内容不会被伪装为完整。")
        }

        switch previewStatus {
        case .unavailable:
            lines.append("当前没有可用分段，暂时无法生成预览。")
        case .complete:
            lines.append("分段完整，可以生成完整预览。")
        case .incomplete:
            lines.append("可以生成不完整预览；预览会明确标记为不完整。")
        }
        if report.issues.contains(where: { if case .durationDeviation = $0 { return true }; return false }) {
            lines.append(report.userMessage.components(separatedBy: "\n").last ?? "录像时长与预期不符。")
        }
        return lines.joined(separator: "\n")
    }
}
