import AVFoundation
import Foundation
import XCTest
@testable import Kwils

@MainActor
final class RecordScorekeeperTests: XCTestCase {
    // MARK: - 1. Score Progression, Service Court, Doubles Slots & VoiceOver Labels

    func testScoreIncrementAdvancesScoreboardServiceCourtAndAccessibilityLabels() throws {
        let haptics = SpyRecordScoreHaptics()
        var currentUptime: TimeInterval = 100
        let viewModel = RecordScoreViewModel(
            configuration: BWFMatchConfiguration(
                discipline: .doubles,
                scoringPreset: .points15,
                gamesToWin: 2,
                initialServer: .home,
                tracksMidGameInterval: true
            ),
            teamNames: RecordScoreTeamNames(home: "蓝羽", away: "雷霆"),
            haptics: haptics,
            uptimeProvider: { currentUptime }
        )

        XCTAssertEqual(viewModel.presentation.gameTitle, "第 1 局")
        XCTAssertEqual(viewModel.presentation.rulesSummaryText, "双打 · 15分制 · 3局2胜")
        XCTAssertEqual(viewModel.presentation.gamesScoreText, "0 - 0")
        XCTAssertEqual(viewModel.presentation.currentScoreText, "0 - 0")
        XCTAssertFalse(viewModel.presentation.canUndo)
        XCTAssertTrue(viewModel.presentation.undoAccessibilityLabel.contains("当前比分 蓝羽 0 比 0 雷霆"))

        let initialService = try XCTUnwrap(viewModel.presentation.service)
        XCTAssertEqual(initialService.servingSide, .home)
        XCTAssertEqual(initialService.serviceCourt, .right)
        XCTAssertEqual(initialService.serverSlot, .first)
        XCTAssertEqual(initialService.summaryText, "蓝羽1号发球 · 右发球区")
        XCTAssertTrue(viewModel.presentation.home.isServing)
        XCTAssertFalse(viewModel.presentation.away.isServing)
        XCTAssertEqual(viewModel.presentation.home.servicePillText, "发球 · 右区1号")
        XCTAssertNil(viewModel.presentation.away.servicePillText)
        XCTAssertTrue(viewModel.presentation.home.accessibilityLabel.contains("蓝羽加一分"))
        XCTAssertTrue(viewModel.presentation.home.accessibilityLabel.contains("当前比分 蓝羽 0 比 0 雷霆"))

        // Serving side scores -> 1:0, home pair swaps courts, home_p1 now serves from left court
        currentUptime = 104
        let firstPoint = try XCTUnwrap(viewModel.tapScore(for: .home))
        XCTAssertEqual(firstPoint.snapshot.displayGameScore, BWFGameScore(home: 1, away: 0))
        XCTAssertEqual(haptics.events, [.pointScored])
        XCTAssertEqual(viewModel.presentation.currentScoreText, "1 - 0")
        XCTAssertTrue(viewModel.presentation.canUndo)

        let afterFirstService = try XCTUnwrap(viewModel.presentation.service)
        XCTAssertEqual(afterFirstService.servingSide, .home)
        XCTAssertEqual(afterFirstService.serviceCourt, .left)
        XCTAssertEqual(afterFirstService.serverSlot, .first)
        XCTAssertEqual(afterFirstService.summaryText, "蓝羽1号发球 · 左发球区")
        XCTAssertTrue(viewModel.presentation.away.accessibilityLabel.contains("当前比分 蓝羽 1 比 0 雷霆"))
        XCTAssertTrue(viewModel.presentation.undoAccessibilityLabel.contains("当前比分 蓝羽 1 比 0 雷霆"))

        // Receiving side wins rally (side-out) -> 1:1, away serves from left court (odd score 1), no formation swap
        currentUptime = 109
        _ = try XCTUnwrap(viewModel.tapScore(for: .away))
        let sideOutService = try XCTUnwrap(viewModel.presentation.service)
        XCTAssertEqual(sideOutService.servingSide, .away)
        XCTAssertEqual(sideOutService.serviceCourt, .left)
        XCTAssertEqual(sideOutService.serverSlot, .second)
        XCTAssertEqual(sideOutService.summaryText, "雷霆2号发球 · 左发球区")
        XCTAssertFalse(viewModel.presentation.home.isServing)
        XCTAssertTrue(viewModel.presentation.away.isServing)
    }

