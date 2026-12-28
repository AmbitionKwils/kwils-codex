import Combine
import CoreMedia
import Foundation

final class OverlayStateStore: ObservableObject {
    @Published private(set) var overlay: PerceptionOverlayState = .empty
    @Published private(set) var metrics: FrameInferenceMetrics = .zero
    @Published private(set) var budget: InferenceBudget = .inactive
    @Published private(set) var status: PerceptionRuntimeStatus = .inactive

    func publish(
        overlay: PerceptionOverlayState? = nil,
        metrics: FrameInferenceMetrics? = nil,
        budget: InferenceBudget? = nil,
        status: PerceptionRuntimeStatus? = nil
    ) {
        if let overlay { self.overlay = overlay }
        if let metrics { self.metrics = metrics }
        if let budget { self.budget = budget }
        if let status { self.status = status }
    }
}

final class PerceptionCoordinator: @unchecked Sendable {
    static let analysisVersion = "3.0.0"
    static let defaultCourtProfileID = "default-court"

    private struct State {
        var configuration = PerceptionFeatureConfiguration()
        var budget = InferenceBudget.inactive
        var sessionID: UUID?
        var recordingActive = false
        var previewSourceOriginSeconds: TimeInterval?
        var segmentSourceOriginSeconds: TimeInterval?
        var sessionBaseSeconds: TimeInterval = 0
        var lastSessionTimestamp = SessionTimelineTimestamp.zero
        var events: [SessionEvent] = []
        var highlights: [HighlightCandidate] = []
        var warnings: [String] = []
        var modelVersions: [String: String] = [:]
        var currentCalibration: CourtCalibration?
        var latestPlayers: [TrackedPlayerPose] = []
        var latestShuttle = TrackedShuttleObservation.searching()
        var latestImageWidth = 1
        var latestImageHeight = 1
        var lastPoseInferenceSeconds: TimeInterval?
        var lastShuttleInferenceSeconds: TimeInterval?
        var lastOverlayPublishUptime: TimeInterval?
        var generation = 0
    }

    private struct AnalysisSnapshot {
        let sessionID: UUID
        let events: [SessionEvent]
        let warnings: [String]
        let modelVersions: [String: String]
        let calibration: CourtCalibration?
        let candidates: [HighlightCandidate]
    }

    private struct ProcessPlan {
        let generation: Int
        let configuration: PerceptionFeatureConfiguration
        let poseDue: Bool
        let shuttleDue: Bool
    }

    private struct OverlayInputSnapshot {
        let players: [TrackedPlayerPose]
        let shuttle: TrackedShuttleObservation
        let recordingActive: Bool
    }

    let overlayStore = OverlayStateStore()
    let isShuttleDetectionAvailable: Bool

    var onOverlayState: (@Sendable (PerceptionOverlayState) -> Void)?

    private let stateLock = NSLock()
    private let trackerLock = NSLock()
    private let poseProvider: any PoseProvider
    private let shuttleProvider: (any ShuttleDetectionProvider)?
    private let frameEncoder: any PerceptionFrameEncoding
    private let budgetController: InferenceBudgetController
    private let calibrationService: CourtCalibrationService
    private let performanceMonitor = AIPerformanceMonitor()
    private let thermalState: @Sendable () -> PerceptionThermalState
    private let highlightEngine: HighlightEngine
    private var playerTracker = PlayerTracker()
    private var shuttleTracker = ShuttleTracker()
    private var fusionEngine = EventFusionEngine()
    private var state = State()
    private var scheduler: FrameInferenceScheduler!

    init(
        poseProvider: any PoseProvider = VisionPoseProvider(),
        shuttleProvider: (any ShuttleDetectionProvider)? = PerceptionCoordinator.approvedBundledShuttleProvider(),
        frameEncoder: any PerceptionFrameEncoding = PerceptionFrameEncoder(),
        budgetController: InferenceBudgetController = InferenceBudgetController(),
        calibrationService: CourtCalibrationService = CourtCalibrationService(),
        highlightEngine: HighlightEngine = HighlightEngine(),
        thermalState: @escaping @Sendable () -> PerceptionThermalState = {
            PerceptionCoordinator.currentThermalState()
        }
    ) {
        self.poseProvider = poseProvider
        self.shuttleProvider = shuttleProvider
        self.frameEncoder = frameEncoder
        self.budgetController = budgetController
        self.calibrationService = calibrationService
        self.highlightEngine = highlightEngine
        self.thermalState = thermalState
        isShuttleDetectionAvailable = shuttleProvider != nil
        scheduler = FrameInferenceScheduler { [weak self] frame in
            await self?.process(frame)
        }
    }

