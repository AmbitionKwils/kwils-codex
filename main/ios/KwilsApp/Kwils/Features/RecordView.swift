import AVFoundation
import Combine
import Network
import SwiftUI
import UIKit

struct RecordAIToolState {
    var serviceState: AIServiceState = .unavailable("AI 服务尚未接入 Record V2")
    var trackingEnabled = false
    var playerRecognitionEnabled = false
    var courtCalibrationEnabled = false
    var highlightMarkerEnabled = true
    var shuttleTrackingAvailable = false
    var shuttleStatus = "羽毛球追踪暂不可用"
}

@MainActor
final class CapturePermissionService {
    func missingPermissionMessage() -> String? {
        Self.missingCameraPermissionMessage(videoStatus: AVCaptureDevice.authorizationStatus(for: .video))
    }

    func microphoneSilentNotice() -> String? {
        Self.microphoneSilentNotice(audioStatus: AVCaptureDevice.authorizationStatus(for: .audio))
    }

    nonisolated static func missingCameraPermissionMessage(videoStatus: AVAuthorizationStatus) -> String? {
        guard videoStatus != .authorized else { return nil }
        return "相机权限未授权，请在系统设置中允许 Kwils 使用相机。"
    }

    nonisolated static func microphoneSilentNotice(audioStatus: AVAuthorizationStatus) -> String? {
        guard audioStatus != .authorized else { return nil }
        return CaptureAudioDegradationReason.permissionDenied.displayText
    }

    func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

@MainActor
final class LocalMediaRepository {
    private let store: AppStore
    private let media: MediaStore

    init(store: AppStore, media: MediaStore) {
        self.store = store
        self.media = media
    }

    func saveRecording(
        fileURL: URL,
        durationSeconds: Int,
        courtName: String,
        motionReport: MotionReport?,
        liveMarkers: [LiveMarker],
        audioStatus: CaptureAudioStatus = .withAudio,
        scoreline: String? = nil,
        isRecovered: Bool = false,
        isIncompleteRecovery: Bool = false
    ) async throws -> Recording {
        guard
            FileManager.default.fileExists(atPath: fileURL.path),
            let size = try FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? NSNumber,
            size.int64Value > 0
        else {
            throw RecordPersistenceError.fileMissing
        }

        if isRecovered, let existing = store.recordings.first(where: { $0.localURL == fileURL }) {
            media.bridgeRecordings(store.recordings)
            return existing
        }

        let markerDescriptions = liveMarkers.map { marker in
            "\(marker.kind) \(String(format: "%d:%02d", marker.second / 60, marker.second % 60))"
        }
        let nextRecordingNumber = store.recordings.filter { $0.source != .demo }.count + 1
        let metadata = CaptureRecordingMetadataBuilder.build(
            recordingNumber: nextRecordingNumber,
            audioStatus: audioStatus,
            markerDescriptions: markerDescriptions,
            isRecovered: isRecovered
        )

        let recordingID = store.addRecording(
            url: fileURL,
            source: .camera,
            duration: TimeInterval(durationSeconds),
            courtName: courtName,
            title: isIncompleteRecovery
                ? "\(metadata.title ?? "Kwils 本地录像 \(nextRecordingNumber)") · 不完整"
                : metadata.title,
            tags: metadata.tags + (isIncompleteRecovery ? ["不完整"] : []),
            reviewNotes: metadata.reviewNotes,
            captureMode: .record,
            motionReport: motionReport,
            liveMarkers: liveMarkers.isEmpty ? nil : liveMarkers.map {
                RecordingMarker(second: $0.second, kind: $0.kind)
            }
        )
        if let trimmedScoreline = scoreline?.trimmingCharacters(in: .whitespacesAndNewlines),
           !trimmedScoreline.isEmpty,
           let index = store.snapshot.recordings.firstIndex(where: { $0.id == recordingID }) {
            store.snapshot.recordings[index].scoreline = trimmedScoreline
        }
        await store.generateCover(for: recordingID)
        media.bridgeRecordings(store.recordings)

        guard let recording = store.recording(id: recordingID) else {
            throw RecordPersistenceError.recordMissing
        }
        return recording
    }
}

enum RecordPersistenceError: LocalizedError {
    case fileMissing
    case recordMissing

    var errorDescription: String? {
        switch self {
        case .fileMissing:
            return "录像文件未成功写入本地，请检查系统存储空间。"
        case .recordMissing:
            return "录像记录生成失败，请重新录制。"
        }
    }
}

typealias CaptureAccessValidator = @MainActor (
    CaptureContext,
    CaptureAccessToken?
) async throws -> CaptureAccessValidation

struct CaptureStartResult: Sendable {
    let preflight: CapturePreflightResult
    let session: RecordingSessionManifest
}

struct CaptureSaveResult {
    let recording: Recording
    let session: RecordingSessionManifest
}

struct CourtCalibrationDraft: Identifiable {
    let id = UUID()
    let frame: CourtCalibrationFrame
    let existingCalibration: CourtCalibration?

    var initialCorners: [NormalizedPoint] {
        existingCalibration?.imageCorners ?? [
            NormalizedPoint(x: 0.18, y: 0.18),
            NormalizedPoint(x: 0.82, y: 0.18),
            NormalizedPoint(x: 0.86, y: 0.84),
            NormalizedPoint(x: 0.14, y: 0.84),
        ]
    }
}

@MainActor
final class CaptureEngine: ObservableObject {
    @Published private(set) var interruptionMessage: String?

    let recorder: CameraRecorder
    var onInterruptionEvent: ((CaptureInterruptionEvent) -> Void)?
    private let interruptionHandler: CaptureInterruptionHandler

    init(recorder: CameraRecorder) {
        self.recorder = recorder
        interruptionHandler = CaptureInterruptionHandler(session: recorder.session)
        interruptionHandler.currentAudioMode = { [weak recorder] in
            recorder?.audioStatus.mode ?? .withAudio
        }
        interruptionHandler.onEvent = { [weak self] event in
            self?.handleInterruptionEvent(event)
        }
    }

    var session: AVCaptureSession { recorder.session }
    var perceptionCoordinator: PerceptionCoordinator { recorder.perceptionCoordinator }

    func activatePreview() {
        interruptionHandler.start()
        recorder.activatePreview()
        updateVideoOrientation()
    }

    func attachPreviewLayer(_ layer: AVCaptureVideoPreviewLayer?) {
        recorder.attachPreviewLayer(layer)
    }

    func suspendPreview() {
        recorder.suspendPreview()
    }

    func retryPreparation() {
        recorder.retryPreparation()
    }

    func selectCameraSlot(_ slot: CameraSlot) {
        recorder.switchCamera(to: slot)
    }

    func setZoomFactor(_ zoomFactor: CGFloat) {
        recorder.setZoomFactor(zoomFactor)
    }

    func setExposureLocked(_ locked: Bool) {
        recorder.setExposureLocked(locked)
    }

    func setWhiteBalanceLocked(_ locked: Bool) {
        recorder.setWhiteBalanceLocked(locked)
    }

    func addHighlightMarker() {
        recorder.addMarker(kind: "精彩标记", icon: "sparkles")
    }

    func captureSnapshot() async -> URL? {
        await recorder.captureSnapshot()
    }

    func captureCalibrationFrame() async -> CourtCalibrationFrame? {
        await recorder.captureCalibrationFrame()
    }

    func clearInterruptionMessage() {
        interruptionMessage = nil
    }

    func shutdown() {
        interruptionHandler.stop()
        if recorder.isCaptureActive {
            onInterruptionEvent?(.interrupted(
                .sessionInterrupted,
                reason: .unknown,
                message: "录像页面已离开，正在安全结束当前录像分段。"
            ))
        } else {
            recorder.suspendPreview()
        }
    }

    private func updateVideoOrientation() {
        recorder.updateVideoOrientation()
    }

    private func handleInterruptionEvent(_ event: CaptureInterruptionEvent) {
        switch event {
        case .interrupted(_, _, let message):
            interruptionMessage = recorder.isCaptureActive ? message : nil
        case .enteredBackground:
            interruptionMessage = recorder.isCaptureActive
                ? CaptureInterruptionReason.backgrounded.userMessage
                : nil
            if !recorder.isCaptureActive { recorder.suspendPreview() }
        case .interruptionEnded, .enteredForeground:
            interruptionMessage = nil
            recorder.activatePreview()
            updateVideoOrientation()
        case .mediaServicesReset:
            interruptionMessage = nil
        case .runtimeError:
            interruptionMessage = nil
        }
        onInterruptionEvent?(event)
    }
}

@MainActor
final class RecordingEngine {
    private let recorder: CameraRecorder

    init(recorder: CameraRecorder) {
        self.recorder = recorder
    }

    func startRecording(segmentURL: URL, exportURL: URL) throws {
        guard case .ready = recorder.state else {
            throw RecordActionError.captureNotReady
        }
        recorder.startRecording(to: segmentURL, exportURL: exportURL)
    }

    func pauseRecording() throws {
        guard recorder.state == .recording else {
            throw RecordActionError.invalidPauseState
        }
        recorder.pauseRecording()
    }

    func resumeRecording(segmentURL: URL) throws {
        guard recorder.state == .paused else {
            throw RecordActionError.invalidResumeState
        }
        recorder.resumeRecording(to: segmentURL)
    }

    func stopRecording() throws {
        guard recorder.state == .recording || recorder.state == .paused else {
            throw RecordActionError.invalidStopState
        }
        recorder.stopRecording()
    }

    nonisolated static func availableFreeSpaceBytes() -> Int64? {
        guard
            let supportURL = try? FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
        else {
            return nil
        }
        if let values = try? supportURL.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let importantBytes = values.volumeAvailableCapacityForImportantUsage,
           importantBytes >= 0 {
            return importantBytes
        }
        if let attributes = try? FileManager.default.attributesOfFileSystem(forPath: supportURL.path),
           let value = attributes[.systemFreeSize] as? NSNumber {
            return value.int64Value >= 0 ? value.int64Value : nil
        }
        return nil
    }
}

enum RecordActionError: LocalizedError {
    case captureNotReady
    case invalidPauseState
    case invalidResumeState
    case invalidStopState

    var errorDescription: String? {
        switch self {
        case .captureNotReady:
            return "相机尚未准备完成，请等待实时画面稳定后再开始录像。"
        case .invalidPauseState:
            return "当前不在录制中，无法暂停。"
        case .invalidResumeState:
            return "当前不在暂停状态，无法继续录制。"
        case .invalidStopState:
            return "当前没有可结束的录像。"
        }
    }
}

@MainActor
final class CaptureCoordinator {
    let permissionService: CapturePermissionService
    let captureEngine: CaptureEngine
    let recordingEngine: RecordingEngine
    let sessionManager: RecordingSessionManager
    private(set) var analysisPersistenceMessage: String?
    private let preflightService = CapturePreflightService()
    private let availableStorageBytesProvider: @Sendable () -> Int64?
    private let thermalStateProvider: @Sendable () -> CaptureThermalState

    private var repository: LocalMediaRepository?
    private var activeScoreSessionID: UUID?
    private var activeScoreEvents: [SessionEvent] = []
    private var activeScoreline: String?
    private var scoreCheckpointTask: Task<Void, Never>?

    init(
        permissionService: CapturePermissionService,
        captureEngine: CaptureEngine,
        recordingEngine: RecordingEngine,
        sessionManager: RecordingSessionManager,
        availableStorageBytesProvider: @escaping @Sendable () -> Int64? = RecordingEngine.availableFreeSpaceBytes,
        thermalStateProvider: @escaping @Sendable () -> CaptureThermalState = CaptureCoordinator.systemThermalState
    ) {
        self.permissionService = permissionService
        self.captureEngine = captureEngine
        self.recordingEngine = recordingEngine
        self.sessionManager = sessionManager
        self.availableStorageBytesProvider = availableStorageBytesProvider
        self.thermalStateProvider = thermalStateProvider
    }

    func currentAvailableStorageBytes() -> Int64? {
        availableStorageBytesProvider()
    }

    func sampleStorage() async -> Int64? {
        let read = availableStorageBytesProvider
        return await Task.detached(priority: .utility) { read() }.value
    }

    func currentThermalState() -> CaptureThermalState {
        thermalStateProvider()
    }

    func configure(store: AppStore, media: MediaStore) {
        guard repository == nil else { return }
        repository = LocalMediaRepository(store: store, media: media)
    }

    func prepareCapture() {
        captureEngine.activatePreview()
    }