    // MARK: - 2. Undo Across Mid-Game Interval, Game Boundary & Accidental Match Win

    func testUndoRestoresPreviousPointAcrossIntervalBetweenGamesAndMatchCompletion() throws {
        let haptics = SpyRecordScoreHaptics()
        let viewModel = RecordScoreViewModel(
            configuration: BWFMatchConfiguration(
                discipline: .singles,
                scoringPreset: .points11,
                gamesToWin: 2,
                initialServer: .home,
                tracksMidGameInterval: true
            ),
            haptics: haptics
        )

        // Advance to 5-4, then Home scores 6th point -> 11-pt preset mid-game interval at 6
        advance(viewModel, home: 5, away: 4)
        _ = try XCTUnwrap(viewModel.tapScore(for: .home))
        XCTAssertTrue(viewModel.presentation.isMidGameInterval)
        XCTAssertNotNil(viewModel.presentation.intervalBannerText)

        // Undo interval point -> back to 5-4 inGame
        _ = try XCTUnwrap(viewModel.undoLastPoint())
        XCTAssertFalse(viewModel.presentation.isMidGameInterval)
        XCTAssertEqual(viewModel.presentation.currentScoreText, "5 - 4")

        // Win Game 1 (11-4) -> enters betweenGames (gamesWon 1-0)
        advance(viewModel, home: 6, away: 0)
        XCTAssertTrue(viewModel.presentation.isBetweenGames)
        XCTAssertEqual(viewModel.presentation.gamesScoreText, "1 - 0")
        XCTAssertEqual(viewModel.presentation.nextGameButtonTitle, "新开第 2 局")

        // Undo across Game 1 win -> back to 10-4 Game Point in Game 1!
        _ = try XCTUnwrap(viewModel.undoLastPoint())
        XCTAssertFalse(viewModel.presentation.isBetweenGames)
        XCTAssertEqual(viewModel.presentation.gamesScoreText, "0 - 0")
        XCTAssertEqual(viewModel.presentation.currentScoreText, "10 - 4")
        XCTAssertEqual(viewModel.presentation.criticalBadge?.kind, .gamePoint)

        // Re-win Game 1, confirm Game 2, advance to 10-8 Match Point in Game 2, then clinch match 2-0
        _ = try XCTUnwrap(viewModel.tapScore(for: .home))
        viewModel.requestStartNextGame()
        viewModel.confirmPendingAction()
        XCTAssertEqual(viewModel.presentation.gameTitle, "第 2 局")
        XCTAssertTrue(viewModel.presentation.isCourtEndsSwapped)

        advance(viewModel, home: 10, away: 8)
        XCTAssertEqual(viewModel.presentation.criticalBadge?.kind, .matchPoint)
        XCTAssertEqual(viewModel.presentation.home.criticalTagText, "赛点")

        _ = try XCTUnwrap(viewModel.tapScore(for: .home))
        XCTAssertTrue(viewModel.presentation.isMatchCompleted)
        XCTAssertEqual(viewModel.presentation.gamesScoreText, "2 - 0")

        // Tapping +1 after match completion is rejected with notice and error haptic
        XCTAssertNil(viewModel.tapScore(for: .away))
        XCTAssertNotNil(viewModel.statusNotice)
        XCTAssertEqual(haptics.events.last, .actionRejected)

        // Undo accidental match-winning point -> reopens Game 2 at 10-8 Match Point!
        _ = try XCTUnwrap(viewModel.undoLastPoint())
        XCTAssertFalse(viewModel.presentation.isMatchCompleted)
        XCTAssertEqual(viewModel.presentation.gamesScoreText, "1 - 0")
        XCTAssertEqual(viewModel.presentation.currentScoreText, "10 - 8")
        XCTAssertEqual(viewModel.presentation.criticalBadge?.kind, .matchPoint)
    }

