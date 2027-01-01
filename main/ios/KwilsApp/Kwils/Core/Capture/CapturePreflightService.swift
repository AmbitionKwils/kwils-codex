import Foundation

enum CaptureThermalState: String, Codable, Sendable {
    case nominal
    case fair
    case serious
    case critical

    init(processInfoState: ProcessInfo.ThermalState) {
        switch processInfoState {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: self = .fair
        }
    }

    var displayLabel: String {
        switch self {
        case .nominal: "温度正常"
        case .fair: "温度尚可"
        case .serious: "温度偏高"
        case .critical: "温度过高"
        }
    }
}

struct CapturePreflightSnapshot: Equatable, Sendable {
    var cameraAuthorized: Bool
    var microphoneAuthorized: Bool
    var sourceReady: Bool
    var availableStorageBytes: Int64?
    var sessionHealthy: Bool
    var hasActiveSession: Bool
    var thermalState: CaptureThermalState
    var remoteRequired: Bool
    var remoteReady: Bool
    var audioInputAvailable: Bool = true
}

enum CapturePreflightWarning: Equatable, Sendable {
    case thermalPressure
    case remoteDeviceUnavailable
    case silentRecording(CaptureAudioDegradationReason)
    case storageUnknown
    case lowStorage(availableBytes: Int64)
}

struct CapturePreflightResult: Equatable, Sendable {
    let blockingIssues: [CaptureError]
    let warnings: [CapturePreflightWarning]

    var canStart: Bool { blockingIssues.isEmpty }

    var silentRecordingReason: CaptureAudioDegradationReason? {
        for warning in warnings {
            if case .silentRecording(let reason) = warning {
                return reason
            }
        }
        return nil
    }

    var lowStorageBytes: Int64? {
        for warning in warnings {
            if case .lowStorage(let bytes) = warning {
                return bytes
            }
        }
        return nil
    }

    var isSilentRecording: Bool { silentRecordingReason != nil }

    func startBannerMessage(audioStatus: CaptureAudioStatus? = nil) -> String? {
        let hasThermal = warnings.contains(.thermalPressure)
        let lowStorageText = warnings.contains(.storageUnknown) ? "可用存储未知，请检查本机空间" : lowStorageBytes.map {
            "可用存储仅剩 \(CaptureStoragePolicy.formatStorage($0))，不足 200MB 时将自动安全保存"
        }
        let effectiveSilentReason: CaptureAudioDegradationReason?
        if let audioStatus, audioStatus.isSilent {
            effectiveSilentReason = audioStatus.reason ?? silentRecordingReason ?? .deviceUnavailable
        } else {
            effectiveSilentReason = silentRecordingReason
        }
        let base: String?
        switch (effectiveSilentReason, hasThermal) {
        case (.some, true):
            base = "当前为无声录像，且设备温度偏高；请留意系统温度。"
        case (.some(let reason), false):
            base = "\(reason.displayText)（无音频轨）。"
        case (.none, true):
            base = "设备温度偏高，本地录像可继续；请留意系统温度。"
        case (.none, false):
            base = nil
        }

        switch (base, lowStorageText) {
        case (.some(let existing), .some(let storage)):
            let trimmed = existing.hasSuffix("。") ? String(existing.dropLast()) : existing
            return "\(trimmed)；\(storage)。"
        case (.some(let existing), .none):
            return existing
        case (.none, .some(let storage)):
            return "\(storage)。"
        case (.none, .none):
            return nil
        }
    }

    func blockingMessage(availableStorageBytes: Int64? = nil) -> String? {
        guard let first = blockingIssues.first else { return nil }
        if first == .storageLow, let availableStorageBytes {
            return "本地可用存储不足（当前约剩 \(CaptureStoragePolicy.formatStorage(availableStorageBytes))），请至少保留 500MB 可用空间。"
        }
        return first.localizedDescription
    }
}

struct CapturePreflightService {
    static let minimumFreeSpaceBytes: Int64 = 500 * 1024 * 1024
    static let lowStorageWarningBytes: Int64 = 1000 * 1024 * 1024

    func evaluate(_ snapshot: CapturePreflightSnapshot) -> CapturePreflightResult {
        var blocking: [CaptureError] = []
        var warnings: [CapturePreflightWarning] = []
        if !snapshot.cameraAuthorized { blocking.append(.permissionDenied) }
        if !snapshot.microphoneAuthorized {
            warnings.append(.silentRecording(.permissionDenied))
        } else if !snapshot.audioInputAvailable {
            warnings.append(.silentRecording(.deviceUnavailable))
        }
        if !snapshot.sourceReady { blocking.append(.cameraUnavailable) }
        if let bytes = snapshot.availableStorageBytes {
            if bytes < Self.minimumFreeSpaceBytes {
                blocking.append(.storageLow)
            } else if bytes < Self.lowStorageWarningBytes {
                warnings.append(.lowStorage(availableBytes: bytes))
            }
        } else {
            warnings.append(.storageUnknown)
        }
        if !snapshot.sessionHealthy { blocking.append(.configurationFailed) }
        if snapshot.hasActiveSession { blocking.append(.unknown("已有录像会话正在处理中，请先完成当前录像。")) }
        if snapshot.thermalState == .critical { blocking.append(.thermalWarning) }
        if snapshot.thermalState == .serious { warnings.append(.thermalPressure) }
        if snapshot.remoteRequired && !snapshot.remoteReady { warnings.append(.remoteDeviceUnavailable) }
        return CapturePreflightResult(blockingIssues: unique(blocking), warnings: warnings)
    }

