import Foundation

struct ArenaLevelMatchHistory: Equatable {
    var completedMatchLevels: [Int?] = []
    var hasUnreadableAnalysis = false

    func recommendation(selfAssessment: Int?) throws -> ArenaLevelRecommendation? {
        guard let selfAssessment else { return nil }
        return try ArenaLevelRecommendationEngine.recommend(
            selfAssessment: selfAssessment,
            completedMatchLevels: completedMatchLevels
        )
    }
}

struct ArenaLevelLocalHistoryLoader: Sendable {
    var analysisReader: any SessionAnalysisReading = LocalSessionAnalysisReader()

    func load(candidates: [ProfileCareerSessionCandidate]) async throws -> ArenaLevelMatchHistory {
        var history = ArenaLevelMatchHistory()
        var seenSessionIDs = Set<UUID>()

        for candidate in candidates {
            try Task.checkCancellation()
            let lookup = await analysisReader.loadAnalysis(
                sessionID: candidate.sessionID,
                assetID: candidate.assetID,
                localVideoURL: candidate.localVideoURL
            )
            switch lookup {
            case .loaded(let analysis, _):
                if let sessionID = candidate.sessionID, sessionID != analysis.sessionId {
                    history.hasUnreadableAnalysis = true
                    continue
                }
                // Bridge recordings and multi-camera assets can share the same analysis file.
                guard seenSessionIDs.insert(analysis.sessionId).inserted else { continue }
                let record = ProfileCareerAggregator.evaluateSession(
                    ProfileCareerSessionInput(
                        id: candidate.id,
                        sessionID: analysis.sessionId,
                        title: candidate.title,
                        recordedAt: candidate.recordedAt,
                        duration: candidate.duration,
                        analysis: analysis
                    )
                )
                // Local score events establish completion. They carry no per-match player level.
                history.completedMatchLevels.append(contentsOf: repeatElement(nil, count: record.wins + record.losses))
            case .missing:
                break
            case .failed:
                history.hasUnreadableAnalysis = true
            }
        }

        try Task.checkCancellation()
        return history
    }
}
