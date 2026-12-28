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
}

enum CapturePreflightWarning: Equatable, Sendable {
    case thermalPressure
    case remoteDeviceUnavailable
}

struct CapturePreflightResult: Equatable, Sendable {
    let blockingIssues: [CaptureError]
    let warnings: [CapturePreflightWarning]

    var canStart: Bool { blockingIssues.isEmpty }
}

struct CapturePreflightService {
    static let minimumFreeSpaceBytes: Int64 = 500 * 1024 * 1024

    func evaluate(_ snapshot: CapturePreflightSnapshot) -> CapturePreflightResult {
        var blocking: [CaptureError] = []
        var warnings: [CapturePreflightWarning] = []
        if !snapshot.cameraAuthorized { blocking.append(.permissionDenied) }
        if !snapshot.microphoneAuthorized { blocking.append(.permissionDenied) }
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

