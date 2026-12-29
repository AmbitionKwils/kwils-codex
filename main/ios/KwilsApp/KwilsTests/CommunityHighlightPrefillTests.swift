import XCTest
@testable import Kwils

final class CommunityHighlightPrefillTests: XCTestCase {

    // MARK: - 1. 空数据与占位/演示隔离（空数据）

    func testEmptyInputProducesNoFabricatedScoresDurationsOrTags() {
        let prefill = CommunityHighlightPrefillBuilder.build(CommunityHighlightPrefillInput())

        XCTAssertEqual(prefill.matchStatus, .unscored)
        XCTAssertNil(prefill.discipline)
        XCTAssertNil(prefill.scoringPreset)
        XCTAssertNil(prefill.gamesWon)
        XCTAssertTrue(prefill.gameScores.isEmpty)
        XCTAssertNil(prefill.gameScoresText)
        XCTAssertNil(prefill.clipScore)
        XCTAssertNil(prefill.scoreSummaryText)
        XCTAssertNil(prefill.matchOverlayScore)

        XCTAssertNil(prefill.rallyDurationSeconds)
        XCTAssertEqual(prefill.rallyCountInClip, 0)
        XCTAssertNil(prefill.totalSessionRallyCount)
        XCTAssertNil(prefill.clipDurationSeconds)
        XCTAssertNil(prefill.durationSource)
        XCTAssertNil(prefill.durationSummaryText)

        XCTAssertTrue(prefill.autoSelectedTags.isEmpty)
        XCTAssertTrue(prefill.suggestedTags.isEmpty)
        XCTAssertEqual(prefill.suggestedTitle, "")
        XCTAssertNil(prefill.suggestedLocation)
        XCTAssertEqual(prefill.captionBody, "")
        XCTAssertFalse(prefill.hasPrefilledContext)
    }

    func testPlaceholdersAndDemoSourceAreSanitizedWithoutLeakingFakeData() {
        let placeholderPrefill = CommunityHighlightPrefillBuilder.build(
            CommunityHighlightPrefillInput(
                assetTitle: "   ",
                courtName: "未命名球场",
                legacyScoreline: "待补充"
            )
        )
        XCTAssertEqual(placeholderPrefill.matchStatus, .unscored)
        XCTAssertNil(placeholderPrefill.suggestedLocation)
        XCTAssertNil(placeholderPrefill.scoreSummaryText)
        XCTAssertTrue(placeholderPrefill.suggestedTags.isEmpty)
        XCTAssertEqual(placeholderPrefill.captionBody, "")

        let demoSessionID = UUID()
        let demoAnalysis = makeAnalysis(
            sessionID: demoSessionID,
            scoreline: "21-17",
            events: []
        )
        let demoPrefill = CommunityHighlightPrefillBuilder.build(
            CommunityHighlightPrefillInput(
                assetTitle: "周三双打训练回放",
                clipTitle: "连续防守后的反击",
                courtName: "青岛羽羽中心",
                recordingSource: .demo,
                captureMode: .match,
                isHighlight: true,
                clipRange: 10...24,
                analysis: demoAnalysis,
                legacyScoreline: "21-17"
            )
        )
        XCTAssertEqual(demoPrefill.matchStatus, .unscored)
        XCTAssertNil(demoPrefill.scoreSummaryText)
        XCTAssertNil(demoPrefill.durationSummaryText)
        XCTAssertTrue(demoPrefill.suggestedTags.isEmpty)
        XCTAssertEqual(demoPrefill.captionBody, "")
    }

    // MARK: - 2. 已完赛场景（完赛）

