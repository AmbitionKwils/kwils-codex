@preconcurrency import AVFoundation
import Combine
import CoreImage
import CoreMedia
import CoreTransferable
import Foundation
import ImageIO
import os
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct CourtStatus: Equatable {
    let detected: Bool
    let confidence: Double
    let coverage: Double
    let centered: Bool
    let box: CGRect

    static let none = CourtStatus(detected: false, confidence: 0, coverage: 0, centered: false, box: .zero)
}

struct PoseSegment: Equatable {
    let start: CGPoint
    let end: CGPoint
}

enum LocalVideoFiles {
    static func makeURL(prefix: String, fileExtension: String = "mov") throws -> URL {
        let fileManager = FileManager.default
        let support = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let directory = support.appendingPathComponent("KwilsVideos", isDirectory: true)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
            .appendingPathComponent("\(prefix)-\(UUID().uuidString)")
            .appendingPathExtension(fileExtension)
    }
}

struct ImportedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let sourceExtension = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let destination = try LocalVideoFiles.makeURL(prefix: "imported", fileExtension: sourceExtension)
            try FileManager.default.copyItem(at: received.file, to: destination)
            return ImportedMovie(url: destination)
        }
    }
}

struct CameraSlot: Identifiable, Equatable {
    let id: String
    let name: String
    let detail: String
    let position: AVCaptureDevice.Position
    let zoomLabel: String
}

struct LiveMarker: Identifiable, Equatable {
    let id = UUID()
    let second: Int
    let kind: String
    let icon: String
}

private struct MotionAccumulator {
    static let heatCols = 12
    static let heatRows = 8

    var samples = 0
    var detections = 0
    var totalMovement = 0.0
    var activeFrames = 0
    var left = 0
    var middle = 0
    var right = 0
    var minX = 1.0
    var maxX = 0.0
    var minY = 1.0
    var maxY = 0.0
    var lastCenter: CGPoint?
    var heat = Array(repeating: 0, count: heatCols * heatRows)

    mutating func observe(_ box: CGRect?) {
        samples += 1
        guard let box else { return }
        detections += 1
        let center = CGPoint(x: box.midX, y: box.midY)
        minX = min(minX, center.x)
        maxX = max(maxX, center.x)
        minY = min(minY, center.y)
        maxY = max(maxY, center.y)
        if center.x < 1 / 3 { left += 1 }
        else if center.x > 2 / 3 { right += 1 }
        else { middle += 1 }

        if let previous = lastCenter {
            let movement = hypot(center.x - previous.x, center.y - previous.y)
            totalMovement += movement
            if movement > 0.015 { activeFrames += 1 }
        }
        lastCenter = center

        let column = min(Self.heatCols - 1, max(0, Int(center.x * CGFloat(Self.heatCols))))
        let row = min(Self.heatRows - 1, max(0, Int(center.y * CGFloat(Self.heatRows))))
        heat[row * Self.heatCols + column] += 1
    }

    func report(duration: Int, shotCount: Int) -> MotionReport? {
        guard samples > 0 else { return nil }
        let detected = max(detections, 1)
        return MotionReport(
            durationSeconds: duration,
            samples: samples,
            detectionRate: Double(detections) / Double(samples),
            movementIndex: min(100, totalMovement * 45),
            activityRate: Double(activeFrames) / Double(detected),
            horizontalRange: detections > 0 ? max(0, maxX - minX) : 0,
            verticalRange: detections > 0 ? max(0, maxY - minY) : 0,
            leftRatio: Double(left) / Double(detected),
            midRatio: Double(middle) / Double(detected),
            rightRatio: Double(right) / Double(detected),
            heatCols: Self.heatCols,
            heatRows: Self.heatRows,
            heat: heat,
            shotCount: shotCount,
            topSpeedIndex: nil
        )
    }
}

private struct SendablePixelBuffer: @unchecked Sendable {
    let value: CVPixelBuffer
}

private struct SendableExporter: @unchecked Sendable {
    let value: AVAssetExportSession
}

final class CameraRecorder: NSObject, ObservableObject, @unchecked Sendable {
    enum OperatingMode: Hashable {
        case live
        case simulatedUITest
    }

    private enum CameraError: Error {
        case cameraUnavailable
        case inputUnavailable
        case outputUnavailable
    }

    private enum PendingStopAction {
        case pause
        case finish
    }

    /// How `stopRecording()` closes the session. A segment whose
    /// `startRecording` was issued always gets exactly one
    /// `didFinishRecordingTo` callback, even when the OS already ended it
    /// (background, call, system pressure), so an in-flight segment must be
    /// awaited rather than inferred from `output.isRecording`.
    enum StopDisposition: Equatable {
        case finalizeNow
        case finishSimulatedSegment
        case stopOutputOrAwaitSegment
    }

    static func stopDisposition(hasInFlightSegment: Bool, simulated: Bool) -> StopDisposition {
        guard hasInFlightSegment else { return .finalizeNow }
        return simulated ? .finishSimulatedSegment : .stopOutputOrAwaitSegment
    }

    enum FileOutputFinishClassification: Equatable, Sendable {
        case normal
        case diskFull(savedSuccessfully: Bool)
        case interrupted(savedSuccessfully: Bool)
        case otherFailure(savedSuccessfully: Bool, message: String)

        var succeeded: Bool {
            switch self {
            case .normal:
                true
            case .diskFull(let saved), .interrupted(let saved), .otherFailure(let saved, _):
                saved
            }
        }
    }

    static func classifyFileOutputError(_ error: Error?) -> FileOutputFinishClassification {
        guard let error else { return .normal }
        let nsError = error as NSError
        let finishedDespiteError = (nsError.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool) == true
        if nsError.domain == AVFoundationErrorDomain {
            switch nsError.code {
            case AVError.Code.diskFull.rawValue:
                return .diskFull(savedSuccessfully: finishedDespiteError)
            case AVError.Code.sessionWasInterrupted.rawValue,
                 AVError.Code.mediaServicesWereReset.rawValue:
                return .interrupted(savedSuccessfully: finishedDespiteError)
            default:
                break
            }
        }
        return .otherFailure(savedSuccessfully: finishedDespiteError, message: error.localizedDescription)
    }

    /// Flush QuickTime movie fragments periodically so force-quit/crash mid-match
    /// leaves playable video on disk up to the most recent fragment boundary.
    static let movieFragmentInterval = CMTime(seconds: 10, preferredTimescale: 600)

    private static let logger = Logger(subsystem: "com.kwils.app", category: "capture")

    @Published var state: CaptureDeviceState = .idle
    @Published var elapsedSeconds = 0
    @Published var courtStatus: CourtStatus?
    @Published var subjectBox: CGRect?
    @Published var lastMotionReport: MotionReport?
    @Published var trajectoryPoints: [CGPoint]?
    @Published var liveShotCount = 0
    @Published var availableSlots: [CameraSlot] = []
    @Published var activeSlotID: String?
    @Published var liveMarkers: [LiveMarker] = []
    @Published var bodyPoseSegments: [PoseSegment] = []
    @Published var activeFormatLabel = "--"
    @Published private(set) var audioStatus: CaptureAudioStatus = .withAudio
    @Published private(set) var activeVideoProfile: CaptureVideoProfileMetadata?
    @Published private(set) var videoFormatFallbackReason: CaptureVideoFallbackReason?
    @Published private(set) var isThermalFrameRateThrottled = false
    @Published var exposureLocked = false
    @Published var whiteBalanceLocked = false
    @Published var zoomFactor: CGFloat = 1
    @Published var minimumZoomFactor: CGFloat = 1
    @Published var maximumZoomFactor: CGFloat = 1
    @Published var captureOrientationLabel = "竖屏"
    @Published private(set) var isLandscapeCapture = false
    @Published var controlRotationDegrees: Double = 0
    @Published var previewOverlayOrientation: PerceptionImageOrientation = .up

    let session = AVCaptureSession()
    let perceptionCoordinator: PerceptionCoordinator
    private let courtRegionProvider: any CourtRegionProviding
    private let personRegionProvider: any PersonRegionProviding
    var onRecordingFinished: (@MainActor (URL) -> Void)?
    var onSegmentFinished: (@MainActor (URL, Bool, Double) -> Void)?
    var onAutoStopDetected: (@MainActor (CaptureAutoStopReason) -> Void)?

    private let output = AVCaptureMovieFileOutput()
    private var configuredVideoBitRate: Double?

    // The current segment includes audio and container overhead once bytes are available.
    func storageBitRate(isRecording: Bool) -> Double? {
        if isRecording, output.isRecording,
           let measured = CaptureStoragePolicy.measuredBitRate(
               bytes: output.recordedFileSize, seconds: output.recordedDuration.seconds
           ) {
            return measured
        }
        return configuredVideoBitRate
    }

