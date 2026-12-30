import Foundation

/// A rally window and the optional context that should travel with it into an export plan.
struct HighlightRallyInterval: Equatable, Sendable {
    let startSeconds: TimeInterval
    let endSeconds: TimeInterval
    let labels: [String]
    let scoringSide: MatchSide?

    init(
        startSeconds: TimeInterval,
        endSeconds: TimeInterval,
        labels: [String] = [],
        scoringSide: MatchSide? = nil
    ) {
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.labels = labels
        self.scoringSide = scoringSide
    }

    var durationSeconds: TimeInterval {
        endSeconds - startSeconds
    }
}

/// A merged source-media window in playback order.
struct HighlightExportSegment: Equatable, Sendable {
    let startSeconds: TimeInterval
    let endSeconds: TimeInterval
    let labels: [String]
    let scoringSides: [MatchSide]

    var durationSeconds: TimeInterval {
        endSeconds - startSeconds
    }
}

/// A deterministic export plan. It describes ranges only; it does not imply that media was exported.
struct HighlightExportPlan: Equatable, Sendable {
    let segments: [HighlightExportSegment]
    let totalDurationSeconds: TimeInterval
    /// Number of merged segments that were shortened or omitted by the total-duration limit.
    let truncatedSegmentCount: Int

    var isEmpty: Bool { segments.isEmpty }
}

struct HighlightExportPlanConfiguration: Equatable, Sendable {
    var minimumRallyDurationSeconds: TimeInterval
    var mergeGapSeconds: TimeInterval
    var maximumTotalDurationSeconds: TimeInterval

    init(
        minimumRallyDurationSeconds: TimeInterval = 0,
        mergeGapSeconds: TimeInterval = 0,
        maximumTotalDurationSeconds: TimeInterval = .greatestFiniteMagnitude
    ) {
        self.minimumRallyDurationSeconds = minimumRallyDurationSeconds
        self.mergeGapSeconds = mergeGapSeconds
        self.maximumTotalDurationSeconds = maximumTotalDurationSeconds
    }
}

enum HighlightExportPlanner {
    static func makePlan(
        from rallies: [HighlightRallyInterval],
        configuration: HighlightExportPlanConfiguration = HighlightExportPlanConfiguration()
    ) -> HighlightExportPlan {
        let validConfiguration = configuration.minimumRallyDurationSeconds.isFinite
            && configuration.minimumRallyDurationSeconds >= 0
            && configuration.mergeGapSeconds.isFinite
            && configuration.mergeGapSeconds >= 0
            && configuration.maximumTotalDurationSeconds.isFinite
            && configuration.maximumTotalDurationSeconds >= 0

        guard validConfiguration else {
            return HighlightExportPlan(segments: [], totalDurationSeconds: 0, truncatedSegmentCount: 0)
        }

        let eligibleRallies = rallies
            .filter { rally in
                rally.startSeconds.isFinite
                    && rally.endSeconds.isFinite
                    && rally.startSeconds >= 0
                    && rally.endSeconds > rally.startSeconds
                    && rally.durationSeconds >= configuration.minimumRallyDurationSeconds
            }
            .sorted {
                if $0.startSeconds == $1.startSeconds {
                    return $0.endSeconds < $1.endSeconds
                }
                return $0.startSeconds < $1.startSeconds
            }

        guard let first = eligibleRallies.first else {
            return HighlightExportPlan(segments: [], totalDurationSeconds: 0, truncatedSegmentCount: 0)
        }

        var merged = [MergedWindow(rally: first)]
        for rally in eligibleRallies.dropFirst() {
            guard var current = merged.popLast() else { continue }
            if rally.startSeconds - current.endSeconds <= configuration.mergeGapSeconds {
                current.endSeconds = max(current.endSeconds, rally.endSeconds)
                current.addContext(from: rally)
                merged.append(current)
            } else {
                merged.append(current)
                merged.append(MergedWindow(rally: rally))
            }
        }

        var remainingDuration = configuration.maximumTotalDurationSeconds
        var plannedSegments: [HighlightExportSegment] = []
        var truncatedCount = 0

        for window in merged {
            let duration = window.endSeconds - window.startSeconds
            guard remainingDuration > 0 else {
                truncatedCount += 1
                continue
            }

            let includedDuration = min(duration, remainingDuration)
            plannedSegments.append(HighlightExportSegment(
                startSeconds: window.startSeconds,
                endSeconds: window.startSeconds + includedDuration,
                labels: window.labels,
                scoringSides: window.scoringSides
            ))
            remainingDuration -= includedDuration
            if includedDuration < duration {
                truncatedCount += 1
            }
        }

        let totalDuration = plannedSegments.reduce(0) { $0 + $1.durationSeconds }
        return HighlightExportPlan(
            segments: plannedSegments,
            totalDurationSeconds: totalDuration,
            truncatedSegmentCount: truncatedCount
        )
    }
}

private struct MergedWindow {
    let startSeconds: TimeInterval
    var endSeconds: TimeInterval
    var labels: [String]
    var scoringSides: [MatchSide]

    init(rally: HighlightRallyInterval) {
        startSeconds = rally.startSeconds
        endSeconds = rally.endSeconds
        labels = Self.uniqueLabels(rally.labels)
        scoringSides = rally.scoringSide.map { [$0] } ?? []
    }

    mutating func addContext(from rally: HighlightRallyInterval) {
        for label in Self.uniqueLabels(rally.labels) where !labels.contains(label) {
            labels.append(label)
        }
        if let scoringSide = rally.scoringSide, !scoringSides.contains(scoringSide) {
            scoringSides.append(scoringSide)
        }
    }

    private static func uniqueLabels(_ values: [String]) -> [String] {
        values.reduce(into: []) { result, value in
            if !value.isEmpty, !result.contains(value) {
                result.append(value)
            }
        }
    }
}
