import Foundation

/// ActivityKit-independent values needed to render a live badminton score.
///
/// This type is a projection of `BWFScoreSnapshot`; it owns no scoring rules and
/// can be serialized by a future Live Activity adapter.
struct ScoreLiveActivityModel: Codable, Hashable, Sendable {
    let gameNumber: Int
    let gamesWon: BWFGameScore
    let currentGameScore: BWFGameScore
    let servingSide: MatchSide?
    let isGamePoint: Bool
    let isMatchPoint: Bool
    let isMatchCompleted: Bool
    let matchWinner: MatchSide?

    init(snapshot: BWFScoreSnapshot) {
        gameNumber = snapshot.displayGameNumber
        gamesWon = snapshot.gamesWon
        currentGameScore = snapshot.displayGameScore
        servingSide = snapshot.service?.servingSide
        isGamePoint = snapshot.criticalPoint.isGamePoint
        isMatchPoint = snapshot.criticalPoint.isMatchPoint
        isMatchCompleted = snapshot.matchWinner != nil
        matchWinner = snapshot.matchWinner
    }
}