    private func estimatedVideoBitRateOnSessionQueue() -> Double? {
        func bitRate(_ settings: [String: Any]?) -> Double? {
            let compression = settings?[AVVideoCompressionPropertiesKey] as? [String: Any]
            return (compression?[AVVideoAverageBitRateKey] as? NSNumber)?.doubleValue
        }
        if let connection = output.connection(with: .video),
           let rate = bitRate(output.outputSettings(for: connection)), rate > 0 {
            return rate
        }
        return bitRate(videoDataOutput.recommendedVideoSettingsForAssetWriter(writingTo: .mov) as? [String: Any])
    }
    private let videoDataOutput = AVCaptureVideoDataOutput()
    private let sessionQueue = DispatchQueue(label: "com.kwils.camera.session", qos: .userInitiated)
    private let frameDeliveryQueue = DispatchQueue(label: "com.kwils.camera.frame-delivery", qos: .userInitiated)
    private let snapshotQueue = DispatchQueue(label: "com.kwils.camera.snapshot", qos: .userInitiated)
    private let latestFrameLock = NSLock()
    private let motionLock = NSLock()
    private let orientationLock = NSLock()
    private let operatingMode: OperatingMode
    private let targetVideoProfile: CaptureVideoTargetProfile
    private var simulatedAudioStatus: CaptureAudioStatus = .withAudio
    private var simulatedVideoProfile: CaptureVideoProfileMetadata?
    private var preThermalVideoProfile: CaptureVideoProfileMetadata?

    private var currentVideoInput: AVCaptureDeviceInput?
    private var activeVideoDevice: AVCaptureDevice?
    private weak var previewLayer: AVCaptureVideoPreviewLayer?
    private var orientationController = CaptureOrientationController()
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var previewRotationObservation: NSKeyValueObservation?
    private var captureRotationObservation: NSKeyValueObservation?
    private var latestFrame: CVPixelBuffer?
    private var latestFrameOrientation: PerceptionImageOrientation = .up
    private var latestFrameMirrored = false
    private var segments: [URL] = []
    private var exportURL: URL?
    private var currentSegmentURL: URL?
    private var currentSegmentStartElapsed = 0
    private var timer: Timer?
    private var isConfiguredFlag = false
    private var captureActive = false
    private var pendingStopAction: PendingStopAction?
    private var motionAcc = MotionAccumulator()
    private var simulatedTask: Task<Void, Never>?
    private var finalizationInFlight = false

    var isRecording: Bool { state == .recording || state == .starting || state == .resuming }
    var isPaused: Bool { state == .paused || state == .pausing }
    var isCaptureActive: Bool { captureActive || isRecording || isPaused || state == .finalizing }
    var isSimulatedUITest: Bool { operatingMode == .simulatedUITest }
    var usesShuttleModel: Bool { perceptionCoordinator.isShuttleDetectionAvailable }
    var currentCaptureOrientation: CaptureOrientationController {
        orientationLock.lock()
        defer { orientationLock.unlock() }
        return orientationController
    }

    init(
        mode: OperatingMode = .live,
        targetVideoProfile: CaptureVideoTargetProfile = .badmintonDefault1080p60,
        perceptionCoordinator: PerceptionCoordinator = PerceptionCoordinator(),
        courtRegionProvider: any CourtRegionProviding = VisionCourtRegionProvider(),
        personRegionProvider: any PersonRegionProviding = VisionPersonRegionProvider()
    ) {
        operatingMode = mode
        self.targetVideoProfile = targetVideoProfile
        self.perceptionCoordinator = perceptionCoordinator
        self.courtRegionProvider = courtRegionProvider
        self.personRegionProvider = personRegionProvider
        super.init()
        perceptionCoordinator.onOverlayState = { [weak self] overlay in
            DispatchQueue.main.async {
                self?.applyPerceptionOverlay(overlay)
            }
        }
    }

    func configureSimulatedEnvironment(
        audioStatus: CaptureAudioStatus = .withAudio,
        videoProfile: CaptureVideoProfileMetadata? = nil
    ) {
        guard isSimulatedUITest else { return }
        simulatedAudioStatus = audioStatus
        simulatedVideoProfile = videoProfile
        self.audioStatus = audioStatus
        let resolvedProfile = videoProfile ?? CaptureVideoProfileMetadata(
            width: targetVideoProfile.width,
            height: targetVideoProfile.height,
            targetFPS: targetVideoProfile.preferredFPS,
            actualFPS: targetVideoProfile.preferredFPS,
            fallbackReason: nil
        )
        activeVideoProfile = resolvedProfile
        videoFormatFallbackReason = resolvedProfile.fallbackReason
        isThermalFrameRateThrottled = resolvedProfile.fallbackReason == .thermalThrottled
        preThermalVideoProfile = nil
        activeFormatLabel = resolvedProfile.formatSummary
    }

    deinit {
        timer?.invalidate()
        simulatedTask?.cancel()
        previewRotationObservation?.invalidate()
        captureRotationObservation?.invalidate()
        videoDataOutput.setSampleBufferDelegate(nil, queue: nil)
    }

    func prepare() {
        if isConfiguredFlag {
            activatePreview()
            return
        }
        switch state {
        case .idle, .denied, .failed:
            break
        default:
            return
        }
        if isSimulatedUITest {
            installSimulatedSlot()
            return
        }

        state = .requestingPermission
        Self.logger.info("Preparing camera permissions")
        requestPermission(for: .video) { [weak self] cameraGranted in
            guard let self else { return }
            guard cameraGranted else {
                DispatchQueue.main.async {
                    self.state = .denied("相机权限未授权，请在系统设置中允许 Kwils 使用相机。")
                }
                return
            }
            self.requestPermission(for: .audio) { [weak self] microphoneGranted in
                guard let self else { return }
                if !microphoneGranted {
                    Self.logger.info("Microphone permission denied; proceeding with silent video capture")
                }
                DispatchQueue.main.async {
                    self.discoverSlots()
                    guard let slot = self.preferredSlot() else {
                        self.state = .failed("没有找到可用摄像头。")
                        return
                    }
                    self.configure(slot: slot, microphoneAuthorized: microphoneGranted)
                }
            }
        }
    }

    func activatePreview() {
        if isSimulatedUITest {
            if availableSlots.isEmpty { installSimulatedSlot() }
            return
        }
        guard isConfiguredFlag else {
            prepare()
            return
        }
        if !isCaptureActive, state != .configuring {
            let microphoneAuthorized = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
            if CaptureAudioStatus.shouldReconfigureForAuthorizationChange(
                currentStatus: audioStatus,
                microphoneAuthorized: microphoneAuthorized
            ), let slot = availableSlots.first(where: { $0.id == activeSlotID }) ?? preferredSlot() {
                Self.logger.info("Microphone authorization changed while idle; reconfiguring capture session")
                configure(slot: slot, microphoneAuthorized: microphoneAuthorized)
                return
            }
        }
        sessionQueue.async { [weak self] in
            guard let self, !self.session.isRunning else { return }
            self.session.startRunning()
        }
    }

    func suspendPreview() {
        guard !isCaptureActive, !isSimulatedUITest else { return }
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }

    func retryPreparation() {
        guard !isCaptureActive else { return }
        if isSimulatedUITest {
            installSimulatedSlot()
            return
        }
        teardownRotationCoordinatorOnMain(clearDevice: true)
        unlockCaptureOrientationAfterSession(applyToOutput: false)
        isConfiguredFlag = false
        state = .idle
        prepare()
    }