    // MARK: - 3. Pure Presentation Critical Point Badges (Deuce / Game Point / Match Point / Sudden Death)

    func testCriticalPointBadgesCoverDeuceGamePointMatchPointAndSuddenDeathCap() throws {
        var engine = BWFScoreEngine(
            configuration: BWFMatchConfiguration(
                discipline: .singles,
                scoringPreset: .points21,
                gamesToWin: 2,
                initialServer: .home
            )
        )

        // 1) Game 1 at 20-18 -> Home Game Point
        try scoreEngine(&engine, home: 20, away: 18)
        let gamePointUI = RecordScorePresentation.build(snapshot: engine.snapshot)
        XCTAssertEqual(gamePointUI.criticalBadge?.kind, .gamePoint)
        XCTAssertEqual(gamePointUI.criticalBadge?.side, .home)
        XCTAssertEqual(gamePointUI.criticalBadge?.text, "我方局点")
        XCTAssertTrue(gamePointUI.home.isGamePointHolder)
        XCTAssertFalse(gamePointUI.home.isMatchPointHolder)
        XCTAssertEqual(gamePointUI.home.criticalTagText, "局点")
        XCTAssertNil(gamePointUI.away.criticalTagText)
        XCTAssertTrue(gamePointUI.away.accessibilityLabel.contains("我方局点"))

        // 2) Game 1 at 20-20 -> Deuce
        try scoreEngine(&engine, home: 0, away: 2)
        let deuceUI = RecordScorePresentation.build(snapshot: engine.snapshot)
        XCTAssertEqual(deuceUI.criticalBadge?.kind, .deuce)
        XCTAssertEqual(deuceUI.criticalBadge?.text, "平分延分 · 需领先2分")
        XCTAssertNil(deuceUI.home.criticalTagText)
        XCTAssertNil(deuceUI.away.criticalTagText)

        // 3) Game 1 at 29-29 -> Sudden-death Cap Point (dual game point)
        for _ in 0..<9 {
            _ = try engine.recordPoint(for: .home)
            _ = try engine.recordPoint(for: .away)
        }
        let suddenDeathGameUI = RecordScorePresentation.build(snapshot: engine.snapshot)
        XCTAssertEqual(suddenDeathGameUI.criticalBadge?.kind, .suddenDeathGamePoint)
        XCTAssertEqual(suddenDeathGameUI.criticalBadge?.text, "双局点 · 金球封顶")
        XCTAssertEqual(suddenDeathGameUI.home.criticalTagText, "金球局点")
        XCTAssertEqual(suddenDeathGameUI.away.criticalTagText, "金球局点")

        // Home wins Game 1 (30-29), Away wins Game 2 (15-21) -> Deciding Game 3 (1-1)
        _ = try engine.recordPoint(for: .home)
        _ = try engine.startNextGame()
        try scoreEngine(&engine, home: 15, away: 20)
        // Away holds Game Point (not match point, since Away only has 0 games won)
        let awayGame2PointUI = RecordScorePresentation.build(snapshot: engine.snapshot)
        XCTAssertEqual(awayGame2PointUI.criticalBadge?.kind, .gamePoint)
        XCTAssertEqual(awayGame2PointUI.criticalBadge?.text, "对方局点")

        _ = try engine.recordPoint(for: .away)
        _ = try engine.startNextGame()

        // 4) Deciding Game 3 at 19-20 -> Away Match Point
        try scoreEngine(&engine, home: 19, away: 20)
        let matchPointUI = RecordScorePresentation.build(snapshot: engine.snapshot)
        XCTAssertEqual(matchPointUI.gameTitle, "决胜局")
        XCTAssertEqual(matchPointUI.criticalBadge?.kind, .matchPoint)
        XCTAssertEqual(matchPointUI.criticalBadge?.side, .away)
        XCTAssertEqual(matchPointUI.criticalBadge?.text, "对方赛点")
        XCTAssertTrue(matchPointUI.away.isMatchPointHolder)
        XCTAssertEqual(matchPointUI.away.criticalTagText, "赛点")

        // 5) Deciding Game 3 at 29-29 -> Dual Sudden-Death Match Point
        _ = try engine.recordPoint(for: .home)
        for _ in 0..<9 {
            _ = try engine.recordPoint(for: .home)
            _ = try engine.recordPoint(for: .away)
        }
        let suddenDeathMatchUI = RecordScorePresentation.build(snapshot: engine.snapshot)
        XCTAssertEqual(suddenDeathMatchUI.criticalBadge?.kind, .suddenDeathMatchPoint)
        XCTAssertEqual(suddenDeathMatchUI.criticalBadge?.text, "双赛点 · 金球封顶")
        XCTAssertEqual(suddenDeathMatchUI.home.criticalTagText, "金球赛点")
        XCTAssertEqual(suddenDeathMatchUI.away.criticalTagText, "金球赛点")
    }