    func startRecording(context: CaptureContext? = nil) async throws -> CaptureStartResult {
        let recorder = captureEngine.recorder
        let microphoneAuthorized: Bool = recorder.isSimulatedUITest
            ? (recorder.audioStatus.reason != .permissionDenied)
            : (AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
        let result = preflightService.evaluate(CapturePreflightSnapshot(
            cameraAuthorized: recorder.isSimulatedUITest || AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
            microphoneAuthorized: microphoneAuthorized,
            sourceReady: recorder.activeSlotID != nil,
            availableStorageBytes: currentAvailableStorageBytes(),
            sessionHealthy: await recorder.isSessionHealthy(),
            hasActiveSession: await sessionManager.hasActiveSession(),
            thermalState: currentThermalState(),
            remoteRequired: false,
            remoteReady: true,
            audioInputAvailable: !recorder.audioStatus.isSilent
        ))
        guard result.canStart else {
            throw result.blockingIssues.first ?? CaptureError.configurationFailed
        }
        let effectiveAudioStatus: CaptureAudioStatus
        if recorder.audioStatus.isSilent {
            effectiveAudioStatus = recorder.audioStatus
        } else if let silentReason = result.silentRecordingReason {
            effectiveAudioStatus = .silent(silentReason)
        } else {
            effectiveAudioStatus = .withAudio
        }
        let primaryCameraID = recorder.activeSlotID ?? "ios-local-camera"
        let session = try await sessionManager.createSession(
            primaryCameraId: primaryCameraID,
            cameraIds: recorder.availableSlots.map(\.id),
            sportType: context?.sportType.rawValue ?? "badminton",
            mode: context?.requestedCameraMode?.rawValue ?? "record",
            venueId: context?.venueId?.uuidString,
            courtId: context?.courtId?.uuidString,
            matchId: context?.matchId?.uuidString,
            bookingId: context?.bookingId?.uuidString,
            captureReservationId: context?.captureReservationId?.uuidString,
            captureSource: context?.source.rawValue,
            audioMode: effectiveAudioStatus.mode,
            audioDegradationReason: effectiveAudioStatus.reason,
            videoProfile: recorder.activeVideoProfile
        )
        let segmentURL = try await sessionManager.reserveNextSegment(cameraId: primaryCameraID)
        let exportURL = try await sessionManager.exportURL()
        activeScoreSessionID = session.id
        activeScoreEvents = []
        activeScoreline = nil
        captureEngine.perceptionCoordinator.beginSession(id: session.id, cameraID: primaryCameraID)
        do {
            try recordingEngine.startRecording(segmentURL: segmentURL, exportURL: exportURL)
        } catch {
            try? await sessionManager.markInterrupted()
            captureEngine.perceptionCoordinator.cancelSession()
            throw error
        }
        return CaptureStartResult(preflight: result, session: session)
    }

    func pauseRecording() async throws {
        try recordingEngine.pauseRecording()
        try await sessionManager.markPaused()
        captureEngine.perceptionCoordinator.pauseSession()
    }

    func resumeRecording() async throws {
        guard let primaryCameraID = await sessionManager.currentSession()?.primaryCameraId else {
            throw RecordingSessionManager.SessionError.noActiveSession
        }
        let segmentURL = try await sessionManager.reserveNextSegment(cameraId: primaryCameraID)
        try recordingEngine.resumeRecording(segmentURL: segmentURL)
        captureEngine.perceptionCoordinator.resumeSession()
    }

    func stopRecording() async throws {
        try await sessionManager.markFinishing()
        try recordingEngine.stopRecording()
        captureEngine.perceptionCoordinator.stopSession()
    }

    func retryPreparation() {
        captureEngine.clearInterruptionMessage()
        captureEngine.retryPreparation()
    }

    func loadRecordingRecoveryNotices() async throws -> [RecordingRecoveryNotice] {
        _ = try await sessionManager.recoverInterruptedSessions()
        let pending = try await sessionManager.pendingInterruptedSessions()
        var notices: [RecordingRecoveryNotice] = []
        for session in pending {
            do {
                let candidate = try await sessionManager.recoveryCandidate(for: session.id)
                notices.append(candidate.notice)
            } catch RecordingSessionManager.SessionError.recoveryUnavailable {
                continue
            }
        }
        return notices
    }

    func keepRecoveredRecording(_ confirmedNotice: RecordingRecoveryNotice) async throws -> Recording {
        guard let repository else { throw RecordPersistenceError.recordMissing }
        let candidate = try await sessionManager.recoveryCandidate(for: confirmedNotice.id)
        guard candidate.notice == confirmedNotice, candidate.notice.canKeep else {
            throw RecordingSessionManager.SessionError.recoveryUnavailable
        }
        let session = candidate.manifest
        let exportURL = await sessionManager.recoveryExportURL(for: session.id)
        let temporaryURL = exportURL.deletingLastPathComponent()
            .appendingPathComponent("recovery-\(UUID()).mov")
        defer { try? FileManager.default.removeItem(at: temporaryURL) }

        let playbackURL: URL
        if FileManager.default.fileExists(atPath: exportURL.path) {
            // Resume a previously confirmed save if the export was already published.
            playbackURL = exportURL
        } else {
            // mergeSegments can fall back to a source URL. Only publish a separate export.
            guard
                let merged = await CameraRecorder.mergeSegments(candidate.segmentURLs, outputURL: temporaryURL),
                merged == temporaryURL,
                candidate.segmentURLs.allSatisfy({ FileManager.default.fileExists(atPath: $0.path) })
            else { throw RecordPersistenceError.fileMissing }
            playbackURL = temporaryURL
        }

        let validation = await RecordingSessionManager.defaultSegmentValidator(for: playbackURL)
        guard validation.isPlayable, abs(validation.duration - candidate.expectedPlaybackDuration) <= 1 else {
            throw RecordPersistenceError.fileMissing
        }
        if playbackURL == temporaryURL {
            try FileManager.default.moveItem(at: temporaryURL, to: exportURL)
        }
        let analysis = await sessionManager.loadAnalysis(sessionID: session.id)
        let durationSeconds = max(1, Int(validation.duration.rounded()))
        let recording = try await repository.saveRecording(
            fileURL: exportURL,
            durationSeconds: durationSeconds,
            courtName: session.courtId == nil ? "Kwils Record" : "Arena Court",
            motionReport: nil,
            liveMarkers: session.highlights
                .filter { $0 >= 0 && Double($0) < validation.duration }
                .map { LiveMarker(second: $0, kind: "精彩标记", icon: "sparkles") },
            audioStatus: session.isSilentRecording
                ? .silent(session.audioDegradationReason ?? .deviceUnavailable)
                : .withAudio,
            scoreline: analysis?.summary.scoreline,
            isRecovered: true,
            isIncompleteRecovery: candidate.notice.previewStatus == .incomplete
        )
        _ = try await sessionManager.markRecoveredPlayback(
            sessionID: session.id,
            playbackURL: exportURL,
            duration: validation.duration
        )
        return recording
    }

    func segmentFinished(at url: URL, succeeded: Bool, duration: TimeInterval) async {
        try? await sessionManager.completeSegment(at: url, duration: duration, succeeded: succeeded)
    }

    func noteInterruption() async {
        try? await sessionManager.noteInterruption()
    }

    func abandonActiveSession() async {
        scoreCheckpointTask?.cancel()
        scoreCheckpointTask = nil
        activeScoreSessionID = nil
        activeScoreEvents = []
        activeScoreline = nil
        try? await sessionManager.markInterrupted()
        captureEngine.perceptionCoordinator.cancelSession()
    }

    func recordScoreEvents(
        _ events: [SessionEvent],
        scoreline: String?,
        for sessionID: UUID,
        at elapsed: SessionTimelineTimestamp
    ) {
        activeScoreSessionID = sessionID
        activeScoreEvents = events
        activeScoreline = scoreline
        let checkpoint = RecordScoreSessionEventMerger.makeLiveCheckpoint(
            sessionID: sessionID,
            elapsed: elapsed,
            scoreEvents: events,
            scoreline: scoreline
        )
        let previousTask = scoreCheckpointTask
        let manager = sessionManager
        scoreCheckpointTask = Task {
            await previousTask?.value
            guard !Task.isCancelled else { return }
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            guard let data = try? encoder.encode(checkpoint) else { return }
            _ = try? await manager.writeAnalysisData(data, sessionID: sessionID)
        }
    }

    func recordManualHighlight(at timestamp: SessionTimelineTimestamp) {
        captureEngine.perceptionCoordinator.recordManualHighlight(at: timestamp)
    }

    func loadCalibration(cameraID: String) async -> CourtCalibration? {
        await captureEngine.perceptionCoordinator.loadCalibration(cameraID: cameraID)
    }

    func saveCalibration(_ calibration: CourtCalibration) async throws -> CourtCalibration {
        try await captureEngine.perceptionCoordinator.saveCalibration(calibration)
    }

    func saveFinishedRecording(
        at url: URL,
        durationSeconds: Int,
        courtName: String,
        motionReport: MotionReport?,
        liveMarkers: [LiveMarker],
        audioStatus: CaptureAudioStatus = .withAudio,
        scoreEvents: [SessionEvent] = [],
        scoreline: String? = nil
    ) async throws -> CaptureSaveResult {
        guard let repository else {
            throw RecordPersistenceError.recordMissing
        }
        await scoreCheckpointTask?.value
        scoreCheckpointTask = nil
        let activeSession = await sessionManager.currentSession()
        let resolvedScoreEvents: [SessionEvent]
        if !scoreEvents.isEmpty {
            resolvedScoreEvents = scoreEvents
        } else if let activeSession, activeSession.id == activeScoreSessionID {
            resolvedScoreEvents = activeScoreEvents
        } else {
            resolvedScoreEvents = []
        }
        let resolvedScoreline: String?
        if let scoreline {
            resolvedScoreline = scoreline
        } else if let activeSession, activeSession.id == activeScoreSessionID {
            resolvedScoreline = activeScoreline
        } else {
            resolvedScoreline = nil
        }
        let recordedAudioStatus: CaptureAudioStatus
        if let activeSession {
            recordedAudioStatus = activeSession.isSilentRecording
                ? .silent(activeSession.audioDegradationReason ?? audioStatus.reason ?? .deviceUnavailable)
                : .withAudio
        } else {
            recordedAudioStatus = audioStatus
        }
        let recording = try await repository.saveRecording(
            fileURL: url,
            durationSeconds: durationSeconds,
            courtName: courtName,
            motionReport: motionReport,
            liveMarkers: liveMarkers,
            audioStatus: recordedAudioStatus,
            scoreline: resolvedScoreline
        )
        analysisPersistenceMessage = nil
        let durationTimestamp = SessionTimelineTimestamp(seconds: TimeInterval(durationSeconds))
        let baseAnalysis = await captureEngine.perceptionCoordinator.finishAnalysis(
            duration: durationTimestamp
        )
        let targetSessionID = baseAnalysis?.sessionId ?? activeSession?.id ?? UUID()
        if let analysis = RecordScoreSessionEventMerger.merge(
            baseAnalysis: baseAnalysis,
            sessionID: targetSessionID,
            duration: durationTimestamp,
            scoreEvents: resolvedScoreEvents,
            scoreline: resolvedScoreline
        ) {
            do {
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .iso8601
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                let data = try encoder.encode(analysis)
                _ = try await sessionManager.writeAnalysisData(data, sessionID: analysis.sessionId)
            } catch {
                analysisPersistenceMessage = "AI 分析记录保存失败；本地录像不受影响。"
            }
        }
        activeScoreSessionID = nil
        activeScoreEvents = []
        activeScoreline = nil
        let session = try await sessionManager.markSaved(
            playbackURL: url,
            duration: TimeInterval(durationSeconds),
            highlights: liveMarkers.map(\.second)
        )
        captureEngine.perceptionCoordinator.completeSession()
        return CaptureSaveResult(recording: recording, session: session)
    }

    static func systemThermalState() -> CaptureThermalState {
        CaptureThermalState(processInfoState: ProcessInfo.processInfo.thermalState)
    }
}

@MainActor
final class RecordViewModel: ObservableObject {
    @Published private(set) var state: CaptureState = .idle
    @Published private(set) var elapsedSeconds = 0
    @Published private(set) var availableSlots: [CameraSlot] = []
    @Published private(set) var activeSlotID: String?
    @Published private(set) var zoomFactor: CGFloat = 1
    @Published private(set) var minimumZoomFactor: CGFloat = 1
    @Published private(set) var maximumZoomFactor: CGFloat = 1
    @Published private(set) var formatSummary = "准备中"
    @Published private(set) var audioStatus: CaptureAudioStatus = .withAudio
    @Published private(set) var activeVideoProfile: CaptureVideoProfileMetadata?
    @Published private(set) var videoFormatFallbackReason: CaptureVideoFallbackReason?
    @Published private(set) var networkSummary = "网络检测中"
    @Published private(set) var batterySummary = "电量 --"
    @Published private(set) var batteryPercentage: Int?
    @Published private(set) var isBatteryCharging = false
    @Published private(set) var deviceCountSummary = "0 镜头"
    @Published private(set) var freeSpaceSummary = "可用存储 --"
    @Published private(set) var availableStorageBytes: Int64?
    @Published private(set) var storageLevel: CaptureStorageLevel = .unknown
    @Published private(set) var thermalSummary = "温度检测中"
    @Published private(set) var thermalState: CaptureThermalState = .nominal
    @Published private(set) var activeAutoStopReason: CaptureAutoStopReason?
    @Published private(set) var orientationSummary = "竖屏"
    @Published private(set) var isLandscapeCapture = false
    @Published private(set) var exposureLocked = false
    @Published private(set) var whiteBalanceLocked = false
    @Published private(set) var framingGuidePreferences: CaptureFramingGuidePreferences
    @Published private(set) var savedPileVenueNames: [String]
    @Published private(set) var preCaptureChecklistState: CapturePreCaptureChecklistState
    @Published private(set) var controlRotationDegrees: Double = 0
    @Published private(set) var previewOverlayOrientation: PerceptionImageOrientation = .up
    @Published private(set) var latestRecording: Recording?
    @Published private(set) var bannerMessage: String?
    @Published private(set) var recoveryNotices: [RecordingRecoveryNotice] = []
    @Published private(set) var isHandlingRecovery = false
    @Published private(set) var recoveryActionError: String?
    @Published private(set) var isScanningRecovery = false

    var canReviewRecordingRecovery: Bool {
        !state.isActiveCapture && !awaitingSave && state != .preparing && state != .requestingPermission
    }
    @Published private(set) var perceptionOverlay = PerceptionOverlayState.empty
    @Published private(set) var inferenceMetrics = FrameInferenceMetrics.zero
    @Published private(set) var aiStatusSummary = "AI 关闭"
    @Published var aiTools = RecordAIToolState()
    @Published var calibrationDraft: CourtCalibrationDraft?

    let coordinator: CaptureCoordinator
    let scoreViewModel: RecordScoreViewModel

    var previewSession: AVCaptureSession { coordinator.captureEngine.session }
    var activeStateMessage: String? { coordinator.captureEngine.interruptionMessage }
    var canReplay: Bool { latestRecording != nil }
    var isSilentCapture: Bool { audioStatus.isSilent }
    var audioStatusPillLabel: String? { audioStatus.pillLabel }
    var audioSettingsSummary: String { audioStatus.settingsLabel }
    var videoFallbackPillLabel: String? { videoFormatFallbackReason?.pillLabel }
    var videoFallbackSettingsSummary: String? { videoFormatFallbackReason?.displayText }
    var scoreSettingsSummary: String {
        let p = scoreViewModel.presentation
        return "\(p.gameTitle) \(p.currentScoreText)（局分 \(p.gamesScoreText) · \(p.compactRulesText)）"
    }
    var shouldShowScoreOverlay: Bool {
        switch state {
        case .ready, .recording, .paused, .saved:
            return true
        case .preparing, .finishing:
            return scoreViewModel.activeSessionID != nil || scoreViewModel.hasActiveMatchProgress
        case .idle, .requestingPermission, .interrupted, .failed:
            return false
        }
    }
    var canOpenSettingsFromSheet: Bool {
        showOpenSettingsAction || audioStatus.reason == .permissionDenied
    }
    var canAdjustZoom: Bool {
        guard maximumZoomFactor > minimumZoomFactor else { return false }
        return state == .ready || state == .recording || state == .paused || state == .saved
    }
    var shouldShowFramingGuideOverlay: Bool {
        guard framingGuidePreferences.isGuideVisible else { return false }
        switch state {
        case .ready, .saved:
            return true
        default:
            return false
        }
    }
    var shouldShowPreCaptureChecklist: Bool {
        switch state {
        case .ready, .saved:
            return true
        default:
            return false
        }
    }
    var canAdjustCameraParameters: Bool {
        state == .ready || state == .recording || state == .paused || state == .saved
    }
    var showOpenSettingsAction = false

    private var store: AppStore?
    private var media: MediaStore?
    private var cancellables = Set<AnyCancellable>()
    private var configured = false
    private var awaitingSave = false
    /// Set synchronously when the recorder hands over a merged file, so the
    /// interruption path can tell "save already in progress" from "nothing to save".
    private var recordingDeliveredSinceStart = false
    private var lastAnnouncedDegradationNotice: String?
    private var networkMonitor: NWPathMonitor?
    private let networkQueue = DispatchQueue(label: "com.kwils.record.network")
    private var batteryToken: NSObjectProtocol?
    private var batteryStateToken: NSObjectProtocol?
    private var thermalToken: NSObjectProtocol?
    private var snapshotResetTask: Task<Void, Never>?
    private let featureFlags: FeatureFlagConfiguration
    private let storagePolicy: CaptureStoragePolicy
    private let thermalPolicy: CaptureThermalProtectionPolicy
    private let checklistEvaluator: CapturePreCaptureChecklistEvaluator
    private let framingGuidePreferencesStore: CaptureFramingGuidePreferencesStore
    private let pileCameraCalibrationStore: CapturePileCameraCalibrationStore
    private let batterySnapshotProvider: @MainActor () -> (percentage: Int?, isCharging: Bool)
    private let thermalStateProvider: @Sendable () -> CaptureThermalState
    private var recoveryMachine = CaptureInterruptionRecoveryMachine()
    private var hasWarnedThermalSeriousInSession = false
    private var autoStopTriggeredInSession = false
    private var isThermalStepDownInFlight = false
    private var storageSampleTask: Task<Void, Never>?
    private var lastCheckedStorageSecond = -1
    private let captureContext: CaptureContext?
    private let captureAccessToken: CaptureAccessToken?
    private let validateCaptureAccess: CaptureAccessValidator?
    private let onSessionStarted: (UUID, CaptureContext) -> Void
    private let onSessionSaved: (CaptureSessionReference) -> Void

