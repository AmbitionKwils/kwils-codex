import Foundation

enum CaptureError: Error, Equatable, Sendable {
    case permissionDenied
    case cameraUnavailable
    case microphoneUnavailable
    case configurationFailed
    case storageLow
    case writeFailed
    case sessionInterrupted
    case deviceDisconnected
    case thermalWarning
    case unknown(String)
}

extension CaptureError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            "相机权限未授权，请在系统设置中允许 Kwils 访问相机。"
        case .cameraUnavailable:
            "相机当前不可用，请关闭其他相机应用后重试。"
        case .microphoneUnavailable:
            "麦克风当前不可用，请关闭其他录音应用后重试。"
        case .configurationFailed:
            "录像设备初始化失败，请重新准备相机。"
        case .storageLow:
            "本地可用存储不足，请至少保留 500MB 可用空间。"
        case .writeFailed:
            "录像文件写入失败，已完成的分段仍保留在本地。"
        case .sessionInterrupted:
            "录像被系统中断，Kwils 已保留成功写入的分段。"
        case .deviceDisconnected:
            "当前录像设备已断开。"
        case .thermalWarning:
            "设备温度过高，请等待设备降温后再录制。"
        case .unknown(let message):
            message
        }
    }

    var alertTitle: String {
        switch self {
        case .permissionDenied:
            "需要相机权限"
        case .storageLow:
            "存储空间不足"
        case .thermalWarning:
            "设备温度过高"
        default:
            "录像当前不可用"
        }
    }
}

/// Explicit reason why Kwils or the OS automatically ended an active recording.
enum CaptureAutoStopReason: String, Codable, Equatable, Sendable {
    case interruption
    case thermalCritical
    case storageLow
    case storageFull
    case mediaServicesReset
}

enum CaptureState: Equatable, Sendable {
    case idle
    case requestingPermission
    case preparing
    case ready
    case recording
    case paused
    case finishing
    case saved
    case interrupted
    case failed(CaptureError)

    var isActiveCapture: Bool {
        switch self {
        case .recording, .paused, .finishing:
            true
        default:
            false
        }
    }
}

struct CaptureStateMachine {
    enum TransitionError: Error, Equatable {
        case invalid(from: CaptureState, to: CaptureState)
    }

    private(set) var state: CaptureState = .idle

    init(state: CaptureState = .idle) {
        self.state = state
    }

    mutating func transition(to next: CaptureState) throws {
        if state.kind == next.kind {
            state = next
            return
        }
        guard Self.allowedTransitions[state.kind]?.contains(next.kind) == true else {
            throw TransitionError.invalid(from: state, to: next)
        }
        state = next
    }

    private static let allowedTransitions: [CaptureState.Kind: Set<CaptureState.Kind>] = [
        .idle: [.requestingPermission, .preparing, .interrupted, .failed],
        .requestingPermission: [.preparing, .failed],
        .preparing: [.requestingPermission, .ready, .recording, .paused, .finishing, .failed, .interrupted],
        .ready: [.preparing, .recording, .failed, .interrupted],
        .recording: [.preparing, .paused, .finishing, .interrupted, .failed],
        .paused: [.preparing, .recording, .finishing, .interrupted, .failed],
        .finishing: [.saved, .ready, .interrupted, .failed],
        .saved: [.preparing, .recording, .ready, .failed],
        .interrupted: [.preparing, .ready, .failed],
        .failed: [.preparing, .requestingPermission, .ready],
    ]
}

private extension CaptureState {
    enum Kind: Hashable {
        case idle
        case requestingPermission
        case preparing
        case ready
        case recording
        case paused
        case finishing
        case saved
        case interrupted
        case failed
    }

    var kind: Kind {
        switch self {
        case .idle: .idle
        case .requestingPermission: .requestingPermission
        case .preparing: .preparing
        case .ready: .ready
        case .recording: .recording
        case .paused: .paused
        case .finishing: .finishing
        case .saved: .saved
        case .interrupted: .interrupted
        case .failed: .failed
        }
    }
}

/// Tracks camera capture and preview rotation angles for portrait-locked UI
/// recording (Scheme B with `AVCaptureDevice.RotationCoordinator`).
///
/// The capture angle updates freely while framing so holding the phone sideways
/// records upright landscape video, then locks across an entire recording
/// session (including pause/resume segments) so every segment shares a single
/// `preferredTransform` when merged.
struct CaptureOrientationController: Equatable, Sendable {
    static let defaultPortraitAngle: Double = 90