    // MARK: - 4. Explicit Confirmation Flows (Next Game / Manual Finish / New Match)

    func testNextGameAndManualCompletionAndNewMatchRequireConfirmation() throws {
        let viewModel = RecordScoreViewModel(
            configuration: BWFMatchConfiguration(
                discipline: .singles,
                scoringPreset: .points11,
                gamesToWin: 2,
                initialServer: .home
            )
        )

        // Win Game 1 (11-7)
        advance(viewModel, home: 11, away: 7)
        XCTAssertTrue(viewModel.presentation.isBetweenGames)
        XCTAssertNil(viewModel.pendingConfirmation)

        // Tapping score pad while between games prompts confirmation instead of silently resetting to 0-0
        XCTAssertNil(viewModel.tapScore(for: .home))
        XCTAssertEqual(
            viewModel.pendingConfirmation,
            .startNextGame(completedGame: 1, completedScore: "11-7", nextGame: 2, nextServerName: "我方")
        )

        // Cancel keeps Game 1 final score visible
        viewModel.cancelPendingAction()
        XCTAssertNil(viewModel.pendingConfirmation)
        XCTAssertTrue(viewModel.presentation.isBetweenGames)
        XCTAssertEqual(viewModel.presentation.currentScoreText, "11 - 7")

        // Confirm starts Game 2 at 0-0
        viewModel.requestStartNextGame()
        viewModel.confirmPendingAction()
        XCTAssertFalse(viewModel.presentation.isBetweenGames)
        XCTAssertEqual(viewModel.presentation.gameTitle, "第 2 局")
        XCTAssertEqual(viewModel.presentation.currentScoreText, "0 - 0")

        // Manual early match completion requires confirmation
        advance(viewModel, home: 4, away: 3)
        XCTAssertTrue(viewModel.presentation.canFinishMatchManually)
        viewModel.requestFinishMatch()
        XCTAssertEqual(viewModel.pendingConfirmation, .finishMatch(currentScoreline: "11-7, 4-3"))
        viewModel.confirmPendingAction()
        XCTAssertTrue(viewModel.isManuallyCompleted)
        XCTAssertTrue(viewModel.presentation.isMatchCompleted)
        XCTAssertNil(viewModel.tapScore(for: .home))

        // Resume manual completion unlocks scoring
        viewModel.resumeManuallyCompletedMatch()
        XCTAssertFalse(viewModel.isManuallyCompleted)
        XCTAssertNotNil(viewModel.tapScore(for: .home))
        XCTAssertEqual(viewModel.presentation.currentScoreText, "5 - 3")

        // Changing match configuration mid-match requires confirmation
        let newConfig = BWFMatchConfiguration(discipline: .doubles, scoringPreset: .points15, gamesToWin: 2)
        viewModel.applyConfiguration(newConfig)
        XCTAssertEqual(viewModel.pendingConfirmation, .startNewMatch(pendingConfiguration: newConfig))
        viewModel.confirmPendingAction()
        XCTAssertEqual(viewModel.configuration, newConfig)
        XCTAssertEqual(viewModel.presentation.gameTitle, "第 1 局")
        XCTAssertEqual(viewModel.presentation.currentScoreText, "0 - 0")
        XCTAssertEqual(viewModel.presentation.gamesScoreText, "0 - 0")
    }

