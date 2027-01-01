import Foundation

// MARK: - BWF Match Domain Types

/// 比赛双方阵营，与既有 `ScoreOverlay(homeScore:awayScore:)` 及 `ScoreOverlayEvent` 字段严格对齐。
enum MatchSide: String, Codable, CaseIterable, Hashable, Sendable {
    case home
    case away

    var opponent: MatchSide {
        switch self {
        case .home:
            return .away
        case .away:
            return .home
        }
    }
}

/// 羽毛球单项类别：单打（2 人）或双打（4 人，含男双/女双/混双发球轮换规则）。
enum BadmintonDiscipline: String, Codable, CaseIterable, Hashable, Sendable {
    case singles
    case doubles
}

/// 发球区（BWF Laws of Badminton §9.1 / §11.1）。
///
/// 方向以各阵营面向球网的自身视角定义：
/// - 发球方本局得分为 0 或偶数时，从右发球区（`.right`）发球；
/// - 发球方本局得分为奇数时，从左发球区（`.left`）发球；
/// - 接发球方站在斜对角同侧名义发球区（右发球区斜对对方右发球区，左发球区斜对对方左发球区）。
enum ServiceCourt: String, Codable, CaseIterable, Hashable, Sendable {
    case right
    case left

    var alternate: ServiceCourt {
        switch self {
        case .right:
            return .left
        case .left:
            return .right
        }
    }

    static func forServerScore(_ score: Int) -> ServiceCourt {
        score.isMultiple(of: 2) ? .right : .left
    }
}

/// 阵营内球员槽位：单打固定为 `.first`；双打每局初始默认 `.first` 站右区、`.second` 站左区。
enum BadmintonPlayerSlot: Int, Codable, CaseIterable, Hashable, Sendable {
    case first = 1
    case second = 2

    var partner: BadmintonPlayerSlot {
        switch self {
        case .first:
            return .second
        case .second:
            return .first
        }
    }
}

/// 场上具体球员标识（用于发球人 / 接发球人追踪与 `SessionEvent.metadata` 序列化）。
struct MatchPlayerID: Codable, Hashable, Sendable {
    let side: MatchSide
    let slot: BadmintonPlayerSlot

    var metadataToken: String {
        "\(side.rawValue)_p\(slot.rawValue)"
    }

    init(side: MatchSide, slot: BadmintonPlayerSlot) {
        self.side = side
        self.slot = slot
    }

    init?(metadataToken: String) {
        switch metadataToken {
        case "home_p1":
            self.init(side: .home, slot: .first)
        case "home_p2":
            self.init(side: .home, slot: .second)
        case "away_p1":
            self.init(side: .away, slot: .first)
        case "away_p2":
            self.init(side: .away, slot: .second)
        default:
            return nil
        }
    }
}

/// 双打单侧阵营的左右发球区站位（BWF Laws of Badminton §11）。
///
/// BWF §11.1.3–§11.1.5 核心不变量：
/// - 仅当本方作为**发球方**赢下一回合时，本方两名球员互换左右发球区；
/// - 当本方作为**接发球方**赢下一回合（换发球）或输掉回合时，本方两名球员保持原左右发球区不变。
struct DoublesSideFormation: Codable, Hashable, Sendable {
    private(set) var rightCourtSlot: BadmintonPlayerSlot
    private(set) var leftCourtSlot: BadmintonPlayerSlot

    static let initial = DoublesSideFormation(rightCourtSlot: .first)

    init(rightCourtSlot: BadmintonPlayerSlot = .first) {
        self.rightCourtSlot = rightCourtSlot
        self.leftCourtSlot = rightCourtSlot.partner
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedRight = try container.decode(BadmintonPlayerSlot.self, forKey: .rightCourtSlot)
        self.rightCourtSlot = decodedRight
        self.leftCourtSlot = decodedRight.partner
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(rightCourtSlot, forKey: .rightCourtSlot)
        try container.encode(leftCourtSlot, forKey: .leftCourtSlot)
    }

    private enum CodingKeys: String, CodingKey {
        case rightCourtSlot
        case leftCourtSlot
    }

    func slot(in court: ServiceCourt) -> BadmintonPlayerSlot {
        switch court {
        case .right:
            return rightCourtSlot
        case .left:
            return leftCourtSlot
        }
    }

    mutating func swapCourts() {
        let previousRight = rightCourtSlot
        rightCourtSlot = leftCourtSlot
        leftCourtSlot = previousRight
    }
}

// MARK: - BWF Scoring Rules & Scaled Presets

/// BWF 每球得分制分制预设（`KWILS_MASTER_DIRECTIVE.md` §5.2 / §9 #3）。
///
/// 单局胜负统一遵循 BWF 三段式规则：
/// 1. **常规局胜**：一方先达到 `targetPoints` 且至少领先 2 分（对手分数 `<= targetPoints - 2`）；
/// 2. **平分延分（Deuce）**：双方战至 `deucePoints`（`targetPoints - 1`）平后，须领先 2 分方能获胜；
/// 3. **封顶金球（Cap）**：双方战至 `suddenDeathPoints`（`capPoints - 1`）平时，先拿到第 `capPoints` 分者直接获胜。
///
/// 各分制参数依据 BWF 官方规则与替代赛制章程（BWF Laws of Badminton §7 / §16.2 及 BWF Statutes
/// Section 4.1.4 Alternative Laws of Badminton）按比例缩放：
/// - **21 分标准制（`.points21`）**：BWF 国际标准每球得分制（Laws §7.1–7.3, §16.2.1）
///   - `targetPoints = 21`；`20` 平后须领先 2 分；`29` 平后先到 `30` 分封顶获胜（上限冗余 +9 分）；
///   - `midGameIntervalPoints = 11`（领先方首次到 11 分局中暂停 / 决胜局交换场地，`ceil(21 / 2) = 11`）。
/// - **15 分制（`.points15`）**：BWF Statutes §4.1.4 Alternative Laws Option 2（3×15 每球得分制）
///   - `targetPoints = 15`；`14` 平后须领先 2 分；`20` 平后先到 `21` 分封顶获胜（上限冗余 +6 分，按 ~1.4x 缩放）；
///   - `midGameIntervalPoints = 8`（BWF 3×15 官方规定领先方首次到 8 分暂停 / 决胜局换边，`ceil(15 / 2) = 8`）。
/// - **11 分制（`.points11`）**：BWF Statutes §4.1.4 Alternative Laws Option 3（业余快捷赛制缩放）
///   - `targetPoints = 11`；`10` 平后须领先 2 分；`14` 平后先到 `15` 分封顶获胜（上限冗余 +4 分，按 ~1.36x 缩放）；
///   - `midGameIntervalPoints = 6`（领先方首次到 6 分暂停 / 决胜局换边，`ceil(11 / 2) = 6`）。
enum BWFScoringPreset: Int, Codable, CaseIterable, Hashable, Sendable {
    case points21 = 21
    case points15 = 15
    case points11 = 11