    func testCompletedThreeGameDoublesMatchHighlightPrefillsScoreGamesDurationAndTags() throws {
        let sessionID = UUID()
        var engine = BWFScoreEngine(
            configuration: BWFMatchConfiguration(
                discipline: .doubles,
                scoringPreset: .points21,
                gamesToWin: 2,
                initialServer: .home
            )
        )
        var events: [SessionEvent] = []
        var cursor: TimeInterval = 10

        // 第 1 局：我方 21-17 获胜
        try playGameToScore(
            engine: &engine,
            sessionID: sessionID,
            targetHome: 21,
            targetAway: 17,
            cursor: &cursor,
            events: &events
        )
        let startG2 = try engine.startNextGame(
            at: SessionTimelineTimestamp(seconds: cursor),
            sessionId: sessionID
        )
        events.append(try XCTUnwrap(startG2.sessionEvent))
        cursor += 5

        // 第 2 局：对手 19-21 扳回一局
        try playGameToScore(
            engine: &engine,
            sessionID: sessionID,
            targetHome: 19,
            targetAway: 21,
            cursor: &cursor,
            events: &events
        )
        let startG3 = try engine.startNextGame(
            at: SessionTimelineTimestamp(seconds: cursor),
            sessionId: sessionID
        )
        events.append(try XCTUnwrap(startG3.sessionEvent))
        cursor += 5

        // 第 3 局先打到 20-18（我方握有赛点）
        try playGameToScore(
            engine: &engine,
            sessionID: sessionID,
            targetHome: 20,
            targetAway: 18,
            cursor: &cursor,
            events: &events
        )

        // 决胜回合：1400s 开始，1418.4s 结束（长回合 18.4 秒），1420s 记下赛胜分 21-18
        let finalRallyStart: TimeInterval = 1400.0
        let finalRallyEnd: TimeInterval = 1418.4
        events.append(
            SessionEvent(
                sessionId: sessionID,
                timestamp: SessionTimelineTimestamp(seconds: finalRallyStart),
                type: .rallyStarted,
                source: .system,
                confidence: 0.9
            )
        )
        events.append(
            SessionEvent(
                sessionId: sessionID,
                timestamp: SessionTimelineTimestamp(seconds: finalRallyEnd),
                type: .rallyEnded,
                source: .system,
                confidence: 0.9
            )
        )
        let winningPoint = try engine.recordPoint(
            for: .home,
            at: SessionTimelineTimestamp(seconds: 1420.0),
            sessionId: sessionID
        )
        events.append(try XCTUnwrap(winningPoint.sessionEvent))

        let analysis = makeAnalysis(
            sessionID: sessionID,
            scoreline: engine.snapshot.formattedScoreline,
            events: events
        )

        let prefill = CommunityHighlightPrefillBuilder.build(
            CommunityHighlightPrefillInput(
                assetTitle: "周五晚双打对抗",
                clipTitle: "精彩标记",
                courtName: "青岛羽羽中心 3号场",
                recordingSource: .camera,
                captureMode: .match,
                isHighlight: true,
                clipRange: 1399.0...1421.0,
                assetDuration: 1500.0,
                analysis: analysis
            )
        )

        XCTAssertEqual(prefill.suggestedType, .highlight)
        XCTAssertEqual(prefill.matchStatus, .completed(winner: .home))
        XCTAssertEqual(prefill.discipline, .doubles)
        XCTAssertEqual(prefill.scoringPreset, .points21)
        XCTAssertEqual(prefill.gamesWon, BWFGameScore(home: 2, away: 1))
        XCTAssertEqual(
            prefill.gameScores,
            [
                CommunityPrefillGameScore(gameNumber: 1, score: BWFGameScore(home: 21, away: 17), isGameCompleted: true),
                CommunityPrefillGameScore(gameNumber: 2, score: BWFGameScore(home: 19, away: 21), isGameCompleted: true),
                CommunityPrefillGameScore(gameNumber: 3, score: BWFGameScore(home: 21, away: 18), isGameCompleted: true)
            ]
        )
        XCTAssertEqual(prefill.gameScoresText, "21-17 / 19-21 / 21-18")

        let clipScore = try XCTUnwrap(prefill.clipScore)
        XCTAssertEqual(clipScore.gameNumber, 3)
        XCTAssertEqual(clipScore.endScore, BWFGameScore(home: 21, away: 18))
        XCTAssertTrue(clipScore.criticalLabels.contains("赛胜分"))
        XCTAssertEqual(prefill.matchOverlayScore, ScoreOverlay(homeScore: 21, awayScore: 18))

        let rallyDuration = try XCTUnwrap(prefill.rallyDurationSeconds)
        XCTAssertEqual(rallyDuration, 18.4, accuracy: 0.01)
        XCTAssertEqual(prefill.durationSource, .rallyEvent)
        XCTAssertEqual(prefill.durationSummaryText, "回合时长：18 秒")

        XCTAssertEqual(prefill.suggestedTitle, "精彩标记 · 第 3 局 21-18")
        XCTAssertEqual(prefill.suggestedLocation, "青岛羽羽中心 3号场")
        XCTAssertTrue(prefill.captionBody.contains("本球比分：第 3 局 21-18（赛胜分）"))
        XCTAssertTrue(prefill.captionBody.contains("整场局分：总比分 2-1（21-17 / 19-21 / 21-18 · 已完赛）"))
        XCTAssertTrue(prefill.captionBody.contains("回合时长：18 秒"))

        XCTAssertTrue(prefill.suggestedTags.contains("高光"))
        XCTAssertTrue(prefill.suggestedTags.contains("双打"))
        XCTAssertTrue(prefill.suggestedTags.contains("赛胜分"))
        XCTAssertTrue(prefill.suggestedTags.contains("决胜局"))
        XCTAssertTrue(prefill.suggestedTags.contains("比赛"))
        XCTAssertTrue(prefill.suggestedTags.contains("长回合"))
        XCTAssertTrue(prefill.suggestedTags.contains("羽毛球"))
        XCTAssertTrue(prefill.suggestedTags.contains("21分制"))
        XCTAssertLessThanOrEqual(prefill.autoSelectedTags.count, CommunityHighlightPrefillBuilder.maxAutoSelectedTagCount)
    }