    init(
        featureFlags: FeatureFlagConfiguration? = nil,
        captureContext: CaptureContext? = nil,
        captureAccessToken: CaptureAccessToken? = nil,
        validateCaptureAccess: CaptureAccessValidator? = nil,
        onSessionStarted: @escaping (UUID, CaptureContext) -> Void = { _, _ in },
        onSessionSaved: @escaping (CaptureSessionReference) -> Void = { _ in },
        recorder: CameraRecorder? = nil,
        sessionManager: RecordingSessionManager? = nil,
        scoreViewModel: RecordScoreViewModel? = nil,
        storagePolicy: CaptureStoragePolicy = .default,
        thermalPolicy: CaptureThermalProtectionPolicy = .default,
        framingGuidePreferencesStore: CaptureFramingGuidePreferencesStore = CaptureFramingGuidePreferencesStore(),
        pileCameraCalibrationStore: CapturePileCameraCalibrationStore = CapturePileCameraCalibrationStore(),
        availableStorageBytesProvider: @escaping @Sendable () -> Int64? = RecordingEngine.availableFreeSpaceBytes,
        thermalStateProvider: @escaping @Sendable () -> CaptureThermalState = CaptureCoordinator.systemThermalState,
        batterySnapshotProvider: @escaping @MainActor () -> (percentage: Int?, isCharging: Bool) = RecordViewModel.systemBatterySnapshot
    ) {
        self.storagePolicy = storagePolicy
        self.thermalPolicy = thermalPolicy
        let resolvedChecklistEvaluator = CapturePreCaptureChecklistEvaluator(storagePolicy: storagePolicy)
        self.checklistEvaluator = resolvedChecklistEvaluator
        self.framingGuidePreferencesStore = framingGuidePreferencesStore
        self.pileCameraCalibrationStore = pileCameraCalibrationStore
        self.thermalStateProvider = thermalStateProvider
        self.batterySnapshotProvider = batterySnapshotProvider
        let initialPreferences = framingGuidePreferencesStore.load()
        let initialStorageBytes = availableStorageBytesProvider()
        let initialThermal = thermalStateProvider()
        let initialBattery = batterySnapshotProvider()
        _framingGuidePreferences = Published(initialValue: initialPreferences)
        _savedPileVenueNames = Published(initialValue: pileCameraCalibrationStore.savedVenueNames)
        _preCaptureChecklistState = Published(
            initialValue: resolvedChecklistEvaluator.evaluate(
                CapturePreCaptureChecklistInput(
                    isLandscapeCapture: false,
                    batteryPercentage: initialBattery.percentage,
                    isBatteryCharging: initialBattery.isCharging,
                    availableStorageBytes: initialStorageBytes,
                    thermalState: initialThermal,
                    hasManualCourtCalibration: false,
                    isGuideVisible: initialPreferences.isGuideVisible,
                    courtLineMode: initialPreferences.courtLineMode,
                    mountPerspective: initialPreferences.mountPerspective
                )
            )
        )
        self.captureContext = captureContext
        self.captureAccessToken = captureAccessToken
        self.validateCaptureAccess = validateCaptureAccess
        self.onSessionStarted = onSessionStarted
        self.onSessionSaved = onSessionSaved
#if DEBUG
        self.featureFlags = featureFlags ?? FeatureFlagConfiguration(
            enabled: [.poseOverlay, .courtCalibration, .shuttleTracking, .autoHighlight]
        )
#else
        self.featureFlags = featureFlags ?? .releaseDefault
#endif
#if DEBUG
        let mode: CameraRecorder.OperatingMode = {
            let env = ProcessInfo.processInfo.environment
            if env["KWILS_UI_TEST_PRO_CAPTURE"] == "1" || env["KWILS_PREVIEW"] == "1" {
                return .simulatedUITest
            }
            return .live
        }()
#else
        let mode: CameraRecorder.OperatingMode = .live
#endif
        let resolvedRecorder = recorder ?? CameraRecorder(mode: mode)
        let captureEngine = CaptureEngine(recorder: resolvedRecorder)
        let resolvedCoordinator = CaptureCoordinator(
            permissionService: CapturePermissionService(),
            captureEngine: captureEngine,
            recordingEngine: RecordingEngine(recorder: resolvedRecorder),
            sessionManager: sessionManager ?? RecordingSessionManager(),
            availableStorageBytesProvider: availableStorageBytesProvider,
            thermalStateProvider: thermalStateProvider
        )
        coordinator = resolvedCoordinator
        let resolvedScoreViewModel = scoreViewModel ?? RecordScoreViewModel()
        resolvedScoreViewModel.onSessionEventsUpdated = { [weak resolvedCoordinator] sessionID, events, scoreline, elapsed in
            resolvedCoordinator?.recordScoreEvents(
                events,
                scoreline: scoreline,
                for: sessionID,
                at: elapsed
            )
        }
        self.scoreViewModel = resolvedScoreViewModel
        self.availableStorageBytes = initialStorageBytes
        self.thermalState = initialThermal
        self.batteryPercentage = initialBattery.percentage
        self.isBatteryCharging = initialBattery.isCharging
        resolvedScoreViewModel.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
        let poseAvailable = self.featureFlags.isEnabled(.poseOverlay)
        aiTools.serviceState = poseAvailable ? .ready : .unavailable("AI 功能尚未通过发布开关")
        aiTools.shuttleTrackingAvailable = self.featureFlags.isEnabled(.shuttleTracking)
            && resolvedRecorder.usesShuttleModel
        aiTools.shuttleStatus = aiTools.shuttleTrackingAvailable
            ? "羽毛球追踪可用"
            : "羽毛球追踪暂不可用"
    }

    func configureIfNeeded(store: AppStore, media: MediaStore) {
        guard !configured else { return }
        configured = true
        self.store = store
        self.media = media
        coordinator.configure(store: store, media: media)
        latestRecording = store.recordings.first(where: { $0.localURL != nil })
        bindRecorder()
        startSystemObservers()
        coordinator.captureEngine.recorder.onSegmentFinished = { [weak self] url, succeeded, duration in
            Task { [weak self] in
                await self?.coordinator.segmentFinished(at: url, succeeded: succeeded, duration: duration)
            }
        }
        coordinator.captureEngine.recorder.onRecordingFinished = { [weak self] url in
            self?.recordingDeliveredSinceStart = true
            Task { @MainActor [weak self] in
                await self?.handleRecordingFinished(url)
            }
        }
        coordinator.captureEngine.recorder.onAutoStopDetected = { [weak self] reason in
            self?.handleHardwareAutoStop(reason)
        }
        coordinator.captureEngine.onInterruptionEvent = { [weak self] event in
            self?.handleInterruption(event)
        }
        transition(to: .preparing)
        refreshDerivedSummaries()
        refreshRecordingRecovery()
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.coordinator.prepareCapture()
            if self.captureContext?.source == .arena {
                self.presentBanner("已接收 Arena CaptureContext；开始时将验证短期访问权限。")
            }
        }
    }