    struct CaptureAngleUpdate: Equatable, Sendable {
        let effectiveCaptureAngle: Double
        let shouldApplyToCaptureOutput: Bool
    }

    private(set) var liveCaptureAngle: Double
    private(set) var previewAngle: Double
    private(set) var lockedCaptureAngle: Double?
    private(set) var isFrontCamera: Bool

    init(
        liveCaptureAngle: Double = CaptureOrientationController.defaultPortraitAngle,
        previewAngle: Double = CaptureOrientationController.defaultPortraitAngle,
        isFrontCamera: Bool = false
    ) {
        self.liveCaptureAngle = Self.normalizedRightAngle(liveCaptureAngle)
        self.previewAngle = Self.normalizedRightAngle(previewAngle)
        self.lockedCaptureAngle = nil
        self.isFrontCamera = isFrontCamera
    }

    /// Angle applied to the movie file output and downstream frame orientation.
    var effectiveCaptureAngle: Double {
        lockedCaptureAngle ?? liveCaptureAngle
    }

    var isCaptureAngleLocked: Bool {
        lockedCaptureAngle != nil
    }

    var isLandscapeCapture: Bool {
        effectiveCaptureAngle == 0 || effectiveCaptureAngle == 180
    }

    /// Short Chinese status pill for the Record top bar and settings sheet.
    var orientationStatusLabel: String {
        let base = isLandscapeCapture ? "横屏" : "竖屏"
        return isCaptureAngleLocked ? "\(base) · 已锁定" : base
    }

    /// Clockwise rotation angle in `{0, 90, 180, 270}` needed to map an upright
    /// capture-oriented frame into the preview layer's coordinate space.
    var previewRelativeRotationAngle: Double {
        Self.relativeAngle(
            previewAngle: previewAngle,
            captureAngle: effectiveCaptureAngle,
            isFrontCamera: isFrontCamera
        )
    }

    /// Signed SwiftUI `.rotationEffect` angle in `{-90, 0, 90, 180}` so icons
    /// in the portrait-locked UI stay upright when the user holds the phone
    /// sideways, without altering layout geometry. Follows live device hold.
    var controlRotationDegrees: Double {
        let clockwise = Self.relativeAngle(
            previewAngle: previewAngle,
            captureAngle: liveCaptureAngle,
            isFrontCamera: isFrontCamera
        )
        return clockwise == 270 ? -90 : clockwise
    }

    /// Updates the live horizon-level capture angle from `RotationCoordinator`.
    /// While a recording session is locked, the live angle is still tracked for
    /// UI controls and post-session sync, while the capture output stays frozen.
    @discardableResult
    mutating func updateLiveCaptureAngle(_ angle: Double) -> CaptureAngleUpdate {
        let normalized = Self.normalizedRightAngle(angle)
        liveCaptureAngle = normalized
        if let lockedCaptureAngle {
            return CaptureAngleUpdate(
                effectiveCaptureAngle: lockedCaptureAngle,
                shouldApplyToCaptureOutput: false
            )
        }
        return CaptureAngleUpdate(
            effectiveCaptureAngle: normalized,
            shouldApplyToCaptureOutput: true
        )
    }

    /// Updates the horizon-level preview angle from `RotationCoordinator`.
    @discardableResult
    mutating func updatePreviewAngle(_ angle: Double) -> Double {
        let normalized = Self.normalizedRightAngle(angle)
        previewAngle = normalized
        return normalized
    }

    /// Freezes the capture angle for the duration of a recording session
    /// (including across pause/resume segments). Calling again while already
    /// locked preserves the original session angle.
    @discardableResult
    mutating func lockForRecordingSession() -> Double {
        if let lockedCaptureAngle {
            return lockedCaptureAngle
        }
        lockedCaptureAngle = liveCaptureAngle
        return liveCaptureAngle
    }

    /// Releases the session lock and returns the latest live capture angle to
    /// re-apply to the movie output before the next session begins.
    @discardableResult
    mutating func unlockAfterRecordingSession() -> CaptureAngleUpdate {
        let previousEffective = effectiveCaptureAngle
        lockedCaptureAngle = nil
        return CaptureAngleUpdate(
            effectiveCaptureAngle: liveCaptureAngle,
            shouldApplyToCaptureOutput: previousEffective != liveCaptureAngle
        )
    }

