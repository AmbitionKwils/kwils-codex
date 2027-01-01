import AVFoundation
import Foundation
import UIKit

enum CaptureInterruptionReason: String, Codable, Equatable, Sendable {
    case audioInUseByAnotherClient
    case videoInUseByAnotherClient
    case backgrounded
    case multipleForegroundApps
    case systemPressure
    case audioSessionInterrupted
    case runtimeError
    case mediaServicesReset
    case unknown

    var userMessage: String {
        switch self {
        case .audioInUseByAnotherClient:
            "麦克风正被其他应用占用，正在安全结束当前分段。"
        case .videoInUseByAnotherClient:
            "相机正被其他应用占用，正在安全结束当前分段。"
        case .backgrounded:
            "应用进入后台，正在安全结束当前录像分段。"
        case .multipleForegroundApps:
            "分屏或多任务占用相机，正在安全结束当前分段。"
        case .systemPressure:
            "设备温度或系统压力过高，正在安全结束当前分段。"
        case .audioSessionInterrupted:
            "系统音频被来电或其他服务中断，正在安全结束当前分段。"
        case .runtimeError:
            "录像设备发生运行时错误，正在安全结束当前分段。"
        case .mediaServicesReset:
            "系统相机服务已重置，正在安全结束当前录像分段。"
        case .unknown:
            "录像被系统打断，正在保留已完成分段。"
        }
    }

    var idleUserMessage: String {
        switch self {
        case .audioInUseByAnotherClient:
            "麦克风正被其他应用占用，结束占用后将自动恢复。"
        case .videoInUseByAnotherClient:
            "相机正被其他应用占用，结束占用后将自动恢复。"
        case .backgrounded:
            "应用已进入后台，返回后将自动恢复预览。"
        case .multipleForegroundApps:
            "当前分屏暂不可使用相机，切换回全屏后将自动恢复。"
        case .systemPressure:
            "设备温度或系统压力过高，请待设备降温后恢复。"
        case .audioSessionInterrupted:
            "系统音频暂时被占用，结束后将自动恢复。"
        case .runtimeError:
            "相机遇到临时运行错误，正在尝试自动恢复。"
        case .mediaServicesReset:
            "系统相机服务已重置，正在自动重新准备相机。"
        case .unknown:
            "相机预览被系统暂停，恢复后将继续工作。"
        }
    }
}

enum CaptureInterruptionEvent: Equatable, Sendable {
    case interrupted(CaptureError, reason: CaptureInterruptionReason, message: String)
    case interruptionEnded
    case enteredBackground
    case enteredForeground
    case mediaServicesReset
    case runtimeError(message: String)
}

enum CaptureRecoveryDecision: Equatable, Sendable {
    case ignore
    case updateBannerOnly(String)
    case endActiveCapture(error: CaptureError, stopReason: CaptureAutoStopReason, message: String)
    case deferRecoveryUntilSaveCompletes
    case restartPreviewSession(bannerMessage: String?)
    case reconfigureCamera(bannerMessage: String?)
    case showUnrecoverableFailure(CaptureError, message: String)
}

/// Pure, testable state machine deciding how Record reacts to interruptions,
/// runtime errors, media-services resets, foreground returns, and post-save recovery.
struct CaptureInterruptionRecoveryMachine: Equatable, Sendable {
    private(set) var activeStopReason: CaptureAutoStopReason?
    private(set) var pendingRecoveryAfterSave = false
    private(set) var requiresReconfigureOnRecovery = false
    private(set) var consecutiveRuntimeRecoveryAttempts = 0
    let maxConsecutiveRuntimeRecoveryAttempts: Int

    init(maxConsecutiveRuntimeRecoveryAttempts: Int = 2) {
        self.maxConsecutiveRuntimeRecoveryAttempts = max(1, maxConsecutiveRuntimeRecoveryAttempts)
    }

    mutating func resetForNewSession() {
        activeStopReason = nil
        pendingRecoveryAfterSave = false
        requiresReconfigureOnRecovery = false
    }

    mutating func noteCameraReady() {
        consecutiveRuntimeRecoveryAttempts = 0
        activeStopReason = nil
        pendingRecoveryAfterSave = false
        requiresReconfigureOnRecovery = false
    }

    mutating func noteProtectionAutoStop(_ reason: CaptureAutoStopReason) {
        activeStopReason = reason
        pendingRecoveryAfterSave = false
        requiresReconfigureOnRecovery = (reason == .mediaServicesReset)
    }