    func updateConfiguration(_ configuration: PerceptionFeatureConfiguration) {
        stateLock.lock()
        state.configuration = configuration
        let shouldClear = !configuration.hasInferenceWork
        let overlay = shouldClear ? clearedOverlayLocked() : nil
        stateLock.unlock()
        if let overlay { publish(overlay: overlay, status: .inactive) }
    }

    func receive(_ capturedFrame: CapturedVideoFrame) {
        performanceMonitor.event("frame input")
        let sourceSeconds = CMTimeGetSeconds(capturedFrame.presentationTime)
        guard sourceSeconds.isFinite else { return }

        stateLock.lock()
        let timestamp = timestampLocked(sourceSeconds: sourceSeconds)
        let configuration = state.configuration
        let previousBudget = state.budget
        stateLock.unlock()

        let metrics = scheduler.metrics()
        let budget = budgetController.budget(
            thermalState: thermalState(),
            averageLatencyMilliseconds: metrics.averageLatencyMilliseconds,
            features: configuration
        )
        stateLock.lock()
        state.budget = budget
        stateLock.unlock()

        if budget != previousBudget {
            let status: PerceptionRuntimeStatus = budget.isReduced
                ? .reduced(budget.statusMessage)
                : configuration.hasInferenceWork ? .ready : .inactive
            publish(metrics: metrics, budget: budget, status: status)
        }

        guard configuration.hasInferenceWork, budget.maximumInferenceFramesPerSecond > 0 else {
            scheduler.observeCapture()
            if budget.thermalState == .critical, previousBudget.thermalState != .critical {
                stateLock.lock()
                let overlay = clearedOverlayLocked()
                stateLock.unlock()
                publish(overlay: overlay, metrics: scheduler.metrics(), budget: budget, status: .reduced(budget.statusMessage))
            }
            return
        }

        scheduler.submit(
            PerceptionFrame(captured: capturedFrame, timestamp: timestamp),
            requestedFramesPerSecond: budget.maximumInferenceFramesPerSecond
        )
    }

    func beginSession(id: UUID, cameraID: String) {
        scheduler.reset()
        stateLock.lock()
        state.sessionID = id
        state.recordingActive = true
        state.segmentSourceOriginSeconds = nil
        state.sessionBaseSeconds = 0
        state.lastSessionTimestamp = .zero
        state.events = [SessionEvent(
            sessionId: id,
            timestamp: .zero,
            type: .sessionStarted,
            source: .capture,
            metadata: ["camera_source_id": cameraID]
        )]
        state.highlights = []
        state.warnings = []
        state.modelVersions = [:]
        state.lastPoseInferenceSeconds = nil
        state.lastShuttleInferenceSeconds = nil
        state.generation += 1
        stateLock.unlock()
        trackerLock.lock()
        playerTracker.reset()
        shuttleTracker.reset()
        fusionEngine.begin(sessionID: id)
        trackerLock.unlock()
    }

    func pauseSession() {
        stateLock.lock()
        state.sessionBaseSeconds = state.lastSessionTimestamp.seconds
        state.segmentSourceOriginSeconds = nil
        state.recordingActive = false
        stateLock.unlock()
    }

    func resumeSession() {
        stateLock.lock()
        state.segmentSourceOriginSeconds = nil
        state.recordingActive = true
        stateLock.unlock()
    }

    func stopSession() {
        stateLock.lock()
        state.sessionBaseSeconds = state.lastSessionTimestamp.seconds
        state.segmentSourceOriginSeconds = nil
        state.recordingActive = false
        stateLock.unlock()
    }

    func cancelSession() {
        scheduler.reset()
        stateLock.lock()
        let configuration = state.configuration
        let currentCalibration = state.currentCalibration
        state = State()
        state.configuration = configuration
        state.currentCalibration = currentCalibration
        state.generation = 1
        if let currentCalibration {
            state.latestImageWidth = currentCalibration.imageWidth
            state.latestImageHeight = currentCalibration.imageHeight
        }
        let overlay = clearedOverlayLocked()
        stateLock.unlock()
        trackerLock.lock()
        playerTracker.reset()
        shuttleTracker.reset()
        fusionEngine.reset()
        trackerLock.unlock()
        publish(overlay: overlay, metrics: .zero, budget: .inactive, status: .inactive)
    }