    func testCompletedFifteenPointSingleGameWholeMatchPostPrefillsMatchScoreSummary() throws {
        let sessionID = UUID()
        var engine = BWFScoreEngine(
            configuration: BWFMatchConfiguration(
                discipline: .singles,
                scoringPreset: .points15,
                gamesToWin: 1,
                initialServer: .away
            )
        )
        var events: [SessionEvent] = []
        var cursor: TimeInterval = 5
        try playGameToScore(
            engine: &engine,
            sessionID: sessionID,
            targetHome: 13,
            targetAway: 15,
            cursor: &cursor,
            events: &events
        )

        let segments = [
            MediaSegment(id: UUID(), start: 12, end: 22, title: "回合 1", origin: .rule, confidence: nil),
            MediaSegment(id: UUID(), start: 40, end: 57, title: "回合 2", origin: .rule, confidence: nil)
        ]

        let prefill = CommunityHighlightPrefillBuilder.build(
            CommunityHighlightPrefillInput(
                assetTitle: "",
                courtName: "市北体育馆",
                recordingSource: .camera,
                captureMode: .match,
                isHighlight: false,
                clipRange: nil,
                assetDuration: 420,
                segments: segments,
                analysis: makeAnalysis(sessionID: sessionID, scoreline: nil, events: events)
            )
        )

        XCTAssertEqual(prefill.matchStatus, .completed(winner: .away))
        XCTAssertEqual(prefill.discipline, .singles)
        XCTAssertEqual(prefill.scoringPreset, .points15)
        XCTAssertEqual(prefill.gameScoresText, "13-15")
        XCTAssertNil(prefill.clipScore)
        XCTAssertEqual(prefill.suggestedTitle, "单打对局 · 13-15")
        XCTAssertTrue(prefill.captionBody.contains("比赛比分：13-15（已完赛）"))
        XCTAssertTrue(prefill.captionBody.contains("最长回合 17 秒"))
        XCTAssertTrue(prefill.suggestedTags.contains("单打"))
        XCTAssertTrue(prefill.suggestedTags.contains("15分制"))
    }

    // MARK: - 3. 未完赛场景（未完赛）

    func testUnfinishedMatchMidSecondGameMarksUnfinishedAndPreservesCompletedFirstGame() throws {
        let sessionID = UUID()
        var engine = BWFScoreEngine(
            configuration: BWFMatchConfiguration(
                discipline: .singles,
                scoringPreset: .points21,
                gamesToWin: 2
            )
        )
        var events: [SessionEvent] = []
        var cursor: TimeInterval = 8

        // 第 1 局完局：21-19
        try playGameToScore(
            engine: &engine,
            sessionID: sessionID,
            targetHome: 21,
            targetAway: 19,
            cursor: &cursor,
            events: &events
        )
        let startG2 = try engine.startNextGame(
            at: SessionTimelineTimestamp(seconds: cursor),
            sessionId: sessionID
        )
        events.append(try XCTUnwrap(startG2.sessionEvent))
        cursor += 4

        // 第 2 局打到 14-12 场地到时停录（未完赛）
        try playGameToScore(
            engine: &engine,
            sessionID: sessionID,
            targetHome: 14,
            targetAway: 12,
            cursor: &cursor,
            events: &events
        )
        let latestPointTime = cursor - 8

        let prefill = CommunityHighlightPrefillBuilder.build(
            CommunityHighlightPrefillInput(
                assetTitle: "周二晚单打",
                clipTitle: "网前变线",
                courtName: "运动公园 2号场",
                recordingSource: .camera,
                captureMode: .match,
                isHighlight: true,
                clipRange: (latestPointTime - 10)...(latestPointTime + 1),
                analysis: makeAnalysis(sessionID: sessionID, scoreline: "21-19, 14-12", events: events)
            )
        )

        XCTAssertEqual(prefill.matchStatus, .unfinished)
        XCTAssertFalse(prefill.matchStatus.isCompleted)
        XCTAssertEqual(prefill.gamesWon, BWFGameScore(home: 1, away: 0))
        XCTAssertEqual(
            prefill.gameScores,
            [
                CommunityPrefillGameScore(gameNumber: 1, score: BWFGameScore(home: 21, away: 19), isGameCompleted: true),
                CommunityPrefillGameScore(gameNumber: 2, score: BWFGameScore(home: 14, away: 12), isGameCompleted: false)
            ]
        )
        XCTAssertEqual(prefill.gameScoresText, "21-19 / 14-12")
        XCTAssertEqual(prefill.clipScore?.gameNumber, 2)
        XCTAssertEqual(prefill.clipScore?.endScore, BWFGameScore(home: 14, away: 12))

        // 无回合切分事件时，诚实标注“片段时长”，不冒充“回合时长”
        XCTAssertNil(prefill.rallyDurationSeconds)
        XCTAssertEqual(try XCTUnwrap(prefill.clipDurationSeconds), 11.0, accuracy: 0.01)
        XCTAssertEqual(prefill.durationSource, .highlightClip)
        XCTAssertEqual(prefill.durationSummaryText, "片段时长：11 秒")

        XCTAssertTrue(prefill.captionBody.contains("本球比分：第 2 局 14-12"))
        XCTAssertTrue(prefill.captionBody.contains("当前局分：21-19 / 14-12（大局 1-0 · 未完赛）"))
        XCTAssertTrue(prefill.captionBody.contains("片段时长：11 秒"))
        XCTAssertFalse(prefill.captionBody.contains("已完赛"))
        XCTAssertFalse(prefill.captionBody.contains("总比分"))
    }