    func refreshRecordingRecovery() {
        guard configured, !isScanningRecovery, !isHandlingRecovery else { return }
        isScanningRecovery = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.isScanningRecovery = false }
            do {
                self.recoveryNotices = try await self.coordinator.loadRecordingRecoveryNotices()
            } catch {
                self.presentBanner("暂时无法检查中断录像。返回录像页后可重试。", autoDismiss: false)
            }
        }
    }

    func handleRecordingRecovery(_ notice: RecordingRecoveryNotice, action: RecordingRecoveryNotice.Action) {
        guard
            canReviewRecordingRecovery, !isHandlingRecovery, !isScanningRecovery,
            recoveryNotices.contains(notice), notice.actions.contains(action)
        else { return }
        isHandlingRecovery = true
        recoveryActionError = nil
        Task { [self] in
            defer {
                isHandlingRecovery = false
                refreshRecordingRecovery()
            }
            do {
                switch action {
                case .keep:
                    latestRecording = try await coordinator.keepRecoveredRecording(notice)
                    let message = notice.previewStatus == .incomplete
                        ? "已保存可用分段为不完整录像。"
                        : "已保存通过检查的录像分段。"
                    presentBanner(message, autoDismiss: false)
                case .discard:
                    try await coordinator.sessionManager.discardRecovery(sessionID: notice.id)
                    presentBanner("已关闭这条恢复提示，原文件仍保留在本机。")
                }
                recoveryNotices.removeAll { $0.id == notice.id }
            } catch {
                recoveryActionError = "处理未完成。请查看最新的分段状态后重试。"
            }
        }
    }

    func shutdown() {
        snapshotResetTask?.cancel()
        networkMonitor?.cancel()
        networkMonitor = nil
        if let batteryToken {
            NotificationCenter.default.removeObserver(batteryToken)
        }
        if let batteryStateToken {
            NotificationCenter.default.removeObserver(batteryStateToken)
        }
        if let thermalToken {
            NotificationCenter.default.removeObserver(thermalToken)
        }
        batteryToken = nil
        batteryStateToken = nil
        thermalToken = nil
        coordinator.captureEngine.shutdown()
    }

    func requestExit(or dismiss: () -> Void) {
        if state.isActiveCapture || awaitingSave || isHandlingRecovery {
            presentBanner("请先结束当前录像，等待本地保存完成后再离开。")
            return
        }
        dismiss()
    }

    func retryPreparation() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.scoreViewModel.abandonRecordingSession()
            await self.coordinator.abandonActiveSession()
            self.refreshRecordingRecovery()
            self.recoveryMachine.resetForNewSession()
            self.activeAutoStopReason = nil
            self.autoStopTriggeredInSession = false
            self.hasWarnedThermalSeriousInSession = false
            self.lastCheckedStorageSecond = -1
            self.showOpenSettingsAction = false
            self.lastAnnouncedDegradationNotice = nil
            self.bannerMessage = nil
            self.transition(to: .preparing)
            self.coordinator.retryPreparation()
            self.refreshFreeSpaceSummary()
            self.updateThermalSummary()
        }
    }

    func primaryAction() {
        guard !isHandlingRecovery else { return }
        switch state {
        case .ready, .saved:
            bannerMessage = nil
            showOpenSettingsAction = false
            awaitingSave = false
            recordingDeliveredSinceStart = false
            transition(to: .preparing)
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    if let context = self.captureContext, context.source == .arena {
                        guard let validateCaptureAccess = self.validateCaptureAccess else {
                            throw CaptureAccessError.unauthorized
                        }
                        _ = try await validateCaptureAccess(context, self.captureAccessToken)
                    }
                    let result = try await self.coordinator.startRecording(context: self.captureContext)
                    self.recoveryMachine.resetForNewSession()
                    self.activeAutoStopReason = nil
                    self.autoStopTriggeredInSession = false
                    self.hasWarnedThermalSeriousInSession = false
                    self.lastCheckedStorageSecond = 0
                    self.refreshFreeSpaceSummary(isRecording: true)
                    self.scoreViewModel.bindRecordingSession(sessionID: result.session.id)
                    if let context = self.captureContext {
                        self.onSessionStarted(result.session.id, context)
                    }
                    if let startBanner = result.preflight.startBannerMessage(audioStatus: self.audioStatus) {
                        self.presentBanner(
                            startBanner,
                            autoDismiss: !result.preflight.warnings.contains(.thermalPressure) && result.preflight.lowStorageBytes == nil
                        )
                    }
                    self.evaluateThermalProtection(for: self.thermalStateProvider())
                } catch let captureError as CaptureError {
                    self.scoreViewModel.abandonRecordingSession()
                    await self.coordinator.abandonActiveSession()
                    if captureError == .permissionDenied {
                        self.showOpenSettingsAction = true
                    }
                    self.refreshFreeSpaceSummary()
                    let detailedMessage: String
                    if captureError == .storageLow {
                        let freeBytes = self.coordinator.currentAvailableStorageBytes()
                        detailedMessage = "本地可用存储不足（当前约剩 \(CaptureStoragePolicy.formatStorage(freeBytes))），请至少保留 500MB 可用空间。"
                    } else {
                        detailedMessage = captureError.localizedDescription
                    }
                    self.fail(captureError, message: detailedMessage)
                } catch {
                    self.scoreViewModel.abandonRecordingSession()
                    await self.coordinator.abandonActiveSession()
                    self.fail(.unknown(error.localizedDescription), message: error.localizedDescription)
                }
            }
        case .recording, .paused:
            awaitingSave = true
            transition(to: .finishing)
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    try await self.coordinator.stopRecording()
                } catch {
                    self.fail(error.localizedDescription)
                }
            }
        case .failed, .interrupted:
            retryPreparation()
        default:
            break
        }
    }

    func pauseOrResume() {
        switch state {
        case .recording:
            transition(to: .preparing)
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    try await self.coordinator.pauseRecording()
                    self.scoreViewModel.pauseRecordingSession()
                } catch {
                    self.fail(error.localizedDescription)
                }
            }
        case .paused:
            let currentThermal = thermalStateProvider()
            if currentThermal == .critical {
                triggerProtectionSafeStop(
                    reason: .thermalCritical,
                    error: .thermalWarning,
                    message: "设备温度过高，正在安全停止并保存当前录像。"
                )
                return
            }
            let freeBytes = coordinator.currentAvailableStorageBytes()
            if storagePolicy.level(for: freeBytes, isRecording: true) == .critical {
                triggerProtectionSafeStop(
                    reason: .storageLow,
                    error: .storageLow,
                    message: "可用存储仅剩 \(CaptureStoragePolicy.formatStorage(freeBytes))，正在安全停止并保存当前录像。"
                )
                return
            }
            transition(to: .preparing)
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    try await self.coordinator.resumeRecording()
                    self.scoreViewModel.resumeRecordingSession()
                    self.evaluateThermalProtection(for: self.thermalStateProvider())
                } catch {
                    self.fail(error.localizedDescription)
                }
            }
        default:
            break
        }
    }

    func markHighlight() {
        guard state == .recording else {
            presentBanner("开始录像后才能添加精彩标记。")
            return
        }
        coordinator.captureEngine.addHighlightMarker()
        coordinator.recordManualHighlight(at: SessionTimelineTimestamp(seconds: TimeInterval(elapsedSeconds)))
        presentBanner("已添加精彩标记")
    }

    func toggleTracking() {
        guard aiTools.serviceState.isAvailable else {
            presentBanner("AI 追踪尚未接入；本地录像不受影响。")
            return
        }
        aiTools.trackingEnabled.toggle()
        syncPerceptionConfiguration()
    }

    func togglePlayerRecognition() {
        guard aiTools.serviceState.isAvailable else {
            presentBanner("球员识别尚未接入；本地录像不受影响。")
            return
        }
        aiTools.playerRecognitionEnabled.toggle()
        syncPerceptionConfiguration()
    }

    func toggleCourtCalibration() {
        guard featureFlags.isEnabled(.courtCalibration) else {
            presentBanner("球场校准尚未通过发布开关；本地录像不受影响。")
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            guard let frame = await self.coordinator.captureEngine.captureCalibrationFrame() else {
                self.presentBanner("当前画面尚未准备完成，无法冻结校准帧。")
                return
            }
            let existing = await self.coordinator.loadCalibration(cameraID: frame.cameraID)
            self.calibrationDraft = CourtCalibrationDraft(
                frame: frame,
                existingCalibration: existing
            )
        }
    }

    func showShuttleTrackingStatus() {
        presentBanner(aiTools.shuttleStatus + "；本地录像不受影响。")
    }

    func cancelCourtCalibration() {
        calibrationDraft = nil
    }

    func saveCourtCalibration(corners: [NormalizedPoint]) {
        guard corners.count == 4, let draft = calibrationDraft else { return }
        let now = Date()
        let calibration = CourtCalibration(
            id: draft.existingCalibration?.id ?? UUID(),
            cameraID: draft.frame.cameraID,
            courtProfileID: PerceptionCoordinator.defaultCourtProfileID,
            topLeft: corners[0],
            topRight: corners[1],
            bottomLeft: corners[3],
            bottomRight: corners[2],
            imageWidth: draft.frame.imageWidth,
            imageHeight: draft.frame.imageHeight,
            createdAt: draft.existingCalibration?.createdAt ?? now,
            updatedAt: now
        )
        guard calibration.isValid else {
            presentBanner("四个角点无法形成有效球场区域，请重新调整。")
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                _ = try await self.coordinator.saveCalibration(calibration)
                self.aiTools.courtCalibrationEnabled = true
                self.recomputePreCaptureChecklist()
                self.calibrationDraft = nil
                self.presentBanner("球场校准已保存到当前镜头。")
            } catch {
                self.presentBanner(error.localizedDescription)
            }
        }
    }

    func captureSnapshot() {
        guard state == .ready || state == .recording || state == .paused else {
            presentBanner("相机尚未就绪，无法拍摄快照。")
            return
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            if let url = await self.coordinator.captureEngine.captureSnapshot() {
                self.presentBanner("快照已保存到本地：\(url.lastPathComponent)")
            } else {
                self.presentBanner("快照保存失败，请重试。")
            }
        }
    }

    func openSystemSettings() {
        coordinator.permissionService.openSystemSettings()
    }

    func attachPreviewLayer(_ layer: AVCaptureVideoPreviewLayer?) {
        coordinator.captureEngine.attachPreviewLayer(layer)
    }

    func selectSlot(_ slot: CameraSlot) {
        guard !state.isActiveCapture else {
            presentBanner("录制中不切换镜头，避免文件损坏。")
            return
        }
        coordinator.captureEngine.selectCameraSlot(slot)
    }

    func setZoomFactor(_ value: CGFloat) {
        guard state == .ready || state == .recording || state == .paused || state == .saved else {
            return
        }
        coordinator.captureEngine.setZoomFactor(value)
    }

    func setExposureLocked(_ locked: Bool) {
        guard canAdjustCameraParameters else { return }
        coordinator.captureEngine.setExposureLocked(locked)
    }

    func setWhiteBalanceLocked(_ locked: Bool) {
        guard canAdjustCameraParameters else { return }
        coordinator.captureEngine.setWhiteBalanceLocked(locked)
    }

    func toggleFramingGuideVisible() {
        setFramingGuideVisible(!framingGuidePreferences.isGuideVisible)
    }

    func setFramingGuideVisible(_ visible: Bool) {
        guard framingGuidePreferences.isGuideVisible != visible else { return }
        framingGuidePreferences.isGuideVisible = visible
        persistFramingGuidePreferences()
    }

    func setFramingCourtLineMode(_ mode: CaptureCourtLineMode) {
        guard framingGuidePreferences.courtLineMode != mode else { return }
        framingGuidePreferences.courtLineMode = mode
        persistFramingGuidePreferences()
    }

    func setFramingMountPerspective(_ perspective: CaptureCameraMountPerspective) {
        guard framingGuidePreferences.mountPerspective != perspective else { return }
        framingGuidePreferences.mountPerspective = perspective
        persistFramingGuidePreferences()
    }

    func setFramingShowsSafeZone(_ showsSafeZone: Bool) {
        guard framingGuidePreferences.showsSafeZone != showsSafeZone else { return }
        framingGuidePreferences.showsSafeZone = showsSafeZone
        persistFramingGuidePreferences()
    }

    func setFramingMountMode(_ mode: CaptureCameraMountMode) {
        guard framingGuidePreferences.mountMode != mode else { return }
        framingGuidePreferences.mountMode = mode
        persistFramingGuidePreferences()
    }

    func setPileCameraHeight(_ height: Double) {
        let normalized = CapturePileCameraScale.normalizedHeight(height)
        guard framingGuidePreferences.pileHeightMeters != normalized else { return }
        framingGuidePreferences.pileHeightMeters = normalized
        persistFramingGuidePreferences()
    }

    func setPileCameraPitch(_ pitch: Int) {
        let normalized = CapturePileCameraScale.normalizedPitch(pitch)
        guard framingGuidePreferences.pilePitchDegrees != normalized else { return }
        framingGuidePreferences.pilePitchDegrees = normalized
        persistFramingGuidePreferences()
    }

    func setPileVenueName(_ name: String) {
        guard framingGuidePreferences.selectedPileVenueName != name else { return }
        framingGuidePreferences.selectedPileVenueName = name
        persistFramingGuidePreferences()
    }

    func loadPileCalibration(for venueName: String) {
        guard let calibration = pileCameraCalibrationStore.calibration(for: venueName) else {
            setPileVenueName(venueName)
            return
        }
        framingGuidePreferences.selectedPileVenueName = calibration.venueName
        framingGuidePreferences.pileHeightMeters = calibration.heightMeters
        framingGuidePreferences.pilePitchDegrees = calibration.pitchDegrees
        persistFramingGuidePreferences()
    }

    func savePileCalibration() {
        let calibration = CapturePileCameraCalibration(
            venueName: framingGuidePreferences.selectedPileVenueName,
            heightMeters: framingGuidePreferences.pileHeightMeters,
            pitchDegrees: framingGuidePreferences.pilePitchDegrees
        )
        guard pileCameraCalibrationStore.save(calibration) else { return }
        savedPileVenueNames = pileCameraCalibrationStore.savedVenueNames
    }

    func togglePreCaptureChecklistExpanded() {
        framingGuidePreferences.isChecklistExpanded.toggle()
        persistFramingGuidePreferences()
    }

    private func persistFramingGuidePreferences() {
        framingGuidePreferencesStore.save(framingGuidePreferences)
        recomputePreCaptureChecklist()
    }

    func recomputePreCaptureChecklist() {
        preCaptureChecklistState = checklistEvaluator.evaluate(
            CapturePreCaptureChecklistInput(
                isLandscapeCapture: isLandscapeCapture,
                batteryPercentage: batteryPercentage,
                isBatteryCharging: isBatteryCharging,
                availableStorageBytes: availableStorageBytes,
                thermalState: thermalState,
                hasManualCourtCalibration: aiTools.courtCalibrationEnabled,
                isGuideVisible: framingGuidePreferences.isGuideVisible,
                courtLineMode: framingGuidePreferences.courtLineMode,
                mountPerspective: framingGuidePreferences.mountPerspective
            )
        )
    }

    static func systemBatterySnapshot() -> (percentage: Int?, isCharging: Bool) {
        let level = UIDevice.current.batteryLevel
        let percentage: Int? = level < 0 ? nil : min(max(Int((level * 100).rounded()), 0), 100)
        let state = UIDevice.current.batteryState
        let isCharging = state == .charging || state == .full
        return (percentage, isCharging)
    }

    func playbackRecording() -> Recording? {
        if let latestRecording {
            return latestRecording
        }
        return store?.recordings.first(where: { $0.localURL != nil })
    }

    func requestPlaybackRecording() -> Recording? {
        guard let recording = playbackRecording() else {
            presentBanner("暂无可回放的本地录像，请先完成一次录像。")
            return nil
        }
        return recording
    }

    func statusLabelText() -> String {
        switch state {
        case .idle:
            return "IDLE"
        case .requestingPermission:
            return "PERMISSION"
        case .preparing:
            return "PREPARING"
        case .ready:
            return "READY"
        case .recording:
            return "REC"
        case .paused:
            return "PAUSED"
        case .finishing:
            return "SAVING"
        case .saved:
            return "SAVED"
        case .interrupted:
            return "INTERRUPTED"
        case .failed:
            return "FAILED"
        }
    }

    func statusTint() -> Color {
        switch state {
        case .recording:
            return Brand.danger
        case .paused:
            return Brand.amber
        case .saved, .ready:
            return Brand.lime
        case .failed, .interrupted:
            return Brand.danger
        default:
            return Color.white.opacity(0.88)
        }
    }

    func formatAndFPSLabel() -> String {
        Self.formatAndFPSLabel(profile: activeVideoProfile, formatSummary: formatSummary)
    }

    static func formatAndFPSLabel(
        profile: CaptureVideoProfileMetadata?,
        formatSummary: String
    ) -> String {
        if let profile {
            return profile.compactPillLabel
        }
        let parts = formatSummary.components(separatedBy: "·").map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        guard let resolution = parts.first, resolution.contains("x") else { return formatSummary }
        let fps = parts.dropFirst().first ?? "60 FPS"
        let height = resolution.split(separator: "x").last.map(String.init) ?? "1080"
        return "\(height)P / \(fps.replacingOccurrences(of: " ", with: ""))"
    }

    private func syncPerceptionConfiguration() {
        coordinator.captureEngine.recorder.setAnalysisFeatures(
            court: aiTools.courtCalibrationEnabled,
            player: aiTools.trackingEnabled,
            shuttle: false,
            pose: aiTools.playerRecognitionEnabled
        )
    }

    private func refreshCalibration(cameraID: String) async {
        let calibration = await coordinator.loadCalibration(cameraID: cameraID)
        guard activeSlotID == cameraID else { return }
        aiTools.courtCalibrationEnabled = calibration != nil
        syncPerceptionConfiguration()
        recomputePreCaptureChecklist()
    }

    private func bindRecorder() {
        let recorder = coordinator.captureEngine.recorder

        recorder.$state
            .receive(on: RunLoop.main)
            .sink { [weak self] recorderState in
                self?.handleRecorderState(recorderState)
            }
            .store(in: &cancellables)

        recorder.$elapsedSeconds
            .receive(on: RunLoop.main)
            .sink { [weak self] seconds in
                guard let self else { return }
                self.elapsedSeconds = seconds
                if self.state == .recording,
                   self.storagePolicy.shouldSampleStorage(elapsedSeconds: seconds),
                   seconds != self.lastCheckedStorageSecond {
                    self.lastCheckedStorageSecond = seconds
                    guard self.storageSampleTask == nil else { return }
                    self.storageSampleTask = Task { [weak self, coordinator = self.coordinator] in
                        let bytes = await coordinator.sampleStorage()
                        guard let self, !Task.isCancelled else { return }
                        self.storageSampleTask = nil
                        guard self.state == .recording else { return }
                        self.applyStorageSample(bytes)
                    }
                }
            }
            .store(in: &cancellables)

        recorder.$availableSlots
            .receive(on: RunLoop.main)
            .sink { [weak self] slots in
                self?.availableSlots = slots
                self?.deviceCountSummary = "\(slots.count) 镜头"
            }
            .store(in: &cancellables)

        recorder.$activeSlotID
            .receive(on: RunLoop.main)
            .sink { [weak self] value in
                self?.activeSlotID = value
                guard let value else { return }
                Task { @MainActor [weak self] in
                    await self?.refreshCalibration(cameraID: value)
                }
            }
            .store(in: &cancellables)

        recorder.$zoomFactor
            .receive(on: RunLoop.main)
            .assign(to: &$zoomFactor)

        recorder.$minimumZoomFactor
            .receive(on: RunLoop.main)
            .assign(to: &$minimumZoomFactor)

        recorder.$maximumZoomFactor
            .receive(on: RunLoop.main)
            .assign(to: &$maximumZoomFactor)

        recorder.$activeFormatLabel
            .receive(on: RunLoop.main)
            .sink { [weak self] label in
                self?.formatSummary = label == "--" ? "准备中" : label
            }
            .store(in: &cancellables)

        recorder.$audioStatus
            .receive(on: RunLoop.main)
            .sink { [weak self] status in
                guard let self else { return }
                self.audioStatus = status
                self.announceDegradationNoticeIfNeeded()
            }
            .store(in: &cancellables)

        recorder.$activeVideoProfile
            .receive(on: RunLoop.main)
            .assign(to: &$activeVideoProfile)

        recorder.$videoFormatFallbackReason
            .receive(on: RunLoop.main)
            .sink { [weak self] reason in
                guard let self else { return }
                self.videoFormatFallbackReason = reason
                self.announceDegradationNoticeIfNeeded()
            }
            .store(in: &cancellables)

        recorder.$captureOrientationLabel
            .receive(on: RunLoop.main)
            .assign(to: &$orientationSummary)

        recorder.$isLandscapeCapture
            .receive(on: RunLoop.main)
            .sink { [weak self] isLandscape in
                guard let self else { return }
                self.isLandscapeCapture = isLandscape
                self.recomputePreCaptureChecklist()
            }
            .store(in: &cancellables)

        recorder.$exposureLocked
            .receive(on: RunLoop.main)
            .assign(to: &$exposureLocked)

        recorder.$whiteBalanceLocked
            .receive(on: RunLoop.main)
            .assign(to: &$whiteBalanceLocked)

        recorder.$controlRotationDegrees
            .receive(on: RunLoop.main)
            .assign(to: &$controlRotationDegrees)

        recorder.$previewOverlayOrientation
            .receive(on: RunLoop.main)
            .assign(to: &$previewOverlayOrientation)

        coordinator.captureEngine.$interruptionMessage
            .receive(on: RunLoop.main)
            .sink { [weak self] message in
                guard let message else { return }
                self?.presentBanner(message)
            }
            .store(in: &cancellables)

        let overlayStore = coordinator.captureEngine.perceptionCoordinator.overlayStore
        overlayStore.$overlay
            .receive(on: RunLoop.main)
            .sink { [weak self] overlay in
                self?.perceptionOverlay = overlay
            }
            .store(in: &cancellables)

        overlayStore.$metrics
            .receive(on: RunLoop.main)
            .sink { [weak self] metrics in
                self?.inferenceMetrics = metrics
            }
            .store(in: &cancellables)

        overlayStore.$status
            .receive(on: RunLoop.main)
            .sink { [weak self] status in
                self?.aiStatusSummary = status.displayText
            }
            .store(in: &cancellables)
    }

    private func handleRecorderState(_ recorderState: CaptureDeviceState) {
        switch recorderState {
        case .idle:
            if state == .idle {
                transition(to: .preparing)
            }
        case .requestingPermission:
            if state != .finishing { transition(to: .requestingPermission) }
        case .configuring, .starting, .resuming, .pausing:
            if state != .finishing && state != .interrupted {
                transition(to: .preparing)
            }
        case .ready:
            if awaitingSave || state == .interrupted {
                return
            }
            if case .saved = state {
                return
            }
            recoveryMachine.noteCameraReady()
            transition(to: .ready)
            announceDegradationNoticeIfNeeded()
            evaluateThermalProtection(for: thermalStateProvider())
        case .recording:
            if state != .interrupted { transition(to: .recording) }
        case .paused:
            if state != .interrupted { transition(to: .paused) }
        case .finalizing:
            if state != .interrupted { transition(to: .finishing) }
        case .denied(let message):
            showOpenSettingsAction = true
            transition(to: .failed(.permissionDenied))
            presentBanner(message)
        case .failed(let message):
            fail(message)
        }
        refreshDerivedSummaries()
    }

    private func handleRecordingFinished(_ url: URL) async {
        let wasInterrupted = state == .interrupted
        let stopReason = activeAutoStopReason
        let duration = elapsedSeconds
        let progressLabel = CaptureStatusBannerBuilder.progressCheckpointLabel(
            elapsedSeconds: duration,
            gameTitle: scoreViewModel.presentation.gameTitle,
            hasActiveScore: scoreViewModel.hasActiveMatchProgress
        )
        let motionReport = coordinator.captureEngine.recorder.lastMotionReport
        let liveMarkers = coordinator.captureEngine.recorder.liveMarkers
        let finalizedScore = scoreViewModel.finalizeRecordingSession()

        do {
            let result = try await coordinator.saveFinishedRecording(
                at: url,
                durationSeconds: duration,
                courtName: captureContext?.courtId == nil ? "Kwils Record" : "Arena Court",
                motionReport: motionReport,
                liveMarkers: liveMarkers,
                audioStatus: audioStatus,
                scoreEvents: finalizedScore.events,
                scoreline: finalizedScore.scoreline
            )
            awaitingSave = false
            autoStopTriggeredInSession = false
            activeAutoStopReason = nil
            latestRecording = result.recording
            if let captureContext {
                onSessionSaved(CaptureSessionReference(
                    recordingSessionId: result.session.id,
                    recordingId: result.recording.id,
                    context: captureContext
                ))
            }
            transition(to: wasInterrupted ? .interrupted : .saved)
            refreshFreeSpaceSummary(isRecording: false)
            if wasInterrupted || stopReason != nil {
                let savedNotice = CaptureStatusBannerBuilder.autoStoppedSavedMessage(
                    reason: stopReason ?? .interruption,
                    progressLabel: progressLabel,
                    isSilent: result.session.isSilentRecording,
                    analysisPersistenceMessage: coordinator.analysisPersistenceMessage
                )
                presentBanner(savedNotice, autoDismiss: false)
                let postSaveDecision = recoveryMachine.handleAutoStopSaveCompleted(
                    thermalState: thermalStateProvider(),
                    availableStorageBytes: coordinator.currentAvailableStorageBytes()
                )
                executeRecoveryDecision(postSaveDecision, preserveExistingBanner: true)
            } else {
                presentBanner(CaptureStatusBannerBuilder.savedMessage(
                    wasInterrupted: false,
                    isSilent: result.session.isSilentRecording,
                    analysisPersistenceMessage: coordinator.analysisPersistenceMessage
                ))
                evaluateThermalProtection(for: thermalStateProvider())
            }
        } catch {
            awaitingSave = false
            autoStopTriggeredInSession = false
            activeAutoStopReason = nil
            recoveryMachine.handleAutoStopSaveFailed()
            await coordinator.abandonActiveSession()
            refreshRecordingRecovery()
            fail(error.localizedDescription)
        }
    }

    private func fail(_ message: String) {
        fail(.unknown(message), message: message)
    }

    private func fail(_ error: CaptureError, message: String) {
        awaitingSave = false
        autoStopTriggeredInSession = false
        transition(to: .failed(error))
        presentBanner(message, autoDismiss: false)
    }

    func checkStorageProtectionDuringRecording() {
        applyStorageSample(coordinator.currentAvailableStorageBytes())
    }

    private func applyStorageSample(_ freeBytes: Int64?) {
        availableStorageBytes = freeBytes
        let isRecording = state.isActiveCapture || coordinator.captureEngine.recorder.isCaptureActive
        freeSpaceSummary = storageSummary(isRecording: isRecording)
        guard isRecording else {
            storageLevel = storagePolicy.level(for: freeBytes, isRecording: false)
            recomputePreCaptureChecklist()
            return
        }
        let evaluation = storagePolicy.evaluateInRecording(
            availableBytes: freeBytes,
            previousLevel: storageLevel == .critical && !autoStopTriggeredInSession ? .unknown : storageLevel
        )
        storageLevel = evaluation.level
        switch evaluation.action {
        case .none:
            break
        case .warn(_, let message):
            presentBanner(message, autoDismiss: false)
        case .safeStop(_, let message):
            triggerProtectionSafeStop(reason: .storageLow, error: .storageLow, message: message)
        }
    }

    func evaluateThermalProtection(for newThermalState: CaptureThermalState) {
        thermalState = newThermalState
        thermalSummary = newThermalState.displayLabel
        recomputePreCaptureChecklist()
        let recorder = coordinator.captureEngine.recorder
        let isCaptureActive = state.isActiveCapture || recorder.isCaptureActive
        let currentFPS = recorder.activeVideoProfile?.actualFPS ?? CaptureVideoTargetProfile.badmintonDefault1080p60.preferredFPS
        let preferredFPS = recorder.activeVideoProfile?.targetFPS ?? CaptureVideoTargetProfile.badmintonDefault1080p60.preferredFPS

        let action = thermalPolicy.evaluate(
            thermalState: newThermalState,
            isCaptureActive: isCaptureActive,
            currentActualFPS: currentFPS,
            preferredFPS: preferredFPS,
            isThermalDegraded: recorder.isThermalFrameRateThrottled,
            hasWarnedSeriousInSession: hasWarnedThermalSeriousInSession
        )

        switch action {
        case .none:
            break
        case .safeStop(let message):
            triggerProtectionSafeStop(reason: .thermalCritical, error: .thermalWarning, message: message)
        case .degradeFrameRate(let targetFPS, let message):
            guard !isThermalStepDownInFlight else { return }
            isThermalStepDownInFlight = true
            recorder.applyThermalFrameRateLimit(targetFPS) { [weak self] applied in
                guard let self else { return }
                self.isThermalStepDownInFlight = false
                if applied {
                    self.hasWarnedThermalSeriousInSession = true
                    self.presentBanner(message, autoDismiss: !isCaptureActive)
                } else if isCaptureActive, !self.hasWarnedThermalSeriousInSession {
                    self.hasWarnedThermalSeriousInSession = true
                    self.presentBanner("设备温度偏高，当前镜头格式无法在录中降帧，请注意散热。", autoDismiss: false)
                }
            }
        case .notifySeriousWithoutFPSChange(let message):
            hasWarnedThermalSeriousInSession = true
            presentBanner(message, autoDismiss: false)
        case .restoreFrameRate(_, let message):
            recorder.restoreThermalFrameRateIfNeeded { [weak self] restored in
                guard let self, restored else { return }
                self.presentBanner(message)
            }
        }
    }

    private func handleHardwareAutoStop(_ reason: CaptureAutoStopReason) {
        guard !autoStopTriggeredInSession else { return }
        autoStopTriggeredInSession = true
        activeAutoStopReason = reason
        recoveryMachine.noteProtectionAutoStop(reason)
        if state.isActiveCapture {
            transition(to: .interrupted)
            awaitingSave = true
        }
        let message: String
        switch reason {
        case .storageFull:
            message = "存储空间已满，正在安全保存已完成录像。"
        case .storageLow:
            message = "可用存储不足，正在安全保存当前录像。"
        case .thermalCritical:
            message = "设备温度过高，正在安全保存当前录像。"
        case .mediaServicesReset:
            message = CaptureInterruptionReason.mediaServicesReset.userMessage
        case .interruption:
            message = CaptureInterruptionReason.unknown.userMessage
        }
        presentBanner(message, autoDismiss: false)
        Task { @MainActor [weak self] in
            await self?.coordinator.noteInterruption()
        }
    }

    private func triggerProtectionSafeStop(
        reason: CaptureAutoStopReason,
        error: CaptureError,
        message: String
    ) {
        guard !autoStopTriggeredInSession else { return }
        guard state.isActiveCapture || coordinator.captureEngine.recorder.isCaptureActive else { return }
        autoStopTriggeredInSession = true
        activeAutoStopReason = reason
        recoveryMachine.noteProtectionAutoStop(reason)
        safelyEndInterruptedCapture(error: error, stopReason: reason, message: message)
    }

    func handleInterruption(_ event: CaptureInterruptionEvent) {
        let recorderActive = coordinator.captureEngine.recorder.isCaptureActive
        switch event {
        case .interrupted(_, let reason, _):
            let decision = recoveryMachine.handleInterruptionBegan(
                reason: reason,
                isCaptureActive: recorderActive,
                currentState: state
            )
            executeRecoveryDecision(decision, preserveExistingBanner: false)
        case .enteredBackground:
            let decision = recoveryMachine.handleInterruptionBegan(
                reason: .backgrounded,
                isCaptureActive: recorderActive,
                currentState: state
            )
            executeRecoveryDecision(decision, preserveExistingBanner: false)
        case .runtimeError(let message):
            let decision = recoveryMachine.handleRuntimeError(
                message: message,
                isMediaServicesReset: false,
                isCaptureActive: recorderActive,
                currentState: state
            )
            executeRecoveryDecision(decision, preserveExistingBanner: false)
        case .mediaServicesReset:
            let decision = recoveryMachine.handleRuntimeError(
                message: "",
                isMediaServicesReset: true,
                isCaptureActive: recorderActive,
                currentState: state
            )
            executeRecoveryDecision(decision, preserveExistingBanner: false)
        case .interruptionEnded:
            refreshFreeSpaceSummary(isRecording: false)
            let currentThermal = thermalStateProvider()
            thermalState = currentThermal
            thermalSummary = currentThermal.displayLabel
            let decision = recoveryMachine.handleRecoverySignal(
                isForegroundReturn: false,
                currentState: state,
                awaitingSave: awaitingSave,
                thermalState: currentThermal,
                availableStorageBytes: coordinator.currentAvailableStorageBytes()
            )
            executeRecoveryDecision(decision, preserveExistingBanner: false)
        case .enteredForeground:
            refreshRecordingRecovery()
            refreshFreeSpaceSummary(isRecording: false)
            let currentThermal = thermalStateProvider()
            thermalState = currentThermal
            thermalSummary = currentThermal.displayLabel
            let decision = recoveryMachine.handleRecoverySignal(
                isForegroundReturn: true,
                currentState: state,
                awaitingSave: awaitingSave,
                thermalState: currentThermal,
                availableStorageBytes: coordinator.currentAvailableStorageBytes()
            )
            executeRecoveryDecision(decision, preserveExistingBanner: false)
        }
    }

    private func executeRecoveryDecision(
        _ decision: CaptureRecoveryDecision,
        preserveExistingBanner: Bool
    ) {
        switch decision {
        case .ignore, .deferRecoveryUntilSaveCompletes:
            break
        case .updateBannerOnly(let message):
            if !preserveExistingBanner {
                presentBanner(message, autoDismiss: false)
            }
        case .endActiveCapture(let error, let stopReason, let message):
            guard !autoStopTriggeredInSession else { return }
            autoStopTriggeredInSession = true
            activeAutoStopReason = stopReason
            safelyEndInterruptedCapture(error: error, stopReason: stopReason, message: message)
        case .restartPreviewSession(let notice):
            if !preserveExistingBanner, let notice {
                presentBanner(notice)
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.coordinator.captureEngine.activatePreview()
                let healthy = await self.coordinator.captureEngine.recorder.isSessionHealthy()
                if healthy, self.coordinator.captureEngine.recorder.state == .ready, !self.awaitingSave {
                    self.recoveryMachine.noteCameraReady()
                    if self.state == .interrupted {
                        self.transition(to: .ready)
                    }
                    self.evaluateThermalProtection(for: self.thermalStateProvider())
                } else if !self.awaitingSave, self.state == .interrupted {
                    self.transition(to: .preparing)
                    self.coordinator.retryPreparation()
                }
            }
        case .reconfigureCamera(let notice):
            if !preserveExistingBanner, let notice {
                presentBanner(notice)
            }
            if !awaitingSave {
                transition(to: .preparing)
                coordinator.retryPreparation()
            }
        case .showUnrecoverableFailure(let error, let message):
            fail(error, message: message)
        }
    }

    private func safelyEndInterruptedCapture(
        error: CaptureError,
        stopReason: CaptureAutoStopReason,
        message: String
    ) {
        guard state.isActiveCapture || coordinator.captureEngine.recorder.isCaptureActive else {
            presentBanner(message)
            return
        }
        activeAutoStopReason = stopReason
        transition(to: .interrupted)
        awaitingSave = true
        presentBanner(message, autoDismiss: false)
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.coordinator.noteInterruption()
            do {
                try await self.finishInterruptedRecorder(error: error)
            } catch {
                self.awaitingSave = false
                self.autoStopTriggeredInSession = false
                self.recoveryMachine.handleAutoStopSaveFailed()
                await self.coordinator.abandonActiveSession()
                self.refreshRecordingRecovery()
                self.transition(to: .failed(.unknown(error.localizedDescription)))
            }
        }
    }

    private func finishInterruptedRecorder(error: CaptureError) async throws {
        for _ in 0..<30 {
            switch Self.interruptedRecorderAction(
                for: coordinator.captureEngine.recorder.state,
                recordingDelivered: recordingDeliveredSinceStart
            ) {
            case .stop:
                try await coordinator.stopRecording()
                return
            case .awaitSave:
                // The recorder is merging, or already delivered the file;
                // `handleRecordingFinished` completes the save.
                return
            case .wait:
                try await Task.sleep(nanoseconds: 100_000_000)
            case .fail:
                await coordinator.abandonActiveSession()
                refreshRecordingRecovery()
                awaitingSave = false
                transition(to: .failed(error))
                return
            }
        }
        awaitingSave = false
        transition(to: .failed(error))
    }

    enum InterruptedRecorderAction: Equatable {
        case stop
        case awaitSave
        case wait
        case fail
    }

    /// The OS may end the movie output before Record reacts to an interruption,
    /// so a recorder that is finalizing or already back to ready with a
    /// delivered file means "save in progress", not failure.
    static func interruptedRecorderAction(
        for recorderState: CaptureDeviceState,
        recordingDelivered: Bool
    ) -> InterruptedRecorderAction {
        switch recorderState {
        case .recording, .paused:
            .stop
        case .finalizing:
            .awaitSave
        case .ready where recordingDelivered:
            .awaitSave
        case .starting, .pausing, .resuming:
            .wait
        default:
            .fail
        }
    }

    private func transition(to next: CaptureState) {
        if next != .recording {
            storageSampleTask?.cancel()
            storageSampleTask = nil
        }
        do {
            var machine = CaptureStateMachine(state: state)
            try machine.transition(to: next)
            state = machine.state
        } catch {
            state = .failed(.unknown("录像状态异常，请重新准备相机。"))
        }
    }

    private func announceDegradationNoticeIfNeeded() {
        guard state == .ready else { return }
        let notice = CaptureStatusBannerBuilder.readyNotice(
            audioStatus: audioStatus,
            videoFallbackReason: videoFormatFallbackReason
        )
        guard let notice else {
            lastAnnouncedDegradationNotice = nil
            return
        }
        guard notice != lastAnnouncedDegradationNotice else { return }
        lastAnnouncedDegradationNotice = notice
        if bannerMessage == nil {
            presentBanner(notice)
        }
    }

    private func presentBanner(_ message: String, autoDismiss: Bool = true) {
        bannerMessage = message
        snapshotResetTask?.cancel()
        guard autoDismiss else { return }
        snapshotResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled else { return }
            self?.bannerMessage = nil
        }
    }

    private func startSystemObservers() {
        startNetworkMonitoring()
        UIDevice.current.isBatteryMonitoringEnabled = true
        updateBatterySummary()
        batteryToken = NotificationCenter.default.addObserver(
            forName: UIDevice.batteryLevelDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateBatterySummary()
            }
        }
        batteryStateToken = NotificationCenter.default.addObserver(
            forName: UIDevice.batteryStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateBatterySummary()
            }
        }
        updateThermalSummary()
        thermalToken = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: ProcessInfo.processInfo,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.updateThermalSummary() }
        }
    }

    private func startNetworkMonitoring() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor [weak self] in
                self?.networkSummary = Self.networkLabel(for: path)
            }
        }
        monitor.start(queue: networkQueue)
        networkMonitor = monitor
    }

    private static func networkLabel(for path: NWPath) -> String {
        if path.status != .satisfied { return "离线" }
        if path.usesInterfaceType(.wifi) { return "Wi-Fi" }
        if path.usesInterfaceType(.cellular) { return "蜂窝" }
        if path.usesInterfaceType(.wiredEthernet) { return "有线" }
        return "在线"
    }

    private func updateBatterySummary() {
        let snapshot = batterySnapshotProvider()
        batteryPercentage = snapshot.percentage
        isBatteryCharging = snapshot.isCharging
        if let percentage = snapshot.percentage {
            batterySummary = snapshot.isCharging ? "电量 \(percentage)% · 充电中" : "电量 \(percentage)%"
        } else {
            batterySummary = "电量 --"
        }
        recomputePreCaptureChecklist()
    }

    private func updateThermalSummary() {
        evaluateThermalProtection(for: thermalStateProvider())
    }

    private func storageSummary(isRecording: Bool) -> String {
        storagePolicy.summary(
            availableBytes: availableStorageBytes,
            bitsPerSecond: coordinator.captureEngine.recorder.storageBitRate(isRecording: isRecording),
            isRecording: isRecording
        )
    }

    private func refreshFreeSpaceSummary(isRecording: Bool? = nil) {
        let freeBytes = coordinator.currentAvailableStorageBytes()
        availableStorageBytes = freeBytes
        let activeCapture = isRecording ?? (state.isActiveCapture || coordinator.captureEngine.recorder.isCaptureActive)
        storageLevel = storagePolicy.level(for: freeBytes, isRecording: activeCapture)
        freeSpaceSummary = storageSummary(isRecording: activeCapture)
        recomputePreCaptureChecklist()
    }

    private func refreshDerivedSummaries() {
        refreshFreeSpaceSummary()
        deviceCountSummary = "\(availableSlots.count) 镜头"
    }
}