    /// Re-initializes orientation tracking after switching to another camera
    /// device (only valid while not recording; preserves lock if unexpectedly
    /// called during an active session).
    mutating func resetForCamera(
        liveCaptureAngle: Double,
        previewAngle: Double,
        isFrontCamera: Bool
    ) {
        self.liveCaptureAngle = Self.normalizedRightAngle(liveCaptureAngle)
        self.previewAngle = Self.normalizedRightAngle(previewAngle)
        self.isFrontCamera = isFrontCamera
        if !isCaptureAngleLocked {
            lockedCaptureAngle = nil
        }
    }

    /// Normalizes any finite degree angle to the nearest right angle in
    /// `{0, 90, 180, 270}`. Non-finite values fall back to portrait (`90`).
    static func normalizedRightAngle(_ angle: Double) -> Double {
        guard angle.isFinite else { return defaultPortraitAngle }
        let wrapped = angle.truncatingRemainder(dividingBy: 360)
        let positive = wrapped < 0 ? wrapped + 360 : wrapped
        let quadrant = Int((positive / 90).rounded()) % 4
        return Double(quadrant * 90)
    }

    private static func relativeAngle(
        previewAngle: Double,
        captureAngle: Double,
        isFrontCamera: Bool
    ) -> Double {
        let raw = isFrontCamera ? (captureAngle - previewAngle) : (previewAngle - captureAngle)
        return normalizedRightAngle(raw)
    }
}

/// Whether a capture session records audio alongside video or intentionally
/// runs in video-only silent mode when microphone access/hardware is absent.
enum CaptureAudioMode: String, Codable, Equatable, Sendable {
    case withAudio = "with_audio"
    case silent = "silent"

    var isSilent: Bool { self == .silent }

    var shortLabel: String {
        switch self {
        case .withAudio: "有声"
        case .silent: "无声"
        }
    }
}

/// Explicit reason why a recording degraded to silent video-only capture.
enum CaptureAudioDegradationReason: String, Codable, Equatable, Sendable {
    case permissionDenied = "microphone_permission_denied"
    case deviceUnavailable = "microphone_unavailable"
    case inputConfigurationFailed = "audio_input_configuration_failed"

    var displayText: String {
        switch self {
        case .permissionDenied:
            "麦克风未授权，当前为无声录像"
        case .deviceUnavailable:
            "未检测到可用麦克风，当前为无声录像"
        case .inputConfigurationFailed:
            "麦克风通道暂不可用，当前为无声录像"
        }
    }

    var recordingNoteText: String {
        switch self {
        case .permissionDenied:
            "无声录像（未开启麦克风权限）"
        case .deviceUnavailable:
            "无声录像（麦克风设备不可用）"
        case .inputConfigurationFailed:
            "无声录像（麦克风通道不可用）"
        }
    }
}

/// Explicit audio capture status surfaced on the Record page, settings sheet,
/// clip metadata, and session manifest so silent capture is never silent-by-stealth.
struct CaptureAudioStatus: Codable, Equatable, Sendable {
    let mode: CaptureAudioMode
    let reason: CaptureAudioDegradationReason?

    static let withAudio = CaptureAudioStatus(mode: .withAudio, reason: nil)

    static func silent(_ reason: CaptureAudioDegradationReason) -> CaptureAudioStatus {
        CaptureAudioStatus(mode: .silent, reason: reason)
    }

    var isSilent: Bool { mode.isSilent }

    var pillLabel: String? {
        isSilent ? "无声" : nil
    }

    var settingsLabel: String {
        switch mode {
        case .withAudio:
            return "有声（麦克风已启用）"
        case .silent:
            switch reason {
            case .permissionDenied:
                return "无声（麦克风未授权）"
            case .deviceUnavailable:
                return "无声（麦克风不可用）"
            case .inputConfigurationFailed:
                return "无声（音频通道不可用）"
            case .none:
                return "无声"
            }
        }
    }

    var bannerHint: String? {
        guard isSilent else { return nil }
        return reason?.displayText ?? "当前为无声录像"
    }