    /// 常规局胜目标分（21 / 15 / 11）。
    var targetPoints: Int {
        rawValue
    }

    /// 触发“须领先 2 分”延分的平分线（20 / 14 / 10，即 `targetPoints - 1`）。
    var deucePoints: Int {
        targetPoints - 1
    }

    /// 单局封顶最高分（30 / 21 / 15）。
    var capPoints: Int {
        switch self {
        case .points21:
            return 30
        case .points15:
            return 21
        case .points11:
            return 15
        }
    }

    /// 触发“下一球直接定胜负”的封顶平分线（29 / 20 / 14，即 `capPoints - 1`）。
    var suddenDeathPoints: Int {
        capPoints - 1
    }

    /// 局中技术暂停及决胜局交换场地的领先触发分（11 / 8 / 6，即 `(targetPoints + 1) / 2`）。
    var midGameIntervalPoints: Int {
        (targetPoints + 1) / 2
    }

    /// 判定在当前小分下是否已决出本局获胜方。
    func gameWinner(homeScore: Int, awayScore: Int) -> MatchSide? {
        if hasWonGame(sideScore: homeScore, opponentScore: awayScore) {
            return .home
        }
        if hasWonGame(sideScore: awayScore, opponentScore: homeScore) {
            return .away
        }
        return nil
    }

    /// 判断单侧分数相对于对手分数是否满足 BWF 局胜条件。
    func hasWonGame(sideScore: Int, opponentScore: Int) -> Bool {
        guard sideScore > opponentScore else {
            return false
        }
        if sideScore >= capPoints {
            return true
        }
        return sideScore >= targetPoints && (sideScore - opponentScore) >= 2
    }
}

/// 整场比赛规则配置（默认：单打、BWF 21 分每球得分、三局两胜、主队先发、开启局中暂停标记）。
struct BWFMatchConfiguration: Codable, Hashable, Sendable {
    let discipline: BadmintonDiscipline
    let scoringPreset: BWFScoringPreset
    /// 赢得整场比赛所需的局数；默认 `2`（三局两胜，`maxGames = 3`）。
    let gamesToWin: Int
    /// 第 1 局初始发球方；后续各局按 BWF §7.4 由上一局获胜方先发球。
    let initialServer: MatchSide
    /// 是否在每局领先方首次达到 `midGameIntervalPoints` 时进入 `.midGameInterval` 状态。
    let tracksMidGameInterval: Bool

    var maxGames: Int {
        gamesToWin * 2 - 1
    }

    init(
        discipline: BadmintonDiscipline = .singles,
        scoringPreset: BWFScoringPreset = .points21,
        gamesToWin: Int = 2,
        initialServer: MatchSide = .home,
        tracksMidGameInterval: Bool = true
    ) {
        self.discipline = discipline
        self.scoringPreset = scoringPreset
        self.gamesToWin = max(1, gamesToWin)
        self.initialServer = initialServer
        self.tracksMidGameInterval = tracksMidGameInterval
    }
}

// MARK: - Score, Service, Critical Point & Lifecycle Snapshots

/// 单局小分值类型。
struct BWFGameScore: Codable, Hashable, Sendable {
    var home: Int
    var away: Int

    static let zero = BWFGameScore(home: 0, away: 0)

    func score(for side: MatchSide) -> Int {
        switch side {
        case .home:
            return home
        case .away:
            return away
        }
    }

    mutating func increment(_ side: MatchSide) {
        switch side {
        case .home:
            home += 1
        case .away:
            away += 1
        }
    }

    var formatted: String {
        "\(home)-\(away)"
    }

    /// 直接投影为既有 `CreatorStudioContracts.ScoreOverlay` 契约，避免平行比分模型。
    var scoreOverlay: ScoreOverlay {
        ScoreOverlay(homeScore: home, awayScore: away)
    }
}

/// 已完赛单局归档结果。
struct BWFCompletedGame: Identifiable, Codable, Hashable, Sendable {
    let gameNumber: Int
    let score: BWFGameScore
    let winner: MatchSide
    let rallyCount: Int

    var id: Int { gameNumber }
}

/// 当前或下一发球的完整发球状态（发球阵营、左右发球区、具体发球员与斜对角接发球员、双打站位）。
struct BWFServiceState: Codable, Hashable, Sendable {
    let servingSide: MatchSide
    let serviceCourt: ServiceCourt
    let server: MatchPlayerID
    let receiver: MatchPlayerID
    let homeFormation: DoublesSideFormation
    let awayFormation: DoublesSideFormation

    func formation(for side: MatchSide) -> DoublesSideFormation {
        switch side {
        case .home:
            return homeFormation
        case .away:
            return awayFormation
        }
    }
}

/// 关键分态势（服务于回放标记、高光加权与直播比分牌提示）。
struct BWFCriticalPointState: Codable, Hashable, Sendable {
    /// 双方平分且均达到 `deucePoints`（如 21 分制下的 20:20..29:29）。
    let isDeuce: Bool
    /// 双方均达到 `deucePoints` 后的延分阶段（含 20:20、21:20、22:21 等）。
    let isExtension: Bool
    /// 封顶决胜金球点（如 29:29 / 20:20 / 14:14，下一分直接决定局胜）。
    let isSuddenDeathCapPoint: Bool
    /// 当前握有局点的阵营（封顶金球点时双方同时握有局点：`[.home, .away]`）。
    let gamePointSides: [MatchSide]
    /// 当前握有赛点的阵营（决胜局封顶金球点时双方同时握有赛点：`[.home, .away]`）。
    let matchPointSides: [MatchSide]

    static let none = BWFCriticalPointState(
        isDeuce: false,
        isExtension: false,
        isSuddenDeathCapPoint: false,
        gamePointSides: [],
        matchPointSides: []
    )

    var isGamePoint: Bool {
        !gamePointSides.isEmpty
    }

    var isMatchPoint: Bool {
        !matchPointSides.isEmpty
    }

    var criticalPointMetadataToken: String? {
        let activeSides = isMatchPoint ? matchPointSides : gamePointSides
        guard !activeSides.isEmpty else {
            return nil
        }
        if activeSides.count == 2 {
            return "both"
        }
        return activeSides.first?.rawValue
    }
}

