import AVFoundation
import SwiftUI
import UIKit

// ============================================================================
// Capture Studio — 录制工作台(真实采集 + Preflight 预检 + 会话状态机)
// 复用既有 CameraRecorder(真实 AVCaptureSession / 录制 / 标记),停录后产出带真实
// 本地文件的 RecordingAsset,自动驱动会话状态机并解锁后续上传 / 云端视频 AI。
// ============================================================================

struct CaptureStudioView: View {
    @Environment(MediaStore.self) private var media
    @StateObject private var recorder = CameraRecorder()
    var courtName: String = "青岛羽羽中心 · 3号场"

    @State private var report: PreflightReport?
    @State private var sessionID: UUID?
    @State private var captureMode: RecordingCaptureMode = .training
    @State private var handoffState: CaptureHandoffState = .none

    private var session: RecordingSession? { sessionID.flatMap { id in media.sessions.first { $0.id == id } } }
    private var producedAsset: RecordingAsset? {
        guard let id = sessionID else { return nil }
        return media.assets.first { $0.sessionID == id }
    }
    private var cameraReady: Bool {
        if case .ready = recorder.state { return true }
        return recorder.isRecording || recorder.isPaused
    }
    private var isLive: Bool { recorder.isCaptureActive }
    private var capturePresentation: CapturePresentation {
        CapturePresentation.resolve(
            deviceState: recorder.state,
            sessionState: session?.state,
            handoffState: handoffState,
            elapsedSeconds: recorder.elapsedSeconds
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                previewArea
                if recorder.availableSlots.count > 1 { cameraSelector }
                headerCard
                if !isLive && producedAsset == nil {
                    modeSelector
                    preflightSection
                }
                if isLive { transportSection; markerSection }
                if let asset = producedAsset { postSection(asset) }
            }
            .padding(16)
        }
        .background(Brand.background.ignoresSafeArea())
        .navigationTitle("Capture Studio").navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if report == nil { runPreflight() }
            recorder.prepare()
        }
        .onDisappear { recorder.setAnalyzing(false) }
        .onReceive(recorder.$state) { st in if case .denied = st { runPreflight() } }
    }

    // MARK: 实时取景
    private var previewArea: some View {
        ZStack {
            Rectangle().fill(.black)
            switch recorder.state {
            case .denied(let m), .failed(let m):
                VStack(spacing: 8) {
                    Image(systemName: "video.slash.fill").font(.largeTitle).foregroundStyle(.white.opacity(0.7))
                    Text(m).font(.caption).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center).padding(.horizontal, 24)
                }
            default:
                CameraPreview(session: recorder.session)
            }
            VStack {
                HStack {
                    if recorder.isRecording {
                        HStack(spacing: 5) {
                            Circle().fill(Brand.danger).frame(width: 8, height: 8)
                            Text("REC \(timeText(recorder.elapsedSeconds))").font(.caption.monospacedDigit().weight(.bold)).foregroundStyle(.white)
                        }
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.black.opacity(0.55), in: Capsule())
                    } else if recorder.isPaused {
                        Text("PAUSED \(timeText(recorder.elapsedSeconds))").font(.caption.weight(.bold)).foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 5).background(Brand.amber.opacity(0.9), in: Capsule())
                    }
                    Spacer()
                    if !recorder.liveMarkers.isEmpty {
                        Text("标记 \(recorder.liveMarkers.count)").font(.caption2.weight(.bold)).foregroundStyle(.white)
                            .padding(.horizontal, 8).padding(.vertical, 4).background(.black.opacity(0.5), in: Capsule())
                    }
                }
                Spacer()
            }
            .padding(10)
        }
        .frame(height: 230)
        .clipShape(RoundedRectangle(cornerRadius: Radius.lg))
    }

    // MARK: 多机位选择(真实枚举的镜头:0.5x/1x/2x/前置,无外接设备绝不虚构)
    private var cameraSelector: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(recorder.availableSlots) { slot in
                    let active = slot.id == recorder.activeSlotID
                    Button { recorder.switchCamera(to: slot) } label: {
                        VStack(spacing: 1) {
                            Text(slot.zoomLabel).font(.caption2.weight(.heavy))
                            Text(slot.name).font(.system(size: 9))
                        }
                        .foregroundStyle(active ? Brand.ink : Brand.textSecondary)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(active ? Brand.lime : Brand.surface, in: Capsule())
                        .overlay { if !active { Capsule().stroke(Brand.hairline) } }
                    }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    // MARK: Header
    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(courtName) · \(captureMode.label)")
                .font(.caption.weight(.bold))
                .foregroundStyle(Brand.textSecondary)
            CaptureStatusPanel(
                presentation: capturePresentation,
                perform: performCaptureAction
            )
        }
    }

    private var modeSelector: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("录制用途").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
            Picker("录制用途", selection: $captureMode) {
                ForEach(RecordingCaptureMode.setupCases, id: \.rawValue) { mode in
                    Text(mode.shortLabel).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            Text(captureMode.guidance).font(.caption).foregroundStyle(Brand.textSecondary)
        }
        .padding(14)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg).stroke(Brand.hairline) }
    }

    // MARK: Preflight
    private var preflightSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("录前预检").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                Spacer()
                Button { runPreflight() } label: { Image(systemName: "arrow.clockwise") }
            }
            if let report {
                ForEach(report.checks) { check in
                    HStack(spacing: 10) {
                        Image(systemName: icon(check.status)).foregroundStyle(color(check.status))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(check.title).font(.caption.weight(.semibold)).foregroundStyle(Brand.textPrimary)
                            Text(check.detail).font(.caption2).foregroundStyle(Brand.textTertiary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 7).padding(.horizontal, 12)
                    .background(Brand.surface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).stroke(Brand.hairline) }
                }
                let canStart = report.canRecord && cameraReady
                Button { startRecording() } label: {
                    Label(startLabel(report), systemImage: "record.circle")
                        .font(.subheadline.weight(.heavy)).foregroundStyle(canStart ? Brand.ink : Brand.textTertiary)
                        .frame(maxWidth: .infinity).padding(.vertical, 13)
                        .background(canStart ? Brand.lime : Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: 14))
                }.buttonStyle(.plain).disabled(!canStart)
            } else {
                ProgressView("正在预检设备…")
            }
        }
    }
    private func startLabel(_ r: PreflightReport) -> String {
        if !r.canRecord { return "存在阻塞项,无法开录" }
        if !cameraReady { return "相机准备中…" }
        return "开始录制"
    }

    // MARK: Transport
    private var transportSection: some View {
        HStack(spacing: 16) {
            if recorder.isPaused {
                transportButton("继续", "play.fill", Brand.sport) { resume() }
            } else {
                transportButton("暂停", "pause.fill", Brand.amber) { pause() }
            }
            transportButton("停止并保存", "stop.fill", Brand.danger) { stop() }
        }
        .padding(14).background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg).stroke(Brand.hairline) }
    }

    private var markerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("实时标记").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
            HStack(spacing: 8) {
                markerButton("回合开始", "flag.fill")
                markerButton("回合结束", "flag.checkered")
                markerButton("比分", "number")
                markerButton("高光", "star.fill")
            }
        }
    }

    // MARK: Post
    private func postSection(_ asset: RecordingAsset) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("本地已保存 · \(asset.durationText)", systemImage: "checkmark.seal.fill").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.sport)
            HStack(spacing: 10) {
                Button { media.enqueueAIJob(type: .highlightLocal, assetID: asset.id) } label: { smallChip("AI 高光候选", "sparkles", Brand.cyanBrand) }
                Button { media.startUpload(assetID: asset.id) } label: { smallChip("上传云端", "arrow.up.circle", Brand.sport) }
            }.buttonStyle(.plain)
            Button { resetForNext() } label: { Text("再录一段").font(.caption.weight(.bold)).foregroundStyle(Brand.textPrimary) }
        }
        .padding(14).background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg).stroke(Brand.hairline) }
    }

    // MARK: - 录制流程(驱动真实 recorder + 会话状态机)
    private func startRecording() {
        handoffState = .none
        let s = media.startSession(courtName: courtName)
        sessionID = s.id
        media.transition(sessionID: s.id, to: .preflight)
        media.transition(sessionID: s.id, to: .ready)
        media.updateSessionCaptureContext(
            sessionID: s.id,
            cameraSlotIDs: recorder.availableSlots.map(\.id),
            activeSlotID: recorder.activeSlotID,
            captureMode: captureMode
        )
        media.transition(sessionID: s.id, to: .recording)
        // 用静态 finish + 显式捕获,避免 escaping 闭包捕获到陈旧的 @State。
        let store = media
        let sid = s.id
        let court = courtName
        let rec = recorder
        recorder.onRecordingFinished = { url in
            handoffState = .saving
            Self.finish(store: store, sessionID: sid, courtName: court, recorder: rec, url: url)
            handoffState = .complete
        }
        recorder.startRecording()
    }

    private func pause() { recorder.pauseRecording(); if let id = sessionID { media.transition(sessionID: id, to: .paused) } }
    private func resume() { recorder.resumeRecording(); if let id = sessionID { media.transition(sessionID: id, to: .recording) } }

    private func stop() {
        recorder.stopRecording()
        if let id = sessionID { media.transition(sessionID: id, to: .finalizing) }
    }

    private func resetForNext() {
        sessionID = nil
        handoffState = .none
        runPreflight()
    }

    private func performCaptureAction(_ action: CapturePresentation.Action) {
        switch action {
        case .openSettings:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        case .retryPreparation:
            handoffState = .none
            recorder.retryPreparation()
        case .startNewCapture:
            resetForNext()
        }
    }

    /// 录制完成(recorder 回调):写标记 → 落盘态 → 产出带真实文件的 RecordingAsset。
    @MainActor
    private static func finish(store: MediaStore, sessionID: UUID, courtName: String, recorder: CameraRecorder, url: URL) {
        for m in recorder.liveMarkers {
            store.addMarker(sessionID: sessionID, time: TimeInterval(m.second), kind: markerKind(m.kind), label: m.kind)
        }
        store.transition(sessionID: sessionID, to: .localSaved)
        guard let fresh = store.sessions.first(where: { $0.id == sessionID }) else { return }
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attrs?[.size] as? Int64) ?? 0
        let duration = TimeInterval(recorder.elapsedSeconds)
        _ = store.finalizeAsset(from: fresh, title: "\(courtName) · 录像", localPath: url.path, duration: duration, byteSize: size)
    }

    private static func markerKind(_ kind: String) -> MediaMarker.Kind {
        if kind.contains("高光") || kind.contains("好球") { return .highlight }
        if kind.contains("比分") { return .score }
        if kind.contains("开始") { return .rallyStart }
        if kind.contains("结束") { return .rallyEnd }
        return .note
    }

    private func markerButton(_ title: String, _ icon: String) -> some View {
        Button { recorder.addMarker(kind: title, icon: icon) } label: {
            Text(title).font(.caption.weight(.bold)).foregroundStyle(Brand.ink)
                .padding(.horizontal, 12).padding(.vertical, 9)
                .background(Brand.lime.opacity(0.9), in: Capsule())
        }.buttonStyle(.plain).disabled(!recorder.isRecording)
    }

    // MARK: - 预检(真实设备信号)
    private func runPreflight() {
        var checks: [PreflightReport.Check] = []
        let cam = AVCaptureDevice.authorizationStatus(for: .video)
        checks.append(.init(id: "camera", title: "摄像头权限",
                            status: cam == .authorized ? .pass : (cam == .notDetermined ? .warn : .fail), detail: permText(cam)))
        let mic = AVCaptureDevice.authorizationStatus(for: .audio)
        checks.append(.init(id: "mic", title: "麦克风权限",
                            status: mic == .authorized ? .pass : (mic == .notDetermined ? .warn : .fail), detail: permText(mic)))
        let free = freeDiskBytes()
        let freeGB = Double(free) / 1_073_741_824
        let mins = Int(Double(free) / (8 * 1024 * 1024) / 60)
        checks.append(.init(id: "disk", title: "存储空间",
                            status: freeGB < 1 ? .fail : (freeGB < 3 ? .warn : .pass),
                            detail: String(format: "可用 %.1fGB · 约可录 %d 分钟", freeGB, mins)))
        UIDevice.current.isBatteryMonitoringEnabled = true
        let level = UIDevice.current.batteryLevel
        checks.append(.init(id: "battery", title: "电池电量",
                            status: level < 0 ? .unknown : (level < 0.15 ? .warn : .pass),
                            detail: level < 0 ? "无法读取" : "\(Int(level * 100))%"))
        let thermal = ProcessInfo.processInfo.thermalState
        checks.append(.init(id: "thermal", title: "系统温度 / 压力",
                            status: thermal == .serious || thermal == .critical ? .warn : .pass, detail: thermalText(thermal)))
        checks.append(.init(id: "camera-ready", title: "相机机位",
                            status: cameraReady ? .pass : .warn,
                            detail: recorder.availableSlots.isEmpty ? "枚举中…" : "\(recorder.availableSlots.count) 个机位就绪"))
        checks.append(.init(id: "network", title: "网络 / 云同步",
                            status: media.isOnline ? .pass : .warn,
                            detail: media.isOnline ? "在线 · 录后可同步" : "离线 · 本地保存,联网后续传"))
        report = PreflightReport(checks: checks, generatedAt: Date())
    }

    // MARK: helpers
    private func transportButton(_ title: String, _ icon: String, _ tone: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) { Image(systemName: icon).font(.title2); Text(title).font(.caption2.weight(.bold)) }
                .foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 12)
                .background(tone, in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.plain)
    }
    private func smallChip(_ t: String, _ i: String, _ c: Color) -> some View {
        Label(t, systemImage: i).font(.caption.weight(.bold)).foregroundStyle(c)
            .padding(.horizontal, 12).padding(.vertical, 8).background(c.opacity(0.12), in: Capsule())
    }
    private func freeDiskBytes() -> Int64 {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return v?.volumeAvailableCapacityForImportantUsage ?? 0
    }
    private func permText(_ s: AVAuthorizationStatus) -> String {
        switch s { case .authorized: "已授权"; case .notDetermined: "未询问(开录时申请)"; case .denied: "已拒绝,请到系统设置开启"; case .restricted: "受限"; @unknown default: "未知" }
    }
    private func thermalText(_ s: ProcessInfo.ThermalState) -> String {
        switch s { case .nominal: "正常"; case .fair: "良好"; case .serious: "偏热,建议降规格"; case .critical: "过热,可能降帧"; @unknown default: "未知" }
    }
    private func icon(_ s: PreflightReport.Check.Status) -> String {
        switch s { case .pass: "checkmark.circle.fill"; case .warn: "exclamationmark.triangle.fill"; case .fail: "xmark.octagon.fill"; case .unknown: "questionmark.circle" }
    }
    private func color(_ s: PreflightReport.Check.Status) -> Color {
        switch s { case .pass: Brand.sport; case .warn: Brand.amber; case .fail: Brand.danger; case .unknown: Brand.textTertiary }
    }
    private func timeText(_ s: Int) -> String { String(format: "%02d:%02d", s / 60, s % 60) }
}