    /// Resolves audio status from authorization and hardware attach state.
    static func resolve(
        microphoneAuthorized: Bool,
        hasAudioDevice: Bool,
        audioInputAttached: Bool
    ) -> CaptureAudioStatus {
        guard microphoneAuthorized else {
            return .silent(.permissionDenied)
        }
        guard hasAudioDevice else {
            return .silent(.deviceUnavailable)
        }
        guard audioInputAttached else {
            return .silent(.inputConfigurationFailed)
        }
        return .withAudio
    }

    /// Returns true when a foreground permission flip should re-configure the
    /// capture session to attach or detach the microphone input.
    static func shouldReconfigureForAuthorizationChange(
        currentStatus: CaptureAudioStatus,
        microphoneAuthorized: Bool
    ) -> Bool {
        if microphoneAuthorized {
            return currentStatus.mode == .silent && currentStatus.reason == .permissionDenied
        }
        return currentStatus.mode == .withAudio
    }
}

/// Clip-level metadata generated when saving a finished recording into the library.
struct CaptureRecordingMetadata: Equatable, Sendable {
    let title: String?
    let tags: [String]
    let reviewNotes: String
}

/// Pure metadata formatter so silent recordings are explicitly labeled on saved
/// clips while keeping with-audio clip metadata completely unchanged.
enum CaptureRecordingMetadataBuilder {
    static func build(
        recordingNumber: Int,
        audioStatus: CaptureAudioStatus,
        markerDescriptions: [String],
        isRecovered: Bool = false
    ) -> CaptureRecordingMetadata {
        let markerNotes = markerDescriptions.isEmpty
            ? nil
            : "录制标记：\(markerDescriptions.joined(separator: "、"))"
        let recoveryNote = isRecovered ? "异常中断自动恢复" : nil

        guard audioStatus.isSilent else {
            var tags = ["本地", "本机录像"]
            if isRecovered {
                tags.append("中断恢复")
            }
            if !markerDescriptions.isEmpty {
                tags.append("\(markerDescriptions.count) 个标记")
            }
            let notes = [recoveryNote, markerNotes].compactMap { $0 }.joined(separator: "；")
            return CaptureRecordingMetadata(
                title: nil,
                tags: tags,
                reviewNotes: notes
            )
        }

        let safeNumber = max(1, recordingNumber)
        var tags = ["本地", "本机录像", "无声"]
        if isRecovered {
            tags.append("中断恢复")
        }
        if !markerDescriptions.isEmpty {
            tags.append("\(markerDescriptions.count) 个标记")
        }
        let silentNote = audioStatus.reason?.recordingNoteText ?? "无声录像"
        let notes = [silentNote, recoveryNote, markerNotes].compactMap { $0 }.joined(separator: "；")
        return CaptureRecordingMetadata(
            title: "Kwils 本地录像 \(safeNumber) · 无声",
            tags: tags,
            reviewNotes: notes
        )
    }
}

/// Frame rate interval extracted from `AVFrameRateRange` for pure format selection.
struct CaptureFrameRateRange: Equatable, Sendable {
    /// Allows standard NTSC fractional rates (e.g. 59.94 / 29.97) to match 60 / 30 FPS targets
    /// without matching distinct rates like 50 or 24 FPS.
    static let frameRateTolerance: Double = 0.25

    let minFrameRate: Double
    let maxFrameRate: Double

    func supports(fps: Int) -> Bool {
        guard fps > 0, minFrameRate.isFinite, maxFrameRate.isFinite, minFrameRate <= maxFrameRate else {
            return false
        }
        let target = Double(fps)
        return (minFrameRate - Self.frameRateTolerance) <= target
            && target <= (maxFrameRate + Self.frameRateTolerance)
    }
}

/// Pure descriptor of an `AVCaptureDevice.Format` candidate.
struct CaptureVideoFormatCandidate: Equatable, Sendable {
    let index: Int
    let width: Int32
    let height: Int32
    let frameRateRanges: [CaptureFrameRateRange]
    let isStandardSDR8Bit: Bool
    let isBinned: Bool
    let supportsAutoStabilization: Bool
    let fieldOfView: Float
    let maxZoomFactor: Double

    func supports(fps: Int) -> Bool {
        frameRateRanges.contains { $0.supports(fps: fps) }
    }