/// 比赛生命周期阶段（覆盖开赛前场间、局内、局中暂停、局间休息、完赛场间五种状态）。
enum BWFMatchPhase: Codable, Hashable, Sendable {
    /// 开赛前场间态（第 1 局 0:0 就绪）。
    case preMatch
    /// 局内进行态（`gameNumber` 为 1-based 局号）。
    case inGame(gameNumber: Int)
    /// 局中技术暂停态（BWF §16.2.1 / §8.1.3：每局领先方首次达到 11/8/6 分；决胜局同时标记需交换场地）。
    case midGameInterval(gameNumber: Int, leadingSide: MatchSide, requiresChangeOfEnds: Bool)
    /// 局间休息态（BWF §16.2.2 / §8.1.1–2：上一局已结束、整场未结束，等待进入下一局）。
    case betweenGames(completedGame: Int, nextGame: Int, lastGameWinner: MatchSide)
    /// 完赛场间态（一方已赢满 `gamesToWin` 局）。
    case matchCompleted(winner: MatchSide)

    var metadataToken: String {
        switch self {
        case .preMatch:
            return "pre_match"
        case .inGame:
            return "in_progress"
        case .midGameInterval:
            return "mid_game_interval"
        case .betweenGames:
            return "between_games"
        case .matchCompleted:
            return "match_completed"
        }
    }

    var isIntervalOrBreak: Bool {
        switch self {
        case .preMatch, .midGameInterval, .betweenGames, .matchCompleted:
            return true
        case .inGame:
            return false
        }
    }
}

/// 引擎对外只读状态快照（纯值类型，可直接持久化或驱动回放/UI）。
struct BWFScoreSnapshot: Codable, Hashable, Sendable {
    let configuration: BWFMatchConfiguration
    let phase: BWFMatchPhase
    /// 当前展示局号（局间休息时为刚结束的局号；调用 `startNextGame` 后为新局号）。
    let displayGameNumber: Int
    /// 当前展示小分（局间休息时保留刚结束局的决胜比分如 `21-17`；进入下一局后为 `0-0`）。
    let displayGameScore: BWFGameScore
    /// 双方已赢大局分。
    let gamesWon: BWFGameScore
    /// 已完赛各局详情列表。
    let completedGames: [BWFCompletedGame]
    /// 当前（或局间休息时下一局开球）发球与发球区状态；整场完赛后为 `nil`。
    let service: BWFServiceState?
    /// 当前关键分态势（局内或局中暂停时有效；局间与完赛后为 `.none`）。
    let criticalPoint: BWFCriticalPointState
    /// 整场累计已计分回合数。
    let totalRallies: Int
    /// 当前局累计已计分回合数。
    let currentGameRallies: Int
    /// 相对开赛初始场地是否已发生奇数次交换场地（BWF §8.1：每局结束及决胜局到 11/8/6 分换边）。
    let areCourtEndsSwapped: Bool
    /// 是否存在可撤销的上一分。
    let canUndo: Bool

    var matchWinner: MatchSide? {
        if case .matchCompleted(let winner) = phase {
            return winner
        }
        return nil
    }

    /// 投影为既有 `ScoreOverlay` 契约。
    var scoreOverlay: ScoreOverlay {
        displayGameScore.scoreOverlay
    }

    /// 生成适合 `SessionAnalysisSummary.scoreline` 与 `Recording.scoreline` 的整场比分串（如 `"21-17, 19-21, 21-18"`）。
    var formattedScoreline: String {
        var parts = completedGames.map(\.score.formatted)
        switch phase {
        case .preMatch, .inGame, .midGameInterval:
            parts.append(displayGameScore.formatted)
        case .betweenGames, .matchCompleted:
            if parts.isEmpty {
                parts.append(displayGameScore.formatted)
            }
        }
        return parts.joined(separator: ", ")
    }

    /// 仅包含已完赛局的比分串；尚无完赛局时返回 `nil`。
    var completedGamesScoreline: String? {
        guard !completedGames.isEmpty else {
            return nil
        }
        return completedGames.map(\.score.formatted).joined(separator: ", ")
    }
}

// MARK: - SessionEvent & ScoreOverlayEvent Contract Bridging

/// `SessionEvent(type: .scoreChanged)` 的结构化 metadata 键名约定。
enum BWFScoreEventMetadataKey {
    static let matchLevel = "match_level"
    static let manuallyCompleted = "manually_completed"
    static let matchLevelRange = 1...7
    static let ruleVersion = "rule_version"
    static let ruleVersionValue = "bwf-score-v1"
    static let action = "action"
    static let gameNumber = "game_number"
    static let homeScore = "home_score"
    static let awayScore = "away_score"
    static let homeGames = "home_games"
    static let awayGames = "away_games"
    static let scoringSide = "scoring_side"
    static let servingSide = "serving_side"
    static let serviceCourt = "service_court"
    static let serverPlayer = "server_player"
    static let receiverPlayer = "receiver_player"
    static let matchPhase = "match_phase"
    static let discipline = "discipline"
    static let scoringPreset = "scoring_preset"
    static let isDeuce = "is_deuce"
    static let isGamePoint = "is_game_point"
    static let isMatchPoint = "is_match_point"
    static let criticalPointFor = "critical_point_for"
    static let rallyIndex = "rally_index"
    static let courtEndsSwapped = "court_ends_swapped"
    static let undoneEventId = "undone_event_id"
}

/// 记分变更动作语义。
enum BWFScoreMutationAction: Codable, Hashable, Sendable {
    case pointScored(side: MatchSide)
    case pointUndone(side: MatchSide, undoneEventId: UUID)
    case gameStarted(gameNumber: Int)

    var metadataToken: String {
        switch self {
        case .pointScored:
            return "point_scored"
        case .pointUndone:
            return "point_undone"
        case .gameStarted:
            return "game_started"
        }
    }
}

/// 每一次记分/撤销/开新局输出的结果包，直接对接既有 `SessionEvent.scoreChanged`、`ScoreOverlay` 与 `ScoreOverlayEvent`。
struct BWFScoreMutation: Codable, Hashable, Sendable {
    let eventId: UUID
    let timestamp: SessionTimelineTimestamp
    let action: BWFScoreMutationAction
    let snapshot: BWFScoreSnapshot
    let sessionEvent: SessionEvent?

    var scoreOverlay: ScoreOverlay {
        snapshot.scoreOverlay
    }

