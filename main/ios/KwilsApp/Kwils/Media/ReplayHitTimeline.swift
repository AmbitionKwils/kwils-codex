import Foundation

struct ReplayHitCandidate: Identifiable, Sendable {
    /// Stable identity supplied with the candidate.
    let id: UUID
    /// Seconds since master session start, aligned by the caller before projection.
    let sessionSeconds: TimeInterval
    /// Optional confidence of the supporting detections.
    let confidence: Double?
    /// Producer identifier supplied with the candidate.
    let source: String
}

struct ReplayHitTimelineItem: Identifiable, Hashable, Sendable {
    let id: UUID
    let timestamp: SessionTimelineTimestamp
    /// Supporting detection confidence in 0...1. Nil indicates unknown confidence.
    let confidence: Double?
    let source: String

    var playbackSeekSeconds: TimeInterval { timestamp.seconds }
    var title: String { "击球候选（测试版）" }
}

enum ReplayHitTimelineBuilder {
    /// Projects candidates for one recording with a known, positive playback duration.
    /// An optional recorded rally window includes its start and excludes its end.
    static func build(
        from candidates: [ReplayHitCandidate],
        playbackDuration: TimeInterval,
        rallyWindow: Range<SessionTimelineTimestamp>? = nil
    ) -> [ReplayHitTimelineItem] {
        guard playbackDuration.isFinite, playbackDuration > 0 else { return [] }

        let items = candidates.compactMap { candidate -> ReplayHitTimelineItem? in
            let seconds = candidate.sessionSeconds
            guard seconds.isFinite, seconds >= 0, seconds <= playbackDuration,
                  let microseconds = Int64(exactly: (seconds * 1_000_000).rounded()) else {
                return nil
            }
            let roundedTimestamp = SessionTimelineTimestamp(microseconds: microseconds)
            // Step back when the nearest microsecond would put the seek after the candidate.
            let timestamp = roundedTimestamp.seconds > seconds
                ? SessionTimelineTimestamp(microseconds: microseconds - 1)
                : roundedTimestamp
            guard timestamp.seconds <= seconds else { return nil }
            if let rallyWindow, !rallyWindow.contains(timestamp) { return nil }

            let confidence = candidate.confidence.flatMap { score in
                (0...1).contains(score) ? score : nil
            }
            return ReplayHitTimelineItem(
                id: candidate.id,
                timestamp: timestamp,
                confidence: confidence,
                source: candidate.source
            )
        }
        // Swift's stable sort preserves the producer's ordering for equal timestamps.
        return items.sorted { $0.timestamp < $1.timestamp }
    }
}
