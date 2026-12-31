import Foundation

struct ReplayRallyStatistics: Equatable, Sendable {
    struct Rally: Identifiable, Equatable, Sendable {
        /// ID of the rally's opening event in the session timeline.
        let id: UUID
        let durationSeconds: TimeInterval
        let shotCount: Int?
    }

    let rallies: [Rally]
    let ralliesWithKnownShotCount: Int
    let averageShotCount: Double?
    let averageDurationSeconds: TimeInterval?
    let longestByShotCount: Rally?
    let longestByDuration: Rally?

    /// Aggregates completed rally windows for a single recording, in timeline order.
    /// Only explicit positive counts keyed by rally start event ID contribute to shot metrics.
    /// Among tied rallies, the earliest is returned.
    static func summarize(
        sessionID: UUID,
        events: [SessionEvent],
        shotCountsByRallyID: [UUID: Int] = [:]
    ) -> Self {
        let sessionEvents = events.filter { $0.sessionId == sessionID }
        let windows = BWFScoreTimelineProjector.alignRalliesWithScores(in: sessionEvents)
        var rallies: [Rally] = []
        var knownShotCount = 0
        var totalShots = 0.0
        var totalDuration: TimeInterval = 0
        var longestByShotCount: Rally?
        var longestByDuration: Rally?

        for window in windows {
            let start = window.startTime.microseconds
            let end = window.endTime.microseconds
            guard start >= 0, end > start else { continue }

            let duration = TimeInterval(end - start) / 1_000_000
            let shotCount = shotCountsByRallyID[window.id].flatMap { $0 > 0 ? $0 : nil }
            let rally = Rally(id: window.id, durationSeconds: duration, shotCount: shotCount)
            rallies.append(rally)
            totalDuration += duration
            if duration > (longestByDuration?.durationSeconds ?? 0) {
                longestByDuration = rally
            }
            if let shotCount {
                knownShotCount += 1
                totalShots += Double(shotCount)
                if shotCount > (longestByShotCount?.shotCount ?? 0) {
                    longestByShotCount = rally
                }
            }
        }

        return Self(
            rallies: rallies,
            ralliesWithKnownShotCount: knownShotCount,
            averageShotCount: knownShotCount > 0 ? totalShots / Double(knownShotCount) : nil,
            averageDurationSeconds: rallies.isEmpty ? nil : totalDuration / Double(rallies.count),
            longestByShotCount: longestByShotCount,
            longestByDuration: longestByDuration
        )
    }
}