    func tightestMaxFrameRateSupporting(fps: Int) -> Double {
        frameRateRanges
            .filter { $0.supports(fps: fps) }
            .map(\.maxFrameRate)
            .min() ?? .greatestFiniteMagnitude
    }
}

/// Desired resolution and frame rate target for local camera capture.
struct CaptureVideoTargetProfile: Equatable, Codable, Sendable {
    let width: Int32
    let height: Int32
    let preferredFPS: Int
    let fallbackFPS: Int

    /// Badminton default: 1080p60 reduces shuttlecock motion blur; falls back to 1080p30.
    static let badmintonDefault1080p60 = CaptureVideoTargetProfile(
        width: 1920,
        height: 1080,
        preferredFPS: 60,
        fallbackFPS: 30
    )
}

/// Recorded reason whenever the camera could not run at the preferred 1080p60 target.
enum CaptureVideoFallbackReason: String, Codable, Equatable, Sendable {
    case deviceDoesNotSupport60FPS = "device_60fps_unsupported"
    case resolutionUnavailable = "target_resolution_unavailable"
    case resolutionAndFrameRateUnavailable = "target_resolution_and_fps_unavailable"
    case formatConfigurationFailed = "format_configuration_failed"
    case presetFallback = "session_preset_fallback"
    case thermalThrottled = "thermal_throttled"

    var displayText: String {
        switch self {
        case .deviceDoesNotSupport60FPS:
            "当前镜头不支持 1080p60，已自动回退至 1080p30"
        case .resolutionUnavailable:
            "当前镜头不支持 1080p，已自动选择最接近规格"
        case .resolutionAndFrameRateUnavailable:
            "当前镜头不支持 1080p60，已回退至可用规格"
        case .formatConfigurationFailed:
            "1080p60 参数应用失败，已自动回退至 30 帧"
        case .presetFallback:
            "未匹配到 60 帧格式，已回退至系统 1080p30 预设"
        case .thermalThrottled:
            "设备温度偏高，已自动降帧至 30 帧保护录制"
        }
    }

    var pillLabel: String {
        switch self {
        case .resolutionUnavailable:
            "规格回退"
        case .thermalThrottled:
            "温控降帧"
        default:
            "已回退 30 帧"
        }
    }
}

/// Result of pure video format selection.
struct CaptureVideoFormatSelection: Equatable, Sendable {
    let candidateIndex: Int?
    let width: Int32
    let height: Int32
    let targetFPS: Int
    let selectedFPS: Int
    let fallbackReason: CaptureVideoFallbackReason?

    var didFallback: Bool { fallbackReason != nil }
}

/// Actual active video capture profile persisted on session manifests and shown in UI.
struct CaptureVideoProfileMetadata: Codable, Equatable, Sendable {
    let width: Int32
    let height: Int32
    let targetFPS: Int
    let actualFPS: Int
    let fallbackReason: CaptureVideoFallbackReason?

    var formatSummary: String {
        "\(width)x\(height) · \(actualFPS) FPS"
    }

    var compactPillLabel: String {
        "\(height)P / \(actualFPS)FPS"
    }

    var didFallback: Bool { fallbackReason != nil }
}