    func recordManualHighlight(at timestamp: SessionTimelineTimestamp) {
        stateLock.lock()
        guard let sessionID = state.sessionID, state.recordingActive else {
            stateLock.unlock()
            return
        }
        let event = SessionEvent(
            sessionId: sessionID,
            timestamp: timestamp,
            type: .manualHighlight,
            source: .user,
            confidence: 1
        )
        state.events.append(event)
        if let candidate = highlightEngine.manualCandidate(for: event) {
            state.highlights.append(candidate)
        }
        stateLock.unlock()
    }

    func loadCalibration(
        cameraID: String,
        courtProfileID: String = PerceptionCoordinator.defaultCourtProfileID
    ) async -> CourtCalibration? {
        let calibration = try? await calibrationService.calibration(
            cameraID: cameraID,
            courtProfileID: courtProfileID
        )
        let overlay = withStateLock {
            state.currentCalibration = calibration
            if let calibration {
                state.latestImageWidth = calibration.imageWidth
                state.latestImageHeight = calibration.imageHeight
            }
            return overlayLocked()
        }
        publish(overlay: overlay)
        return calibration
    }

    @discardableResult
    func saveCalibration(_ calibration: CourtCalibration) async throws -> CourtCalibration {
        let saved = try await calibrationService.save(calibration)
        let overlay = withStateLock {
            state.currentCalibration = saved
            state.latestImageWidth = saved.imageWidth
            state.latestImageHeight = saved.imageHeight
            state.modelVersions["court_calibration"] = "v\(saved.version)"
            return overlayLocked()
        }
        publish(overlay: overlay)
        return saved
    }

    func finishAnalysis(duration: SessionTimelineTimestamp) async -> SessionAnalysis? {
        scheduler.reset()
        let snapshot = withStateLock { () -> AnalysisSnapshot? in
            guard let sessionID = state.sessionID else { return nil }
            state.generation += 1
            if (state.configuration.poseEnabled || state.configuration.playerTrackingEnabled),
               state.modelVersions["pose"] == nil {
                state.warnings.append("Pose analysis incomplete: no inference result was finalized")
            }
            if state.configuration.shuttleEnabled, state.modelVersions["shuttle"] == nil {
                state.warnings.append("Shuttle analysis incomplete: no inference result was finalized")
            }
            if state.events.last?.type != .sessionEnded {
                state.events.append(SessionEvent(
                    sessionId: sessionID,
                    timestamp: duration,
                    type: .sessionEnded,
                    source: .capture
                ))
            }
            let candidates = state.highlights.map { candidate in
                HighlightCandidate(
                    id: candidate.id,
                    sessionID: candidate.sessionID,
                    eventTime: candidate.eventTime,
                    startTime: candidate.startTime,
                    endTime: min(candidate.endTime, duration),
                    reason: candidate.reason,
                    confidence: candidate.confidence,
                    sourceEventIDs: candidate.sourceEventIDs
                )
            }
            state.highlights = candidates
            return AnalysisSnapshot(
                sessionID: sessionID,
                events: state.events,
                warnings: state.warnings,
                modelVersions: state.modelVersions,
                calibration: state.currentCalibration,
                candidates: candidates
            )
        }
        guard let snapshot else { return nil }

        let highlights = snapshot.candidates.map {
            SessionHighlight(
                id: $0.id,
                start: $0.startTime,
                end: $0.endTime,
                title: Self.highlightTitle($0.reason),
                score: $0.confidence,
                sourceEventIds: $0.sourceEventIDs
            )
        }
        let rallyCount: Int? = isShuttleDetectionAvailable
            ? snapshot.events.filter { $0.type == .rallyStarted }.count
            : nil
        return SessionAnalysis(
            sessionId: snapshot.sessionID,
            analysisVersion: Self.analysisVersion,
            modelVersions: snapshot.modelVersions,
            status: snapshot.warnings.isEmpty ? .completed : .partial,
            startedAt: nil,
            completedAt: Date(),
            summary: SessionAnalysisSummary(
                rallyCount: rallyCount,
                highlightCount: highlights.count,
                scoreline: nil,
                notes: snapshot.warnings
            ),
            events: snapshot.events,
            highlights: highlights,
            playerMetrics: [],
            quality: AnalysisQuality(
                analyzedDuration: duration,
                coverage: nil,
                calibrationConfidence: snapshot.calibration == nil ? nil : 1,
                warnings: snapshot.warnings
            )
        )
    }