    // MARK: - 5. SessionEvent Emission, Monotonic Clock Across Pause/Resume & Projector Alignment

    func testSessionEventsEmitMonotonicTimestampsAndProjectScoreOverlay() throws {
        var currentUptime: TimeInterval = 50
        let viewModel = RecordScoreViewModel(
            configuration: BWFMatchConfiguration(
                discipline: .singles,
                scoringPreset: .points21,
                gamesToWin: 2,
                initialServer: .home
            ),
            haptics: SpyRecordScoreHaptics(),
            uptimeProvider: { currentUptime }
        )

        var updates: [(sessionID: UUID, events: [SessionEvent], scoreline: String?, elapsed: SessionTimelineTimestamp)] = []
        viewModel.onSessionEventsUpdated = { sessionID, events, scoreline, elapsed in
            updates.append((sessionID, events, scoreline, elapsed))
        }

        // Pre-recording tap + undo back to 0-0 leaves zero stale pre-session events
        _ = try XCTUnwrap(viewModel.tapScore(for: .home))
        _ = try XCTUnwrap(viewModel.undoLastPoint())

        // Pre-recording real first point (1-0) before camera starts recording
        _ = try XCTUnwrap(viewModel.tapScore(for: .home))
        let sessionID = UUID()
        currentUptime = 100
        viewModel.bindRecordingSession(sessionID: sessionID)
        XCTAssertEqual(updates.count, 1)
        XCTAssertEqual(updates.last?.events.count, 1)
        XCTAssertEqual(updates.last?.events.first?.timestamp, .zero)
        XCTAssertEqual(updates.last?.scoreline, "1-0")

        // Score at +5s recording time -> 1-1
        currentUptime = 105
        _ = try XCTUnwrap(viewModel.tapScore(for: .away, fallbackElapsedSeconds: 5))

        // Pause recording for 20s wall-clock (105..125), resume at 125, score at 128 (+8s video time)
        viewModel.pauseRecordingSession()
        currentUptime = 125
        viewModel.resumeRecordingSession()
        currentUptime = 128
        _ = try XCTUnwrap(viewModel.tapScore(for: .away, fallbackElapsedSeconds: 8))

        // Accidental tap at +10s (1-3) and undo at +11s (back to 1-2)
        currentUptime = 130
        _ = try XCTUnwrap(viewModel.tapScore(for: .away, fallbackElapsedSeconds: 10))
        currentUptime = 131
        _ = try XCTUnwrap(viewModel.undoLastPoint(fallbackElapsedSeconds: 11))

        let finalized = viewModel.finalizeRecordingSession()
        XCTAssertEqual(finalized.events.count, 5)
        XCTAssertEqual(finalized.scoreline, "1-2")
        XCTAssertTrue(finalized.events.allSatisfy { $0.sessionId == sessionID && $0.type == .scoreChanged && $0.source == .scorekeeper })

        // Timestamps are strictly non-decreasing and pause gap (20s) was excluded
        let seconds = finalized.events.map { $0.timestamp.seconds }
        XCTAssertEqual(seconds[0], 0, accuracy: 0.001)
        XCTAssertEqual(seconds[1], 5, accuracy: 0.001)
        XCTAssertEqual(seconds[2], 8, accuracy: 0.001)
        XCTAssertEqual(seconds[3], 10, accuracy: 0.001)
        XCTAssertEqual(seconds[4], 11, accuracy: 0.001)

        // Undone point is collapsed cleanly by BWFScoreTimelineProjector
        let effective = BWFScoreTimelineProjector.effectiveScoreEvents(from: finalized.events)
        XCTAssertEqual(effective.count, 3)
        XCTAssertEqual(
            BWFScoreTimelineProjector.scoreOverlay(at: SessionTimelineTimestamp(seconds: 6), in: finalized.events),
            ScoreOverlay(homeScore: 1, awayScore: 1)
        )
        XCTAssertEqual(
            BWFScoreTimelineProjector.scoreOverlay(at: SessionTimelineTimestamp(seconds: 12), in: finalized.events),
            ScoreOverlay(homeScore: 1, awayScore: 2)
        )

        // Continuing the ongoing 1-2 match into a second recording session emits a 0s baseline when scoring resumes
        let secondSessionID = UUID()
        currentUptime = 200
        viewModel.bindRecordingSession(sessionID: secondSessionID)
        currentUptime = 204
        _ = try XCTUnwrap(viewModel.tapScore(for: .home, fallbackElapsedSeconds: 4))
        let secondFinalized = viewModel.finalizeRecordingSession()
        XCTAssertEqual(secondFinalized.scoreline, "2-2")
        XCTAssertEqual(
            BWFScoreTimelineProjector.scoreOverlay(at: SessionTimelineTimestamp(seconds: 1), in: secondFinalized.events),
            ScoreOverlay(homeScore: 1, awayScore: 2)
        )
        XCTAssertEqual(
            BWFScoreTimelineProjector.scoreOverlay(at: SessionTimelineTimestamp(seconds: 5), in: secondFinalized.events),
            ScoreOverlay(homeScore: 2, awayScore: 2)
        )
    }

