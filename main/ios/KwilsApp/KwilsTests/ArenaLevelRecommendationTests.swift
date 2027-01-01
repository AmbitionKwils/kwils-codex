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

    func testLocalHistoryCountsOnlyUniqueCompletedScoredMatches() async throws {
        let current = try makeLocalAnalysis(scoredPoints: 11, side: .home)
        let guest = try makeLocalAnalysis(scoredPoints: 11, side: .away)
        let unfinished = try makeLocalAnalysis(scoredPoints: 1, side: .home)
        let summaryOnly = try makeLocalAnalysis(scoredPoints: 0, side: .home)
        let alias = UUID()
        let mismatched = UUID()
        let corrupted = UUID()
        let reader = AnalysisReader(results: [
            current.sessionId: current,
            guest.sessionId: guest,
            unfinished.sessionId: unfinished,
            summaryOnly.sessionId: summaryOnly,
            alias: current,
            mismatched: guest
        ], corruptAssetID: corrupted)
        let candidates = [
            candidate(current.sessionId),
            candidate(guest.sessionId),
            candidate(unfinished.sessionId),
            candidate(summaryOnly.sessionId),
            candidate(alias, hasSessionID: false),
            candidate(mismatched),
            candidate(corrupted),
            candidate(UUID())
        ]

        let history = try await ArenaLevelLocalHistoryLoader(analysisReader: reader).load(candidates: candidates)

        XCTAssertEqual(history.completedMatchLevels, [nil, nil])
        XCTAssertTrue(history.hasUnreadableAnalysis)
        XCTAssertNil(try history.recommendation(selfAssessment: nil))
        XCTAssertEqual(
            try history.recommendation(selfAssessment: 6),
            .unknown(.fewerThanRequiredMatches(required: 5, actual: 2))
        )
    }

    func testFiveLocalMatchesWithoutRecordedLevelsDoNotReuseSelfAssessmentAsSamples() async throws {
        let matches = try (0..<5).map { _ in try makeLocalAnalysis(scoredPoints: 11, side: .home) }
        let reader = AnalysisReader(results: Dictionary(uniqueKeysWithValues: matches.map { ($0.sessionId, $0) }))
        let loader = ArenaLevelLocalHistoryLoader(analysisReader: reader)

        let history = try await loader.load(candidates: matches.map { candidate($0.sessionId) })

        XCTAssertEqual(history.completedMatchLevels.count, 5)
        XCTAssertFalse(history.hasUnreadableAnalysis)
        XCTAssertEqual(
            try history.recommendation(selfAssessment: 6),
            .unknown(.fewerThanRequiredLevelSamples(required: 5, actual: 0))
        )
    }

    private struct AnalysisReader: SessionAnalysisReading {
        let results: [UUID: SessionAnalysis]
        var corruptAssetID: UUID? = nil

        func loadAnalysis(sessionID: UUID?, assetID: UUID?, localVideoURL: URL?) async -> SessionAnalysisLookupResult {
            guard let assetID else { return .missing }
            if assetID == corruptAssetID { return .failed(.corruptedPayload("invalid JSON")) }
            guard let analysis = results[assetID] else { return .missing }
            return .loaded(analysis, sourceURL: URL(fileURLWithPath: "/fixture/metadata/analysis.json"))
        }
    }

    private func candidate(_ id: UUID, hasSessionID: Bool = true) -> ProfileCareerSessionCandidate {
        ProfileCareerSessionCandidate(
            id: id,
            sessionID: hasSessionID ? id : nil,
            assetID: id,
            title: "本机羽毛球比赛",
            courtName: "",
            recordedAt: .now,
            duration: 120,
            localVideoURL: nil,
            legacyScoreline: "11-0"
        )
    }

    private func makeLocalAnalysis(scoredPoints: Int, side: MatchSide) throws -> SessionAnalysis {
        let id = UUID()
        var engine = BWFScoreEngine(
            configuration: BWFMatchConfiguration(discipline: .singles, scoringPreset: .points11, gamesToWin: 1)
        )
        try engine.startMatch()
        let events = try (0..<scoredPoints).map { index in
            if case .midGameInterval = engine.snapshot.phase {
                try engine.resumeFromInterval()
            }
            return try engine.recordPoint(for: side, at: SessionTimelineTimestamp(seconds: Double(index + 1)))
                .makeSessionEvent(sessionId: id, source: .scorekeeper)
        }
        return SessionAnalysis(
            sessionId: id,
            analysisVersion: "arena-level-test",
            modelVersions: [:],
            status: .completed,
            startedAt: nil,
            completedAt: nil,
            summary: SessionAnalysisSummary(rallyCount: nil, highlightCount: 0, scoreline: "11-0", notes: []),
            events: events,
            highlights: [],
            playerMetrics: [],
            quality: AnalysisQuality(
                analyzedDuration: SessionTimelineTimestamp(seconds: 120),
                coverage: nil,
                calibrationConfidence: nil,
                warnings: []
            )
        )
    }

    private func recommend(selfAssessment: Int, levels: [Int?]) throws -> ArenaLevelRecommendation {
        try ArenaLevelRecommendationEngine.recommend(
            selfAssessment: selfAssessment,
            completedMatchLevels: levels
        )
    }
}
