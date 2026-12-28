import AVFoundation
import Foundation
import UIKit

enum CaptureInterruptionEvent: Equatable {
    case interrupted(CaptureError, message: String)
    case interruptionEnded
    case enteredBackground
    case enteredForeground
    case mediaServicesReset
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

    func start() {
        guard tokens.isEmpty, let session else { return }
        let center = NotificationCenter.default
        tokens.append(center.addObserver(
            forName: .AVCaptureSessionWasInterrupted,
            object: session,
            queue: .main
        ) { [weak self] notification in
            let message = Self.sessionMessage(notification)
            Task { @MainActor [weak self] in
                self?.onEvent?(.interrupted(.sessionInterrupted, message: message))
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
            Task { @MainActor [weak self] in
                if error?.code == .mediaServicesWereReset {
                    self?.onEvent?(.mediaServicesReset)
                } else {
                    self?.onEvent?(.interrupted(.configurationFailed, message: error?.localizedDescription ?? "录像设备发生运行时错误。"))
                }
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
                    self.onEvent?(.interrupted(.sessionInterrupted, message: "系统音频被来电或其他服务中断，正在安全结束当前分段。"))
                } else {
                    self.onEvent?(.interruptionEnded)
                }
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

    nonisolated private static func sessionMessage(_ notification: Notification) -> String {
        guard
            let rawReason = notification.userInfo?[AVCaptureSessionInterruptionReasonKey] as? NSNumber,
            let reason = AVCaptureSession.InterruptionReason(rawValue: rawReason.intValue)
        else { return "录像被系统中断，正在保留已完成分段。" }
        switch reason {
        case .audioDeviceInUseByAnotherClient:
            return "麦克风正被其他 App 占用，正在安全结束当前分段。"
        case .videoDeviceInUseByAnotherClient:
            return "相机正被其他 App 占用，正在安全结束当前分段。"
        case .videoDeviceNotAvailableDueToSystemPressure:
            return "设备温度或系统压力过高，正在安全结束当前分段。"
        default:
            return "录像被系统打断，正在保留已完成分段。"
        }
    }
}
