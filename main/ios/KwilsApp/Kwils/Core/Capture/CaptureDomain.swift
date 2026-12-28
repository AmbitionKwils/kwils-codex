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
            "相机或麦克风权限未授权，请在系统设置中允许 Kwils 访问。"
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
