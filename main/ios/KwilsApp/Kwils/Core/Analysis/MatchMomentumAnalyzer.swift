import Foundation

struct MatchMomentumPoint: Hashable, Sendable {
    let winningSide: MatchSide
    let rallyDurationSeconds: TimeInterval?
    let gameNumber: Int

    init(winningSide: MatchSide, rallyDurationSeconds: TimeInterval? = nil, gameNumber: Int) {
        self.winningSide = winningSide
        self.rallyDurationSeconds = rallyDurationSeconds
        self.gameNumber = gameNumber
    }
}

struct MatchMomentumConfiguration: Hashable, Sendable {
    let longRallyThresholdSeconds: TimeInterval
    let minimumLongRallySamples: Int
    let minimumScoringRunLength: Int

    init(
        longRallyThresholdSeconds: TimeInterval = 20,
        minimumLongRallySamples: Int = 3,
        minimumScoringRunLength: Int = 2
    ) {
        self.longRallyThresholdSeconds = max(0, longRallyThresholdSeconds)
        self.minimumLongRallySamples = max(1, minimumLongRallySamples)
        self.minimumScoringRunLength = max(2, minimumScoringRunLength)
    }
}

struct MatchMomentumSideSummary: Hashable, Sendable {
    let side: MatchSide
    let longestScoringRun: Int
}

struct MatchMomentumCurrentRun: Hashable, Sendable {
    let side: MatchSide
    let pointCount: Int
    let gameNumber: Int
}

struct MatchMomentumTurningPoint: Hashable, Sendable {
    let pointIndex: Int
    let gameNumber: Int
    let side: MatchSide
    let runLength: Int
}

struct MatchMomentumLongRallySummary: Hashable, Sendable {
    let thresholdSeconds: TimeInterval
    let sampleCount: Int
    let winsBySide: [MatchSide: Int]
    let winRateBySide: [MatchSide: Double]?
}

struct MatchMomentumAnalysis: Hashable, Sendable {
    let pointCount: Int
    let sideSummaries: [MatchMomentumSideSummary]
    let currentRun: MatchMomentumCurrentRun?
    let longRallies: MatchMomentumLongRallySummary
    let turningPoints: [MatchMomentumTurningPoint]

    var isEmpty: Bool { pointCount == 0 }
    var currentMomentumSide: MatchSide? { currentRun?.side }

    func longestScoringRun(for side: MatchSide) -> Int {
        sideSummaries.first(where: { $0.side == side })?.longestScoringRun ?? 0
    }
}

enum MatchMomentumAnalyzer {
    static func analyze(
        points: [MatchMomentumPoint],
        configuration: MatchMomentumConfiguration = MatchMomentumConfiguration()
    ) -> MatchMomentumAnalysis {
        var longestBySide: [MatchSide: Int] = [:]
        var runSide: MatchSide?
        var runGameNumber: Int?
        var runStartIndex = 0
        var runLength = 0
        var turningPoints: [MatchMomentumTurningPoint] = []
        // Seed every side so a side that lost all long rallies reports 0 wins
        // instead of a missing key (nil).
        var longRallyWins: [MatchSide: Int] = Dictionary(
            uniqueKeysWithValues: MatchSide.allCases.map { ($0, 0) }
        )
        var longRallyCount = 0

        for (index, point) in points.enumerated() {
            if let duration = point.rallyDurationSeconds,
               duration.isFinite,
               duration >= 0,
               duration >= configuration.longRallyThresholdSeconds {
                longRallyCount += 1
                longRallyWins[point.winningSide, default: 0] += 1
            }

            if runSide == point.winningSide, runGameNumber == point.gameNumber {
                runLength += 1
            } else {
                if let previousSide = runSide, let previousGameNumber = runGameNumber {
                    recordRun(
                        side: previousSide,
                        gameNumber: previousGameNumber,
                        startIndex: runStartIndex,
                        length: runLength,
                        minimumLength: configuration.minimumScoringRunLength,
                        longestBySide: &longestBySide,
                        turningPoints: &turningPoints
                    )
                }
                runSide = point.winningSide
                runGameNumber = point.gameNumber
                runStartIndex = index
                runLength = 1
            }
        }

        if let lastSide = runSide, let lastGameNumber = runGameNumber {
            recordRun(
                side: lastSide,
                gameNumber: lastGameNumber,
                startIndex: runStartIndex,
                length: runLength,
                minimumLength: configuration.minimumScoringRunLength,
                longestBySide: &longestBySide,
                turningPoints: &turningPoints
            )
        }

        let rates = longRallyWinRates(
            sampleCount: longRallyCount,
            winsBySide: longRallyWins,
            minimumSampleCount: configuration.minimumLongRallySamples
        )

        let currentRun: MatchMomentumCurrentRun?
        if let runSide, let runGameNumber {
            currentRun = MatchMomentumCurrentRun(side: runSide, pointCount: runLength, gameNumber: runGameNumber)
        } else {
            currentRun = nil
        }

        return MatchMomentumAnalysis(
            pointCount: points.count,
            sideSummaries: MatchSide.allCases.map {
                MatchMomentumSideSummary(side: $0, longestScoringRun: longestBySide[$0, default: 0])
            },
            currentRun: currentRun,
            longRallies: MatchMomentumLongRallySummary(
                thresholdSeconds: configuration.longRallyThresholdSeconds,
                sampleCount: longRallyCount,
                winsBySide: longRallyWins,
                winRateBySide: rates
            ),
            turningPoints: turningPoints
        )
    }

    private static func recordRun(
        side: MatchSide,
        gameNumber: Int,
        startIndex: Int,
        length: Int,
        minimumLength: Int,
        longestBySide: inout [MatchSide: Int],
        turningPoints: inout [MatchMomentumTurningPoint]
    ) {
        longestBySide[side] = max(longestBySide[side, default: 0], length)
        guard length >= minimumLength else { return }
        turningPoints.append(
            MatchMomentumTurningPoint(
                pointIndex: startIndex,
                gameNumber: gameNumber,
                side: side,
                runLength: length
            )
        )
    }

    private static func longRallyWinRates(
        sampleCount: Int,
        winsBySide: [MatchSide: Int],
        minimumSampleCount: Int
    ) -> [MatchSide: Double]? {
        guard sampleCount >= minimumSampleCount else { return nil }

        let denominator = Double(sampleCount)
        return Dictionary(uniqueKeysWithValues: MatchSide.allCases.map { side in
            let wins = Double(winsBySide[side, default: 0])
            return (side, wins / denominator)
        })
    }
}