    func completeSession() {
        cancelSession()
    }

    private func process(_ frame: PerceptionFrame) async {
        let plan = withStateLock { () -> ProcessPlan in
            let poseDue = Self.isDue(
                timestamp: frame.timestamp.seconds,
                lastTimestamp: state.lastPoseInferenceSeconds,
                framesPerSecond: state.budget.poseFramesPerSecond
            )
            let shuttleDue = Self.isDue(
                timestamp: frame.timestamp.seconds,
                lastTimestamp: state.lastShuttleInferenceSeconds,
                framesPerSecond: state.budget.shuttleFramesPerSecond
            )
            if poseDue { state.lastPoseInferenceSeconds = frame.timestamp.seconds }
            if shuttleDue { state.lastShuttleInferenceSeconds = frame.timestamp.seconds }
            return ProcessPlan(
                generation: state.generation,
                configuration: state.configuration,
                poseDue: poseDue,
                shuttleDue: shuttleDue
            )
        }

        var encodedFrame: AIFrameInput?
        var players: [TrackedPlayerPose]?
        var shuttle: TrackedShuttleObservation?

        if plan.poseDue && (plan.configuration.poseEnabled || plan.configuration.playerTrackingEnabled) {
            let identifier = performanceMonitor.begin("pose inference")
            do {
                encodedFrame = try frameEncoder.encode(frame, compressionQuality: 0.82)
                let observations: [PlayerPoseObservation]
                if let provider = poseProvider as? any MultiPlayerPoseProviding {
                    observations = try await provider.detectPlayerPoses(in: encodedFrame!)
                } else if let observation = try await poseProvider.detectPose(in: encodedFrame!) {
                    observations = [PlayerPoseObservation(
                        timestamp: observation.timestamp,
                        boundingBox: Self.boundingBox(for: observation.joints),
                        joints: observation.joints,
                        confidence: observation.confidence,
                        modelVersion: observation.modelVersion
                    )]
                } else {
                    observations = []
                }
                performanceMonitor.end("pose inference", identifier: identifier)
                let trackingIdentifier = performanceMonitor.begin("tracking")
                players = withTrackerLock {
                    playerTracker.update(observations: observations, timestamp: frame.timestamp)
                }
                performanceMonitor.end("tracking", identifier: trackingIdentifier)
                withStateLock {
                    guard state.generation == plan.generation else { return }
                    state.modelVersions["pose"] = observations.first?.modelVersion ?? VisionPoseProvider.modelVersion
                }
            } catch {
                performanceMonitor.end("pose inference", identifier: identifier)
                appendWarning("Pose inference failed: \(error.localizedDescription)", generation: plan.generation)
            }
        }

        if plan.shuttleDue && plan.configuration.shuttleEnabled {
            guard let shuttleProvider else {
                appendWarning(
                    "Shuttle tracking disabled: approved model unavailable",
                    generation: plan.generation
                )
                await publishAfterProcessing(frame: frame, generation: plan.generation, players: players, shuttle: nil)
                return
            }
            let identifier = performanceMonitor.begin("shuttle inference")
            do {
                if encodedFrame == nil {
                    encodedFrame = try frameEncoder.encode(frame, compressionQuality: 0.82)
                }
                let observation = try await shuttleProvider.detectShuttle(in: encodedFrame!)
                performanceMonitor.end("shuttle inference", identifier: identifier)
                let trackingIdentifier = performanceMonitor.begin("tracking")
                shuttle = withTrackerLock {
                    shuttleTracker.update(observation: observation, timestamp: frame.timestamp)
                }
                performanceMonitor.end("tracking", identifier: trackingIdentifier)
                if let observation {
                    withStateLock {
                        guard state.generation == plan.generation else { return }
                        state.modelVersions["shuttle"] = observation.modelVersion
                    }
                }
            } catch {
                performanceMonitor.end("shuttle inference", identifier: identifier)
                appendWarning("Shuttle inference failed: \(error.localizedDescription)", generation: plan.generation)
                let trackingIdentifier = performanceMonitor.begin("tracking")
                shuttle = withTrackerLock {
                    shuttleTracker.update(observation: nil, timestamp: frame.timestamp)
                }
                performanceMonitor.end("tracking", identifier: trackingIdentifier)
            }
        }

        await publishAfterProcessing(frame: frame, generation: plan.generation, players: players, shuttle: shuttle)
    }

