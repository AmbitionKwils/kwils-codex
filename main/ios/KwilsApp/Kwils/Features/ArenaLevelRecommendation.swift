import Foundation

enum ArenaLevelRecommendationError: Error, Equatable {
    case invalidSelfAssessment
    case invalidMatchLevel(index: Int)
}

enum ArenaLevelUnknownReason: Equatable {
    case fewerThanRequiredMatches(required: Int, actual: Int)
    case fewerThanRequiredLevelSamples(required: Int, actual: Int)
}

enum ArenaLevelRecommendation: Equatable {
    case unknown(ArenaLevelUnknownReason)
    case recommended(level: Int, sampleCount: Int)
}

struct ArenaLevelRecommendationEngine {
    static let levelRange = BWFScoreEventMetadataKey.matchLevelRange
    static let requiredMatchCount = 5

    /// Requires five completed matches and five usable level observations.
    /// The median prevents a single unusual match from dominating the result.
    static func recommend(
        selfAssessment: Int,
        completedMatchLevels: [Int?]
    ) throws -> ArenaLevelRecommendation {
        guard levelRange.contains(selfAssessment) else {
            throw ArenaLevelRecommendationError.invalidSelfAssessment
        }

        for (index, level) in completedMatchLevels.enumerated() {
            if let level, !levelRange.contains(level) {
                throw ArenaLevelRecommendationError.invalidMatchLevel(index: index)
            }
        }

        guard completedMatchLevels.count >= requiredMatchCount else {
            return .unknown(.fewerThanRequiredMatches(
                required: requiredMatchCount,
                actual: completedMatchLevels.count
            ))
        }

        let samples = completedMatchLevels.compactMap { $0 }.sorted()
        guard samples.count >= requiredMatchCount else {
            return .unknown(.fewerThanRequiredLevelSamples(
                required: requiredMatchCount,
                actual: samples.count
            ))
        }

        let middle = samples.count / 2
        let median: Int
        if samples.count.isMultiple(of: 2) {
            median = (samples[middle - 1] + samples[middle] + 1) / 2
        } else {
            median = samples[middle]
        }
        return .recommended(level: median, sampleCount: samples.count)
    }
}