    func testUnfinishedSingleGameAvoidsDuplicateScoreLineAndCollapsesUndoneMatchPoint() throws {
        let sessionID = UUID()
        var engine = BWFScoreEngine(
            configuration: BWFMatchConfiguration(
                discipline: .doubles,
                scoringPreset: .points21,
                gamesToWin: 1
            )
        )
        var events: [SessionEvent] = []
        var cursor: TimeInterval = 10

        try playGameToScore(
            engine: &engine,
            sessionID: sessionID,
            targetHome: 20,
            targetAway: 18,
            cursor: &cursor,
            events: &events
        )
        let matchPointTime = cursor - 8

        // 误触加到 21-18 完赛，随后立刻撤销回 20-18
        let accidentalWin = try engine.recordPoint(
            for: .home,
            at: SessionTimelineTimestamp(seconds: cursor),
            sessionId: sessionID
        )
        events.append(try XCTUnwrap(accidentalWin.sessionEvent))
        let undo = try engine.undoLastPoint(
            at: SessionTimelineTimestamp(seconds: cursor + 2),
            sessionId: sessionID
        )
        events.append(try XCTUnwrap(undo.sessionEvent))

        let prefill = CommunityHighlightPrefillBuilder.build(
            CommunityHighlightPrefillInput(
                assetTitle: "队内赛",
                recordingSource: .camera,
                captureMode: .match,
                isHighlight: true,
                clipRange: (matchPointTime - 6)...(matchPointTime + 1),
                analysis: makeAnalysis(sessionID: sessionID, scoreline: "21-18", events: events)
            )
        )

        XCTAssertEqual(prefill.matchStatus, .unfinished)
        XCTAssertEqual(prefill.gameScoresText, "20-18")
        XCTAssertEqual(prefill.clipScore?.endScore, BWFGameScore(home: 20, away: 18))
        XCTAssertTrue(prefill.captionBody.contains("赛点"))
        XCTAssertTrue(prefill.captionBody.contains("未完赛"))
        XCTAssertFalse(prefill.captionBody.contains("21-18"))
        XCTAssertFalse(prefill.captionBody.contains("已完赛"))
        XCTAssertTrue(prefill.suggestedTags.contains("赛点"))
    }

    func testUndoingAllScoredPointsClearsStaleSummaryScorelineToUnscored() throws {
        let sessionID = UUID()
        var engine = BWFScoreEngine()
        let point = try engine.recordPoint(
            for: .home,
            at: SessionTimelineTimestamp(seconds: 12),
            sessionId: sessionID
        )
        let undo = try engine.undoLastPoint(
            at: SessionTimelineTimestamp(seconds: 14),
            sessionId: sessionID
        )
        let events = [try XCTUnwrap(point.sessionEvent), try XCTUnwrap(undo.sessionEvent)]

        let prefill = CommunityHighlightPrefillBuilder.build(
            CommunityHighlightPrefillInput(
                assetTitle: "测试录像",
                recordingSource: .camera,
                isHighlight: true,
                analysis: makeAnalysis(sessionID: sessionID, scoreline: "1-0", events: events),
                legacyScoreline: "1-0"
            )
        )

        XCTAssertEqual(prefill.matchStatus, .unscored)
        XCTAssertNil(prefill.scoreSummaryText)
        XCTAssertNil(prefill.gameScoresText)
        XCTAssertNil(prefill.matchOverlayScore)
    }

    // MARK: - 4. 击球类型 AI 诚实门禁（无达标 AI 时绝不自动填、不冒充）