    private func unique(_ errors: [CaptureError]) -> [CaptureError] {
        errors.reduce(into: []) { result, error in
            if !result.contains(error) { result.append(error) }
        }
    }
}

/// Severity level for local storage capacity before and during recording.
enum CaptureStorageLevel: String, Codable, Equatable, Sendable {
    case unknown
    case healthy
    case warning
    case critical
}

/// Action decided by `CaptureStoragePolicy` during active capture.
enum CaptureStorageAction: Equatable, Sendable {
    case none
    case warn(availableBytes: Int64, message: String)
    case safeStop(availableBytes: Int64, message: String)
}

/// Pure, deterministic storage threshold and in-recording protection policy.
struct CaptureStoragePolicy: Equatable, Sendable {
    let preflightBlockBytes: Int64
    let preflightWarningBytes: Int64
    let inRecordingWarningBytes: Int64
    let inRecordingCriticalBytes: Int64
    let avFoundationMinFreeDiskSpaceBytes: Int64
    let monitorIntervalSeconds: Int

    static let `default` = CaptureStoragePolicy(
        preflightBlockBytes: CapturePreflightService.minimumFreeSpaceBytes,
        preflightWarningBytes: CapturePreflightService.lowStorageWarningBytes,
        inRecordingWarningBytes: 1024 * 1024 * 1024,
        inRecordingCriticalBytes: 200 * 1024 * 1024,
        avFoundationMinFreeDiskSpaceBytes: 150 * 1024 * 1024,
        monitorIntervalSeconds: 5
    )

    init(
        preflightBlockBytes: Int64 = CapturePreflightService.minimumFreeSpaceBytes,
        preflightWarningBytes: Int64 = CapturePreflightService.lowStorageWarningBytes,
        inRecordingWarningBytes: Int64 = 1024 * 1024 * 1024,
        inRecordingCriticalBytes: Int64 = 200 * 1024 * 1024,
        avFoundationMinFreeDiskSpaceBytes: Int64 = 150 * 1024 * 1024,
        monitorIntervalSeconds: Int = 5
    ) {
        self.preflightBlockBytes = max(0, preflightBlockBytes)
        self.preflightWarningBytes = max(self.preflightBlockBytes, preflightWarningBytes)
        self.inRecordingCriticalBytes = max(0, inRecordingCriticalBytes)
        self.inRecordingWarningBytes = max(self.inRecordingCriticalBytes, inRecordingWarningBytes)
        self.avFoundationMinFreeDiskSpaceBytes = max(0, avFoundationMinFreeDiskSpaceBytes)
        self.monitorIntervalSeconds = max(1, monitorIntervalSeconds)
    }

    func shouldSampleStorage(elapsedSeconds: Int) -> Bool {
        elapsedSeconds > 0 && elapsedSeconds % monitorIntervalSeconds == 0
    }

    func level(for availableBytes: Int64?, isRecording: Bool) -> CaptureStorageLevel {
        guard let availableBytes else { return .unknown }
        let safeBytes = max(0, availableBytes)
        if isRecording {
            if safeBytes < inRecordingCriticalBytes { return .critical }
            if safeBytes < inRecordingWarningBytes { return .warning }
            return .healthy
        }
        if safeBytes < preflightBlockBytes { return .critical }
        if safeBytes < preflightWarningBytes { return .warning }
        return .healthy
    }

    func evaluateInRecording(
        availableBytes: Int64?,
        previousLevel: CaptureStorageLevel
    ) -> (level: CaptureStorageLevel, action: CaptureStorageAction) {
        guard let availableBytes else { return (.unknown, .none) }
        let safeBytes = max(0, availableBytes)
        let nextLevel = level(for: safeBytes, isRecording: true)
        switch nextLevel {
        case .critical:
            guard previousLevel != .critical else {
                return (.critical, .none)
            }
            let message = "可用存储仅剩 \(Self.formatStorage(safeBytes))，正在安全停止并保存当前录像。"
            return (.critical, .safeStop(availableBytes: safeBytes, message: message))
        case .warning:
            guard previousLevel == .healthy || previousLevel == .unknown else {
                return (.warning, .none)
            }
            let thresholdLabel = Self.formatStorage(inRecordingCriticalBytes)
            let message = "可用存储偏低（剩余 \(Self.formatStorage(safeBytes))），低于 \(thresholdLabel) 时将自动安全保存。"
            return (.warning, .warn(availableBytes: safeBytes, message: message))
        case .healthy, .unknown:
            return (nextLevel, .none)
        }
    }