struct RecordView: View {
    @Environment(AppStore.self) private var store
    @Environment(MediaStore.self) private var media
    @StateObject private var viewModel: RecordViewModel

    let onExit: () -> Void
    let openReplay: (Recording.ID) -> Void
    let captureContext: CaptureContext?

    @State private var playbackRecording: Recording?
    @State private var showSettings = false
    @State private var showRecordingRecovery = false

    init(
        onExit: @escaping () -> Void,
        openReplay: @escaping (Recording.ID) -> Void,
        featureFlags: FeatureFlagConfiguration = .releaseDefault,
        captureContext: CaptureContext? = nil,
        captureAccessToken: CaptureAccessToken? = nil,
        validateCaptureAccess: CaptureAccessValidator? = nil,
        onSessionStarted: @escaping (UUID, CaptureContext) -> Void = { _, _ in },
        onSessionSaved: @escaping (CaptureSessionReference) -> Void = { _ in }
    ) {
        self.onExit = onExit
        self.openReplay = openReplay
        self.captureContext = captureContext
        _viewModel = StateObject(wrappedValue: RecordViewModel(
            featureFlags: featureFlags,
            captureContext: captureContext,
            captureAccessToken: captureAccessToken,
            validateCaptureAccess: validateCaptureAccess,
            onSessionStarted: onSessionStarted,
            onSessionSaved: onSessionSaved
        ))
    }