    mutating func handleInterruptionBegan(
        reason: CaptureInterruptionReason,
        isCaptureActive: Bool,
        currentState: CaptureState
    ) -> CaptureRecoveryDecision {
        let error: CaptureError = reason == .systemPressure ? .thermalWarning : .sessionInterrupted
        if isCaptureActive || currentState.isActiveCapture {
            let stopReason: CaptureAutoStopReason = reason == .systemPressure ? .thermalCritical : .interruption
            activeStopReason = stopReason
            pendingRecoveryAfterSave = false
            requiresReconfigureOnRecovery = (reason == .mediaServicesReset || reason == .runtimeError)
            return .endActiveCapture(error: error, stopReason: stopReason, message: reason.userMessage)
        }
        if reason == .backgrounded {
            return .ignore
        }
        return .updateBannerOnly(reason.idleUserMessage)
    }

    mutating func handleRuntimeError(
        message: String,
        isMediaServicesReset: Bool,
        isCaptureActive: Bool,
        currentState: CaptureState
    ) -> CaptureRecoveryDecision {
        if isCaptureActive || currentState.isActiveCapture {
            let stopReason: CaptureAutoStopReason = isMediaServicesReset ? .mediaServicesReset : .interruption
            activeStopReason = stopReason
            pendingRecoveryAfterSave = isMediaServicesReset
            requiresReconfigureOnRecovery = true
            let displayMessage = isMediaServicesReset
                ? CaptureInterruptionReason.mediaServicesReset.userMessage
                : (message.isEmpty ? CaptureInterruptionReason.runtimeError.userMessage : message)
            return .endActiveCapture(error: .configurationFailed, stopReason: stopReason, message: displayMessage)
        }

        consecutiveRuntimeRecoveryAttempts += 1
        if consecutiveRuntimeRecoveryAttempts > maxConsecutiveRuntimeRecoveryAttempts {
            let fallback = isMediaServicesReset
                ? "系统相机服务重置后自动恢复失败，请点击重新准备。"
                : "相机运行异常且自动恢复失败，请点击重新准备。"
            return .showUnrecoverableFailure(.configurationFailed, message: fallback)
        }

        if isMediaServicesReset || consecutiveRuntimeRecoveryAttempts >= 2 {
            let notice = isMediaServicesReset
                ? "系统相机服务已重置，正在自动重新准备相机。"
                : "相机遇到运行错误，正在自动重新准备相机。"
            return .reconfigureCamera(bannerMessage: notice)
        }
        return .restartPreviewSession(bannerMessage: "相机遇到临时运行错误，正在自动恢复预览。")
    }

    mutating func handleRecoverySignal(
        isForegroundReturn: Bool,
        currentState: CaptureState,
        awaitingSave: Bool,
        thermalState: CaptureThermalState,
        availableStorageBytes: Int64?
    ) -> CaptureRecoveryDecision {
        if awaitingSave {
            if canAutoRecover(
                thermalState: thermalState,
                availableStorageBytes: availableStorageBytes
            ) {
                pendingRecoveryAfterSave = true
            }
            return .deferRecoveryUntilSaveCompletes
        }

        guard currentState == .interrupted else {
            return .ignore
        }

        if let blockedNotice = recoveryBlockedNotice(
            thermalState: thermalState,
            availableStorageBytes: availableStorageBytes
        ) {
            return .updateBannerOnly(blockedNotice)
        }

        let shouldReconfigure = requiresReconfigureOnRecovery
        pendingRecoveryAfterSave = false
        requiresReconfigureOnRecovery = false
        activeStopReason = nil
        let notice = isForegroundReturn
            ? "已返回前台，相机正在恢复就绪；中断前的录像已安全保留。"
            : "系统中断已结束，相机正在恢复就绪。"
        return shouldReconfigure
            ? .reconfigureCamera(bannerMessage: notice)
            : .restartPreviewSession(bannerMessage: notice)
    }

    mutating func handleAutoStopSaveCompleted(
        thermalState: CaptureThermalState,
        availableStorageBytes: Int64?
    ) -> CaptureRecoveryDecision {
        let shouldAttemptAutoRecovery = pendingRecoveryAfterSave || requiresReconfigureOnRecovery
        pendingRecoveryAfterSave = false
        guard shouldAttemptAutoRecovery else {
            return .ignore
        }
        guard canAutoRecover(
            thermalState: thermalState,
            availableStorageBytes: availableStorageBytes
        ) else {
            requiresReconfigureOnRecovery = false
            return .ignore
        }
        let shouldReconfigure = requiresReconfigureOnRecovery
        requiresReconfigureOnRecovery = false
        activeStopReason = nil
        return shouldReconfigure
            ? .reconfigureCamera(bannerMessage: nil)
            : .restartPreviewSession(bannerMessage: nil)
    }

    mutating func handleAutoStopSaveFailed() {
        pendingRecoveryAfterSave = false
    }

    private func canAutoRecover(
        thermalState: CaptureThermalState,
        availableStorageBytes: Int64?
    ) -> Bool {
        recoveryBlockedNotice(
            thermalState: thermalState,
            availableStorageBytes: availableStorageBytes
        ) == nil
    }