    func testUnverifiedSmashCandidateAndUnverifiedStrokeEvidenceNeverAutoFillStrokeTags() {
        let sessionID = UUID()
        let unverifiedEvents: [SessionEvent] = [
            SessionEvent(
                sessionId: sessionID,
                timestamp: SessionTimelineTimestamp(seconds: 15),
                type: .rallyStarted,
                source: .system,
                confidence: 0.75
            ),
            SessionEvent(
                sessionId: sessionID,
                timestamp: SessionTimelineTimestamp(seconds: 21),
                type: .smashCandidate,
                source: .shuttleProvider,
                confidence: 0.96,
                metadata: ["rule_version": "event-fusion-v1"]
            ),
            SessionEvent(
                sessionId: sessionID,
                timestamp: SessionTimelineTimestamp(seconds: 24),
                type: .rallyEnded,
                source: .system,
                confidence: 0.75
            )
        ]

        let unverifiedEvidences: [VerifiedStrokeTagEvidence] = [
            VerifiedStrokeTagEvidence(
                stroke: .smash,
                confidence: 0.99,
                modelVersion: "heuristic-v0",
                isBenchmarkVerified: false
            ),
            VerifiedStrokeTagEvidence(
                stroke: .netKill,
                confidence: 0.72,
                modelVersion: "m3-candidate",
                isBenchmarkVerified: true
            )
        ]

        let prefill = CommunityHighlightPrefillBuilder.build(
            CommunityHighlightPrefillInput(
                assetTitle: "训练录像",
                clipTitle: "杀球候选",
                recordingSource: .camera,
                captureMode: .training,
                isHighlight: true,
                clipRange: 14...25,
                analysis: makeAnalysis(sessionID: sessionID, scoreline: nil, events: unverifiedEvents),
                verifiedStrokes: unverifiedEvidences
            )
        )

        let forbiddenStrokeTags = Set(BadmintonVerifiedStrokeKind.allCases.map(\.tagLabel))
        XCTAssertTrue(forbiddenStrokeTags.isDisjoint(with: Set(prefill.autoSelectedTags)))
        XCTAssertTrue(forbiddenStrokeTags.isDisjoint(with: Set(prefill.suggestedTags)))
        XCTAssertFalse(prefill.captionBody.contains("杀球"))
        XCTAssertNotNil(prefill.strokeTagAvailability.noticeText)

        // 当未来模型通过评测集验证且置信度达标时，契约允许显式放行并标记 `.verifiedStrokeAI` 来源
        let verifiedPrefill = CommunityHighlightPrefillBuilder.build(
            CommunityHighlightPrefillInput(
                assetTitle: "训练录像",
                recordingSource: .camera,
                captureMode: .training,
                isHighlight: true,
                clipRange: 14...25,
                analysis: makeAnalysis(sessionID: sessionID, scoreline: nil, events: unverifiedEvents),
                verifiedStrokes: [
                    VerifiedStrokeTagEvidence(
                        stroke: .smash,
                        confidence: 0.91,
                        modelVersion: "tracknet-action-v1",
                        isBenchmarkVerified: true
                    )
                ]
            )
        )
        XCTAssertTrue(verifiedPrefill.suggestedTags.contains("杀球"))
        XCTAssertEqual(
            verifiedPrefill.tagSuggestions.first(where: { $0.tag == "杀球" })?.source,
            .verifiedStrokeAI
        )
        XCTAssertEqual(verifiedPrefill.strokeTagAvailability, .verified(tags: ["杀球"]))
    }

    // MARK: - 5. 同场多比赛段、连得分区间与延迟加分对齐