    var body: some View {
        recordSurface
            .statusBarHidden(true)
            .sheet(item: $playbackRecording) { recording in
                PlaybackSheet(recording: recording)
            }
            .sheet(isPresented: $showSettings) {
                settingsSheet
            }
            .sheet(item: $viewModel.calibrationDraft) { draft in
                CourtCalibrationEditorView(
                    draft: draft,
                    onCancel: viewModel.cancelCourtCalibration,
                    onSave: viewModel.saveCourtCalibration
                )
            }
            .sheet(isPresented: $showRecordingRecovery) {
                RecordingRecoverySheet(viewModel: viewModel)
            }
            .onAppear {
                viewModel.configureIfNeeded(store: store, media: media)
                viewModel.refreshRecordingRecovery()
            }
            .onDisappear {
                viewModel.shutdown()
            }
    }

    private var recordSurface: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(
                session: viewModel.previewSession,
                onPreviewLayerReady: viewModel.attachPreviewLayer
            )
            .ignoresSafeArea()

            overlayGradient
            RecordOverlayInterface(
                aiTools: viewModel.aiTools,
                overlay: viewModel.perceptionOverlay,
                overlayOrientation: viewModel.previewOverlayOrientation,
                showsFramingGuide: viewModel.shouldShowFramingGuideOverlay,
                framingPreferences: viewModel.framingGuidePreferences,
                controlRotationDegrees: viewModel.controlRotationDegrees,
                isLandscapeCapture: viewModel.isLandscapeCapture
            )
            RecordMainLayout(
                viewModel: viewModel,
                onExit: { viewModel.requestExit(or: onExit) },
                onSettings: { showSettings = true },
                onPlayback: openLatestPlayback,
                onOpenReplay: openSavedReplay,
                onReviewRecovery: { showRecordingRecovery = true }
            )
            RecordFailureOverlay(viewModel: viewModel)
            if let captureContext, captureContext.source == .arena {
                VStack {
                    Text("Arena · \(captureContext.devicePreference.rawValue)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.55), in: Capsule())
                        .accessibilityIdentifier("kwils.capture.arena.context")
                    Spacer()
                }
                .padding(.top, 72)
            }
        }
    }

    private var settingsSheet: some View {
        RecordSettingsSheet(
            stateLabel: viewModel.statusLabelText(),
            formatLabel: viewModel.formatAndFPSLabel(),
            videoFallbackLabel: viewModel.videoFallbackSettingsSummary,
            audioLabel: viewModel.audioSettingsSummary,
            scoreLabel: viewModel.scoreSettingsSummary,
            orientationLabel: viewModel.orientationSummary,
            networkLabel: viewModel.networkSummary,
            batteryLabel: viewModel.batterySummary,
            storageLabel: viewModel.freeSpaceSummary,
            thermalLabel: viewModel.thermalSummary,
            framingPreferences: viewModel.framingGuidePreferences,
            checklistState: viewModel.preCaptureChecklistState,
            exposureLocked: viewModel.exposureLocked,
            whiteBalanceLocked: viewModel.whiteBalanceLocked,
            isCameraControlsEnabled: viewModel.canAdjustCameraParameters,
            savedPileVenueNames: viewModel.savedPileVenueNames,
            onSetGuideVisible: { viewModel.setFramingGuideVisible($0) },
            onSelectCourtMode: { viewModel.setFramingCourtLineMode($0) },
            onSelectPerspective: { viewModel.setFramingMountPerspective($0) },
            onSetShowsSafeZone: { viewModel.setFramingShowsSafeZone($0) },
            onSetMountMode: { viewModel.setFramingMountMode($0) },
            onSetPileHeight: { viewModel.setPileCameraHeight($0) },
            onSetPilePitch: { viewModel.setPileCameraPitch($0) },
            onSetPileVenueName: { viewModel.setPileVenueName($0) },
            onLoadPileVenue: { viewModel.loadPileCalibration(for: $0) },
            onSavePileCalibration: { viewModel.savePileCalibration() },
            onSetExposureLocked: { viewModel.setExposureLocked($0) },
            onSetWhiteBalanceLocked: { viewModel.setWhiteBalanceLocked($0) },
            openSettings: viewModel.canOpenSettingsFromSheet ? { viewModel.openSystemSettings() } : nil,
            retry: { viewModel.retryPreparation() }
        )
    }

    private var overlayGradient: some View {
        LinearGradient(
            colors: [.black.opacity(0.72), .clear, .clear, .black.opacity(0.88)],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }

    private func openLatestPlayback() {
        guard let recording = viewModel.requestPlaybackRecording() else { return }
        playbackRecording = recording
    }

    private func openSavedReplay() {
        guard let recording = viewModel.playbackRecording() else { return }
        openReplay(recording.id)
    }
}

private struct RecordOverlayInterface: View {
    let aiTools: RecordAIToolState
    let overlay: PerceptionOverlayState
    let overlayOrientation: PerceptionImageOrientation
    let showsFramingGuide: Bool
    let framingPreferences: CaptureFramingGuidePreferences
    let controlRotationDegrees: Double
    let isLandscapeCapture: Bool

    var body: some View {
        ZStack {
            if showsFramingGuide {
                RecordFramingGuideOverlay(
                    preferences: framingPreferences,
                    overlayOrientation: overlayOrientation,
                    controlRotationDegrees: controlRotationDegrees,
                    isLandscapeCapture: isLandscapeCapture,
                    hasManualCalibration: aiTools.courtCalibrationEnabled
                )
            }
            if aiTools.courtCalibrationEnabled, let calibration = overlay.calibration {
                CourtCalibrationOverlay(
                    calibration: calibration,
                    imageSize: CGSize(width: CGFloat(overlay.imageWidth), height: CGFloat(overlay.imageHeight)),
                    overlayOrientation: overlayOrientation
                )
            }
            if aiTools.trackingEnabled {
                PlayerTrackingOverlay(overlay: overlay, overlayOrientation: overlayOrientation)
            }
            if aiTools.playerRecognitionEnabled {
                PoseOverlayRenderer(overlay: overlay, overlayOrientation: overlayOrientation)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct RecordMainLayout: View {
    @ObservedObject var viewModel: RecordViewModel
    let onExit: () -> Void
    let onSettings: () -> Void
    let onPlayback: () -> Void
    let onOpenReplay: () -> Void
    let onReviewRecovery: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            RecordTopBar(
                statusLabel: viewModel.statusLabelText(),
                statusTint: viewModel.statusTint(),
                elapsedSeconds: viewModel.elapsedSeconds,
                silentAudioLabel: viewModel.audioStatusPillLabel,
                silentAudioAccessibilityLabel: viewModel.audioStatus.bannerHint,
                formatLabel: viewModel.formatAndFPSLabel(),
                videoFallbackLabel: viewModel.videoFallbackPillLabel,
                orientationLabel: viewModel.orientationSummary,
                networkLabel: viewModel.networkSummary,
                batteryLabel: viewModel.batterySummary,
                deviceLabel: viewModel.deviceCountSummary,
                storageLabel: viewModel.freeSpaceSummary,
                storageLevel: viewModel.storageLevel,
                thermalLabel: viewModel.thermalSummary,
                thermalState: viewModel.thermalState,
                aiLabel: viewModel.aiStatusSummary,
                controlRotationDegrees: viewModel.controlRotationDegrees,
                onExit: onExit,
                onSettings: onSettings
            )
            if let bannerMessage = viewModel.bannerMessage {
                RecordBanner(message: bannerMessage)
                    .padding(.top, 12)
            }
            if viewModel.canReviewRecordingRecovery, !viewModel.recoveryNotices.isEmpty {
                Button(action: onReviewRecovery) {
                    Label("待处理的中断录像（\(viewModel.recoveryNotices.count)）", systemImage: "exclamationmark.circle")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.54), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("kwils.capture.recovery")
                .padding(.top, 12)
            }
            if viewModel.shouldShowPreCaptureChecklist {
                RecordPreCaptureChecklistView(
                    checklist: viewModel.preCaptureChecklistState,
                    preferences: viewModel.framingGuidePreferences,
                    onToggleExpanded: { viewModel.togglePreCaptureChecklistExpanded() },
                    onToggleGuideVisible: { viewModel.toggleFramingGuideVisible() },
                    onSelectCourtMode: { viewModel.setFramingCourtLineMode($0) },
                    onSelectPerspective: { viewModel.setFramingMountPerspective($0) },
                    onOpenManualCalibration: { viewModel.toggleCourtCalibration() }
                )
                .padding(.top, Space.xs)
            }
            Spacer(minLength: Space.xs)
            if viewModel.shouldShowScoreOverlay {
                RecordScoreOverlayView(
                    viewModel: viewModel.scoreViewModel,
                    elapsedSeconds: viewModel.elapsedSeconds,
                    isRecordingActive: viewModel.state == .recording || viewModel.state == .paused
                )
                .padding(.bottom, Space.sm)
            }
            RecordSideToolArea(viewModel: viewModel)
            RecordBottomDock(viewModel: viewModel, onPlayback: onPlayback, onOpenReplay: onOpenReplay)
        }
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, 18)
    }
}

private struct RecordTopBar: View {
    let statusLabel: String
    let statusTint: Color
    let elapsedSeconds: Int
    let silentAudioLabel: String?
    let silentAudioAccessibilityLabel: String?
    let formatLabel: String
    let videoFallbackLabel: String?
    let orientationLabel: String
    let networkLabel: String
    let batteryLabel: String
    let deviceLabel: String
    let storageLabel: String
    let storageLevel: CaptureStorageLevel
    let thermalLabel: String
    let thermalState: CaptureThermalState
    let aiLabel: String
    let controlRotationDegrees: Double
    let onExit: () -> Void
    let onSettings: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: onExit) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .rotationEffect(.degrees(controlRotationDegrees))
                    .animation(.easeInOut(duration: 0.2), value: controlRotationDegrees)
                    .frame(width: 42, height: 42)
                    .background(Color.black.opacity(0.42), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("kwils.capture.close")

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(statusTint)
                        .frame(width: 10, height: 10)
                    Text(statusLabel)
                        .font(.system(size: 12, weight: .black, design: .monospaced))
                        .foregroundStyle(.white)
                        .accessibilityIdentifier("kwils.capture.status")
                    Text(String(format: "%02d:%02d", elapsedSeconds / 60, elapsedSeconds % 60))
                        .font(.system(size: 20, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                    if let silentAudioLabel {
                        RecordSilentAudioBadge(
                            text: silentAudioLabel,
                            accessibilityDescription: silentAudioAccessibilityLabel ?? "当前为无声录像"
                        )
                    }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        storagePill
                            .accessibilityIdentifier("kwils.capture.storage")
                        RecordInfoPill(text: formatLabel)
                        if let videoFallbackLabel {
                            RecordWarningPill(
                                icon: "exclamationmark.triangle.fill",
                                text: videoFallbackLabel
                            )
                            .accessibilityIdentifier("kwils.capture.video.fallback")
                        }
                        RecordInfoPill(text: orientationLabel)
                        RecordInfoPill(text: networkLabel)
                        RecordInfoPill(text: batteryLabel)
                        RecordInfoPill(text: deviceLabel)
                        thermalPill
                            .accessibilityIdentifier("kwils.capture.thermal")
                        RecordInfoPill(text: aiLabel)
                    }
                }
            }

            Spacer(minLength: 0)

            Button(action: onSettings) {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .rotationEffect(.degrees(controlRotationDegrees))
                    .animation(.easeInOut(duration: 0.2), value: controlRotationDegrees)
                    .frame(width: 42, height: 42)
                    .background(Color.black.opacity(0.42), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("kwils.capture.settings")
        }
    }

    @ViewBuilder
    private var storagePill: some View {
        switch storageLevel {
        case .healthy:
            RecordInfoPill(text: storageLabel)
        case .unknown, .warning:
            RecordWarningPill(icon: "internaldrive.fill", text: storageLabel)
        case .critical:
            RecordCriticalPill(icon: "internaldrive.fill", text: storageLabel)
        }
    }

    @ViewBuilder
    private var thermalPill: some View {
        switch thermalState {
        case .nominal, .fair:
            RecordInfoPill(text: thermalLabel)
        case .serious:
            RecordWarningPill(icon: "thermometer.high", text: thermalLabel)
        case .critical:
            RecordCriticalPill(icon: "thermometer.high", text: thermalLabel)
        }
    }
}

