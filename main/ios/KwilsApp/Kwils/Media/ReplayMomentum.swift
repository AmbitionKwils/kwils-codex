import Foundation

struct ReplayMomentumGame: Identifiable, Equatable, Sendable {
    struct Turn: Identifiable, Equatable, Sendable {
        let point: MatchMomentumTurningPoint
        let target: ReplayScoreEventItem
        let before: BWFGameScore
        let after: BWFGameScore

        var id: UUID { target.id }

        func canSeek(duration: TimeInterval) -> Bool {
            duration.isFinite && target.timestampSeconds >= 0 && target.timestampSeconds < duration
        }
    }

    enum Summary: Equatable, Sendable {
        case incomplete
        case insufficient
        case analyzed(MatchMomentumAnalysis, [Turn])
    }

    let id: Int
    let summary: Summary

    static func project(_ timeline: ReplayScoreTimeline) -> [Self] {
        timeline.availableGames.map { game in
            let items = timeline.filteredItems(filter: .all, gameNumber: game)
            return Self(id: game, summary: summarize(items))
        }
    }

    private static func summarize(_ items: [ReplayScoreEventItem]) -> Summary {
        let configuration = MatchMomentumConfiguration()
        var previous = BWFGameScore.zero
        var points: [MatchMomentumPoint] = []
        var events: [(item: ReplayScoreEventItem, before: BWFGameScore)] = []

        // Keep analyzer indices aligned with effective points only. Never bridge a missing score.
        for item in items {
            if item.isGameStartMarker {
                guard points.isEmpty else { return .incomplete }
                previous = item.score
                continue
            }
            guard let side = item.scoringSide, previous.score(for: side) < Int.max else {
                return .incomplete
            }
            var expected = previous
            expected.increment(side)
            guard expected == item.score else { return .incomplete }
            events.append((item, previous))
            points.append(MatchMomentumPoint(winningSide: side, gameNumber: item.gameNumber))
            previous = item.score
        }

        guard points.count >= configuration.minimumScoringRunLength else { return .insufficient }
        let analysis = MatchMomentumAnalyzer.analyze(points: points, configuration: configuration)
        let turns = analysis.turningPoints.map { point in
            let first = events[point.pointIndex]
            let last = events[point.pointIndex + point.runLength - 1]
            return Turn(point: point, target: first.item, before: first.before, after: last.item.score)
        }
        return .analyzed(analysis, turns)
    }
}