    static func measuredBitRate(bytes: Int64, seconds: Double) -> Double? {
        guard bytes > 0, seconds.isFinite, seconds >= 2 else { return nil }
        return Double(bytes) * 8 / seconds
    }

    func remainingSeconds(availableBytes: Int64?, bitsPerSecond: Double?) -> Int? {
        guard let availableBytes, let bitsPerSecond,
              bitsPerSecond.isFinite, bitsPerSecond > 0 else { return nil }
        let usable = max(0, availableBytes) - inRecordingCriticalBytes
        return Int(exactly: (Double(max(0, usable)) * 8 / bitsPerSecond).rounded(.down))
    }

    func summary(availableBytes: Int64?, bitsPerSecond: Double?, isRecording: Bool) -> String {
        guard let availableBytes else { return "可用存储未知" }
        let space = Self.formatStorage(availableBytes)
        if level(for: availableBytes, isRecording: isRecording) == .critical {
            return "空间不足 · \(space)"
        }
        guard let seconds = remainingSeconds(availableBytes: availableBytes, bitsPerSecond: bitsPerSecond) else {
            return "\(space) · 可录时长未知"
        }
        let time = seconds < 60 ? "\(seconds)秒" : "\(seconds / 60)分钟"
        return "\(space) · 约可录\(time)"
    }

    static func formatStorage(_ bytes: Int64?) -> String {
        guard let bytes else { return "未知" }
        let safeBytes = max(0, bytes)
        let gib: Int64 = 1_073_741_824
        if safeBytes >= gib {
            return String(format: "%.1fGB", Double(safeBytes) / Double(gib))
        }
        let mib = safeBytes / (1024 * 1024)
        return "\(mib)MB"
    }
}

/// Action decided by `CaptureThermalProtectionPolicy` when system thermal state changes.
enum CaptureThermalAction: Equatable, Sendable {
    case none
    case degradeFrameRate(targetFPS: Int, message: String)
    case notifySeriousWithoutFPSChange(message: String)
    case safeStop(message: String)
    case restoreFrameRate(targetFPS: Int, message: String)
}

/// Pure, deterministic thermal degradation and safe-stop decision policy.
/// - `serious`: step down from >30fps to 30fps without interrupting capture; warn once per session.
/// - `critical`: proactively safe-stop and save during active capture; block start at preflight.
/// - `nominal` / `fair`: restore preferred FPS only when idle to avoid mid-recording churn.
struct CaptureThermalProtectionPolicy: Equatable, Sendable {
    let degradedFPS: Int

    static let `default` = CaptureThermalProtectionPolicy(degradedFPS: 30)

    init(degradedFPS: Int = 30) {
        self.degradedFPS = max(1, degradedFPS)
    }

    func evaluate(
        thermalState: CaptureThermalState,
        isCaptureActive: Bool,
        currentActualFPS: Int,
        preferredFPS: Int,
        isThermalDegraded: Bool,
        hasWarnedSeriousInSession: Bool
    ) -> CaptureThermalAction {
        let safeCurrentFPS = max(1, currentActualFPS)
        let safePreferredFPS = max(1, preferredFPS)

        switch thermalState {
        case .critical:
            guard isCaptureActive else { return .none }
            return .safeStop(message: "设备温度过高，正在安全停止并保存当前录像。")

        case .serious:
            if isCaptureActive {
                if !isThermalDegraded && safeCurrentFPS > degradedFPS {
                    return .degradeFrameRate(
                        targetFPS: degradedFPS,
                        message: "设备温度偏高，已自动降帧至 \(degradedFPS) 帧以保护持续录像。"
                    )
                }
                if !hasWarnedSeriousInSession {
                    return .notifySeriousWithoutFPSChange(
                        message: "设备温度偏高，当前以 \(safeCurrentFPS) 帧继续录制；请注意散热。"
                    )
                }
                return .none
            }
            if !isThermalDegraded && safeCurrentFPS > degradedFPS {
                return .degradeFrameRate(
                    targetFPS: degradedFPS,
                    message: "设备温度偏高，已暂降至 \(degradedFPS) 帧以控制发热。"
                )
            }
            return .none

        case .nominal, .fair:
            guard !isCaptureActive, isThermalDegraded, safePreferredFPS > safeCurrentFPS else {
                return .none
            }
            return .restoreFrameRate(
                targetFPS: safePreferredFPS,
                message: "设备温度已回落，已恢复 \(safePreferredFPS) 帧录制规格。"
            )
        }
    }
}