private struct RecordSideToolArea: View {
    @ObservedObject var viewModel: RecordViewModel
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            if expanded {
                HStack(spacing: 14) {
                    RecordSideToolButton(
                        title: "球员追踪",
                        icon: "scope",
                        isEnabled: viewModel.aiTools.trackingEnabled,
                        controlRotationDegrees: viewModel.controlRotationDegrees,
                        action: viewModel.toggleTracking
                    )
                    .accessibilityIdentifier("kwils.capture.ai.tracking")
                    RecordSideToolButton(
                        title: "AI 骨架",
                        icon: "figure.stand",
                        isEnabled: viewModel.aiTools.playerRecognitionEnabled,
                        controlRotationDegrees: viewModel.controlRotationDegrees,
                        action: viewModel.togglePlayerRecognition
                    )
                    .accessibilityIdentifier("kwils.capture.ai.pose")
                    RecordSideToolButton(
                        title: "球场校准",
                        icon: "rectangle.inset.filled.and.person.filled",
                        isEnabled: viewModel.aiTools.courtCalibrationEnabled,
                        controlRotationDegrees: viewModel.controlRotationDegrees,
                        action: viewModel.toggleCourtCalibration
                    )
                    .accessibilityIdentifier("kwils.capture.ai.court")
                    RecordSideToolButton(
                        title: "羽球追踪",
                        icon: "point.topleft.down.to.point.bottomright.curvepath",
                        isEnabled: viewModel.aiTools.shuttleTrackingAvailable,
                        isAvailable: viewModel.aiTools.shuttleTrackingAvailable,
                        controlRotationDegrees: viewModel.controlRotationDegrees,
                        action: viewModel.showShuttleTrackingStatus
                    )
                    .accessibilityIdentifier("kwils.capture.ai.shuttle")
                    RecordSideToolButton(
                        title: "精彩标记",
                        icon: "sparkles",
                        isEnabled: viewModel.aiTools.highlightMarkerEnabled,
                        controlRotationDegrees: viewModel.controlRotationDegrees,
                        action: viewModel.markHighlight
                    )
                }
                .padding(12)
                .background(Color.black.opacity(0.48), in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                HStack(spacing: 8) {
                    Text(viewModel.aiStatusSummary)
                    if viewModel.inferenceMetrics.completedInferenceFrames > 0 {
                        Text(String(format: "%.1f FPS · P95 %.0f ms",
                                    viewModel.inferenceMetrics.actualInferenceFramesPerSecond,
                                    viewModel.inferenceMetrics.p95LatencyMilliseconds))
                    }
                    Button("收起") { expanded = false }
                        .foregroundStyle(Brand.lime)
                }
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.82))
                .padding(.horizontal, 10)
            } else {
                Button {
                    expanded = true
                } label: {
                    Label("AI 工具", systemImage: "viewfinder.circle")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                        .background(Color.black.opacity(0.46), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("kwils.capture.ai.drawer")
            }
        }
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private struct RecordBottomDock: View {
    @ObservedObject var viewModel: RecordViewModel
    let onPlayback: () -> Void
    let onOpenReplay: () -> Void
    @State private var isZoomExpanded = false

    var body: some View {
        VStack(spacing: 14) {
            RecordZoomBar(viewModel: viewModel, isExpanded: $isZoomExpanded)
            if !isZoomExpanded {
                RecordDeviceStrip(viewModel: viewModel)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
            HStack(alignment: .center, spacing: 20) {
                RecordControlButton(
                    title: "回放",
                    icon: "play.rectangle.fill",
                    controlRotationDegrees: viewModel.controlRotationDegrees,
                    action: onPlayback
                )
                    .accessibilityIdentifier("kwils.capture.playback")
                if viewModel.state == .saved {
                    RecordControlButton(
                        title: "创作",
                        icon: "wand.and.stars",
                        controlRotationDegrees: viewModel.controlRotationDegrees,
                        action: onOpenReplay
                    )
                        .accessibilityIdentifier("kwils.capture.open-replay")
                } else {
                    RecordControlButton(
                        title: "标记",
                        icon: "sparkles",
                        controlRotationDegrees: viewModel.controlRotationDegrees,
                        action: viewModel.markHighlight
                    )
                        .accessibilityIdentifier("kwils.capture.mark")
                }
                RecordButton(viewModel: viewModel)
                RecordControlButton(
                    title: viewModel.state == .paused ? "继续" : "暂停",
                    icon: viewModel.state == .paused ? "play.fill" : "pause.fill",
                    controlRotationDegrees: viewModel.controlRotationDegrees,
                    action: viewModel.pauseOrResume
                )
                .disabled(!(viewModel.state == .recording || viewModel.state == .paused))
                .opacity(viewModel.state == .recording || viewModel.state == .paused ? 1 : 0.4)
                .accessibilityIdentifier("kwils.capture.pause")
                RecordControlButton(
                    title: "快照",
                    icon: "camera.viewfinder",
                    controlRotationDegrees: viewModel.controlRotationDegrees,
                    action: viewModel.captureSnapshot
                )
                    .accessibilityIdentifier("kwils.capture.snapshot")
            }
            .padding(.horizontal, 4)
        }
    }
}

private struct RecordZoomBar: View {
    @ObservedObject var viewModel: RecordViewModel
    @Binding var isExpanded: Bool

    var body: some View {
        RecordFanZoomControl(
            zoomFactor: viewModel.zoomFactor,
            minimumZoomFactor: viewModel.minimumZoomFactor,
            maximumZoomFactor: viewModel.maximumZoomFactor,
            isEnabled: viewModel.canAdjustZoom,
            controlRotationDegrees: viewModel.controlRotationDegrees,
            isExpanded: $isExpanded,
            onChange: viewModel.setZoomFactor
        )
    }
}

private struct RecordFanZoomControl: View {
    let zoomFactor: CGFloat
    let minimumZoomFactor: CGFloat
    let maximumZoomFactor: CGFloat
    let isEnabled: Bool
    let controlRotationDegrees: Double
    @Binding var isExpanded: Bool
    let onChange: (CGFloat) -> Void

    @State private var interactionZoom: CGFloat?
    @State private var collapseTask: Task<Void, Never>?
    @State private var settleTask: Task<Void, Never>?
    @State private var lastSentAt: TimeInterval = 0
    @State private var lastHapticTick = -1

    private var safeMinimum: CGFloat {
        max(0.1, minimumZoomFactor)
    }

    private var safeMaximum: CGFloat {
        max(safeMinimum, maximumZoomFactor)
    }

    private var displayedZoom: CGFloat {
        interactionZoom ?? min(max(zoomFactor, safeMinimum), safeMaximum)
    }

    var body: some View {
        GeometryReader { proxy in
            let dialSize = CGSize(width: min(260, proxy.size.width), height: 112)

            ZStack(alignment: .bottom) {
                if isExpanded {
                    RecordFanZoomDial(
                        progress: progress(for: displayedZoom),
                        minimumLabel: zoomText(safeMinimum),
                        maximumLabel: zoomText(safeMaximum)
                    )
                    .frame(width: dialSize.width, height: dialSize.height)
                    .contentShape(Rectangle())
                    .gesture(dialGesture(size: dialSize))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("连续变焦转盘")
                    .accessibilityIdentifier("kwils.capture.zoom.dial")
                    .transition(.opacity.combined(with: .scale(scale: 0.86, anchor: .bottom)))
                    .zIndex(1)
                }

                Button(action: toggleExpanded) {
                    Text(zoomText(displayedZoom))
                        .font(.system(size: 15, weight: .black, design: .rounded))
                        .foregroundStyle(isExpanded ? Brand.ink : .white)
                        .rotationEffect(.degrees(controlRotationDegrees))
                        .animation(.easeInOut(duration: 0.2), value: controlRotationDegrees)
                        .frame(width: 52, height: 52)
                        .background(isExpanded ? Brand.lime : Color.black.opacity(0.58), in: Circle())
                        .overlay {
                            Circle()
                                .stroke(isExpanded ? Color.white.opacity(0.9) : Color.white.opacity(0.28), lineWidth: 1)
                        }
                        .shadow(color: Color.black.opacity(0.34), radius: 12, y: 6)
                }
                .buttonStyle(.plain)
                .disabled(!isEnabled)
                .opacity(isEnabled ? 1 : 0.45)
                .accessibilityLabel("连续变焦")
                .accessibilityValue(String(format: "%.1f 倍", Double(displayedZoom)))
                .accessibilityHint("轻点展开扇形转盘，然后沿弧线滑动")
                .accessibilityIdentifier("kwils.capture.zoom.fan")
                .zIndex(2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .frame(height: isExpanded ? 112 : 52)
        .animation(.easeOut(duration: 0.18), value: isExpanded)
        .onDisappear {
            collapseTask?.cancel()
            settleTask?.cancel()
        }
    }

    private func toggleExpanded() {
        collapseTask?.cancel()
        withAnimation(.easeOut(duration: 0.18)) {
            isExpanded.toggle()
        }
        if isExpanded {
            scheduleCollapse(after: 4_000_000_000)
        }
    }

    private func dialGesture(size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                collapseTask?.cancel()
                settleTask?.cancel()
                let progress = RecordFanZoomGeometry(size: size).progress(at: value.location)
                let requested = zoomValue(for: progress)
                interactionZoom = requested
                sendZoomIfNeeded(requested)
                prepareHaptic(at: progress)
            }
            .onEnded { value in
                let progress = RecordFanZoomGeometry(size: size).progress(at: value.location)
                let requested = zoomValue(for: progress)
                interactionZoom = requested
                onChange(requested)
                scheduleInteractionSettle()
                scheduleCollapse(after: 1_400_000_000)
            }
    }

    private func progress(for value: CGFloat) -> CGFloat {
        guard safeMaximum > safeMinimum else { return 0 }
        return min(max((value - safeMinimum) / (safeMaximum - safeMinimum), 0), 1)
    }

    private func zoomValue(for progress: CGFloat) -> CGFloat {
        safeMinimum + ((safeMaximum - safeMinimum) * progress)
    }

    private func sendZoomIfNeeded(_ requested: CGFloat) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastSentAt >= (1 / 30) else { return }
        lastSentAt = now
        onChange(requested)
    }

    private func prepareHaptic(at progress: CGFloat) {
        let tick = Int((progress * 24).rounded())
        guard tick != lastHapticTick else { return }
        lastHapticTick = tick
        if tick.isMultiple(of: 4) {
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }

    private func scheduleCollapse(after nanoseconds: UInt64) {
        collapseTask?.cancel()
        collapseTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: nanoseconds)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.18)) {
                isExpanded = false
            }
        }
    }

    private func scheduleInteractionSettle() {
        settleTask?.cancel()
        settleTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            interactionZoom = nil
        }
    }

    private func zoomText(_ value: CGFloat) -> String {
        if abs(value - value.rounded()) < 0.05 {
            return "\(Int(value.rounded()))×"
        }
        return String(format: "%.1f×", Double(value))
    }
}

private struct RecordFanZoomDial: View {
    let progress: CGFloat
    let minimumLabel: String
    let maximumLabel: String

    var body: some View {
        ZStack {
            Canvas { context, size in
                let geometry = RecordFanZoomGeometry(size: size)
                let clampedProgress = min(max(progress, 0), 1)

                var sector = Path()
                sector.move(to: geometry.center)
                for index in 0...64 {
                    let progress = CGFloat(index) / 64
                    sector.addLine(to: geometry.point(progress: progress, radius: geometry.radius + 14))
                }
                sector.closeSubpath()
                context.fill(sector, with: .color(Color.black.opacity(0.68)))

                var baseArc = Path()
                var activeArc = Path()
                for index in 0...64 {
                    let progress = CGFloat(index) / 64
                    let point = geometry.point(progress: progress, radius: geometry.radius)
                    if index == 0 {
                        baseArc.move(to: point)
                        activeArc.move(to: point)
                    } else {
                        baseArc.addLine(to: point)
                        if progress <= clampedProgress {
                            activeArc.addLine(to: point)
                        }
                    }
                }
                context.stroke(baseArc, with: .color(Color.white.opacity(0.26)), lineWidth: 1)
                context.stroke(activeArc, with: .color(Brand.lime.opacity(0.9)), lineWidth: 2)

                let activeTick = Int((clampedProgress * 24).rounded())
                for index in 0...24 {
                    let tickProgress = CGFloat(index) / 24
                    let isMajor = index.isMultiple(of: 4)
                    var tick = Path()
                    tick.move(to: geometry.point(
                        progress: tickProgress,
                        radius: geometry.radius - (isMajor ? 12 : 7)
                    ))
                    tick.addLine(to: geometry.point(progress: tickProgress, radius: geometry.radius + 2))
                    let color = index <= activeTick ? Brand.lime : Color.white.opacity(isMajor ? 0.72 : 0.42)
                    context.stroke(tick, with: .color(color), lineWidth: isMajor ? 1.8 : 1)
                }

                let indicatorPoint = geometry.point(progress: clampedProgress, radius: geometry.radius)
                let indicatorRect = CGRect(
                    x: indicatorPoint.x - 5,
                    y: indicatorPoint.y - 5,
                    width: 10,
                    height: 10
                )
                context.fill(Path(ellipseIn: indicatorRect), with: .color(Brand.lime))
                context.stroke(Path(ellipseIn: indicatorRect), with: .color(Color.white), lineWidth: 1.5)
            }

            HStack {
                Text(minimumLabel)
                Spacer()
                Text(maximumLabel)
            }
            .font(.system(size: 10, weight: .black, design: .monospaced))
            .foregroundStyle(.white.opacity(0.78))
            .padding(.horizontal, 15)
            .padding(.bottom, 16)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}

private struct RecordFanZoomGeometry {
    let size: CGSize

    private let startAngle = -155 * CGFloat.pi / 180
    private let endAngle = -25 * CGFloat.pi / 180

    var center: CGPoint {
        CGPoint(x: size.width / 2, y: size.height - 14)
    }

    var radius: CGFloat {
        min(size.width * 0.36, size.height - 24)
    }

    func point(progress: CGFloat, radius: CGFloat) -> CGPoint {
        let angle = startAngle + ((endAngle - startAngle) * progress)
        return CGPoint(
            x: center.x + (cos(angle) * radius),
            y: center.y + (sin(angle) * radius)
        )
    }

    func progress(at point: CGPoint) -> CGFloat {
        let angle = atan2(point.y - center.y, point.x - center.x)
        return min(max((angle - startAngle) / (endAngle - startAngle), 0), 1)
    }
}

private struct RecordDeviceStrip: View {
    @ObservedObject var viewModel: RecordViewModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(viewModel.availableSlots) { slot in
                    let selected = slot.id == viewModel.activeSlotID
                    Button(action: { viewModel.selectSlot(slot) }) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(slot.zoomLabel)
                                .font(.system(size: 11, weight: .black, design: .monospaced))
                            Text(slot.name)
                                .font(.system(size: 13, weight: .bold))
                            Text(slot.detail)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.white.opacity(0.66))
                                .lineLimit(1)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(selected ? Color.white.opacity(0.22) : Color.black.opacity(0.26))
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(selected ? Brand.lime : Color.white.opacity(0.16), lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.state.isActiveCapture)
                }
            }
        }
        .accessibilityIdentifier("kwils.capture.device-selector")
    }
}

private struct RecordButton: View {
    @ObservedObject var viewModel: RecordViewModel

    var body: some View {
        Button(action: viewModel.primaryAction) {
            ZStack {
                Circle()
                    .fill(Color.white)
                    .frame(width: 94, height: 94)
                if viewModel.state == .recording || viewModel.state == .paused {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Brand.danger)
                        .frame(width: 34, height: 34)
                } else {
                    Circle()
                        .fill(Brand.danger)
                        .frame(width: 68, height: 68)
                }
            }
            .shadow(color: Brand.danger.opacity(0.4), radius: 18, y: 8)
        }
        .buttonStyle(.plain)
        .disabled(viewModel.state == .requestingPermission || viewModel.state == .preparing || viewModel.state == .finishing)
        .opacity(viewModel.state == .requestingPermission || viewModel.state == .preparing || viewModel.state == .finishing ? 0.68 : 1)
        .accessibilityIdentifier("kwils.capture.record")
    }
}

private struct RecordFailureOverlay: View {
    @ObservedObject var viewModel: RecordViewModel

    var body: some View {
        Group {
            if case .failed(let error) = viewModel.state {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(Brand.danger)
                    Text(error.alertTitle)
                        .font(.title2.weight(.heavy))
                        .foregroundStyle(Brand.onMedia)
                    Text(error.localizedDescription)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Brand.onMedia.opacity(0.86))
                        .multilineTextAlignment(.center)
                    HStack(spacing: 12) {
                        Button("重新准备", action: viewModel.retryPreparation)
                            .buttonStyle(RecordPrimaryCapsuleButtonStyle())
                        if viewModel.showOpenSettingsAction {
                            Button("打开设置", action: viewModel.openSystemSettings)
                                .buttonStyle(RecordSecondaryCapsuleButtonStyle())
                        }
                    }
                    Text("\(viewModel.freeSpaceSummary) · \(viewModel.thermalSummary)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Brand.onMedia.opacity(0.72))
                }
                .padding(24)
                .frame(maxWidth: 360)
                .background(Color.black.opacity(0.66), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
        }
    }
}

private struct RecordControlButton: View {
    let title: String
    let icon: String
    var controlRotationDegrees: Double = 0
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .rotationEffect(.degrees(controlRotationDegrees))
                    .animation(.easeInOut(duration: 0.2), value: controlRotationDegrees)
                    .frame(width: 46, height: 46)
                    .background(Color.black.opacity(0.34), in: Circle())
                Text(title)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 62)
        }
        .buttonStyle(.plain)
    }
}

