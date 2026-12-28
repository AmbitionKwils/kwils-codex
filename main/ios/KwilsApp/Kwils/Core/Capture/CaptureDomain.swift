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
