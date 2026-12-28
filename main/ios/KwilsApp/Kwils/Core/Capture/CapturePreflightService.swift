import Foundation

enum CaptureThermalState: String, Codable, Sendable {
    case nominal
    case fair
    case serious
    case critical
}

struct CapturePreflightSnapshot: Equatable, Sendable {
    var cameraAuthorized: Bool
    var microphoneAuthorized: Bool
    var sourceReady: Bool
    var availableStorageBytes: Int64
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

    var isSilentRecording: Bool { silentRecordingReason != nil }

    func startBannerMessage(audioStatus: CaptureAudioStatus? = nil) -> String? {
        let hasThermal = warnings.contains(.thermalPressure)
        let effectiveSilentReason: CaptureAudioDegradationReason?
        if let audioStatus, audioStatus.isSilent {
            effectiveSilentReason = audioStatus.reason ?? silentRecordingReason ?? .deviceUnavailable
        } else {
            effectiveSilentReason = silentRecordingReason
        }
        switch (effectiveSilentReason, hasThermal) {
        case (.some, true):
            return "当前为无声录像，且设备温度偏高；请留意系统温度。"
        case (.some(let reason), false):
            return "\(reason.displayText)（无音频轨）。"
        case (.none, true):
            return "设备温度偏高，本地录像可继续；请留意系统温度。"
        case (.none, false):
            return nil
        }
    }
}

struct CapturePreflightService {
    static let minimumFreeSpaceBytes: Int64 = 500 * 1024 * 1024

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
        if snapshot.availableStorageBytes < Self.minimumFreeSpaceBytes { blocking.append(.storageLow) }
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

