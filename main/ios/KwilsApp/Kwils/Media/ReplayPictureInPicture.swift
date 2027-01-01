import AVFoundation
import AVKit
import Combine

enum ReplayPiPState: Equatable {
    enum Phase { case inline, starting, active, stopping }

    case unavailable(String)
    case ready, starting, active, stopping

    static func resolve(phase: Phase, supported: Bool, hasSource: Bool,
                        failed: Bool, ready: Bool, possible: Bool) -> Self {
        switch phase {
        case .starting: return .starting
        case .active: return .active
        case .stopping: return .stopping
        case .inline: break
        }
        guard supported else { return .unavailable("设备不支持画中画") }
        guard hasSource else { return .unavailable("没有可播放的视频") }
        guard !failed else { return .unavailable("视频加载失败") }
        guard ready else { return .unavailable("视频画面尚未就绪") }
        guard possible else { return .unavailable("系统当前无法启动画中画") }
        return .ready
    }

    var title: String {
        switch self {
        case .starting: "正在开启"
        case .active: "退出画中画"
        case .stopping: "正在退出"
        default: "画中画"
        }
    }

    var enabled: Bool { self == .ready || self == .active }
}

@MainActor
final class ReplayPictureInPicture: NSObject, ObservableObject, AVPictureInPictureControllerDelegate {
    @Published private var phase = ReplayPiPState.Phase.inline
    @Published private var ready = false
    @Published private var possible = false
    @Published private(set) var message: String?

    private weak var layer: AVPlayerLayer?
    private var controller: AVPictureInPictureController?
    private var observations: [NSKeyValueObservation] = []
    private var itemObservation: NSKeyValueObservation?
    private weak var observedItem: AVPlayerItem?
    private var previousAudio: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
    private var visible = false

    func state(hasSource: Bool) -> ReplayPiPState {
        let status = layer?.player?.currentItem?.status
        return .resolve(phase: phase, supported: AVPictureInPictureController.isPictureInPictureSupported(),
                        hasSource: hasSource, failed: status == .failed,
                        ready: ready && status == .readyToPlay, possible: possible)
    }

    func attach(_ layer: AVPlayerLayer) {
        guard self.layer !== layer else { return }
        if controller != nil {
            disconnect()
        }
        self.layer = layer
        if visible { connect() }
    }

    func appear() {
        visible = true
        connect()
    }

    private func connect() {
        guard let layer, controller == nil, AVPictureInPictureController.isPictureInPictureSupported(),
              let pip = AVPictureInPictureController(playerLayer: layer) else { return }
        controller = pip
        pip.delegate = self
        pip.canStartPictureInPictureAutomaticallyFromInline = false
        observations = [
            pip.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] _, _ in
                Task { @MainActor in self?.refresh() }
            },
            layer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] _, _ in
                Task { @MainActor in self?.refresh() }
            }
        ]
        if let player = layer.player {
            observations.append(player.observe(\.currentItem, options: [.initial, .new]) { [weak self] _, _ in
                Task { @MainActor in self?.refresh() }
            })
        }
    }

    private func refresh() {
        guard visible else { return }
        let item = layer?.player?.currentItem
        if observedItem !== item {
            observedItem = item
            itemObservation = item?.observe(\.status, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.refresh() }
            }
        }
        ready = layer?.isReadyForDisplay == true
        possible = controller?.isPictureInPicturePossible == true
    }

    func toggle() {
        guard let controller else { return }
        refresh()
        switch state(hasSource: layer?.player?.currentItem != nil) {
        case .active:
            phase = .stopping
            controller.stopPictureInPicture()
        case .ready:
            let session = AVAudioSession.sharedInstance()
            guard session.category != .record, session.category != .playAndRecord,
                  session.category != .multiRoute else {
                message = "录音会话占用中，无法启动画中画"
                return
            }
            do {
                previousAudio = (session.category, session.mode, session.categoryOptions)
                try session.setCategory(.playback, mode: .moviePlayback)
                try session.setActive(true)
                message = nil
                phase = .starting
                controller.startPictureInPicture()
            } catch {
                restoreAudio()
                message = "无法启用后台音频，请重试"
            }
        default: break
        }
    }

    private func restoreAudio() {
        guard let previousAudio else { return }
        self.previousAudio = nil
        let session = AVAudioSession.sharedInstance()
        // Capture may already have reclaimed the shared session.
        guard session.category == .playback, session.mode == .moviePlayback else { return }
        if layer?.player?.rate == 0 {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
        }
        try? session.setCategory(previousAudio.0, mode: previousAudio.1, options: previousAudio.2)
    }

    func disappear() {
        visible = false
        disconnect()
    }

    private func disconnect() {
        observations.removeAll()
        itemObservation = nil
        observedItem = nil
        controller?.delegate = nil
        controller?.stopPictureInPicture()
        controller = nil
        restoreAudio()
        phase = .inline
        message = nil
        ready = false
        possible = false
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ pip: AVPictureInPictureController) {
        guard pip === controller else { return }
        phase = .active
    }

    func pictureInPictureController(_ pip: AVPictureInPictureController,
                                    failedToStartPictureInPictureWithError error: Error) {
        guard pip === controller else { return }
        restoreAudio()
        phase = .inline
        message = "系统未能启动画中画，请重试"
        refresh()
    }

    func pictureInPictureControllerWillStopPictureInPicture(_ pip: AVPictureInPictureController) {
        guard pip === controller else { return }
        phase = .stopping
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pip: AVPictureInPictureController) {
        guard pip === controller else { return }
        restoreAudio()
        phase = .inline
        refresh()
    }

    func pictureInPictureController(_ pip: AVPictureInPictureController,
                                    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        completionHandler(visible && pip === controller)
    }
}