    /// 投影为既有 `Core/AI/EventAndHighlightPipeline.ScoreOverlayEvent` 契约。
    func makeScoreOverlayEvent(confidence: Double = 1.0) -> ScoreOverlayEvent {
        ScoreOverlayEvent(
            timestamp: timestamp,
            homeScore: snapshot.displayGameScore.home,
            awayScore: snapshot.displayGameScore.away,
            confidence: min(max(confidence, 0), 1)
        )
    }

    /// 构造既有 `Core/Domain/SessionEvent`（`type: .scoreChanged`，默认 `source: .scorekeeper`）。
    func makeSessionEvent(
        sessionId: UUID,
        source: SessionEventSource = .scorekeeper,
        confidence: Double = 1.0
    ) -> SessionEvent {
        SessionEvent(
            sessionId: sessionId,
            eventId: eventId,
            timestamp: timestamp,
            type: .scoreChanged,
            source: source,
            confidence: min(max(confidence, 0), 1),
            metadata: makeMetadata()
        )
    }

    func makeMetadata() -> [String: String] {
        var metadata: [String: String] = [
            BWFScoreEventMetadataKey.ruleVersion: BWFScoreEventMetadataKey.ruleVersionValue,
            BWFScoreEventMetadataKey.action: action.metadataToken,
            BWFScoreEventMetadataKey.gameNumber: String(snapshot.displayGameNumber),
            BWFScoreEventMetadataKey.homeScore: String(snapshot.displayGameScore.home),
            BWFScoreEventMetadataKey.awayScore: String(snapshot.displayGameScore.away),
            BWFScoreEventMetadataKey.homeGames: String(snapshot.gamesWon.home),
            BWFScoreEventMetadataKey.awayGames: String(snapshot.gamesWon.away),
            BWFScoreEventMetadataKey.matchPhase: snapshot.phase.metadataToken,
            BWFScoreEventMetadataKey.discipline: snapshot.configuration.discipline.rawValue,
            BWFScoreEventMetadataKey.scoringPreset: String(snapshot.configuration.scoringPreset.rawValue),
            BWFScoreEventMetadataKey.isDeuce: snapshot.criticalPoint.isDeuce ? "true" : "false",
            BWFScoreEventMetadataKey.isGamePoint: snapshot.criticalPoint.isGamePoint ? "true" : "false",
            BWFScoreEventMetadataKey.isMatchPoint: snapshot.criticalPoint.isMatchPoint ? "true" : "false",
            BWFScoreEventMetadataKey.rallyIndex: String(snapshot.totalRallies),
            BWFScoreEventMetadataKey.courtEndsSwapped: snapshot.areCourtEndsSwapped ? "true" : "false"
        ]

        switch action {
        case .pointScored(let side):
            metadata[BWFScoreEventMetadataKey.scoringSide] = side.rawValue
        case .pointUndone(let side, let undoneEventId):
            metadata[BWFScoreEventMetadataKey.scoringSide] = side.rawValue
            metadata[BWFScoreEventMetadataKey.undoneEventId] = undoneEventId.uuidString
        case .gameStarted:
            break
        }

        if let service = snapshot.service {
            metadata[BWFScoreEventMetadataKey.servingSide] = service.servingSide.rawValue
            metadata[BWFScoreEventMetadataKey.serviceCourt] = service.serviceCourt.rawValue
            metadata[BWFScoreEventMetadataKey.serverPlayer] = service.server.metadataToken
            metadata[BWFScoreEventMetadataKey.receiverPlayer] = service.receiver.metadataToken
        }

        if let criticalFor = snapshot.criticalPoint.criticalPointMetadataToken {
            metadata[BWFScoreEventMetadataKey.criticalPointFor] = criticalFor
        }

        return metadata
    }
}

// MARK: - Engine Errors

enum BWFScoreEngineError: LocalizedError, Equatable, Sendable {
    case matchAlreadyCompleted(winner: MatchSide)
    case nothingToUndo
    case invalidPhaseTransition(expected: String, actual: BWFMatchPhase)
    case cannotChangeFormationAfterGameStarted

    var errorDescription: String? {
        switch self {
        case .matchAlreadyCompleted:
            return "整场比赛已结束，如需修正请先撤销上一分。"
        case .nothingToUndo:
            return "当前没有可撤销的得分记录。"
        case .invalidPhaseTransition:
            return "当前比赛阶段不支持该操作。"
        case .cannotChangeFormationAfterGameStarted:
            return "本局已开球，不能直接更改初始发球站位。"
        }
    }
}

// MARK: - Pure Value-Type BWF Score Engine

/// 纯 Swift 值类型羽毛球 BWF 记分规则引擎。
///
/// 职责边界：
/// - 封装每球得分、21/15/11 分局胜与封顶判定、三局两胜、发球方轮换、单双打左右发球区站位、
///   局中暂停/局间休息/完赛场间状态、交换场地计数及跨局精确撤销；
/// - 输出直接适配既有 `SessionEvent(type: .scoreChanged, source: .scorekeeper)`、`ScoreOverlay`
///   与 `ScoreOverlayEvent` 契约；
/// - 不依赖任何 UI 框架、持久化单例或相机状态。
struct BWFScoreEngine: Codable, Hashable, Sendable {
    private struct CoreState: Codable, Hashable, Sendable {
        var phase: BWFMatchPhase
        var currentGameNumber: Int
        var currentGameScore: BWFGameScore
        var gamesWon: BWFGameScore
        var completedGames: [BWFCompletedGame]
        var servingSide: MatchSide
        var homeFormation: DoublesSideFormation
        var awayFormation: DoublesSideFormation
        var midGameIntervalTriggered: Bool
        var totalRallies: Int
        var currentGameRallies: Int
        var endsSwappedCount: Int
    }

    private struct UndoEntry: Codable, Hashable, Sendable {
        let previousState: CoreState
        let scoredSide: MatchSide
        let scoredEventId: UUID
    }

    let configuration: BWFMatchConfiguration
    private var state: CoreState
    private var undoStack: [UndoEntry]

    init(configuration: BWFMatchConfiguration = BWFMatchConfiguration()) {
        self.configuration = configuration
        self.state = CoreState(
            phase: .preMatch,
            currentGameNumber: 1,
            currentGameScore: .zero,
            gamesWon: .zero,
            completedGames: [],
            servingSide: configuration.initialServer,
            homeFormation: .initial,
            awayFormation: .initial,
            midGameIntervalTriggered: false,
            totalRallies: 0,
            currentGameRallies: 0,
            endsSwappedCount: 0
        )
        self.undoStack = []
    }

    // MARK: Read-Only Projections

    var phase: BWFMatchPhase {
        state.phase
    }