private struct RecordSideToolButton: View {
    let title: String
    let icon: String
    let isEnabled: Bool
    var isAvailable = true
    var controlRotationDegrees: Double = 0
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(isEnabled ? Brand.ink : .white)
                    .rotationEffect(.degrees(controlRotationDegrees))
                    .animation(.easeInOut(duration: 0.2), value: controlRotationDegrees)
                    .frame(width: 48, height: 48)
                    .background(isEnabled ? Brand.lime : Color.black.opacity(0.34), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                Text(title)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .frame(width: 62)
            }
        }
        .buttonStyle(.plain)
        .opacity(isAvailable ? 1 : 0.48)
    }
}

private struct RecordInfoPill: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.28), in: Capsule())
    }
}

private struct RecordBanner: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.black.opacity(0.54), in: Capsule())
            .accessibilityIdentifier("kwils.capture.banner")
    }
}

private struct RecordSilentAudioBadge: View {
    let text: String
    let accessibilityDescription: String

    var body: some View {
        Label(text, systemImage: "mic.slash.fill")
            .font(.caption2.weight(.black))
            .foregroundStyle(Brand.onAccent)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Brand.statusWarning, in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityDescription)
            .accessibilityIdentifier("kwils.capture.audio.silent")
    }
}

private struct RecordWarningPill: View {
    let icon: String
    let text: String

    var body: some View {
        Label(text, systemImage: icon)
            .font(.caption2.weight(.bold))
            .foregroundStyle(Brand.onAccent)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Brand.statusWarning, in: Capsule())
    }
}

private struct RecordCriticalPill: View {
    let icon: String
    let text: String

    var body: some View {
        Label(text, systemImage: icon)
            .font(.caption2.weight(.bold))
            .foregroundStyle(Brand.onMedia)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Brand.statusCritical, in: Capsule())
    }
}

private struct RecordSettingsSheet: View {
    let stateLabel: String
    let formatLabel: String
    let videoFallbackLabel: String?
    let audioLabel: String
    let scoreLabel: String
    let orientationLabel: String
    let networkLabel: String
    let batteryLabel: String
    let storageLabel: String
    let thermalLabel: String
    let framingPreferences: CaptureFramingGuidePreferences
    let checklistState: CapturePreCaptureChecklistState
    let exposureLocked: Bool
    let whiteBalanceLocked: Bool
    let isCameraControlsEnabled: Bool
    let savedPileVenueNames: [String]
    let onSetGuideVisible: (Bool) -> Void
    let onSelectCourtMode: (CaptureCourtLineMode) -> Void
    let onSelectPerspective: (CaptureCameraMountPerspective) -> Void
    let onSetShowsSafeZone: (Bool) -> Void
    let onSetMountMode: (CaptureCameraMountMode) -> Void
    let onSetPileHeight: (Double) -> Void
    let onSetPilePitch: (Int) -> Void
    let onSetPileVenueName: (String) -> Void
    let onLoadPileVenue: (String) -> Void
    let onSavePileCalibration: () -> Void
    let onSetExposureLocked: (Bool) -> Void
    let onSetWhiteBalanceLocked: (Bool) -> Void
    let openSettings: (() -> Void)?
    let retry: () -> Void

    var body: some View {
        NavigationStack {
            List {
                RecordFramingGuideSettingsSection(
                    preferences: framingPreferences,
                    checklist: checklistState,
                    exposureLocked: exposureLocked,
                    whiteBalanceLocked: whiteBalanceLocked,
                    isCameraControlsEnabled: isCameraControlsEnabled,
                    savedPileVenueNames: savedPileVenueNames,
                    onSetGuideVisible: onSetGuideVisible,
                    onSelectCourtMode: onSelectCourtMode,
                    onSelectPerspective: onSelectPerspective,
                    onSetShowsSafeZone: onSetShowsSafeZone,
                    onSetMountMode: onSetMountMode,
                    onSetPileHeight: onSetPileHeight,
                    onSetPilePitch: onSetPilePitch,
                    onSetPileVenueName: onSetPileVenueName,
                    onLoadPileVenue: onLoadPileVenue,
                    onSavePileCalibration: onSavePileCalibration,
                    onSetExposureLocked: onSetExposureLocked,
                    onSetWhiteBalanceLocked: onSetWhiteBalanceLocked
                )

                Section("当前状态") {
                    settingsRow("录像状态", stateLabel)
                    settingsRow("机位检查", checklistState.compactHeadline)
                    settingsRow("比赛记分", scoreLabel)
                    settingsRow("分辨率", formatLabel)
                    if let videoFallbackLabel {
                        settingsRow("帧率回退", videoFallbackLabel)
                    }
                    settingsRow("音频模式", audioLabel)
                    settingsRow("画面方向", orientationLabel)
                    settingsRow("网络", networkLabel)
                    settingsRow("电量", batteryLabel)
                    settingsRow("存储", storageLabel)
                    settingsRow("设备温度", thermalLabel)
                }

                Section("操作") {
                    Button("重新准备相机", action: retry)
                    if let openSettings {
                        Button("打开系统权限设置", action: openSettings)
                    }
                }
            }
            .navigationTitle("录像设置")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func settingsRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundStyle(Brand.textSecondary)
                .multilineTextAlignment(.trailing)
        }
    }
}

private struct RecordPrimaryCapsuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(Brand.ink)
            .padding(.horizontal, 18)
            .frame(height: 42)
            .background(Brand.lime, in: Capsule())
            .opacity(configuration.isPressed ? 0.86 : 1)
    }
}

private struct RecordSecondaryCapsuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(height: 42)
            .background(Color.white.opacity(0.12), in: Capsule())
            .overlay {
                Capsule().stroke(Color.white.opacity(0.24), lineWidth: 1)
            }
            .opacity(configuration.isPressed ? 0.86 : 1)
    }
}

private struct PlayerTrackingOverlay: View {
    let overlay: PerceptionOverlayState
    let overlayOrientation: PerceptionImageOrientation

    var body: some View {
        GeometryReader { proxy in
            let transformer = PreviewGeometryTransformer(
                imageSize: CGSize(width: CGFloat(overlay.imageWidth), height: CGFloat(overlay.imageHeight)),
                viewSize: proxy.size,
                orientation: overlayOrientation,
                mirrored: false,
                gravity: .aspectFill
            )
            ForEach(overlay.players) { player in
                let rect = transformer.viewRect(fromImage: player.boundingBox)
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Brand.lime, lineWidth: 2)
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
            }
        }
        .allowsHitTesting(false)
    }
}

private struct PoseOverlayRenderer: View {
    let overlay: PerceptionOverlayState
    let overlayOrientation: PerceptionImageOrientation

    var body: some View {
        GeometryReader { proxy in
            let transformer = PreviewGeometryTransformer(
                imageSize: CGSize(width: CGFloat(overlay.imageWidth), height: CGFloat(overlay.imageHeight)),
                viewSize: proxy.size,
                orientation: overlayOrientation,
                mirrored: false,
                gravity: .aspectFill
            )
            Path { path in
                for segment in overlay.poseSegments {
                    path.move(to: transformer.viewPoint(fromImage: segment.start))
                    path.addLine(to: transformer.viewPoint(fromImage: segment.end))
                }
            }
            .stroke(Brand.lime, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))

            ForEach(overlay.players) { player in
                ForEach(player.joints, id: \.name) { joint in
                    Circle()
                        .fill(Color.white)
                        .frame(width: 5, height: 5)
                        .position(transformer.viewPoint(fromImage: joint.position))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

private struct CourtCalibrationOverlay: View {
    let calibration: CourtCalibration
    let imageSize: CGSize
    let overlayOrientation: PerceptionImageOrientation

    var body: some View {
        GeometryReader { proxy in
            let preview = PreviewGeometryTransformer(
                imageSize: imageSize,
                viewSize: proxy.size,
                orientation: overlayOrientation,
                mirrored: false,
                gravity: .aspectFill
            )
            if let court = try? CourtCoordinateTransformer(calibration: calibration) {
                CourtGridShape(court: court, preview: preview)
                    .stroke(Brand.statusSuccess.opacity(0.88), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            }
        }
        .allowsHitTesting(false)
    }
}

private struct CourtGridShape: Shape {
    let court: CourtCoordinateTransformer
    let preview: PreviewGeometryTransformer

    func path(in rect: CGRect) -> Path {
        var path = Path()
        func line(from start: NormalizedPoint, to end: NormalizedPoint) {
            guard let imageStart = court.courtToImage(start),
                  let imageEnd = court.courtToImage(end)
            else { return }
            path.move(to: preview.viewPoint(fromImage: imageStart))
            path.addLine(to: preview.viewPoint(fromImage: imageEnd))
        }
        line(from: NormalizedPoint(x: 0, y: 0), to: NormalizedPoint(x: 1, y: 0))
        line(from: NormalizedPoint(x: 1, y: 0), to: NormalizedPoint(x: 1, y: 1))
        line(from: NormalizedPoint(x: 1, y: 1), to: NormalizedPoint(x: 0, y: 1))
        line(from: NormalizedPoint(x: 0, y: 1), to: NormalizedPoint(x: 0, y: 0))
        for x in [0.5] {
            line(from: NormalizedPoint(x: x, y: 0), to: NormalizedPoint(x: x, y: 1))
        }
        for y in [0.25, 0.5, 0.75] {
            line(from: NormalizedPoint(x: 0, y: y), to: NormalizedPoint(x: 1, y: y))
        }
        return path
    }
}

private struct CourtCalibrationEditorView: View {
    let draft: CourtCalibrationDraft
    let onCancel: () -> Void
    let onSave: ([NormalizedPoint]) -> Void

    @State private var corners: [NormalizedPoint]

    init(
        draft: CourtCalibrationDraft,
        onCancel: @escaping () -> Void,
        onSave: @escaping ([NormalizedPoint]) -> Void
    ) {
        self.draft = draft
        self.onCancel = onCancel
        self.onSave = onSave
        _corners = State(initialValue: draft.initialCorners)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let image = UIImage(contentsOfFile: draft.frame.imageURL.path) {
                    GeometryReader { proxy in
                        let imageSize = CGSize(
                            width: CGFloat(draft.frame.imageWidth),
                            height: CGFloat(draft.frame.imageHeight)
                        )
                        let preview = PreviewGeometryTransformer(
                            imageSize: imageSize,
                            viewSize: proxy.size,
                            orientation: .up,
                            mirrored: false,
                            gravity: .aspectFit
                        )
                        Image(uiImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        calibrationPath(preview: preview)
                            .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))

                        ForEach(corners.indices, id: \.self) { index in
                            ZStack {
                                Circle().fill(Brand.lime)
                                Circle().stroke(Color.black.opacity(0.8), lineWidth: 2)
                                Text(["TL", "TR", "BR", "BL"][index])
                                    .font(.system(size: 9, weight: .black, design: .monospaced))
                                    .foregroundStyle(Brand.ink)
                            }
                            .frame(width: 34, height: 34)
                            .position(preview.viewPoint(fromImage: corners[index]))
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        corners[index] = preview.imagePoint(fromView: value.location)
                                    }
                            )
                        }
                    }
                } else {
                    ContentUnavailableView("校准帧无法读取", systemImage: "photo.badge.exclamationmark")
                        .foregroundStyle(.white)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Text("拖动四个角到球场外边界。坐标保存到当前镜头，不会烧入原始录像。")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.76))
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(Color.black.opacity(0.88))
            }
            .navigationTitle("手动球场校准")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { onSave(corners) }
                        .fontWeight(.bold)
                }
            }
        }
    }

    private func calibrationPath(preview: PreviewGeometryTransformer) -> Path {
        let temporary = CourtCalibration(
            cameraID: draft.frame.cameraID,
            courtProfileID: PerceptionCoordinator.defaultCourtProfileID,
            topLeft: corners[0],
            topRight: corners[1],
            bottomLeft: corners[3],
            bottomRight: corners[2],
            imageWidth: draft.frame.imageWidth,
            imageHeight: draft.frame.imageHeight
        )
        if let court = try? CourtCoordinateTransformer(calibration: temporary) {
            return CourtGridShape(court: court, preview: preview).path(in: .zero)
        }
        var path = Path()
        guard let first = corners.first else { return path }
        path.move(to: preview.viewPoint(fromImage: first))
        for corner in corners.dropFirst() {
            path.addLine(to: preview.viewPoint(fromImage: corner))
        }
        path.closeSubpath()
        return path
    }
}

struct LiveCenterSheet: View {
    @ObservedObject var recorder: CameraRecorder
    var onEnterCompanion: (() -> Void)? = nil

    var body: some View {
        NavigationStack {
            List {
                Section("直播模式") {
                    Label("本地录像与直播控制已解耦", systemImage: "dot.radiowaves.left.and.right")
                    Label("任何网络或 AI 问题都不会中断本地录像", systemImage: "checkmark.shield")
                    Label("当前镜头数：\(max(recorder.availableSlots.count, 1))", systemImage: "camera.metering.center.weighted")
                }

                if let onEnterCompanion {
                    Section {
                        Button("进入直播伴侣", action: onEnterCompanion)
                    }
                }
            }
            .navigationTitle("直播中心")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct LevelingGrid: View {
    var body: some View {
        GeometryReader { proxy in
            Path { path in
                let width = proxy.size.width
                let height = proxy.size.height
                let verticalSteps = 4
                let horizontalSteps = 6

                for index in 1..<verticalSteps {
                    let x = width * CGFloat(index) / CGFloat(verticalSteps)
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: height))
                }

                for index in 1..<horizontalSteps {
                    let y = height * CGFloat(index) / CGFloat(horizontalSteps)
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: width, y: y))
                }
            }
            .stroke(Color.white.opacity(0.28), style: StrokeStyle(lineWidth: 1, dash: [6, 6]))
        }
        .allowsHitTesting(false)
    }
}

struct CourtBoxOverlay: View {
    let box: CGRect?
    let locked: Bool
    let scanning: Bool

    var body: some View {
        GeometryReader { proxy in
            if let box, box != .zero {
                let rect = normalizedRect(box, in: proxy.size)
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(strokeColor, style: StrokeStyle(lineWidth: 2, dash: scanning ? [8, 6] : []))
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
            }
        }
        .allowsHitTesting(false)
    }

    private var strokeColor: Color {
        if locked { return Brand.lime }
        if scanning { return Color.white }
        return Color.clear
    }
}

struct SubjectTracker: View {
    let box: CGRect?

    var body: some View {
        GeometryReader { proxy in
            if let box, box != .zero {
                let rect = normalizedRect(box, in: proxy.size)
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Brand.lime, lineWidth: 2)
                    .frame(width: rect.width, height: rect.height)
                    .position(x: rect.midX, y: rect.midY)
            }
        }
        .allowsHitTesting(false)
    }
}

struct FramingReticle: View {
    let box: CGRect?
    let fullCourt: Bool

    var body: some View {
        GeometryReader { proxy in
            if let box, box != .zero {
                let rect = normalizedRect(box, in: proxy.size)
                ZStack {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(fullCourt ? Color.white.opacity(0.9) : Brand.amber, lineWidth: 2)
                    if fullCourt {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(Color.white.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [10, 8]))
                            .padding(8)
                    }
                }
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
            }
        }
        .allowsHitTesting(false)
    }
}

struct ShuttleTrailOverlay: View {
    let points: [CGPoint]?

    var body: some View {
        GeometryReader { proxy in
            if let points, points.count > 1 {
                Path { path in
                    let first = denormalize(points[0], in: proxy.size)
                    path.move(to: first)
                    for point in points.dropFirst() {
                        path.addLine(to: denormalize(point, in: proxy.size))
                    }
                }
                .stroke(Brand.amber, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
        }
        .allowsHitTesting(false)
    }
}

private func normalizedRect(_ rect: CGRect, in size: CGSize) -> CGRect {
    CGRect(
        x: rect.origin.x * size.width,
        y: (1 - rect.origin.y - rect.height) * size.height,
        width: rect.width * size.width,
        height: rect.height * size.height
    )
}

private func denormalize(_ point: CGPoint, in size: CGSize) -> CGPoint {
    CGPoint(x: point.x * size.width, y: (1 - point.y) * size.height)
}
