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
                history.completedMatchLevels.append(
                    contentsOf: ProfileCareerAggregator.completedMatchLevels(from: analysis.events)
                )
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