    var canUndo: Bool {
        !undoStack.isEmpty
    }

    var snapshot: BWFScoreSnapshot {
        BWFScoreSnapshot(
            configuration: configuration,
            phase: state.phase,
            displayGameNumber: state.currentGameNumber,
            displayGameScore: state.currentGameScore,
            gamesWon: state.gamesWon,
            completedGames: state.completedGames,
            service: currentServiceState(),
            criticalPoint: currentCriticalPointState(),
            totalRallies: state.totalRallies,
            currentGameRallies: state.currentGameRallies,
            areCourtEndsSwapped: !state.endsSwappedCount.isMultiple(of: 2),
            canUndo: !undoStack.isEmpty
        )
    }

    // MARK: Lifecycle & Formation Controls

    /// 从开赛前场间态显式进入第 1 局进行态（若已在第 1 局 0:0 进行态则幂等保持）。
    mutating func startMatch() throws {
        switch state.phase {
        case .preMatch:
            state.phase = .inGame(gameNumber: 1)
        case .inGame(let gameNumber) where gameNumber == 1 && state.currentGameRallies == 0:
            break
        default:
            throw BWFScoreEngineError.invalidPhaseTransition(expected: "pre_match", actual: state.phase)
        }
    }

    /// 从局中技术暂停（11 / 8 / 6 分）显式恢复比赛。
    mutating func resumeFromInterval() throws {
        guard case .midGameInterval(let gameNumber, _, _) = state.phase else {
            throw BWFScoreEngineError.invalidPhaseTransition(expected: "mid_game_interval", actual: state.phase)
        }
        state.phase = .inGame(gameNumber: gameNumber)
    }

    /// 从局间休息态显式开启下一局（重置新局小分为 `0:0`、按 BWF §7.4 由上一局胜者从右区先发、并按 §8.1 交换场地）。
    @discardableResult
    mutating func startNextGame(
        at timestamp: SessionTimelineTimestamp = .zero,
        sessionId: UUID? = nil,
        eventId: UUID = UUID(),
        source: SessionEventSource = .scorekeeper
    ) throws -> BWFScoreMutation {
        guard case .betweenGames(_, let nextGame, let lastGameWinner) = state.phase else {
            throw BWFScoreEngineError.invalidPhaseTransition(expected: "between_games", actual: state.phase)
        }
        advanceToNewGame(gameNumber: nextGame, initialServer: lastGameWinner)
        return buildMutation(
            eventId: eventId,
            timestamp: timestamp,
            action: .gameStarted(gameNumber: nextGame),
            sessionId: sessionId,
            source: source
        )
    }

    /// 双打每局 `0:0` 未开球前（含开赛前、局间休息及新局 `0:0`），允许按 BWF §11.5 指定某方站右发球区的球员。
    mutating func setDoublesRightCourtPlayer(_ rightCourtSlot: BadmintonPlayerSlot, for side: MatchSide) throws {
        switch state.phase {
        case .preMatch, .betweenGames:
            break
        case .inGame where state.currentGameRallies == 0:
            break
        default:
            throw BWFScoreEngineError.cannotChangeFormationAfterGameStarted
        }
        switch side {
        case .home:
            state.homeFormation = DoublesSideFormation(rightCourtSlot: rightCourtSlot)
        case .away:
            state.awayFormation = DoublesSideFormation(rightCourtSlot: rightCourtSlot)
        }
    }

    // MARK: Rally Point Scoring & Undo

    /// 记录一回合得分（每球得分制），自动更新小分、发球权、单双打发球区、局中暂停、局胜/场胜，并产出对接契约事件。
    ///
    /// - Note: 为适配球场边耳机线控 / Apple Watch 一键加分，若当前处于 `.preMatch`、`.midGameInterval`
    ///   或 `.betweenGames`，调用本方法会自动推进至活跃局内并计入该分；若处于 `.matchCompleted` 则拒绝加分。
    @discardableResult
    mutating func recordPoint(
        for winner: MatchSide,
        at timestamp: SessionTimelineTimestamp = .zero,
        sessionId: UUID? = nil,
        eventId: UUID = UUID(),
        source: SessionEventSource = .scorekeeper
    ) throws -> BWFScoreMutation {
        if case .matchCompleted(let matchWinner) = state.phase {
            throw BWFScoreEngineError.matchAlreadyCompleted(winner: matchWinner)
        }

        undoStack.append(UndoEntry(
            previousState: state,
            scoredSide: winner,
            scoredEventId: eventId
        ))

        switch state.phase {
        case .preMatch:
            state.phase = .inGame(gameNumber: state.currentGameNumber)
        case .midGameInterval(let gameNumber, _, _):
            state.phase = .inGame(gameNumber: gameNumber)
        case .betweenGames(_, let nextGame, let lastGameWinner):
            advanceToNewGame(gameNumber: nextGame, initialServer: lastGameWinner)
        case .inGame:
            break
        case .matchCompleted(let matchWinner):
            throw BWFScoreEngineError.matchAlreadyCompleted(winner: matchWinner)
        }

        state.currentGameScore.increment(winner)
        state.totalRallies += 1
        state.currentGameRallies += 1

        if winner == state.servingSide {
            // BWF §9.3.1 / §11.3.1：发球方得分，发球方不变；双打仅发球方两人互换左右发球区。
            if configuration.discipline == .doubles {
                swapDoublesFormation(for: winner)
            }
        } else {
            // BWF §9.3.2 / §11.3.2：接发球方得分（换发球），双打双方四人站位均保持不变。
            state.servingSide = winner
        }

        let preset = configuration.scoringPreset
        if let gameWinner = preset.gameWinner(
            homeScore: state.currentGameScore.home,
            awayScore: state.currentGameScore.away
        ) {
            let completed = BWFCompletedGame(
                gameNumber: state.currentGameNumber,
                score: state.currentGameScore,
                winner: gameWinner,
                rallyCount: state.currentGameRallies
            )
            state.completedGames.append(completed)
            state.gamesWon.increment(gameWinner)

            if state.gamesWon.score(for: gameWinner) >= configuration.gamesToWin {
                state.phase = .matchCompleted(winner: gameWinner)
            } else {
                state.homeFormation = .initial
                state.awayFormation = .initial
                state.phase = .betweenGames(
                    completedGame: state.currentGameNumber,
                    nextGame: state.currentGameNumber + 1,
                    lastGameWinner: gameWinner
                )
            }
        } else if !state.midGameIntervalTriggered,
                  max(state.currentGameScore.home, state.currentGameScore.away) == preset.midGameIntervalPoints {
            state.midGameIntervalTriggered = true
            let isDecidingGame = state.currentGameNumber == configuration.maxGames
            if isDecidingGame {
                state.endsSwappedCount += 1
            }
            if configuration.tracksMidGameInterval {
                state.phase = .midGameInterval(
                    gameNumber: state.currentGameNumber,
                    leadingSide: winner,
                    requiresChangeOfEnds: isDecidingGame
                )
            } else {
                state.phase = .inGame(gameNumber: state.currentGameNumber)
            }
        } else {
            state.phase = .inGame(gameNumber: state.currentGameNumber)
        }

        return buildMutation(
            eventId: eventId,
            timestamp: timestamp,
            action: .pointScored(side: winner),
            sessionId: sessionId,
            source: source
        )
    }