    private func publishAfterProcessing(
        frame: PerceptionFrame,
        generation: Int,
        players: [TrackedPlayerPose]?,
        shuttle: TrackedShuttleObservation?
    ) async {
        let snapshot = withStateLock { () -> OverlayInputSnapshot? in
            guard generation == state.generation else { return nil }
            if let players { state.latestPlayers = players }
            if let shuttle { state.latestShuttle = shuttle }
            let inputWidth = frame.captured.pixelWidth
            let inputHeight = frame.captured.pixelHeight
            switch frame.captured.orientation {
            case .up, .down:
                state.latestImageWidth = inputWidth
                state.latestImageHeight = inputHeight
            case .left, .right:
                state.latestImageWidth = inputHeight
                state.latestImageHeight = inputWidth
            }
            return OverlayInputSnapshot(
                players: state.latestPlayers,
                shuttle: state.latestShuttle,
                recordingActive: state.recordingActive
            )
        }
        guard let snapshot else { return }

        if snapshot.recordingActive {
            let fusionIdentifier = performanceMonitor.begin("event fusion")
            let events = withTrackerLock {
                fusionEngine.process(
                    timestamp: frame.timestamp,
                    players: snapshot.players,
                    shuttle: snapshot.shuttle
                )
            }
            performanceMonitor.end("event fusion", identifier: fusionIdentifier)
            if !events.isEmpty {
                withStateLock {
                    state.events.append(contentsOf: events)
                    for event in events {
                        if let candidate = highlightEngine.automaticCandidate(for: event) {
                            state.highlights.append(candidate)
                        }
                    }
                }
            }
        }

        let uptime = ProcessInfo.processInfo.systemUptime
        let overlay = withStateLock { () -> PerceptionOverlayState? in
            let overlayDue = Self.isDue(
                timestamp: uptime,
                lastTimestamp: state.lastOverlayPublishUptime,
                framesPerSecond: state.budget.overlayFramesPerSecond
            )
            if overlayDue { state.lastOverlayPublishUptime = uptime }
            return overlayDue ? overlayLocked() : nil
        }

        let metrics = scheduler.metrics()
        if let overlay {
            let identifier = performanceMonitor.begin("overlay")
            publish(overlay: overlay, metrics: metrics, status: .running)
            performanceMonitor.end("overlay", identifier: identifier)
        } else {
            publish(metrics: metrics, status: stateStatus(for: metrics))
        }
    }

    private func timestampLocked(sourceSeconds: TimeInterval) -> SessionTimelineTimestamp {
        if state.previewSourceOriginSeconds == nil { state.previewSourceOriginSeconds = sourceSeconds }
        guard state.sessionID != nil else {
            let timestamp = SessionTimelineTimestamp(
                seconds: sourceSeconds - (state.previewSourceOriginSeconds ?? sourceSeconds)
            )
            state.lastSessionTimestamp = timestamp
            return timestamp
        }
        guard state.recordingActive else { return state.lastSessionTimestamp }
        if state.segmentSourceOriginSeconds == nil { state.segmentSourceOriginSeconds = sourceSeconds }
        let segmentElapsed = max(0, sourceSeconds - (state.segmentSourceOriginSeconds ?? sourceSeconds))
        let timestamp = SessionTimelineTimestamp(seconds: state.sessionBaseSeconds + segmentElapsed)
        state.lastSessionTimestamp = timestamp
        return timestamp
    }

    private func overlayLocked() -> PerceptionOverlayState {
        PerceptionOverlayState(
            timestamp: state.lastSessionTimestamp,
            imageWidth: state.latestImageWidth,
            imageHeight: state.latestImageHeight,
            players: state.latestPlayers,
            poseSegments: Self.poseSegments(from: state.latestPlayers),
            shuttle: state.latestShuttle,
            calibration: state.currentCalibration
        )
    }