    // MARK: - 6. Existing SessionAnalysis & CaptureCoordinator Persistence Integration

    func testCaptureCoordinatorPersistsScoreChangedEventsIntoExistingSessionAnalysisChannel() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-record-score-channel-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let suiteName = "com.kwils.tests.record.score.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = AppStore(defaults: defaults)
        let media = MediaStore(
            seedIfEmpty: false,
            monitorConnectivity: false,
            persistence: MediaPersistenceRepository(url: nil)
        )
        let recorder = CameraRecorder(mode: .simulatedUITest)
        recorder.prepare()

        let sessionManager = RecordingSessionManager(rootURL: root)
        let coordinator = CaptureCoordinator(
            permissionService: CapturePermissionService(),
            captureEngine: CaptureEngine(recorder: recorder),
            recordingEngine: RecordingEngine(recorder: recorder),
            sessionManager: sessionManager
        )
        coordinator.configure(store: store, media: media)

        var currentUptime: TimeInterval = 300
        let scoreViewModel = RecordScoreViewModel(
            haptics: SpyRecordScoreHaptics(),
            uptimeProvider: { currentUptime }
        )
        scoreViewModel.onSessionEventsUpdated = { [weak coordinator] sessionID, events, scoreline, elapsed in
            coordinator?.recordScoreEvents(events, scoreline: scoreline, for: sessionID, at: elapsed)
        }

        let segmentCompleted = expectation(description: "scored segment completed")
        let finished = expectation(description: "scored recording finished")
        var mergedURL: URL?
        recorder.onSegmentFinished = { url, succeeded, duration in
            Task {
                await coordinator.segmentFinished(at: url, succeeded: succeeded, duration: duration)
                segmentCompleted.fulfill()
            }
        }
        recorder.onRecordingFinished = { url in
            mergedURL = url
            finished.fulfill()
        }

        let startResult = try await coordinator.startRecording()
        let sessionID = startResult.session.id
        scoreViewModel.bindRecordingSession(sessionID: sessionID)

        currentUptime = 302
        _ = try XCTUnwrap(scoreViewModel.tapScore(for: .home, fallbackElapsedSeconds: 2))
        currentUptime = 304
        coordinator.recordManualHighlight(at: SessionTimelineTimestamp(seconds: 4))
        currentUptime = 306
        _ = try XCTUnwrap(scoreViewModel.tapScore(for: .away, fallbackElapsedSeconds: 6))
        currentUptime = 307
        _ = try XCTUnwrap(scoreViewModel.tapScore(for: .home, fallbackElapsedSeconds: 7))
        currentUptime = 308
        _ = try XCTUnwrap(scoreViewModel.undoLastPoint(fallbackElapsedSeconds: 8))

        try await coordinator.stopRecording()
        await fulfillment(of: [segmentCompleted, finished], timeout: 12)