/// Deterministic, crash-safe video format selector targeting 1080p60 with explicit
/// 30fps / closest-resolution / preset fallbacks.
enum CaptureVideoFormatSelector {
    static func select(
        from candidates: [CaptureVideoFormatCandidate],
        target: CaptureVideoTargetProfile = .badmintonDefault1080p60
    ) -> CaptureVideoFormatSelection {
        let exactResolution = candidates.filter {
            $0.width == target.width && $0.height == target.height
        }

        if let preferred = bestCandidate(
            from: exactResolution.filter { $0.supports(fps: target.preferredFPS) },
            requestedFPS: target.preferredFPS
        ) {
            return CaptureVideoFormatSelection(
                candidateIndex: preferred.index,
                width: preferred.width,
                height: preferred.height,
                targetFPS: target.preferredFPS,
                selectedFPS: target.preferredFPS,
                fallbackReason: nil
            )
        }

        if let fallback30 = bestCandidate(
            from: exactResolution.filter { $0.supports(fps: target.fallbackFPS) },
            requestedFPS: target.fallbackFPS
        ) {
            return CaptureVideoFormatSelection(
                candidateIndex: fallback30.index,
                width: fallback30.width,
                height: fallback30.height,
                targetFPS: target.preferredFPS,
                selectedFPS: target.fallbackFPS,
                fallbackReason: .deviceDoesNotSupport60FPS
            )
        }

        if let closestPreferred = closestResolutionCandidate(
            from: candidates.filter { $0.supports(fps: target.preferredFPS) },
            target: target,
            requestedFPS: target.preferredFPS
        ) {
            return CaptureVideoFormatSelection(
                candidateIndex: closestPreferred.index,
                width: closestPreferred.width,
                height: closestPreferred.height,
                targetFPS: target.preferredFPS,
                selectedFPS: target.preferredFPS,
                fallbackReason: .resolutionUnavailable
            )
        }

        if let closestFallback = closestResolutionCandidate(
            from: candidates.filter { $0.supports(fps: target.fallbackFPS) },
            target: target,
            requestedFPS: target.fallbackFPS
        ) {
            return CaptureVideoFormatSelection(
                candidateIndex: closestFallback.index,
                width: closestFallback.width,
                height: closestFallback.height,
                targetFPS: target.preferredFPS,
                selectedFPS: target.fallbackFPS,
                fallbackReason: .resolutionAndFrameRateUnavailable
            )
        }

        return CaptureVideoFormatSelection(
            candidateIndex: nil,
            width: target.width,
            height: target.height,
            targetFPS: target.preferredFPS,
            selectedFPS: target.fallbackFPS,
            fallbackReason: .presetFallback
        )
    }

    private static func bestCandidate(
        from candidates: [CaptureVideoFormatCandidate],
        requestedFPS: Int
    ) -> CaptureVideoFormatCandidate? {
        candidates.min { isBetterFormat($0, $1, requestedFPS: requestedFPS) }
    }

    private static func closestResolutionCandidate(
        from candidates: [CaptureVideoFormatCandidate],
        target: CaptureVideoTargetProfile,
        requestedFPS: Int
    ) -> CaptureVideoFormatCandidate? {
        let targetArea = Int64(max(0, target.width)) * Int64(max(0, target.height))
        return candidates.min { lhs, rhs in
            let lhsArea = Int64(max(0, lhs.width)) * Int64(max(0, lhs.height))
            let rhsArea = Int64(max(0, rhs.width)) * Int64(max(0, rhs.height))
            let lhsDistance = abs(lhsArea - targetArea)
            let rhsDistance = abs(rhsArea - targetArea)
            if lhsDistance != rhsDistance {
                return lhsDistance < rhsDistance
            }
            if lhsArea != rhsArea {
                return lhsArea > rhsArea
            }
            return isBetterFormat(lhs, rhs, requestedFPS: requestedFPS)
        }
    }

    private static func isBetterFormat(
        _ lhs: CaptureVideoFormatCandidate,
        _ rhs: CaptureVideoFormatCandidate,
        requestedFPS: Int
    ) -> Bool {
        if lhs.isStandardSDR8Bit != rhs.isStandardSDR8Bit {
            return lhs.isStandardSDR8Bit
        }
        if lhs.isBinned != rhs.isBinned {
            return !lhs.isBinned
        }
        if lhs.supportsAutoStabilization != rhs.supportsAutoStabilization {
            return lhs.supportsAutoStabilization
        }
        let lhsCeiling = quantizedPositive(lhs.tightestMaxFrameRateSupporting(fps: requestedFPS), scale: 100)
        let rhsCeiling = quantizedPositive(rhs.tightestMaxFrameRateSupporting(fps: requestedFPS), scale: 100)
        if lhsCeiling != rhsCeiling {
            return lhsCeiling < rhsCeiling
        }
        let lhsFOV = quantizedPositive(Double(lhs.fieldOfView), scale: 10)
        let rhsFOV = quantizedPositive(Double(rhs.fieldOfView), scale: 10)
        if lhsFOV != rhsFOV {
            return lhsFOV > rhsFOV
        }
        let lhsZoom = quantizedPositive(lhs.maxZoomFactor, scale: 100)
        let rhsZoom = quantizedPositive(rhs.maxZoomFactor, scale: 100)
        if lhsZoom != rhsZoom {
            return lhsZoom > rhsZoom
        }
        return lhs.index < rhs.index
    }