    private func clearedOverlayLocked() -> PerceptionOverlayState {
        state.latestPlayers = []
        state.latestShuttle = .searching(at: state.lastSessionTimestamp)
        return overlayLocked()
    }

    private func publish(
        overlay: PerceptionOverlayState? = nil,
        metrics: FrameInferenceMetrics? = nil,
        budget: InferenceBudget? = nil,
        status: PerceptionRuntimeStatus? = nil
    ) {
        if let overlay { onOverlayState?(overlay) }
        Task { @MainActor [weak overlayStore] in
            overlayStore?.publish(overlay: overlay, metrics: metrics, budget: budget, status: status)
        }
    }

    private func appendWarning(_ warning: String, generation: Int? = nil) {
        stateLock.lock()
        if let generation, generation != state.generation {
            stateLock.unlock()
            return
        }
        if !state.warnings.contains(warning) { state.warnings.append(warning) }
        stateLock.unlock()
    }

    private func withStateLock<Value>(_ operation: () throws -> Value) rethrows -> Value {
        stateLock.lock()
        defer { stateLock.unlock() }
        return try operation()
    }

    private func withTrackerLock<Value>(_ operation: () throws -> Value) rethrows -> Value {
        trackerLock.lock()
        defer { trackerLock.unlock() }
        return try operation()
    }

    private func stateStatus(for metrics: FrameInferenceMetrics) -> PerceptionRuntimeStatus {
        stateLock.lock()
        let budget = state.budget
        let hasWarnings = !state.warnings.isEmpty
        stateLock.unlock()
        if budget.isReduced { return .reduced(budget.statusMessage) }
        if hasWarnings { return .failed("AI 部分失败 · 录像不受影响") }
        return metrics.completedInferenceFrames > 0 ? .running : .ready
    }

    private static func isDue(
        timestamp: TimeInterval,
        lastTimestamp: TimeInterval?,
        framesPerSecond: Double
    ) -> Bool {
        guard framesPerSecond > 0 else { return false }
        guard let lastTimestamp else { return true }
        return timestamp - lastTimestamp >= 1 / framesPerSecond
    }

    private static func boundingBox(for joints: [PoseJoint]) -> NormalizedRect {
        let xs = joints.map(\.position.x)
        let ys = joints.map(\.position.y)
        let minX = max(0, (xs.min() ?? 0) - 0.025)
        let minY = max(0, (ys.min() ?? 0) - 0.025)
        let maxX = min(1, (xs.max() ?? 1) + 0.025)
        let maxY = min(1, (ys.max() ?? 1) + 0.025)
        return NormalizedRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private static func poseSegments(from players: [TrackedPlayerPose]) -> [PoseOverlaySegment] {
        let edges = [
            ("neck", "left_shoulder"), ("neck", "right_shoulder"),
            ("left_shoulder", "left_elbow"), ("left_elbow", "left_wrist"),
            ("right_shoulder", "right_elbow"), ("right_elbow", "right_wrist"),
            ("neck", "root"), ("root", "left_hip"), ("root", "right_hip"),
            ("left_hip", "left_knee"), ("left_knee", "left_ankle"),
            ("right_hip", "right_knee"), ("right_knee", "right_ankle"),
        ]
        return players.flatMap { player in
            let joints = Dictionary(uniqueKeysWithValues: player.joints.map { ($0.name, $0) })
            return edges.compactMap { edge -> PoseOverlaySegment? in
                let (startName, endName) = edge
                guard let start = joints[startName], let end = joints[endName],
                      start.confidence >= 0.25, end.confidence >= 0.25
                else { return nil }
                return PoseOverlaySegment(
                    id: "\(player.id)-\(startName)-\(endName)",
                    playerID: player.id,
                    start: start.position,
                    end: end.position
                )
            }
        }
    }

    private static func highlightTitle(_ reason: HighlightReason) -> String {
        switch reason {
        case .manual: "手动精彩"
        case .smashCandidate: "杀球候选"
        case .rallyCandidate: "回合候选"
        case .longRally: "长回合候选"
        case .scoreChange: "比分变化"
        case .highMovement: "高强度移动"
        case .directorSignal: "导演信号"
        }
    }

    private static func approvedBundledShuttleProvider() -> (any ShuttleDetectionProvider)? {
        try? CoreMLShuttleDetectionProvider()
    }

    private static func currentThermalState() -> PerceptionThermalState {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        @unknown default: .fair
        }
    }
}