    func shutdown() {
        simulatedTask?.cancel()
        timer?.invalidate()
        timer = nil
        teardownRotationCoordinatorOnMain(clearDevice: false)
        unlockCaptureOrientationAfterSession(applyToOutput: false)
        perceptionCoordinator.cancelSession()
        guard !isSimulatedUITest else { return }
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.output.isRecording { self.output.stopRecording() }
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    func discoverSlots() {
        guard !isSimulatedUITest else {
            installSimulatedSlot()
            return
        }
        let types: [AVCaptureDevice.DeviceType] = [
            .builtInTripleCamera,
            .builtInDualWideCamera,
            .builtInDualCamera,
            .builtInUltraWideCamera,
            .builtInWideAngleCamera,
            .builtInTelephotoCamera,
            .builtInTrueDepthCamera,
            .external,
        ]
        let devices = AVCaptureDevice.DiscoverySession(
            deviceTypes: types,
            mediaType: .video,
            position: .unspecified
        ).devices

        var seen = Set<String>()
        availableSlots = devices
            .filter { seen.insert($0.uniqueID).inserted }
            .sorted(by: Self.cameraSort)
            .map { device in
                CameraSlot(
                    id: device.uniqueID,
                    name: Self.cameraName(device),
                    detail: device.localizedName,
                    position: device.position,
                    zoomLabel: Self.zoomLabel(device)
                )
            }
    }

    @MainActor
    func applyThermalFrameRateLimit(
        _ maxFPS: Int,
        onResult: (@MainActor (Bool) -> Void)? = nil
    ) {
        let safeTargetFPS = max(1, maxFPS)
        if isSimulatedUITest {
            let currentProfile = activeVideoProfile ?? CaptureVideoProfileMetadata(
                width: targetVideoProfile.width,
                height: targetVideoProfile.height,
                targetFPS: targetVideoProfile.preferredFPS,
                actualFPS: targetVideoProfile.preferredFPS,
                fallbackReason: nil
            )
            guard currentProfile.actualFPS > safeTargetFPS else {
                onResult?(false)
                return
            }
            if preThermalVideoProfile == nil {
                preThermalVideoProfile = currentProfile
            }
            let throttled = CaptureVideoProfileMetadata(
                width: currentProfile.width,
                height: currentProfile.height,
                targetFPS: currentProfile.targetFPS,
                actualFPS: safeTargetFPS,
                fallbackReason: .thermalThrottled
            )
            activeVideoProfile = throttled
            videoFormatFallbackReason = .thermalThrottled
            activeFormatLabel = throttled.formatSummary
            isThermalFrameRateThrottled = true
            onResult?(true)
            return
        }

        let baselineProfile = activeVideoProfile
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentVideoInput?.device else {
                Task { @MainActor in onResult?(false) }
                return
            }
            let currentFPS = Self.framesPerSecond(
                for: device.activeVideoMinFrameDuration,
                fallback: baselineProfile?.actualFPS ?? self.targetVideoProfile.preferredFPS
            )
            guard currentFPS > safeTargetFPS else {
                Task { @MainActor in onResult?(false) }
                return
            }
            guard let frameDuration = Self.clampedFrameDuration(for: safeTargetFPS, in: device.activeFormat) else {
                Self.logger.warning("Thermal FPS step-down skipped: active format does not support \(safeTargetFPS)fps")
                Task { @MainActor in onResult?(false) }
                return
            }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                device.activeVideoMinFrameDuration = frameDuration
                device.activeVideoMaxFrameDuration = frameDuration
            } catch {
                Self.logger.error("Thermal FPS step-down lock failed: \(error.localizedDescription, privacy: .public)")
                Task { @MainActor in onResult?(false) }
                return
            }

            let dimensions = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
            let actualFPS = Self.framesPerSecond(for: device.activeVideoMinFrameDuration, fallback: safeTargetFPS)
            let throttled = CaptureVideoProfileMetadata(
                width: dimensions.width,
                height: dimensions.height,
                targetFPS: baselineProfile?.targetFPS ?? self.targetVideoProfile.preferredFPS,
                actualFPS: actualFPS,
                fallbackReason: .thermalThrottled
            )
            Self.logger.warning("Thermal throttling applied without format swap: \(dimensions.width)x\(dimensions.height) @ \(actualFPS)fps")
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.preThermalVideoProfile == nil {
                    self.preThermalVideoProfile = baselineProfile
                }
                self.activeVideoProfile = throttled
                self.videoFormatFallbackReason = .thermalThrottled
                self.activeFormatLabel = throttled.formatSummary
                self.isThermalFrameRateThrottled = true
                onResult?(true)
            }
        }
    }

    @MainActor
    func restoreThermalFrameRateIfNeeded(
        onResult: (@MainActor (Bool) -> Void)? = nil
    ) {
        guard !isCaptureActive, isThermalFrameRateThrottled else {
            onResult?(false)
            return
        }
        let targetRestoreProfile = preThermalVideoProfile
        let restoreFPS = targetRestoreProfile?.actualFPS ?? targetVideoProfile.preferredFPS
        if isSimulatedUITest {
            let restored = targetRestoreProfile ?? CaptureVideoProfileMetadata(
                width: targetVideoProfile.width,
                height: targetVideoProfile.height,
                targetFPS: targetVideoProfile.preferredFPS,
                actualFPS: restoreFPS,
                fallbackReason: nil
            )
            activeVideoProfile = restored
            videoFormatFallbackReason = restored.fallbackReason
            activeFormatLabel = restored.formatSummary
            isThermalFrameRateThrottled = false
            preThermalVideoProfile = nil
            onResult?(true)
            return
        }

        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentVideoInput?.device else {
                Task { @MainActor in onResult?(false) }
                return
            }
            guard let frameDuration = Self.clampedFrameDuration(for: restoreFPS, in: device.activeFormat) else {
                Task { @MainActor in onResult?(false) }
                return
            }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                device.activeVideoMinFrameDuration = frameDuration
                device.activeVideoMaxFrameDuration = frameDuration
            } catch {
                Self.logger.error("Thermal FPS restore failed: \(error.localizedDescription, privacy: .public)")
                Task { @MainActor in onResult?(false) }
                return
            }
            let dimensions = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
            let actualFPS = Self.framesPerSecond(for: device.activeVideoMinFrameDuration, fallback: restoreFPS)
            let restored = CaptureVideoProfileMetadata(
                width: dimensions.width,
                height: dimensions.height,
                targetFPS: targetRestoreProfile?.targetFPS ?? self.targetVideoProfile.preferredFPS,
                actualFPS: actualFPS,
                fallbackReason: targetRestoreProfile?.fallbackReason
            )
            Self.logger.info("Thermal throttling cleared while idle: \(dimensions.width)x\(dimensions.height) @ \(actualFPS)fps")
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.activeVideoProfile = restored
                self.videoFormatFallbackReason = restored.fallbackReason
                self.activeFormatLabel = restored.formatSummary
                self.isThermalFrameRateThrottled = false
                self.preThermalVideoProfile = nil
                onResult?(true)
            }
        }
    }

    func switchCamera(to slot: CameraSlot) {
        guard !isCaptureActive else { return }
        guard slot.id != activeSlotID else { return }
        configure(slot: slot)
    }

    func setZoomFactor(_ requestedFactor: CGFloat) {
        guard !isSimulatedUITest else {
            zoomFactor = min(max(requestedFactor, minimumZoomFactor), maximumZoomFactor)
            return
        }
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentVideoInput?.device else { return }
            let clamped = min(max(requestedFactor, device.minAvailableVideoZoomFactor), device.maxAvailableVideoZoomFactor)
            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = clamped
                device.unlockForConfiguration()
                DispatchQueue.main.async { self.zoomFactor = clamped }
            } catch {
                Self.logger.error("zoom update failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func setExposureLocked(_ locked: Bool) {
        guard !isSimulatedUITest else {
            exposureLocked = locked
            return
        }
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentVideoInput?.device else { return }
            do {
                try device.lockForConfiguration()
                if locked, device.isExposureModeSupported(.locked) { device.exposureMode = .locked }
                if !locked, device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
                let actualLocked = device.exposureMode == .locked
                device.unlockForConfiguration()
                DispatchQueue.main.async { self.exposureLocked = actualLocked }
            } catch {
                Self.logger.error("exposure update failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func setWhiteBalanceLocked(_ locked: Bool) {
        guard !isSimulatedUITest else {
            whiteBalanceLocked = locked
            return
        }
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentVideoInput?.device else { return }
            do {
                try device.lockForConfiguration()
                if locked, device.isWhiteBalanceModeSupported(.locked) { device.whiteBalanceMode = .locked }
                if !locked, device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                    device.whiteBalanceMode = .continuousAutoWhiteBalance
                }
                let actualLocked = device.whiteBalanceMode == .locked
                device.unlockForConfiguration()
                DispatchQueue.main.async { self.whiteBalanceLocked = actualLocked }
            } catch {
                Self.logger.error("white balance update failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func attachPreviewLayer(_ layer: AVCaptureVideoPreviewLayer?) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard self.previewLayer !== layer else { return }
            self.previewLayer = layer
            guard !self.isSimulatedUITest else { return }
            if let device = self.activeVideoDevice {
                self.installRotationCoordinatorOnMain(for: device)
            } else if let layer {
                let previewAngle = self.currentOrientationSnapshot().previewAngle
                self.applyPreviewRotationOnMain(angle: CGFloat(previewAngle), to: layer)
            }
        }
    }

    func updateVideoOrientation() {
        guard !isSimulatedUITest else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if let coordinator = self.rotationCoordinator {
                self.applyOrientationSample(
                    captureAngle: Double(coordinator.videoRotationAngleForHorizonLevelCapture),
                    previewAngle: Double(coordinator.videoRotationAngleForHorizonLevelPreview)
                )
            } else if let device = self.activeVideoDevice {
                self.installRotationCoordinatorOnMain(for: device)
            }
        }
    }

    func applyOrientationSample(
        captureAngle: Double,
        previewAngle: Double? = nil,
        isFrontCamera: Bool? = nil
    ) {
        let update: CaptureOrientationController.CaptureAngleUpdate
        let resolvedPreviewAngle: Double
        let resolvedIsFront: Bool
        let label: String
        let isLandscape: Bool
        let controlDegrees: Double
        let overlayOrientation: PerceptionImageOrientation

        orientationLock.lock()
        if let isFrontCamera, !orientationController.isCaptureAngleLocked {
            orientationController.resetForCamera(
                liveCaptureAngle: captureAngle,
                previewAngle: previewAngle ?? orientationController.previewAngle,
                isFrontCamera: isFrontCamera
            )
            update = CaptureOrientationController.CaptureAngleUpdate(
                effectiveCaptureAngle: orientationController.effectiveCaptureAngle,
                shouldApplyToCaptureOutput: true
            )
        } else {
            if let previewAngle {
                _ = orientationController.updatePreviewAngle(previewAngle)
            }
            update = orientationController.updateLiveCaptureAngle(captureAngle)
        }
        resolvedPreviewAngle = orientationController.previewAngle
        resolvedIsFront = orientationController.isFrontCamera
        label = orientationController.orientationStatusLabel
        isLandscape = orientationController.isLandscapeCapture
        controlDegrees = orientationController.controlRotationDegrees
        overlayOrientation = PerceptionImageOrientation(
            rotationAngle: CGFloat(orientationController.previewRelativeRotationAngle)
        )
        orientationLock.unlock()

        let applyMain = { [weak self] in
            guard let self else { return }
            self.publishOrientationStateOnMain(
                label: label,
                isLandscape: isLandscape,
                controlDegrees: controlDegrees,
                overlayOrientation: overlayOrientation
            )
            if let previewLayer = self.previewLayer {
                self.applyPreviewRotationOnMain(angle: CGFloat(resolvedPreviewAngle), to: previewLayer)
            }
        }
        if Thread.isMainThread {
            applyMain()
        } else {
            DispatchQueue.main.async(execute: applyMain)
        }

        if !isSimulatedUITest, update.shouldApplyToCaptureOutput {
            applyCaptureOutputOrientationAsync(angle: CGFloat(update.effectiveCaptureAngle), isFrontCamera: resolvedIsFront)
        }
    }

    func startRecording() {
        do {
            let segment = try LocalVideoFiles.makeURL(prefix: "recording-segment")
            let export = try LocalVideoFiles.makeURL(prefix: "recording")
            startRecording(to: segment, exportURL: export)
        } catch {
            state = .failed("无法创建本地录像文件：\(error.localizedDescription)")
        }
    }

    func startRecording(to segmentURL: URL, exportURL: URL) {
        guard state == .ready else { return }
        segments = []
        self.exportURL = exportURL
        elapsedSeconds = 0
        liveMarkers = []
        lastMotionReport = nil
        liveShotCount = 0
        motionLock.lock()
        motionAcc = MotionAccumulator()
        motionLock.unlock()
        captureActive = true
        lockCaptureOrientationForSession()
        state = .starting
        beginSegment(at: segmentURL, reset: true)
    }

    func pauseRecording() {
        guard state == .recording else { return }
        state = .pausing
        pendingStopAction = .pause
        if isSimulatedUITest {
            finishSimulatedSegment(action: .pause)
        } else {
            sessionQueue.async { [weak self] in self?.output.stopRecording() }
        }
    }

    func resumeRecording() {
        do {
            let segment = try LocalVideoFiles.makeURL(prefix: "recording-segment")
            resumeRecording(to: segment)
        } catch {
            state = .failed("无法继续录像：\(error.localizedDescription)")
        }
    }

    func resumeRecording(to segmentURL: URL) {
        guard state == .paused else { return }
        state = .resuming
        beginSegment(at: segmentURL, reset: false)
    }

    func stopRecording() {
        guard state == .recording || state == .paused else { return }
        Self.logger.info("Stopping recording")
        state = .finalizing
        pendingStopAction = .finish
        switch Self.stopDisposition(hasInFlightSegment: currentSegmentURL != nil, simulated: isSimulatedUITest) {
        case .finalizeNow:
            finalizeRecording()
        case .finishSimulatedSegment:
            finishSimulatedSegment(action: .finish)
        case .stopOutputOrAwaitSegment:
            // If the OS already stopped the output, its pending delegate
            // callback completes the segment with `.finish`.
            sessionQueue.async { [weak self] in
                guard let self, self.output.isRecording else { return }
                self.output.stopRecording()
            }
        }
    }

    func addMarker(kind: String, icon: String) {
        guard state == .recording else { return }
        liveMarkers.append(LiveMarker(second: elapsedSeconds, kind: kind, icon: icon))
    }

    func setAnalyzing(_ enabled: Bool) {
        setAnalysisFeatures(court: enabled, player: enabled, shuttle: false, pose: enabled)
    }

    func setAnalysisFeatures(court: Bool, player: Bool, shuttle: Bool, pose: Bool) {
        perceptionCoordinator.updateConfiguration(PerceptionFeatureConfiguration(
            playerTrackingEnabled: player || court,
            poseEnabled: pose,
            shuttleEnabled: shuttle && usesShuttleModel,
            overlayEnabled: true,
            captureFramesPerSecond: activeCaptureFramesPerSecond
        ))
    }

    func captureSnapshot() async -> URL? {
        if isSimulatedUITest {
            return await Self.makeSimulatedSnapshot()
        }
        guard let frameState = copyLatestFrameState() else { return nil }
        let sendableFrame = SendablePixelBuffer(value: frameState.pixelBuffer)
        let cgOrientation = frameState.orientation.cgImageOrientation(mirrored: frameState.mirrored)
        return await withCheckedContinuation { continuation in
            snapshotQueue.async {
                let context = CIContext(options: [.useSoftwareRenderer: false])
                let image = CIImage(cvPixelBuffer: sendableFrame.value).oriented(cgOrientation)
                guard
                    let cgImage = context.createCGImage(image, from: image.extent),
                    let data = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.9),
                    let url = try? LocalVideoFiles.makeURL(prefix: "snapshot", fileExtension: "jpg")
                else {
                    continuation.resume(returning: nil)
                    return
                }
                do {
                    try data.write(to: url, options: .atomic)
                    continuation.resume(returning: url)
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    func captureCalibrationFrame() async -> CourtCalibrationFrame? {
        guard let url = await captureSnapshot() else { return nil }
        let dimensions: (Int, Int)
        if isSimulatedUITest {
            dimensions = (640, 360)
        } else if let frameState = copyLatestFrameState() {
            let width = CVPixelBufferGetWidth(frameState.pixelBuffer)
            let height = CVPixelBufferGetHeight(frameState.pixelBuffer)
            switch frameState.orientation {
            case .left, .right:
                dimensions = (height, width)
            case .up, .down:
                dimensions = (width, height)
            }
        } else {
            dimensions = (1, 1)
        }
        return CourtCalibrationFrame(
            imageURL: url,
            cameraID: activeSlotID ?? "ios-local-camera",
            imageWidth: dimensions.0,
            imageHeight: dimensions.1
        )
    }

    func detectCourtOnce() async -> (coverage: Double, confidence: Double)? {
        guard let frame = copyLatestFrame() else { return nil }
        return await detectCourt(in: frame)
    }

    /// Framing assist only. A provider failure leaves capture state and the
    /// recording untouched; it only means no court hint is shown.
    func detectCourt(in pixelBuffer: CVPixelBuffer) async -> (coverage: Double, confidence: Double)? {
        let sendableFrame = SendablePixelBuffer(value: pixelBuffer)
        let provider = courtRegionProvider
        return await withCheckedContinuation { continuation in
            snapshotQueue.async { [weak self] in
                let observation: CourtRegionObservation?
                do {
                    observation = try provider.detectCourtRegion(in: sendableFrame.value)
                } catch {
                    Self.logger.error("court assist unavailable: \(error.localizedDescription, privacy: .public)")
                    continuation.resume(returning: nil)
                    return
                }
                guard let observation else {
                    DispatchQueue.main.async { self?.courtStatus = CourtStatus.none }
                    continuation.resume(returning: nil)
                    return
                }
                let box = observation.boundingBox
                let coverage = Double(box.width * box.height)
                let centered = hypot(box.midX - 0.5, box.midY - 0.5) < 0.2
                let status = CourtStatus(
                    detected: true,
                    confidence: observation.confidence,
                    coverage: coverage,
                    centered: centered,
                    box: box
                )
                DispatchQueue.main.async { self?.courtStatus = status }
                continuation.resume(returning: (coverage, observation.confidence))
            }
        }
    }

    func detectPeopleOnce() async -> (count: Int, unionBox: CGRect?) {
        guard let frame = copyLatestFrame() else { return (0, nil) }
        return await detectPeople(in: frame)
    }

    /// Same isolation rule as `detectCourt(in:)`: failure yields "nobody found".
    func detectPeople(in pixelBuffer: CVPixelBuffer) async -> (count: Int, unionBox: CGRect?) {
        let sendableFrame = SendablePixelBuffer(value: pixelBuffer)
        let provider = personRegionProvider
        return await withCheckedContinuation { continuation in
            snapshotQueue.async { [weak self] in
                let boxes: [CGRect]
                do {
                    boxes = try provider.detectPersonRegions(in: sendableFrame.value)
                } catch {
                    Self.logger.error("person assist unavailable: \(error.localizedDescription, privacy: .public)")
                    continuation.resume(returning: (0, nil))
                    return
                }
                let union = boxes.reduce(nil as CGRect?) { partial, box in
                    partial?.union(box) ?? box
                }
                DispatchQueue.main.async { self?.subjectBox = union }
                continuation.resume(returning: (boxes.count, union))
            }
        }
    }

    func isSessionHealthy() async -> Bool {
        if isSimulatedUITest { return true }
        return await withCheckedContinuation { continuation in
            sessionQueue.async { [weak self] in
                guard let self else {
                    continuation.resume(returning: false)
                    return
                }
                continuation.resume(returning: self.isConfiguredFlag && self.session.isRunning && self.currentVideoInput != nil)
            }
        }
    }

    func yieldSessionForStreaming() {
        guard !isCaptureActive else { return }
        suspendPreview()
    }

    func resumeSessionAfterStreaming() {
        activatePreview()
    }

    static func mergeSegments(_ urls: [URL], outputURL: URL? = nil) async -> URL? {
        let existing = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !existing.isEmpty else { return nil }
        let destination: URL
        do {
            destination = try outputURL ?? LocalVideoFiles.makeURL(prefix: "merged")
            try FileManager.default.createDirectory(
                at: destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            if existing.count == 1 {
                do {
                    try FileManager.default.copyItem(at: existing[0], to: destination)
                    return destination
                } catch {
                    do {
                        try FileManager.default.linkItem(at: existing[0], to: destination)
                        return destination
                    } catch {
                        Self.logger.warning("Single-segment export copy/link failed; returning source segment directly: \(error.localizedDescription, privacy: .public)")
                        return existing[0]
                    }
                }
            }
        } catch {
            return nil
        }

        let composition = AVMutableComposition()
        guard let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            return nil
        }
        var audioTrack: AVMutableCompositionTrack?
        var cursor = CMTime.zero
        var preferredTransform = CGAffineTransform.identity
        do {
            for url in existing {
                let asset = AVURLAsset(url: url)
                let duration = try await asset.load(.duration)
                guard duration.isValid, duration.seconds > 0 else { continue }
                if let sourceVideo = try await asset.loadTracks(withMediaType: .video).first {
                    try videoTrack.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: sourceVideo, at: cursor)
                    if cursor == .zero { preferredTransform = try await sourceVideo.load(.preferredTransform) }
                }
                if let sourceAudio = try await asset.loadTracks(withMediaType: .audio).first {
                    if audioTrack == nil {
                        audioTrack = composition.addMutableTrack(
                            withMediaType: .audio,
                            preferredTrackID: kCMPersistentTrackID_Invalid
                        )
                    }
                    if let audioTrack {
                        try audioTrack.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: sourceAudio, at: cursor)
                    }
                }
                cursor = cursor + duration
            }
            guard cursor.seconds > 0 else { return nil }
            videoTrack.preferredTransform = preferredTransform
        } catch {
            return nil
        }

        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) else {
            return nil
        }
        exporter.outputURL = destination
        exporter.outputFileType = .mov
        let sendableExporter = SendableExporter(value: exporter)
        return await withCheckedContinuation { continuation in
            exporter.exportAsynchronously {
                switch sendableExporter.value.status {
                case .completed:
                    continuation.resume(returning: destination)
                default:
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private var activeCaptureFramesPerSecond: Int {
        if let configuredFPS = activeVideoProfile?.actualFPS, configuredFPS > 0 {
            return configuredFPS
        }
        guard let device = currentVideoInput?.device else {
            return targetVideoProfile.preferredFPS
        }
        return Self.framesPerSecond(
            for: device.activeVideoMinFrameDuration,
            fallback: targetVideoProfile.fallbackFPS
        )
    }

    static func framesPerSecond(for frameDuration: CMTime, fallback: Int) -> Int {
        guard frameDuration.isValid, !frameDuration.isIndefinite else { return fallback }
        let seconds = CMTimeGetSeconds(frameDuration)
        guard seconds.isFinite, seconds > 0 else { return fallback }
        return max(1, Int((1 / seconds).rounded()))
    }

    private func requestPermission(for mediaType: AVMediaType, completion: @escaping (Bool) -> Void) {
        switch AVCaptureDevice.authorizationStatus(for: mediaType) {
        case .authorized:
            completion(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: mediaType, completionHandler: completion)
        default:
            completion(false)
        }
    }

    private func preferredSlot() -> CameraSlot? {
        availableSlots.first { slot in
            guard slot.position == .back else { return false }
            return AVCaptureDevice(uniqueID: slot.id)?.deviceType == .builtInWideAngleCamera
        } ?? availableSlots.first(where: { $0.position == .back }) ?? availableSlots.first
    }

    private func configure(slot: CameraSlot, microphoneAuthorized: Bool? = nil) {
        guard let device = AVCaptureDevice(uniqueID: slot.id) else {
            state = .failed("所选摄像头当前不可用。")
            return
        }
        let resolvedMicAuthorized = microphoneAuthorized
            ?? (AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
        state = .configuring
        sessionQueue.async { [weak self] in
            guard let self else { return }
            do {
                let videoInput = try AVCaptureDeviceInput(device: device)
                let existingAudioInputs = self.session.inputs
                    .compactMap { $0 as? AVCaptureDeviceInput }
                    .filter { $0.device.hasMediaType(.audio) }

                var hasAudioDevice = !existingAudioInputs.isEmpty
                var audioInputToAdd: AVCaptureDeviceInput?
                if resolvedMicAuthorized {
                    if existingAudioInputs.isEmpty {
                        if let audioDevice = AVCaptureDevice.default(for: .audio) {
                            hasAudioDevice = true
                            do {
                                audioInputToAdd = try AVCaptureDeviceInput(device: audioDevice)
                            } catch {
                                Self.logger.warning("Audio input init failed; falling back to silent capture: \(error.localizedDescription, privacy: .public)")
                            }
                        } else {
                            Self.logger.warning("No audio capture device available; falling back to silent capture")
                        }
                    }
                } else {
                    Self.logger.info("Microphone not authorized; configuring video-only silent capture")
                }

                let formatCandidates = Self.videoFormatCandidates(for: device)
                let formatSelection = CaptureVideoFormatSelector.select(
                    from: formatCandidates,
                    target: self.targetVideoProfile
                )

                self.session.beginConfiguration()
                if let currentVideoInput = self.currentVideoInput {
                    self.session.removeInput(currentVideoInput)
                }
                guard self.session.canAddInput(videoInput) else {
                    self.session.commitConfiguration()
                    throw CameraError.inputUnavailable
                }
                self.session.addInput(videoInput)
                self.currentVideoInput = videoInput

                var audioInputAttached = false
                if resolvedMicAuthorized {
                    if !existingAudioInputs.isEmpty {
                        audioInputAttached = true
                    } else if let audioInputToAdd, self.session.canAddInput(audioInputToAdd) {
                        self.session.addInput(audioInputToAdd)
                        audioInputAttached = true
                    } else if hasAudioDevice {
                        Self.logger.warning("Session could not add audio input; falling back to silent capture")
                    }
                } else {
                    for existingAudio in existingAudioInputs {
                        self.session.removeInput(existingAudio)
                    }
                }
                self.session.automaticallyConfiguresApplicationAudioSession = audioInputAttached

                self.output.movieFragmentInterval = Self.movieFragmentInterval
                self.output.minFreeDiskSpaceLimit = CaptureStoragePolicy.default.avFoundationMinFreeDiskSpaceBytes
                if !self.session.outputs.contains(where: { $0 === self.output }) {
                    guard self.session.canAddOutput(self.output) else {
                        self.session.commitConfiguration()
                        throw CameraError.outputUnavailable
                    }
                    self.session.addOutput(self.output)
                }
                if !self.session.outputs.contains(where: { $0 === self.videoDataOutput }) {
                    self.videoDataOutput.alwaysDiscardsLateVideoFrames = true
                    self.videoDataOutput.videoSettings = [
                        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    ]
                    self.videoDataOutput.setSampleBufferDelegate(self, queue: self.frameDeliveryQueue)
                    guard self.session.canAddOutput(self.videoDataOutput) else {
                        self.session.commitConfiguration()
                        throw CameraError.outputUnavailable
                    }
                    self.session.addOutput(self.videoDataOutput)
                }

                let appliedFormat = self.applyVideoFormatSelectionOnSessionQueue(
                    formatSelection,
                    to: device
                )
                self.session.commitConfiguration()
                self.configureVideoDataOutputNativeOrientationOnSessionQueue()
                let orientationSnapshot = self.currentOrientationSnapshot()
                self.applyMovieOutputOrientationOnSessionQueue(
                    angle: CGFloat(orientationSnapshot.effectiveCaptureAngle),
                    isFrontCamera: device.position == .front
                )
                if !self.session.isRunning { self.session.startRunning() }

                let dimensions = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
                let actualFPS = Self.framesPerSecond(
                    for: device.activeVideoMinFrameDuration,
                    fallback: appliedFormat.expectedFPS
                )
                let finalFallbackReason: CaptureVideoFallbackReason?
                if let existingFallback = appliedFormat.fallbackReason {
                    finalFallbackReason = existingFallback
                } else if actualFPS < self.targetVideoProfile.preferredFPS {
                    finalFallbackReason = .formatConfigurationFailed
                } else {
                    finalFallbackReason = nil
                }
                let resolvedVideoProfile = CaptureVideoProfileMetadata(
                    width: dimensions.width,
                    height: dimensions.height,
                    targetFPS: self.targetVideoProfile.preferredFPS,
                    actualFPS: actualFPS,
                    fallbackReason: finalFallbackReason
                )
                let resolvedAudioStatus = CaptureAudioStatus.resolve(
                    microphoneAuthorized: resolvedMicAuthorized,
                    hasAudioDevice: hasAudioDevice,
                    audioInputAttached: audioInputAttached
                )
                if resolvedAudioStatus.isSilent {
                    Self.logger.info("Capture configured in silent mode (reason=\(resolvedAudioStatus.reason?.rawValue ?? "unknown", privacy: .public))")
                }
                if let reason = resolvedVideoProfile.fallbackReason {
                    Self.logger.warning("Capture format fallback active: \(dimensions.width)x\(dimensions.height) @ \(actualFPS)fps (target=\(self.targetVideoProfile.preferredFPS)fps, reason=\(reason.rawValue, privacy: .public))")
                } else {
                    Self.logger.info("Capture format configured: \(dimensions.width)x\(dimensions.height) @ \(actualFPS)fps")
                }

                let estimatedBitRate = self.estimatedVideoBitRateOnSessionQueue()
                let minZoom = device.minAvailableVideoZoomFactor
                let maxZoom = min(device.maxAvailableVideoZoomFactor, 15)
                let currentExposureLocked = device.exposureMode == .locked
                let currentWhiteBalanceLocked = device.whiteBalanceMode == .locked
                DispatchQueue.main.async {
                    self.configuredVideoBitRate = estimatedBitRate
                    self.isConfiguredFlag = true
                    self.audioStatus = resolvedAudioStatus
                    self.activeVideoProfile = resolvedVideoProfile
                    self.videoFormatFallbackReason = resolvedVideoProfile.fallbackReason
                    self.isThermalFrameRateThrottled = false
                    self.preThermalVideoProfile = nil
                    self.activeFormatLabel = resolvedVideoProfile.formatSummary
                    self.exposureLocked = currentExposureLocked
                    self.whiteBalanceLocked = currentWhiteBalanceLocked
                    self.minimumZoomFactor = minZoom
                    self.maximumZoomFactor = max(minZoom, maxZoom)
                    self.zoomFactor = min(max(device.videoZoomFactor, minZoom), maxZoom)
                    self.activeSlotID = slot.id
                    self.installRotationCoordinatorOnMain(for: device)
                    self.state = .ready
                }
            } catch {
                Self.logger.error("Camera configuration failed: \(error.localizedDescription, privacy: .public)")
                DispatchQueue.main.async {
                    self.state = .failed(Self.cameraErrorMessage(error))
                }
            }
        }
    }

    private func applyVideoFormatSelectionOnSessionQueue(
        _ selection: CaptureVideoFormatSelection,
        to device: AVCaptureDevice
    ) -> (expectedFPS: Int, fallbackReason: CaptureVideoFallbackReason?) {
        guard
            let index = selection.candidateIndex,
            device.formats.indices.contains(index),
            session.canSetSessionPreset(.inputPriority)
        else {
            applyFallbackSessionPresetOnSessionQueue()
            return (selection.selectedFPS, selection.fallbackReason ?? .presetFallback)
        }

        let chosenFormat = device.formats[index]
        guard let frameDuration = Self.clampedFrameDuration(for: selection.selectedFPS, in: chosenFormat) else {
            Self.logger.warning("Selected camera format lacked valid CMTime duration for \(selection.selectedFPS)fps; falling back to session preset")
            applyFallbackSessionPresetOnSessionQueue()
            return (targetVideoProfile.fallbackFPS, .formatConfigurationFailed)
        }

        session.sessionPreset = .inputPriority
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            device.activeFormat = chosenFormat
            device.activeVideoMinFrameDuration = frameDuration
            device.activeVideoMaxFrameDuration = frameDuration
            return (selection.selectedFPS, selection.fallbackReason)
        } catch {
            Self.logger.warning("Camera lock/format update failed for \(selection.selectedFPS)fps; falling back to session preset: \(error.localizedDescription, privacy: .public)")
            applyFallbackSessionPresetOnSessionQueue()
            return (targetVideoProfile.fallbackFPS, .formatConfigurationFailed)
        }
    }

    private func applyFallbackSessionPresetOnSessionQueue() {
        if session.canSetSessionPreset(.hd1920x1080) {
            session.sessionPreset = .hd1920x1080
        } else if session.canSetSessionPreset(.high) {
            session.sessionPreset = .high
        }
    }

    private static func videoFormatCandidates(for device: AVCaptureDevice) -> [CaptureVideoFormatCandidate] {
        device.formats.enumerated().compactMap { index, format in
            guard CMFormatDescriptionGetMediaType(format.formatDescription) == kCMMediaType_Video else {
                return nil
            }
            let dimensions = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            let subType = CMFormatDescriptionGetMediaSubType(format.formatDescription)
            let isStandardSDR8Bit =
                subType == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
                || subType == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
            let ranges = format.videoSupportedFrameRateRanges.map {
                CaptureFrameRateRange(
                    minFrameRate: $0.minFrameRate,
                    maxFrameRate: $0.maxFrameRate
                )
            }
            return CaptureVideoFormatCandidate(
                index: index,
                width: dimensions.width,
                height: dimensions.height,
                frameRateRanges: ranges,
                isStandardSDR8Bit: isStandardSDR8Bit,
                isBinned: format.isVideoBinned,
                supportsAutoStabilization: format.isVideoStabilizationModeSupported(.auto),
                fieldOfView: format.videoFieldOfView,
                maxZoomFactor: Double(format.videoMaxZoomFactor)
            )
        }
    }

    private static func clampedFrameDuration(
        for fps: Int,
        in format: AVCaptureDevice.Format
    ) -> CMTime? {
        let desired = CMTime(value: 1, timescale: CMTimeScale(max(1, fps)))
        let tolerance = CaptureFrameRateRange.frameRateTolerance
        for range in format.videoSupportedFrameRateRanges {
            guard
                range.minFrameRate.isFinite,
                range.maxFrameRate.isFinite,
                range.minFrameRate <= range.maxFrameRate,
                (range.minFrameRate - tolerance) <= Double(fps),
                Double(fps) <= (range.maxFrameRate + tolerance),
                range.minFrameDuration.isValid,
                !range.minFrameDuration.isIndefinite,
                range.maxFrameDuration.isValid,
                !range.maxFrameDuration.isIndefinite
            else { continue }
            let clamped = CMTimeMaximum(range.minFrameDuration, CMTimeMinimum(desired, range.maxFrameDuration))
            if clamped.isValid,
               !clamped.isIndefinite,
               clamped.seconds > 0,
               CMTimeCompare(clamped, range.minFrameDuration) >= 0,
               CMTimeCompare(clamped, range.maxFrameDuration) <= 0 {
                return clamped
            }
        }
        return nil
    }

    private func beginSegment(at url: URL, reset: Bool) {
        currentSegmentURL = url
        currentSegmentStartElapsed = elapsedSeconds
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: url)
        if isSimulatedUITest {
            state = .recording
            startTimer()
            return
        }
        let orientationSnapshot = currentOrientationSnapshot()
        sessionQueue.async { [weak self] in
            guard let self, let connection = self.output.connection(with: .video) else {
                DispatchQueue.main.async {
                    self?.captureActive = false
                    self?.unlockCaptureOrientationAfterSession(applyToOutput: false)
                    self?.state = .failed("相机视频连接不可用，未开始录像。")
                }
                return
            }
            self.applyMovieOutputOrientationOnSessionQueue(
                angle: CGFloat(orientationSnapshot.effectiveCaptureAngle),
                isFrontCamera: orientationSnapshot.isFrontCamera
            )
            if connection.isVideoStabilizationSupported {
                connection.preferredVideoStabilizationMode = .auto
            }
            Self.logger.info("Starting movie segment (reset=\(reset, privacy: .public), rotation=\(Int(orientationSnapshot.effectiveCaptureAngle), privacy: .public))")
            self.output.startRecording(to: url, recordingDelegate: self)
        }
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, self.state == .recording else { return }
            self.elapsedSeconds += 1
        }
    }

    private func finishSimulatedSegment(action: PendingStopAction) {
        guard let url = currentSegmentURL else {
            if action == .finish { finalizeRecording() }
            else { state = .paused }
            return
        }
        simulatedTask?.cancel()
        simulatedTask = Task { [weak self] in
            let succeeded = await Self.makeSimulatedRecording(at: url)
            guard let self, !Task.isCancelled else { return }
            await MainActor.run {
                self.completeSegment(url: url, succeeded: succeeded, action: action)
            }
        }
    }

    @MainActor
    private func completeSegment(
        url: URL,
        succeeded: Bool,
        action: PendingStopAction,
        failureMessage: String? = nil
    ) {
        let duration = max(0, Double(elapsedSeconds - currentSegmentStartElapsed))
        if succeeded { segments.append(url) }
        onSegmentFinished?(url, succeeded, duration)
        currentSegmentURL = nil
        pendingStopAction = nil
        switch action {
        case .pause:
            if !succeeded {
                captureActive = false
                timer?.invalidate()
                timer = nil
                unlockCaptureOrientationAfterSession()
            }
            state = succeeded ? .paused : .failed(failureMessage ?? "录像分段保存失败，请检查存储空间。")
        case .finish:
            if succeeded || !segments.isEmpty { finalizeRecording() }
            else {
                captureActive = false
                timer?.invalidate()
                timer = nil
                unlockCaptureOrientationAfterSession()
                state = .failed(failureMessage ?? "录像文件写入失败，请检查存储空间后重试。")
            }
        }
    }

    private func finalizeRecording() {
        guard !finalizationInFlight else { return }
        finalizationInFlight = true
        timer?.invalidate()
        timer = nil
        captureActive = false
        state = .finalizing
        motionLock.lock()
        let report = motionAcc.report(duration: elapsedSeconds, shotCount: liveShotCount)
        motionLock.unlock()
        lastMotionReport = report

        let sourceSegments = segments
        let destination = exportURL
        Task { [weak self] in
            let merged = await Self.mergeSegments(sourceSegments, outputURL: destination)
            await MainActor.run {
                guard let self else { return }
                self.finalizationInFlight = false
                self.unlockCaptureOrientationAfterSession()
                guard let merged else {
                    self.state = .failed("录像分段合并失败，原始分段仍保留在本地。")
                    return
                }
                Self.logger.info("Recording finished (\(sourceSegments.count) segment(s))")
                self.state = .ready
                self.onRecordingFinished?(merged)
            }
        }
    }

    private func installSimulatedSlot() {
        availableSlots = [CameraSlot(
            id: "kwils-ui-camera",
            name: "自动化测试镜头",
            detail: "DEBUG UI 模拟；不代表真实相机",
            position: .back,
            zoomLabel: "1x"
        )]
        activeSlotID = availableSlots[0].id
        let profile = simulatedVideoProfile ?? CaptureVideoProfileMetadata(
            width: targetVideoProfile.width,
            height: targetVideoProfile.height,
            targetFPS: targetVideoProfile.preferredFPS,
            actualFPS: targetVideoProfile.preferredFPS,
            fallbackReason: nil
        )
        audioStatus = simulatedAudioStatus
        activeVideoProfile = profile
        videoFormatFallbackReason = profile.fallbackReason
        activeFormatLabel = profile.formatSummary
        isLandscapeCapture = currentOrientationSnapshot().isLandscapeCapture
        minimumZoomFactor = 0.5
        maximumZoomFactor = 5
        zoomFactor = 1
        isConfiguredFlag = true
        state = .ready
    }

    private func applyPerceptionOverlay(_ overlay: PerceptionOverlayState) {
        bodyPoseSegments = overlay.poseSegments.map {
            PoseSegment(start: $0.start.cgPoint, end: $0.end.cgPoint)
        }
        subjectBox = overlay.players.first?.boundingBox.cgRect
        trajectoryPoints = overlay.shuttle.hasReliablePosition
            ? overlay.shuttle.trail.map(\.cgPoint)
            : nil
        if overlay.shuttle.state == .detected { liveShotCount += 1 }
        guard captureActive else { return }
        motionLock.lock()
        motionAcc.observe(subjectBox)
        motionLock.unlock()
    }

    private func copyLatestFrame() -> CVPixelBuffer? {
        latestFrameLock.lock()
        defer { latestFrameLock.unlock() }
        return latestFrame
    }

    private func copyLatestFrameState() -> (pixelBuffer: CVPixelBuffer, orientation: PerceptionImageOrientation, mirrored: Bool)? {
        latestFrameLock.lock()
        defer { latestFrameLock.unlock() }
        guard let latestFrame else { return nil }
        return (latestFrame, latestFrameOrientation, latestFrameMirrored)
    }

    private func currentOrientationSnapshot() -> CaptureOrientationController {
        orientationLock.lock()
        defer { orientationLock.unlock() }
        return orientationController
    }

    private func installRotationCoordinatorOnMain(for device: AVCaptureDevice) {
        previewRotationObservation?.invalidate()
        captureRotationObservation?.invalidate()
        previewRotationObservation = nil
        captureRotationObservation = nil
        activeVideoDevice = device

        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        rotationCoordinator = coordinator

        applyOrientationSample(
            captureAngle: Double(coordinator.videoRotationAngleForHorizonLevelCapture),
            previewAngle: Double(coordinator.videoRotationAngleForHorizonLevelPreview),
            isFrontCamera: device.position == .front
        )

        previewRotationObservation = coordinator.observe(
            \.videoRotationAngleForHorizonLevelPreview,
            options: [.new]
        ) { [weak self] _, change in
            guard let newAngle = change.newValue else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.handleLivePreviewAngleOnMain(Double(newAngle))
            }
        }

        captureRotationObservation = coordinator.observe(
            \.videoRotationAngleForHorizonLevelCapture,
            options: [.new]
        ) { [weak self] _, change in
            guard let newAngle = change.newValue else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.applyOrientationSample(captureAngle: Double(newAngle))
            }
        }
    }

    private func teardownRotationCoordinatorOnMain(clearDevice: Bool) {
        let teardown = { [weak self] in
            guard let self else { return }
            self.previewRotationObservation?.invalidate()
            self.captureRotationObservation?.invalidate()
            self.previewRotationObservation = nil
            self.captureRotationObservation = nil
            self.rotationCoordinator = nil
            if clearDevice {
                self.activeVideoDevice = nil
            }
        }
        if Thread.isMainThread {
            teardown()
        } else {
            DispatchQueue.main.async(execute: teardown)
        }
    }

    private func handleLivePreviewAngleOnMain(_ angle: Double) {
        let previewAngle: Double
        let label: String
        let isLandscape: Bool
        let controlDegrees: Double
        let overlayOrientation: PerceptionImageOrientation

        orientationLock.lock()
        previewAngle = orientationController.updatePreviewAngle(angle)
        label = orientationController.orientationStatusLabel
        isLandscape = orientationController.isLandscapeCapture
        controlDegrees = orientationController.controlRotationDegrees
        overlayOrientation = PerceptionImageOrientation(
            rotationAngle: CGFloat(orientationController.previewRelativeRotationAngle)
        )
        orientationLock.unlock()

        publishOrientationStateOnMain(
            label: label,
            isLandscape: isLandscape,
            controlDegrees: controlDegrees,
            overlayOrientation: overlayOrientation
        )
        if let previewLayer {
            applyPreviewRotationOnMain(angle: CGFloat(previewAngle), to: previewLayer)
        }
    }

    private func lockCaptureOrientationForSession() {
        let freshCaptureAngle: Double?
        if !isSimulatedUITest, Thread.isMainThread, let coordinator = rotationCoordinator {
            freshCaptureAngle = Double(coordinator.videoRotationAngleForHorizonLevelCapture)
        } else {
            freshCaptureAngle = nil
        }

        let label: String
        let isLandscape: Bool
        let controlDegrees: Double
        let overlayOrientation: PerceptionImageOrientation

        orientationLock.lock()
        if let freshCaptureAngle {
            _ = orientationController.updateLiveCaptureAngle(freshCaptureAngle)
        }
        _ = orientationController.lockForRecordingSession()
        label = orientationController.orientationStatusLabel
        isLandscape = orientationController.isLandscapeCapture
        controlDegrees = orientationController.controlRotationDegrees
        overlayOrientation = PerceptionImageOrientation(
            rotationAngle: CGFloat(orientationController.previewRelativeRotationAngle)
        )
        orientationLock.unlock()

        let publish: () -> Void = { [weak self] in
            self?.publishOrientationStateOnMain(
                label: label,
                isLandscape: isLandscape,
                controlDegrees: controlDegrees,
                overlayOrientation: overlayOrientation
            )
        }
        if Thread.isMainThread {
            publish()
        } else {
            DispatchQueue.main.async(execute: publish)
        }
    }

    private func unlockCaptureOrientationAfterSession(applyToOutput: Bool = true) {
        let update: CaptureOrientationController.CaptureAngleUpdate
        let isFront: Bool
        let label: String
        let isLandscape: Bool
        let controlDegrees: Double
        let overlayOrientation: PerceptionImageOrientation

        orientationLock.lock()
        update = orientationController.unlockAfterRecordingSession()
        isFront = orientationController.isFrontCamera
        label = orientationController.orientationStatusLabel
        isLandscape = orientationController.isLandscapeCapture
        controlDegrees = orientationController.controlRotationDegrees
        overlayOrientation = PerceptionImageOrientation(
            rotationAngle: CGFloat(orientationController.previewRelativeRotationAngle)
        )
        orientationLock.unlock()

        let publish: () -> Void = { [weak self] in
            self?.publishOrientationStateOnMain(
                label: label,
                isLandscape: isLandscape,
                controlDegrees: controlDegrees,
                overlayOrientation: overlayOrientation
            )
        }
        if Thread.isMainThread {
            publish()
        } else {
            DispatchQueue.main.async(execute: publish)
        }

        if applyToOutput, !isSimulatedUITest, update.shouldApplyToCaptureOutput {
            applyCaptureOutputOrientationAsync(angle: CGFloat(update.effectiveCaptureAngle), isFrontCamera: isFront)
        }
    }

    private func publishOrientationStateOnMain(
        label: String,
        isLandscape: Bool,
        controlDegrees: Double,
        overlayOrientation: PerceptionImageOrientation
    ) {
        if captureOrientationLabel != label { captureOrientationLabel = label }
        if isLandscapeCapture != isLandscape { isLandscapeCapture = isLandscape }
        if controlRotationDegrees != controlDegrees { controlRotationDegrees = controlDegrees }
        if previewOverlayOrientation != overlayOrientation { previewOverlayOrientation = overlayOrientation }
    }

    private func applyPreviewRotationOnMain(angle: CGFloat, to layer: AVCaptureVideoPreviewLayer) {
        guard let connection = layer.connection, connection.isVideoRotationAngleSupported(angle) else { return }
        if connection.videoRotationAngle != angle {
            connection.videoRotationAngle = angle
        }
    }

    private func applyCaptureOutputOrientationAsync(angle: CGFloat, isFrontCamera: Bool) {
        sessionQueue.async { [weak self] in
            self?.applyMovieOutputOrientationOnSessionQueue(angle: angle, isFrontCamera: isFrontCamera)
        }
    }

    private func configureVideoDataOutputNativeOrientationOnSessionQueue() {
        guard let connection = videoDataOutput.connection(with: .video) else { return }
        if connection.isVideoRotationAngleSupported(0) {
            connection.videoRotationAngle = 0
        }
        if connection.isVideoMirroringSupported {
            connection.isVideoMirrored = false
        }
    }

    private func applyMovieOutputOrientationOnSessionQueue(angle: CGFloat, isFrontCamera: Bool) {
        guard let connection = output.connection(with: .video) else { return }
        if connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
        if connection.isVideoMirroringSupported {
            connection.isVideoMirrored = isFrontCamera
        }
    }

    private static func cameraErrorMessage(_ error: Error) -> String {
        switch error {
        case CameraError.cameraUnavailable: "没有找到可用摄像头。"
        case CameraError.inputUnavailable: "相机正被其他服务占用，无法添加视频输入。"
        case CameraError.outputUnavailable: "无法建立录像输出，请关闭其他相机 App 后重试。"
        default: "相机初始化失败：\(error.localizedDescription)"
        }
    }

    private static func cameraSort(_ lhs: AVCaptureDevice, _ rhs: AVCaptureDevice) -> Bool {
        let leftPosition = lhs.position == .back ? 0 : lhs.position == .front ? 1 : 2
        let rightPosition = rhs.position == .back ? 0 : rhs.position == .front ? 1 : 2
        if leftPosition != rightPosition { return leftPosition < rightPosition }
        return cameraOrder(lhs.deviceType) < cameraOrder(rhs.deviceType)
    }

    private static func cameraOrder(_ type: AVCaptureDevice.DeviceType) -> Int {
        switch type {
        case .builtInUltraWideCamera: 0
        case .builtInWideAngleCamera: 1
        case .builtInTelephotoCamera: 2
        case .builtInDualWideCamera, .builtInTripleCamera, .builtInDualCamera: 3
        default: 4
        }
    }

    private static func cameraName(_ device: AVCaptureDevice) -> String {
        if device.position == .front { return "前置镜头" }
        switch device.deviceType {
        case .builtInUltraWideCamera: return "超广角"
        case .builtInTelephotoCamera: return "长焦"
        case .external: return "外接镜头"
        default: return "主镜头"
        }
    }

    private static func zoomLabel(_ device: AVCaptureDevice) -> String {
        if device.position == .front { return "前置" }
        switch device.deviceType {
        case .builtInUltraWideCamera: return "0.5x"
        case .builtInTelephotoCamera: return "2x"
        default: return "1x"
        }
    }

    private static func makeSimulatedSnapshot() async -> URL? {
        await Task.detached(priority: .userInitiated) {
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: 640, height: 360))
            let image = renderer.image { context in
                UIColor.black.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 640, height: 360))
                UIColor.systemGreen.withAlphaComponent(0.7).setStroke()
                context.cgContext.setLineWidth(4)
                context.stroke(CGRect(x: 90, y: 45, width: 460, height: 270))
            }
            guard
                let data = image.jpegData(compressionQuality: 0.9),
                let url = try? LocalVideoFiles.makeURL(prefix: "snapshot", fileExtension: "jpg")
            else { return nil }
            do {
                try data.write(to: url, options: .atomic)
                return url
            } catch {
                return nil
            }
        }.value
    }

    private static func makeSimulatedRecording(at url: URL) async -> Bool {
        await Task.detached(priority: .userInitiated) {
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? FileManager.default.removeItem(at: url)
                let writer = try AVAssetWriter(url: url, fileType: .mov)
                let settings: [String: Any] = [
                    AVVideoCodecKey: AVVideoCodecType.h264,
                    AVVideoWidthKey: 320,
                    AVVideoHeightKey: 180,
                ]
                let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
                input.expectsMediaDataInRealTime = false
                let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                    assetWriterInput: input,
                    sourcePixelBufferAttributes: [
                        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                        kCVPixelBufferWidthKey as String: 320,
                        kCVPixelBufferHeightKey as String: 180,
                    ]
                )
                guard writer.canAdd(input) else { return false }
                writer.add(input)
                guard writer.startWriting() else { return false }
                writer.startSession(atSourceTime: .zero)

                let context = CIContext(options: [.useSoftwareRenderer: true])
                for index in 0..<12 {
                    while !input.isReadyForMoreMediaData {
                        try? await Task.sleep(nanoseconds: 2_000_000)
                    }
                    guard let pool = adaptor.pixelBufferPool else { return false }
                    var buffer: CVPixelBuffer?
                    guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer else {
                        return false
                    }
                    let shade = CGFloat(index) / 12
                    let image = CIImage(color: CIColor(red: 0.04, green: 0.12 + shade * 0.18, blue: 0.08))
                        .cropped(to: CGRect(x: 0, y: 0, width: 320, height: 180))
                    context.render(image, to: buffer)
                    guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: 30)) else {
                        return false
                    }
                }
                input.markAsFinished()
                await writer.finishWriting()
                return writer.status == .completed && FileManager.default.fileExists(atPath: url.path)
            } catch {
                return false
            }
        }.value
    }
}