    /// 撤销上一分（支持局内、局中暂停、跨局边界及误触赛点完赛后的完整回退）。
    @discardableResult
    mutating func undoLastPoint(
        at timestamp: SessionTimelineTimestamp = .zero,
        sessionId: UUID? = nil,
        eventId: UUID = UUID(),
        source: SessionEventSource = .scorekeeper
    ) throws -> BWFScoreMutation {
        guard let lastEntry = undoStack.popLast() else {
            throw BWFScoreEngineError.nothingToUndo
        }
        state = lastEntry.previousState
        return buildMutation(
            eventId: eventId,
            timestamp: timestamp,
            action: .pointUndone(side: lastEntry.scoredSide, undoneEventId: lastEntry.scoredEventId),
            sessionId: sessionId,
            source: source
        )
    }

    // MARK: Private Helpers

    private mutating func advanceToNewGame(gameNumber: Int, initialServer: MatchSide) {
        state.currentGameNumber = gameNumber
        state.currentGameScore = .zero
        state.servingSide = initialServer
        state.midGameIntervalTriggered = false
        state.currentGameRallies = 0
        state.endsSwappedCount += 1
        state.phase = .inGame(gameNumber: gameNumber)
    }

    private mutating func swapDoublesFormation(for side: MatchSide) {
        switch side {
        case .home:
            state.homeFormation.swapCourts()
        case .away:
            state.awayFormation.swapCourts()
        }
    }

    private func currentServiceState() -> BWFServiceState? {
        switch state.phase {
        case .matchCompleted:
            return nil
        case .betweenGames(_, _, let lastGameWinner):
            // BWF §7.4 / §11.5：下一局 0:0 由上一局胜者从右发球区先发球（支持局间提前调整下一局双打右区球员）。
            return makeServiceState(
                servingSide: lastGameWinner,
                servingSideScore: 0,
                homeFormation: state.homeFormation,
                awayFormation: state.awayFormation
            )
        case .preMatch, .inGame, .midGameInterval:
            return makeServiceState(
                servingSide: state.servingSide,
                servingSideScore: state.currentGameScore.score(for: state.servingSide),
                homeFormation: state.homeFormation,
                awayFormation: state.awayFormation
            )
        }
    }

    private func makeServiceState(
        servingSide: MatchSide,
        servingSideScore: Int,
        homeFormation: DoublesSideFormation,
        awayFormation: DoublesSideFormation
    ) -> BWFServiceState {
        let court = ServiceCourt.forServerScore(servingSideScore)
        let server: MatchPlayerID
        let receiver: MatchPlayerID

        switch configuration.discipline {
        case .singles:
            server = MatchPlayerID(side: servingSide, slot: .first)
            receiver = MatchPlayerID(side: servingSide.opponent, slot: .first)
        case .doubles:
            let servingFormation = servingSide == .home ? homeFormation : awayFormation
            let receivingFormation = servingSide == .home ? awayFormation : homeFormation
            server = MatchPlayerID(side: servingSide, slot: servingFormation.slot(in: court))
            receiver = MatchPlayerID(side: servingSide.opponent, slot: receivingFormation.slot(in: court))
        }

        return BWFServiceState(
            servingSide: servingSide,
            serviceCourt: court,
            server: server,
            receiver: receiver,
            homeFormation: homeFormation,
            awayFormation: awayFormation
        )
    }

    private func currentCriticalPointState() -> BWFCriticalPointState {
        switch state.phase {
        case .betweenGames, .matchCompleted:
            return .none
        case .preMatch, .inGame, .midGameInterval:
            break
        }

        let preset = configuration.scoringPreset
        let home = state.currentGameScore.home
        let away = state.currentGameScore.away

        let isDeuce = home == away && home >= preset.deucePoints
        let isExtension = home >= preset.deucePoints && away >= preset.deucePoints
        let isSuddenDeath = home == preset.suddenDeathPoints && away == preset.suddenDeathPoints

        var gamePointSides: [MatchSide] = []
        var matchPointSides: [MatchSide] = []

        if preset.hasWonGame(sideScore: home + 1, opponentScore: away) {
            gamePointSides.append(.home)
            if state.gamesWon.home + 1 >= configuration.gamesToWin {
                matchPointSides.append(.home)
            }
        }
        if preset.hasWonGame(sideScore: away + 1, opponentScore: home) {
            gamePointSides.append(.away)
            if state.gamesWon.away + 1 >= configuration.gamesToWin {
                matchPointSides.append(.away)
            }
        }

        return BWFCriticalPointState(
            isDeuce: isDeuce,
            isExtension: isExtension,
            isSuddenDeathCapPoint: isSuddenDeath,
            gamePointSides: gamePointSides,
            matchPointSides: matchPointSides
        )
    }

    private func buildMutation(
        eventId: UUID,
        timestamp: SessionTimelineTimestamp,
        action: BWFScoreMutationAction,
        sessionId: UUID?,
        source: SessionEventSource
    ) -> BWFScoreMutation {
        let currentSnapshot = snapshot
        let base = BWFScoreMutation(
            eventId: eventId,
            timestamp: timestamp,
            action: action,
            snapshot: currentSnapshot,
            sessionEvent: nil
        )
        guard let sessionId else {
            return base
        }
        return BWFScoreMutation(
            eventId: eventId,
            timestamp: timestamp,
            action: action,
            snapshot: currentSnapshot,
            sessionEvent: base.makeSessionEvent(sessionId: sessionId, source: source)
        )
    }
}

// MARK: - Session Timeline & Rally Score Alignment