    func testMultiMatchSessionSelectsSegmentByClipTimeAndFormatsScoringRunProgression() throws {
        let sessionID = UUID()
        var events: [SessionEvent] = []

        // 第一场（10s...320s）：11 分制单局完赛 11-8，尾段连得 3 分（8-8 -> 11-8）
        var firstMatch = BWFScoreEngine(
            configuration: BWFMatchConfiguration(
                discipline: .doubles,
                scoringPreset: .points11,
                gamesToWin: 1
            )
        )
        var firstCursor: TimeInterval = 10
        try playGameToScore(
            engine: &firstMatch,
            sessionID: sessionID,
            targetHome: 8,
            targetAway: 8,
            cursor: &firstCursor,
            events: &events
        )
        let runWindowStart = firstCursor
        for _ in 0..<3 {
            let point = try firstMatch.recordPoint(
                for: .home,
                at: SessionTimelineTimestamp(seconds: firstCursor),
                sessionId: sessionID
            )
            events.append(try XCTUnwrap(point.sessionEvent))
            firstCursor += 6
        }
        let runWindowEnd = firstCursor

        // 第二场（600s...720s）：同场新开一局，打到 5-4 未完赛；某回合 700...710s 结束，712.5s 场边延迟点按加分
        var secondMatch = BWFScoreEngine(
            configuration: BWFMatchConfiguration(
                discipline: .doubles,
                scoringPreset: .points11,
                gamesToWin: 1
            )
        )
        var secondCursor: TimeInterval = 600
        try playGameToScore(
            engine: &secondMatch,
            sessionID: sessionID,
            targetHome: 4,
            targetAway: 4,
            cursor: &secondCursor,
            events: &events
        )
        let delayedPoint = try secondMatch.recordPoint(
            for: .home,
            at: SessionTimelineTimestamp(seconds: 712.5),
            sessionId: sessionID
        )
        events.append(try XCTUnwrap(delayedPoint.sessionEvent))

        let analysis = makeAnalysis(sessionID: sessionID, scoreline: nil, events: events)

        // 剪辑落在第一场尾段连得 3 分窗口
        let firstMatchPrefill = CommunityHighlightPrefillBuilder.build(
            CommunityHighlightPrefillInput(
                assetTitle: "周末双打两连场",
                recordingSource: .camera,
                captureMode: .match,
                isHighlight: true,
                clipRange: (runWindowStart - 1)...runWindowEnd,
                analysis: analysis
            )
        )
        XCTAssertEqual(firstMatchPrefill.matchStatus, .completed(winner: .home))
        XCTAssertEqual(firstMatchPrefill.gameScoresText, "11-8")
        XCTAssertEqual(firstMatchPrefill.clipScore?.scoreProgressionText, "第 1 局 8-8 → 11-8")
        XCTAssertTrue(firstMatchPrefill.clipScore?.criticalLabels.contains("连得 3 分") == true)
        XCTAssertTrue(firstMatchPrefill.suggestedTags.contains("连续得分"))
        XCTAssertTrue(firstMatchPrefill.suggestedTags.contains("11分制"))

        // 剪辑落在第二场 700...710s（兼容片段结束后 2.5s 的场边延迟记分）
        let secondMatchPrefill = CommunityHighlightPrefillBuilder.build(
            CommunityHighlightPrefillInput(
                assetTitle: "周末双打两连场",
                recordingSource: .camera,
                captureMode: .match,
                isHighlight: true,
                clipRange: 700.0...710.0,
                analysis: analysis
            )
        )
        XCTAssertEqual(secondMatchPrefill.matchStatus, .unfinished)
        XCTAssertEqual(secondMatchPrefill.gameScoresText, "5-4")
        XCTAssertEqual(secondMatchPrefill.clipScore?.endScore, BWFGameScore(home: 5, away: 4))
    }

    // MARK: - 6. 发布表单接通、非破坏式合并与不假装已发布

    func testMakeDraftFormAndApplyingIfEmptyPreserveUserEditsAndKeepDraftStatus() throws {
        let sessionID = UUID()
        var engine = BWFScoreEngine(
            configuration: BWFMatchConfiguration(discipline: .doubles, scoringPreset: .points21, gamesToWin: 1)
        )
        var events: [SessionEvent] = []
        var cursor: TimeInterval = 5
        try playGameToScore(
            engine: &engine,
            sessionID: sessionID,
            targetHome: 21,
            targetAway: 19,
            cursor: &cursor,
            events: &events
        )

        let asset = RecordingAsset(
            id: UUID(),
            sessionID: sessionID,
            title: "周四晚俱乐部内战",
            courtName: "羽羽中心 1号场",
            kind: .video,
            duration: 600,
            resolution: .p1080,
            frameRate: 60,
            sessionState: .localSaved,
            cameraSlotIDs: ["local"],
            activeSlotID: "local",
            captureMode: .match,
            failureReason: nil,
            localPath: "/tmp/source.mp4",
            remoteID: nil,
            checksum: nil,
            byteSize: 4096,
            coverFrame: nil,
            derived: [],
            markers: [],
            segments: [],
            highlights: [],
            motionReportJSON: nil,
            uploadState: .pending,
            aiState: nil,
            createdAt: Date(timeIntervalSince1970: 1_760_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_760_000_000)
        )
        let highlightID = UUID()
        let clipEnd = cursor
        let clipStart = max(0, clipEnd - 12)
        let project = EditProject.make(
            asset: asset,
            title: "高光",
            sourceIn: clipStart,
            sourceOut: clipEnd,
            highlightID: highlightID
        )
        let reference = CommunityMediaReference(
            sourceAssetID: asset.id,
            playbackAssetID: UUID(),
            sourceSessionID: sessionID,
            sourceHighlightID: highlightID,
            variant: .communityPlayback,
            localPath: "/tmp/community-playback.mp4",
            remoteVideoID: nil,
            duration: 12,
            thumbnailPath: nil,
            sport: "badminton"
        )

        let input = CommunityHighlightPrefillInput.from(
            asset: asset,
            analysis: makeAnalysis(sessionID: sessionID, scoreline: "21-19", events: events),
            project: project
        )
        let prefill = CommunityHighlightPrefillBuilder.build(input)
        let form = prefill.makeDraftForm(
            videoPath: "/tmp/community-playback.mp4",
            visibility: .private,
            mediaReference: reference
        )

        XCTAssertEqual(form.type, .highlight)
        XCTAssertEqual(form.title, "高光 · 第 1 局 21-19")
        XCTAssertFalse(form.body.isEmpty)
        XCTAssertEqual(form.location, "羽羽中心 1号场")
        XCTAssertEqual(form.visibility, .private)
        XCTAssertEqual(form.mediaReference?.variant, .communityPlayback)

        // 转为持久化 PostDraft 时严格处于草稿态，绝不假装已发布
        let persistedDraft = form.asPostDraft(status: .draft, error: nil)
        XCTAssertEqual(persistedDraft.status, .draft)
        XCTAssertNotEqual(persistedDraft.status, .published)

        // 用户已手写字段绝不被覆盖；空白字段自动补齐
        let partiallyEdited = CommunityComposerDraftForm(
            type: .highlight,
            title: "我手写的决胜球标题",
            body: "",
            tags: ["自定义标签"],
            location: "未命名球场",
            videoPath: "/tmp/community-playback.mp4",
            visibility: .public,
            mediaReference: reference
        )
        let merged = prefill.applyingIfEmpty(to: partiallyEdited)
        XCTAssertEqual(merged.title, "我手写的决胜球标题")
        XCTAssertEqual(merged.body, prefill.captionBody)
        XCTAssertEqual(merged.tags, ["自定义标签"])
        XCTAssertEqual(merged.location, "羽羽中心 1号场")
        XCTAssertEqual(merged.visibility, .public)
    }