extension CameraRecorder: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(
        _ output: AVCaptureFileOutput,
        didStartRecordingTo fileURL: URL,
        from connections: [AVCaptureConnection]
    ) {
        DispatchQueue.main.async { [weak self] in
            self?.state = .recording
            self?.startTimer()
        }
    }

    func fileOutput(
        _ output: AVCaptureFileOutput,
        didFinishRecordingTo outputFileURL: URL,
        from connections: [AVCaptureConnection],
        error: Error?
    ) {
        let classification = Self.classifyFileOutputError(error)
        let failureMessage: String?
        switch classification {
        case .diskFull(savedSuccessfully: false):
            failureMessage = CaptureError.storageLow.localizedDescription
        default:
            failureMessage = nil
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            if case .diskFull = classification, self.pendingStopAction == nil {
                self.onAutoStopDetected?(.storageFull)
            }
            let action = self.pendingStopAction ?? .finish
            self.completeSegment(
                url: outputFileURL,
                succeeded: classification.succeeded,
                action: action,
                failureMessage: failureMessage
            )
            if let error, !classification.succeeded {
                Self.logger.error("Recording failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}

extension CameraRecorder: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let orientationSnapshot = currentOrientationSnapshot()
        let orientation = PerceptionImageOrientation(rotationAngle: CGFloat(orientationSnapshot.effectiveCaptureAngle))
        let mirrored = orientationSnapshot.isFrontCamera

        latestFrameLock.lock()
        latestFrame = pixelBuffer
        latestFrameOrientation = orientation
        latestFrameMirrored = mirrored
        let cameraID = activeSlotID ?? "ios-local-camera"
        latestFrameLock.unlock()

        perceptionCoordinator.receive(CapturedVideoFrame(
            pixelBuffer: pixelBuffer,
            presentationTime: CMSampleBufferGetPresentationTimeStamp(sampleBuffer),
            orientation: orientation,
            mirrored: mirrored,
            cameraID: cameraID
        ))
    }
}

final class CameraPreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer? { layer as? AVCaptureVideoPreviewLayer }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        previewLayer?.videoGravity = .resizeAspectFill
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = .black
        previewLayer?.videoGravity = .resizeAspectFill
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    var onPreviewLayerReady: (@MainActor (AVCaptureVideoPreviewLayer?) -> Void)? = nil

    func makeUIView(context: Context) -> CameraPreviewView {
        let view = CameraPreviewView()
        view.previewLayer?.session = session
        onPreviewLayerReady?(view.previewLayer)
        return view
    }

    func updateUIView(_ uiView: CameraPreviewView, context: Context) {
        if uiView.previewLayer?.session !== session {
            uiView.previewLayer?.session = session
        }
        onPreviewLayerReady?(uiView.previewLayer)
    }
}

private extension NormalizedPoint {
    var cgPoint: CGPoint { CGPoint(x: x, y: y) }
}