/// 从 `SessionEvent(type: .scoreChanged)` 解析出的结构化记分事件记录。
struct BWFParsedScoreEvent: Codable, Hashable, Sendable {
    let eventId: UUID
    let sessionId: UUID
    let timestamp: SessionTimelineTimestamp
    let source: SessionEventSource
    let action: BWFScoreMutationAction
    let gameNumber: Int
    let score: BWFGameScore
    let gamesWon: BWFGameScore
    let servingSide: MatchSide?
    let serviceCourt: ServiceCourt?
    let server: MatchPlayerID?
    let receiver: MatchPlayerID?
    let matchPhase: String
    let matchLevel: Int?
    let manuallyCompleted: Bool?
    let isDeuce: Bool
    let isGamePoint: Bool
    let isMatchPoint: Bool
    let rallyIndex: Int
    let confidence: Double

    var scoreOverlay: ScoreOverlay {
        score.scoreOverlay
    }

    var scoreOverlayEvent: ScoreOverlayEvent {
        ScoreOverlayEvent(
            timestamp: timestamp,
            homeScore: score.home,
            awayScore: score.away,
            confidence: confidence
        )
    }
}

/// 回合与比分的对齐结果（服务于回放回合列表、关键分筛选与高光叠加）。
struct BWFScoredRally: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let gameNumber: Int
    let rallyIndexInMatch: Int
    let startTime: SessionTimelineTimestamp
    let endTime: SessionTimelineTimestamp
    let scoreBefore: BWFGameScore
    let scoreAfter: BWFGameScore?
    let scoringSide: MatchSide?
    let wasGamePointRally: Bool
    let wasMatchPointRally: Bool
    let scoreEventId: UUID?
}

/// 基于既有 `SessionEvent` 时间线的记分投影器（不新增第二套事件存储）。
enum BWFScoreTimelineProjector {
    /// 解析单条 `SessionEvent.scoreChanged` 事件；非记分事件或关键字段缺失时返回 `nil`。
    static func parse(_ event: SessionEvent) -> BWFParsedScoreEvent? {
        guard event.type == .scoreChanged else {
            return nil
        }
        guard let homeScore = event.metadata[BWFScoreEventMetadataKey.homeScore].flatMap(Int.init),
              let awayScore = event.metadata[BWFScoreEventMetadataKey.awayScore].flatMap(Int.init) else {
            return nil
        }

        let gameNumber = event.metadata[BWFScoreEventMetadataKey.gameNumber].flatMap(Int.init) ?? 1
        let homeGames = event.metadata[BWFScoreEventMetadataKey.homeGames].flatMap(Int.init) ?? 0
        let awayGames = event.metadata[BWFScoreEventMetadataKey.awayGames].flatMap(Int.init) ?? 0
        let rallyIndex = event.metadata[BWFScoreEventMetadataKey.rallyIndex].flatMap(Int.init) ?? 0
        let scoringSide = event.metadata[BWFScoreEventMetadataKey.scoringSide].flatMap(MatchSide.init(rawValue:))

        let actionToken = event.metadata[BWFScoreEventMetadataKey.action] ?? "point_scored"
        let action: BWFScoreMutationAction
        switch actionToken {
        case "point_undone":
            guard let side = scoringSide,
                  let undoneText = event.metadata[BWFScoreEventMetadataKey.undoneEventId],
                  let undoneID = UUID(uuidString: undoneText) else {
                return nil
            }
            action = .pointUndone(side: side, undoneEventId: undoneID)
        case "game_started":
            action = .gameStarted(gameNumber: gameNumber)
        default:
            action = .pointScored(side: scoringSide ?? .home)
        }

        let servingSide = event.metadata[BWFScoreEventMetadataKey.servingSide].flatMap(MatchSide.init(rawValue:))
        let serviceCourt = event.metadata[BWFScoreEventMetadataKey.serviceCourt].flatMap(ServiceCourt.init(rawValue:))
        let server = event.metadata[BWFScoreEventMetadataKey.serverPlayer].flatMap(MatchPlayerID.init(metadataToken:))
        let receiver = event.metadata[BWFScoreEventMetadataKey.receiverPlayer].flatMap(MatchPlayerID.init(metadataToken:))

        return BWFParsedScoreEvent(
            eventId: event.eventId,
            sessionId: event.sessionId,
            timestamp: event.timestamp,
            source: event.source,
            action: action,
            gameNumber: max(1, gameNumber),
            score: BWFGameScore(home: max(0, homeScore), away: max(0, awayScore)),
            gamesWon: BWFGameScore(home: max(0, homeGames), away: max(0, awayGames)),
            servingSide: servingSide,
            serviceCourt: serviceCourt,
            server: server,
            receiver: receiver,
            matchPhase: event.metadata[BWFScoreEventMetadataKey.matchPhase] ?? "in_progress",
            matchLevel: event.metadata[BWFScoreEventMetadataKey.matchLevel].flatMap(Int.init).flatMap {
                BWFScoreEventMetadataKey.matchLevelRange.contains($0) ? $0 : nil
            },
            manuallyCompleted: event.metadata[BWFScoreEventMetadataKey.manuallyCompleted].flatMap(Bool.init),
            isDeuce: event.metadata[BWFScoreEventMetadataKey.isDeuce] == "true",
            isGamePoint: event.metadata[BWFScoreEventMetadataKey.isGamePoint] == "true",
            isMatchPoint: event.metadata[BWFScoreEventMetadataKey.isMatchPoint] == "true",
            rallyIndex: max(0, rallyIndex),
            confidence: min(max(event.confidence ?? 1.0, 0), 1)
        )
    }

    /// 提取时间线上生效的记分事件序列。
    ///
    /// - Parameter collapseUndonePoints: 为 `true`（默认）时，被 `point_undone` 撤销的误触加分（及跨局误触后未实际打响的
    ///   `game_started`）会从回放时间线中消解，避免导出成片或教练复盘出现短暂错误比分闪烁。
    static func effectiveScoreEvents(
        from events: [SessionEvent],
        collapseUndonePoints: Bool = true
    ) -> [BWFParsedScoreEvent] {
        let indexed = events.enumerated().compactMap { offset, event -> (Int, BWFParsedScoreEvent)? in
            guard let parsed = parse(event) else {
                return nil
            }
            return (offset, parsed)
        }
        let sorted = indexed.sorted { lhs, rhs in
            if lhs.1.timestamp != rhs.1.timestamp {
                return lhs.1.timestamp < rhs.1.timestamp
            }
            return lhs.0 < rhs.0
        }.map(\.1)

        guard collapseUndonePoints else {
            return sorted
        }

        var effective: [BWFParsedScoreEvent] = []
        for item in sorted {
            switch item.action {
            case .pointScored, .gameStarted:
                effective.append(item)
            case .pointUndone(_, let undoneEventId):
                if let index = effective.lastIndex(where: { $0.eventId == undoneEventId }) {
                    effective.remove(at: index)
                }
                // 若跨局撤销回到了更早的局号，一并移除之后尚未产生有效得分的下一局 `game_started` 占位事件。
                effective.removeAll { candidate in
                    if case .gameStarted(let startedGame) = candidate.action {
                        return startedGame > item.gameNumber
                    }
                    return false
                }
            }
        }
        return effective
    }