        let finalURL = try XCTUnwrap(mergedURL)
        let finalizedScore = scoreViewModel.finalizeRecordingSession()
        let saveResult = try await coordinator.saveFinishedRecording(
            at: finalURL,
            durationSeconds: 10,
            courtName: "Kwils Record",
            motionReport: nil,
            liveMarkers: [],
            audioStatus: recorder.audioStatus,
            scoreEvents: finalizedScore.events,
            scoreline: finalizedScore.scoreline
        )

        XCTAssertNil(coordinator.analysisPersistenceMessage)
        XCTAssertEqual(saveResult.recording.scoreline, "1-1")
        XCTAssertEqual(store.recording(id: saveResult.recording.id)?.scoreline, "1-1")

        let analysisURL = await sessionManager.analysisURL(sessionID: sessionID)
        XCTAssertTrue(FileManager.default.fileExists(atPath: analysisURL.path))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let persistedAnalysis = try decoder.decode(SessionAnalysis.self, from: Data(contentsOf: analysisURL))

        XCTAssertEqual(persistedAnalysis.sessionId, sessionID)
        XCTAssertEqual(persistedAnalysis.summary.scoreline, "1-1")
        XCTAssertEqual(persistedAnalysis.summary.highlightCount, 1)
        XCTAssertEqual(persistedAnalysis.events.first?.type, .sessionStarted)
        XCTAssertEqual(persistedAnalysis.events.last?.type, .sessionEnded)

        let persistedScoreEvents = persistedAnalysis.events.filter { $0.type == .scoreChanged }
        XCTAssertEqual(persistedScoreEvents.count, 4)
        XCTAssertTrue(persistedScoreEvents.allSatisfy { $0.source == .scorekeeper })
        XCTAssertTrue(persistedAnalysis.events.contains { $0.type == .manualHighlight })

        // Verify chronological ordering inside merged SessionAnalysis.events
        for pair in zip(persistedAnalysis.events, persistedAnalysis.events.dropFirst()) {
            XCTAssertLessThanOrEqual(pair.0.timestamp, pair.1.timestamp)
        }

        let overlayAfterUndo = BWFScoreTimelineProjector.scoreOverlay(
            at: SessionTimelineTimestamp(seconds: 9),
            in: persistedAnalysis.events
        )
        XCTAssertEqual(overlayAfterUndo, ScoreOverlay(homeScore: 1, awayScore: 1))
    }

    // MARK: - Helpers

    private func advance(
        _ viewModel: RecordScoreViewModel,
        home: Int,
        away: Int,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        var remainingHome = home
        var remainingAway = away
        while remainingHome > 0 || remainingAway > 0 {
            let nextSide: MatchSide
            if remainingHome > 0 && remainingAway > 0 {
                let current = viewModel.snapshot.displayGameScore
                nextSide = current.home <= current.away ? .home : .away
            } else if remainingHome > 0 {
                nextSide = .home
            } else {
                nextSide = .away
            }

            let mutation = viewModel.tapScore(for: nextSide)
            XCTAssertNotNil(mutation, "Expected point for \(nextSide) to be recorded", file: file, line: line)
            if nextSide == .home {
                remainingHome -= 1
            } else {
                remainingAway -= 1
            }
        }
    }

    private func scoreEngine(_ engine: inout BWFScoreEngine, home: Int, away: Int) throws {
        var remainingHome = home
        var remainingAway = away
        while remainingHome > 0 || remainingAway > 0 {
            let nextSide: MatchSide
            if remainingHome > 0 && remainingAway > 0 {
                let current = engine.snapshot.displayGameScore
                nextSide = current.home <= current.away ? .home : .away
            } else if remainingHome > 0 {
                nextSide = .home
            } else {
                nextSide = .away
            }

            _ = try engine.recordPoint(for: nextSide)
            if nextSide == .home {
                remainingHome -= 1
            } else {
                remainingAway -= 1
            }
        }
    }
}

@MainActor
private final class SpyRecordScoreHaptics: RecordScoreHapticFeedbackProviding {
    private(set) var events: [RecordScoreHapticEvent] = []

    func trigger(_ event: RecordScoreHapticEvent) {
        events.append(event)
    }
}