    private static func quantizedPositive(_ value: Double, scale: Double) -> Int64 {
        guard value.isFinite, value > 0 else { return 0 }
        let scaled = (value * scale).rounded()
        guard scaled.isFinite, scaled < Double(Int64.max) else { return Int64.max }
        return Int64(scaled)
    }
}

/// Pure status banner copy formatter for Record readiness and save completion.
enum CaptureStatusBannerBuilder {
    static func readyNotice(
        audioStatus: CaptureAudioStatus,
        videoFallbackReason: CaptureVideoFallbackReason?
    ) -> String? {
        let silentNotice: String?
        if audioStatus.isSilent {
            if audioStatus.reason == .permissionDenied {
                silentNotice = "麦克风未授权，已切换为无声录像；可在设置中随时开启"
            } else {
                silentNotice = audioStatus.bannerHint ?? "当前为无声录像"
            }
        } else {
            silentNotice = nil
        }

        let fallbackNotice = videoFallbackReason?.displayText

        switch (silentNotice, fallbackNotice) {
        case (.some(let silent), .some(let fallback)):
            return "\(silent)；\(fallback)。"
        case (.some(let silent), .none):
            return "\(silent)。"
        case (.none, .some(let fallback)):
            return "\(fallback)。"
        case (.none, .none):
            return nil
        }
    }

    static func savedMessage(
        wasInterrupted: Bool,
        isSilent: Bool,
        analysisPersistenceMessage: String?
    ) -> String {
        let base: String
        switch (wasInterrupted, isSilent) {
        case (true, true):
            base = "中断前的无声录像已安全保存，可立即回放。"
        case (false, true):
            base = "无声录像已保存，可立即回放。"
        case (true, false):
            base = "中断前的录像已安全保存，可立即回放。"
        case (false, false):
            base = "录像已保存，可立即回放。"
        }
        if let analysisPersistenceMessage {
            return "\(base)\(analysisPersistenceMessage)"
        }
        return base
    }

    static func formatDuration(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let remainingSeconds = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, remainingSeconds)
        }
        return String(format: "%02d:%02d", minutes, remainingSeconds)
    }

    static func progressCheckpointLabel(
        elapsedSeconds: Int,
        gameTitle: String?,
        hasActiveScore: Bool
    ) -> String {
        let timeText = formatDuration(elapsedSeconds)
        if hasActiveScore,
           let trimmedTitle = gameTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
           !trimmedTitle.isEmpty {
            return "\(trimmedTitle) \(timeText)"
        }
        return timeText
    }

    static func autoStoppedSavedMessage(
        reason: CaptureAutoStopReason,
        progressLabel: String,
        isSilent: Bool,
        analysisPersistenceMessage: String?
    ) -> String {
        let clipLabel = isSilent ? "无声录像" : "录像"
        let base: String
        switch reason {
        case .storageLow:
            base = "可用存储即将耗尽，\(clipLabel)已安全保存到 \(progressLabel)，可立即回放。"
        case .storageFull:
            base = "存储空间已满，\(clipLabel)已安全保存到 \(progressLabel)，可立即回放。"
        case .thermalCritical:
            base = "设备温度过高，\(clipLabel)已安全保存到 \(progressLabel)，请待降温后再继续录制。"
        case .mediaServicesReset:
            base = "系统相机服务重置，中断前的\(clipLabel)已安全保存到 \(progressLabel)，可立即回放。"
        case .interruption:
            base = "中断前的\(clipLabel)已安全保存到 \(progressLabel)，可立即回放。"
        }
        if let analysisPersistenceMessage {
            return "\(base)\(analysisPersistenceMessage)"
        }
        return base
    }

    static func recoveryBannerMessage(
        importedCount: Int,
        latestDurationSeconds: Int,
        unmergeableCount: Int,
        emptyCount: Int
    ) -> String? {
        if importedCount == 1 {
            return "已自动恢复上次异常中断的录像（\(formatDuration(latestDurationSeconds))），可直接点击回放查看。"
        }
        if importedCount > 1 {
            return "已自动恢复 \(importedCount) 段异常中断的录像，可直接点击回放查看。"
        }
        if unmergeableCount > 0 {
            return "发现 \(unmergeableCount) 个异常中断的录像会话，部分分段无法自动合并，原始文件已保留在本地。"
        }
        if emptyCount > 0 {
            return "上次录像异常中断，未检测到可恢复的录像分段。"
        }
        return nil
    }
}
