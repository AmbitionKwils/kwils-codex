import XCTest
@testable import Kwils

final class ArenaLevelRecommendationTests: XCTestCase {
    func testSelfAssessmentMustBeWithinOneToSeven() {
        XCTAssertThrowsError(try recommend(selfAssessment: 0, levels: [])) {
            XCTAssertEqual($0 as? ArenaLevelRecommendationError, .invalidSelfAssessment)
        }
        XCTAssertThrowsError(try recommend(selfAssessment: 8, levels: [])) {
            XCTAssertEqual($0 as? ArenaLevelRecommendationError, .invalidSelfAssessment)
        }
    }

    func testMatchLevelOutsideOneToSevenIsRejected() {
        XCTAssertThrowsError(try recommend(selfAssessment: 3, levels: [1, 2, 8, 4, 5])) {
            XCTAssertEqual($0 as? ArenaLevelRecommendationError, .invalidMatchLevel(index: 2))
        }
    }

    func testFewerThanFiveMatchesIsUnknown() throws {
        let result = try recommend(selfAssessment: 3, levels: [1, 2, 3, 4])

        XCTAssertEqual(result, .unknown(.fewerThanRequiredMatches(required: 5, actual: 4)))
    }

    func testFiveMatchesWithMissingLevelDataRemainsUnknown() throws {
        let result = try recommend(selfAssessment: 3, levels: [1, 2, nil, 4, 5])

        XCTAssertEqual(result, .unknown(.fewerThanRequiredLevelSamples(required: 5, actual: 4)))
    }

    func testFiveUsableMatchesProduceRecommendationFromMedian() throws {
        let result = try recommend(selfAssessment: 2, levels: [1, 5, 3, 7, 3])

        XCTAssertEqual(result, .recommended(level: 3, sampleCount: 5))
    }

    func testRecommendationUsesAllUsableSamplesAndResistsOutlier() throws {
        let result = try recommend(selfAssessment: 4, levels: [4, 4, 4, 4, 4, 7])

        XCTAssertEqual(result, .recommended(level: 4, sampleCount: 6))
    }

    private func recommend(selfAssessment: Int, levels: [Int?]) throws -> ArenaLevelRecommendation {
        try ArenaLevelRecommendationEngine.recommend(
            selfAssessment: selfAssessment,
            completedMatchLevels: levels
        )
    }
}