    private func recoveryBlockedNotice(
        thermalState: CaptureThermalState,
        availableStorageBytes: Int64?
    ) -> String? {
        switch activeStopReason {
        case .thermalCritical where thermalState == .critical:
            return "设备温度仍过高，请待设备降温后再重新准备。"
        case .storageLow, .storageFull:
            if let availableStorageBytes, availableStorageBytes < CapturePreflightService.minimumFreeSpaceBytes {
                return "本地可用存储仍不足 500MB，请清理空间后再重新准备。"
            }
            return nil
        default:
            return nil
        }
    }
}

@MainActor
final class CaptureInterruptionHandler {
    var onEvent: ((CaptureInterruptionEvent) -> Void)?
    var currentAudioMode: () -> CaptureAudioMode = { .withAudio }

    private weak var session: AVCaptureSession?
    private var tokens: [NSObjectProtocol] = []

    init(session: AVCaptureSession) {
        self.session = session
    }

    nonisolated static func shouldHandleAudioSessionInterruption(audioMode: CaptureAudioMode) -> Bool {
        !audioMode.isSilent
    }

    nonisolated static func interruptionReason(from rawReason: Int) -> CaptureInterruptionReason {
        guard let reason = AVCaptureSession.InterruptionReason(rawValue: rawReason) else {
            return .unknown
        }
        switch reason {
        case .audioDeviceInUseByAnotherClient:
            return .audioInUseByAnotherClient
        case .videoDeviceInUseByAnotherClient:
            return .videoInUseByAnotherClient
        case .videoDeviceNotAvailableInBackground:
            return .backgrounded
        case .videoDeviceNotAvailableWithMultipleForegroundApps:
            return .multipleForegroundApps
        case .videoDeviceNotAvailableDueToSystemPressure:
            return .systemPressure
        @unknown default:
            return .unknown
        }
    }

    nonisolated static func classifyRuntimeErrorCode(
        _ code: AVError.Code?,
        localizedDescription: String?
    ) -> CaptureInterruptionEvent {
        if code == .mediaServicesWereReset {
            return .mediaServicesReset
        }
        let message = localizedDescription?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolved = (message?.isEmpty == false)
            ? (message ?? CaptureInterruptionReason.runtimeError.userMessage)
            : CaptureInterruptionReason.runtimeError.userMessage
        return .runtimeError(message: resolved)
    }

    func start() {
        guard tokens.isEmpty, let session else { return }
        let center = NotificationCenter.default
        tokens.append(center.addObserver(
            forName: .AVCaptureSessionWasInterrupted,
            object: session,
            queue: .main
        ) { [weak self] notification in
            let reason = Self.sessionReason(notification)
            let error: CaptureError = reason == .systemPressure ? .thermalWarning : .sessionInterrupted
            Task { @MainActor [weak self] in
                self?.onEvent?(.interrupted(error, reason: reason, message: reason.userMessage))
            }
        })
        tokens.append(center.addObserver(
            forName: .AVCaptureSessionInterruptionEnded,
            object: session,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.onEvent?(.interruptionEnded) }
        })
        tokens.append(center.addObserver(
            forName: .AVCaptureSessionRuntimeError,
            object: session,
            queue: .main
        ) { [weak self] notification in
            let error = notification.userInfo?[AVCaptureSessionErrorKey] as? AVError
            let event = Self.classifyRuntimeErrorCode(error?.code, localizedDescription: error?.localizedDescription)
            Task { @MainActor [weak self] in
                self?.onEvent?(event)
            }
        })
        tokens.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard
                let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                let type = AVAudioSession.InterruptionType(rawValue: rawType)
            else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard Self.shouldHandleAudioSessionInterruption(audioMode: self.currentAudioMode()) else {
                    return
                }
                if type == .began {
                    self.onEvent?(.interrupted(
                        .sessionInterrupted,
                        reason: .audioSessionInterrupted,
                        message: CaptureInterruptionReason.audioSessionInterrupted.userMessage
                    ))
                } else {
                    self.onEvent?(.interruptionEnded)
                }
            }
        })
        tokens.append(center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard Self.shouldHandleAudioSessionInterruption(audioMode: self.currentAudioMode()) else {
                    return
                }
                self.onEvent?(.mediaServicesReset)
            }
        })
        tokens.append(center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.onEvent?(.enteredBackground) }
        })
        tokens.append(center.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.onEvent?(.enteredForeground) }
        })
    }

    func stop() {
        tokens.forEach(NotificationCenter.default.removeObserver)
        tokens.removeAll()
    }

    nonisolated private static func sessionReason(_ notification: Notification) -> CaptureInterruptionReason {
        guard let rawReason = notification.userInfo?[AVCaptureSessionInterruptionReasonKey] as? NSNumber else {
            return .unknown
        }
        return interruptionReason(from: rawReason.intValue)
    }
}