    // MARK: - 7. 本地 analysis.json 正常 / 缺失 / 损坏三态读取

    func testPrefillLoaderReadsValidAnalysisAndDegradesGracefullyWhenMissingOrCorrupted() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("CommunityHighlightPrefillTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let validSessionID = UUID()
        var engine = BWFScoreEngine(
            configuration: BWFMatchConfiguration(discipline: .singles, scoringPreset: .points21, gamesToWin: 1)
        )
        var events: [SessionEvent] = []
        var cursor: TimeInterval = 4
        try playGameToScore(
            engine: &engine,
            sessionID: validSessionID,
            targetHome: 11,
            targetAway: 9,
            cursor: &cursor,
            events: &events
        )
        let analysis = makeAnalysis(sessionID: validSessionID, scoreline: "11-9", events: events)

        let validMetadataDir = tempRoot
            .appendingPathComponent(validSessionID.uuidString, isDirectory: true)
            .appendingPathComponent("metadata", isDirectory: true)
        try FileManager.default.createDirectory(at: validMetadataDir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let encoded = try encoder.encode(analysis)
        try encoded.write(to: validMetadataDir.appendingPathComponent("analysis.json"), options: .atomic)

        let reader = LocalSessionAnalysisReader(sessionsRootURL: tempRoot)
        let loader = CommunityHighlightPrefillLoader(analysisReader: reader)

        // 1) 正常 analysis.json
        let validAsset = makeTestAsset(sessionID: validSessionID, title: "正常会话", courtName: "1号馆")
        let loadedPrefill = await loader.loadPrefill(
            for: validAsset,
            clipWindowOverride: CommunityPrefillClipWindow(start: max(0, cursor - 12), end: cursor),
            isHighlightOverride: true
        )
        XCTAssertEqual(loadedPrefill.matchStatus, .unfinished)
        XCTAssertEqual(loadedPrefill.gameScoresText, "11-9")
        XCTAssertTrue(loadedPrefill.captionBody.contains("11-9"))

        // 2) 缺失 analysis.json
        let missingAsset = makeTestAsset(sessionID: UUID(), title: "无分析文件录像", courtName: "2号馆")
        let missingPrefill = await loader.loadPrefill(
            for: missingAsset,
            clipWindowOverride: CommunityPrefillClipWindow(start: 2, end: 10),
            isHighlightOverride: true
        )
        XCTAssertEqual(missingPrefill.matchStatus, .unscored)
        XCTAssertNil(missingPrefill.scoreSummaryText)
        XCTAssertEqual(missingPrefill.durationSummaryText, "片段时长：8 秒")

        // 3) 损坏 analysis.json
        let corruptedSessionID = UUID()
        let corruptedDir = tempRoot
            .appendingPathComponent(corruptedSessionID.uuidString, isDirectory: true)
            .appendingPathComponent("metadata", isDirectory: true)
        try FileManager.default.createDirectory(at: corruptedDir, withIntermediateDirectories: true)
        try Data("{ invalid-json".utf8).write(
            to: corruptedDir.appendingPathComponent("analysis.json"),
            options: .atomic
        )
        let corruptedAsset = makeTestAsset(sessionID: corruptedSessionID, title: "损坏分析文件录像", courtName: "3号馆")
        let corruptedPrefill = await loader.loadPrefill(
            for: corruptedAsset,
            clipWindowOverride: CommunityPrefillClipWindow(start: 0, end: 9),
            isHighlightOverride: true
        )
        XCTAssertEqual(corruptedPrefill.matchStatus, .unscored)
        XCTAssertNil(corruptedPrefill.scoreSummaryText)
        XCTAssertEqual(corruptedPrefill.durationSummaryText, "片段时长：9 秒")
    }

    // MARK: - Helpers

    private func playGameToScore(
        engine: inout BWFScoreEngine,
        sessionID: UUID,
        targetHome: Int,
        targetAway: Int,
        cursor: inout TimeInterval,
        events: inout [SessionEvent]
    ) throws {
        var currentHome = engine.snapshot.displayGameScore.home
        var currentAway = engine.snapshot.displayGameScore.away

        // 先交替推进至 min(targetHome, targetAway) - 1，保证中途不提前触发局胜
        let sharedFloor = max(0, min(targetHome, targetAway) - 1)
        while currentHome < sharedFloor || currentAway < sharedFloor {
            if currentHome < sharedFloor {
                let mutation = try engine.recordPoint(
                    for: .home,
                    at: SessionTimelineTimestamp(seconds: cursor),
                    sessionId: sessionID
                )
                events.append(try XCTUnwrap(mutation.sessionEvent))
                currentHome += 1
                cursor += 8
            }
            if currentAway < sharedFloor {
                let mutation = try engine.recordPoint(
                    for: .away,
                    at: SessionTimelineTimestamp(seconds: cursor),
                    sessionId: sessionID
                )
                events.append(try XCTUnwrap(mutation.sessionEvent))
                currentAway += 1
                cursor += 8
            }
        }

        // 先把落后方加到目标分，再把领先方加到目标分，避免领先方提前到达 21 分封局
        if targetHome >= targetAway {
            while currentAway < targetAway {
                let mutation = try engine.recordPoint(
                    for: .away,
                    at: SessionTimelineTimestamp(seconds: cursor),
                    sessionId: sessionID
                )
                events.append(try XCTUnwrap(mutation.sessionEvent))
                currentAway += 1
                cursor += 8
            }
            while currentHome < targetHome {
                let mutation = try engine.recordPoint(
                    for: .home,
                    at: SessionTimelineTimestamp(seconds: cursor),
                    sessionId: sessionID
                )
                events.append(try XCTUnwrap(mutation.sessionEvent))
                currentHome += 1
                cursor += 8
            }
        } else {
            while currentHome < targetHome {
                let mutation = try engine.recordPoint(
                    for: .home,
                    at: SessionTimelineTimestamp(seconds: cursor),
                    sessionId: sessionID
                )
                events.append(try XCTUnwrap(mutation.sessionEvent))
                currentHome += 1
                cursor += 8
            }
            while currentAway < targetAway {
                let mutation = try engine.recordPoint(
                    for: .away,
                    at: SessionTimelineTimestamp(seconds: cursor),
                    sessionId: sessionID
                )
                events.append(try XCTUnwrap(mutation.sessionEvent))
                currentAway += 1
                cursor += 8
            }
        }
    }

    private func makeAnalysis(
        sessionID: UUID,
        scoreline: String?,
        events: [SessionEvent],
        rallyCount: Int? = nil
    ) -> SessionAnalysis {
        SessionAnalysis(
            sessionId: sessionID,
            analysisVersion: "test-prefill-v1",
            modelVersions: [:],
            status: .completed,
            startedAt: Date(timeIntervalSince1970: 1_760_000_000),
            completedAt: Date(timeIntervalSince1970: 1_760_001_800),
            summary: SessionAnalysisSummary(
                rallyCount: rallyCount,
                highlightCount: 0,
                scoreline: scoreline,
                notes: []
            ),
            events: events,
            highlights: [],
            playerMetrics: [],
            quality: AnalysisQuality(
                analyzedDuration: SessionTimelineTimestamp(seconds: 1800),
                coverage: nil,
                calibrationConfidence: nil,
                warnings: []
            )
        )
    }

    private func makeTestAsset(
        sessionID: UUID,
        title: String,
        courtName: String
    ) -> RecordingAsset {
        RecordingAsset(
            id: UUID(),
            sessionID: sessionID,
            title: title,
            courtName: courtName,
            kind: .video,
            duration: 300,
            resolution: .p1080,
            frameRate: 60,
            sessionState: .localSaved,
            cameraSlotIDs: ["local"],
            activeSlotID: "local",
            captureMode: .match,
            failureReason: nil,
            localPath: "/tmp/\(sessionID.uuidString).mp4",
            remoteID: nil,
            checksum: nil,
            byteSize: 2048,
            coverFrame: nil,
            derived: [],
            markers: [],
            segments: [],
            highlights: [],
            motionReportJSON: nil,
            uploadState: .pending,
            aiState: nil,
            createdAt: Date(timeIntervalSince1970: 1_760_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_760_000_000)
        )
    }
}