    /// 将 `SessionEvent` 列表直接投影为既有 `ScoreOverlayEvent` 数组。
    static func overlayEvents(
        from events: [SessionEvent],
        collapseUndonePoints: Bool = true
    ) -> [ScoreOverlayEvent] {
        effectiveScoreEvents(from: events, collapseUndonePoints: collapseUndonePoints)
            .map(\.scoreOverlayEvent)
    }

    /// 查询回放时间轴任意 `SessionTime` 时刻应显示的 `ScoreOverlay`（首分前默认为 `0:0`）。
    static func scoreOverlay(
        at timestamp: SessionTime,
        in events: [SessionEvent],
        collapseUndonePoints: Bool = true
    ) -> ScoreOverlay {
        let timeline = effectiveScoreEvents(from: events, collapseUndonePoints: collapseUndonePoints)
        guard let active = timeline.last(where: { $0.timestamp <= timestamp }) else {
            return BWFGameScore.zero.scoreOverlay
        }
        if active.matchPhase == "between_games" {
            let hasNewGameRallyStarted = events.contains { event in
                event.type == .rallyStarted && event.timestamp > active.timestamp && event.timestamp <= timestamp
            }
            if hasNewGameRallyStarted {
                return BWFGameScore.zero.scoreOverlay
            }
        }
        return active.scoreOverlay
    }

    /// 将 `rallyStarted` / `rallyEnded` 回合区间与生效的 `scoreChanged` 记分事件按时间顺序对齐。
    static func alignRalliesWithScores(in events: [SessionEvent]) -> [BWFScoredRally] {
        let sortedEvents = events.enumerated().sorted { lhs, rhs in
            if lhs.element.timestamp != rhs.element.timestamp {
                return lhs.element.timestamp < rhs.element.timestamp
            }
            return lhs.offset < rhs.offset
        }.map(\.element)

        var rallyWindows: [(id: UUID, start: SessionTimelineTimestamp, end: SessionTimelineTimestamp)] = []
        var openStart: (id: UUID, time: SessionTimelineTimestamp)?
        for event in sortedEvents {
            switch event.type {
            case .rallyStarted:
                if openStart == nil {
                    openStart = (event.eventId, event.timestamp)
                }
            case .rallyEnded:
                if let activeStart = openStart, event.timestamp >= activeStart.time {
                    rallyWindows.append((id: activeStart.id, start: activeStart.time, end: event.timestamp))
                    openStart = nil
                }
            default:
                break
            }
        }

        let pointEvents = effectiveScoreEvents(from: events, collapseUndonePoints: true).filter { item in
            if case .pointScored = item.action {
                return true
            }
            return false
        }

        var unconsumedPointIndex = 0
        var runningGameNumber = 1
        var runningScore = BWFGameScore.zero
        var runningWasGamePoint = false
        var runningWasMatchPoint = false
        var result: [BWFScoredRally] = []

        for (index, window) in rallyWindows.enumerated() {
            let nextRallyStart = index + 1 < rallyWindows.count ? rallyWindows[index + 1].start : nil

            // 若某个计分事件发生在本回合开始前（无匹配回合窗口的手动补记），先推进基线比分。
            while unconsumedPointIndex < pointEvents.count,
                  pointEvents[unconsumedPointIndex].timestamp < window.start {
                let skipped = pointEvents[unconsumedPointIndex]
                advanceBaseline(
                    with: skipped,
                    runningGameNumber: &runningGameNumber,
                    runningScore: &runningScore,
                    runningWasGamePoint: &runningWasGamePoint,
                    runningWasMatchPoint: &runningWasMatchPoint
                )
                unconsumedPointIndex += 1
            }

            var matchedPoint: BWFParsedScoreEvent?
            if unconsumedPointIndex < pointEvents.count {
                let candidate = pointEvents[unconsumedPointIndex]
                let beforeNextRally = nextRallyStart.map { candidate.timestamp <= $0 } ?? true
                if candidate.timestamp >= window.start, beforeNextRally {
                    matchedPoint = candidate
                    unconsumedPointIndex += 1
                }
            }

            let rallyGameNumber: Int
            let scoreBeforeRally: BWFGameScore
            if let matchedPoint, matchedPoint.gameNumber != runningGameNumber {
                rallyGameNumber = matchedPoint.gameNumber
                scoreBeforeRally = .zero
                runningWasGamePoint = false
                runningWasMatchPoint = false
            } else {
                rallyGameNumber = runningGameNumber
                scoreBeforeRally = runningScore
            }

            let scoringSide: MatchSide?
            if let matchedPoint, case .pointScored(let side) = matchedPoint.action {
                scoringSide = side
            } else {
                scoringSide = nil
            }

            result.append(BWFScoredRally(
                id: window.id,
                gameNumber: rallyGameNumber,
                rallyIndexInMatch: index + 1,
                startTime: window.start,
                endTime: window.end,
                scoreBefore: scoreBeforeRally,
                scoreAfter: matchedPoint?.score,
                scoringSide: scoringSide,
                wasGamePointRally: runningWasGamePoint,
                wasMatchPointRally: runningWasMatchPoint,
                scoreEventId: matchedPoint?.eventId
            ))

            if let matchedPoint {
                advanceBaseline(
                    with: matchedPoint,
                    runningGameNumber: &runningGameNumber,
                    runningScore: &runningScore,
                    runningWasGamePoint: &runningWasGamePoint,
                    runningWasMatchPoint: &runningWasMatchPoint
                )
            }
        }

        return result
    }

    private static func advanceBaseline(
        with event: BWFParsedScoreEvent,
        runningGameNumber: inout Int,
        runningScore: inout BWFGameScore,
        runningWasGamePoint: inout Bool,
        runningWasMatchPoint: inout Bool
    ) {
        if event.matchPhase == "between_games" {
            runningGameNumber = event.gameNumber + 1
            runningScore = .zero
            runningWasGamePoint = false
            runningWasMatchPoint = false
        } else {
            runningGameNumber = event.gameNumber
            runningScore = event.score
            runningWasGamePoint = event.isGamePoint
            runningWasMatchPoint = event.isMatchPoint
        }
    }
}
