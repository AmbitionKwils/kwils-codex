import AVKit
import SwiftUI
import UIKit

@MainActor
final class ProfessionalCaptureController: ObservableObject {
    enum Phase: Equatable {
        case idle
        case connecting
        case pairing
        case ready
        case starting
        case recording
        case paused
        case finalizing
        case completed
        case unsupported(String)
        case failed(String)
    }

    let source: CaptureSourceDescriptor
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var gateway: EdgeGatewayInfo?
    @Published private(set) var cameras: [EdgeGatewayCamera] = []
    @Published var selectedCameraID: String?
    @Published private(set) var preview: EdgeGatewayPreview?
    @Published private(set) var recordingSession: EdgeGatewayRecordingSession?
    @Published private(set) var manifest: EdgeGatewayRecordingManifest?
    @Published private(set) var localRecordingURL: URL?

    private let service: (any EdgeGatewayServicing)?

    init(source: CaptureSourceDescriptor, service: (any EdgeGatewayServicing)? = nil) {
        self.source = source
        if let service {
            self.service = service
        } else {
            self.service = Self.defaultService(for: source)
        }
    }

    private static func defaultService(for source: CaptureSourceDescriptor) -> (any EdgeGatewayServicing)? {
#if DEBUG
        if ProcessInfo.processInfo.environment["KWILS_UI_TEST_PRO_CAPTURE"] == "1" {
            return MockEdgeGatewayService()
        }
#endif
        guard let baseURL = source.controlBaseURL else { return nil }
        return EdgeGatewayClient(baseURL: baseURL)
    }

    var selectedCamera: EdgeGatewayCamera? {
        cameras.first { $0.id == selectedCameraID }
    }

    func connect() async {
        guard let service else {
            phase = .unsupported("设备没有发布安全控制地址，无法建立控制会话。")
            return
        }
        phase = .connecting
        do {
            let info = try await service.gatewayInfo()
            gateway = info
            try await loadCameras(service: service, gatewayID: info.gatewayID)
        } catch EdgeGatewayError.unauthorized, EdgeGatewayError.pairingRequired {
            phase = .pairing
        } catch {
            phase = .failed(message(for: error))
        }
    }

    func pair(code: String) async {
        guard let service else { return }
        let cleanCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanCode.isEmpty else {
            phase = .failed("请输入设备屏幕上的配对码。")
            return
        }
        phase = .connecting
        do {
            let result = try await service.pair(code: cleanCode, clientName: UIDevice.current.name)
            if gateway == nil {
                gateway = try await service.gatewayInfo()
            }
            try await loadCameras(service: service, gatewayID: result.gatewayID)
        } catch {
            phase = .failed(message(for: error))
        }
    }

    func selectCamera(_ cameraID: String) async {
        selectedCameraID = cameraID
        await loadPreview()
    }

    func start(courtName: String, mode: RecordingCaptureMode) async {
        guard
            let service,
            let gatewayID = gateway?.gatewayID,
            let cameraID = selectedCameraID
        else {
            phase = .failed("请先连接采集设备并选择一个可用镜头。")
            return
        }
        phase = .starting
        do {
            let created = try await service.createSession(
                cameraID: cameraID,
                courtName: courtName,
                mode: mode,
                gatewayID: gatewayID
            )
            recordingSession = try await service.command(.start, sessionID: created.id, gatewayID: gatewayID)
            phase = .recording
        } catch {
            phase = .failed(message(for: error))
        }
    }

    func pause() async {
        await runCommand(.pause, success: .paused)
    }

    func resume() async {
        await runCommand(.resume, success: .recording)
    }

    func stopAndDownload() async {
        guard
            let service,
            let gatewayID = gateway?.gatewayID,
            let sessionID = recordingSession?.id
        else { return }
        phase = .finalizing
        do {
            recordingSession = try await service.command(.stop, sessionID: sessionID, gatewayID: gatewayID)
            var finalizedManifest: EdgeGatewayRecordingManifest?
            for attempt in 0..<20 {
                let candidate = try await service.manifest(sessionID: sessionID, gatewayID: gatewayID)
                if candidate.finalized {
                    finalizedManifest = candidate
                    break
                }
                if attempt < 19 {
                    try await Task.sleep(for: .milliseconds(500))
                }
            }
            guard let finalizedManifest else { throw EdgeGatewayError.recordingNotFinalized }
            manifest = finalizedManifest
            let temporaryURL = try await service.download(finalizedManifest, gatewayID: gatewayID)
            localRecordingURL = try persistDownload(temporaryURL, fileName: finalizedManifest.fileName)
            phase = .completed
        } catch {
            phase = .failed(message(for: error))
        }
    }

    private func loadCameras(service: any EdgeGatewayServicing, gatewayID: String) async throws {
        let loaded = try await service.cameras(gatewayID: gatewayID)
        cameras = loaded
        selectedCameraID = loaded.first(where: { $0.status == .ready })?.id ?? loaded.first?.id
        guard selectedCameraID != nil else {
            phase = .failed("采集设备已连接，但没有可用镜头。")
            return
        }
        phase = .ready
        await loadPreview()
    }

    private func loadPreview() async {
        guard
            let service,
            let gatewayID = gateway?.gatewayID,
            let cameraID = selectedCameraID
        else { return }
        do {
            preview = try await service.preview(cameraID: cameraID, gatewayID: gatewayID)
        } catch {
            preview = nil
        }
    }

    private func runCommand(_ command: EdgeGatewayClient.Command, success: Phase) async {
        guard
            let service,
            let gatewayID = gateway?.gatewayID,
            let sessionID = recordingSession?.id
        else { return }
        do {
            recordingSession = try await service.command(command, sessionID: sessionID, gatewayID: gatewayID)
            phase = success
        } catch {
            phase = .failed(message(for: error))
        }
    }

    private func persistDownload(_ temporaryURL: URL, fileName: String) throws -> URL {
        let root = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ).appendingPathComponent("Kwils/ProfessionalCaptures", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let cleanName = URL(fileURLWithPath: fileName).lastPathComponent
        let destination = root.appendingPathComponent("\(UUID().uuidString)-\(cleanName)")
        try FileManager.default.moveItem(at: temporaryURL, to: destination)
        return destination
    }

    private func message(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }
}

private enum CaptureConsoleSection: String, Hashable, CaseIterable {
    case mode = "录像模式"
    case ai = "AI 功能"
    case camera = "专业拍摄设置"
    case metrics = "实时数据看板"
    case workflow = "工作流程"

    var icon: String {
        switch self {
        case .mode: "camera.aperture"
        case .ai: "scope"
        case .camera: "slider.horizontal.3"
        case .metrics: "chart.xyaxis.line"
        case .workflow: "arrow.triangle.branch"
        }
    }

    var number: Int {
        Self.allCases.firstIndex(of: self).map { $0 + 1 } ?? 1
    }
}

struct ProfessionalCaptureView: View {
    @Environment(AppStore.self) private var store
    @Environment(MediaStore.self) private var media
    @Environment(\.dismiss) private var dismiss

    let courtName: String
    let openReplay: (Recording.ID) -> Void

    @StateObject private var controller: ProfessionalCaptureController
    @ObservedObject private var localRecorder: CameraRecorder
    @State private var mode: RecordingCaptureMode
    @State private var pairingCode = ""
    @State private var player: AVPlayer?
    @State private var savedRecordingID: Recording.ID?
    @State private var showPairing = false
    @State private var playerTracking = true
    @State private var shuttleTracking = true
    @State private var selectedLocalSlotID: String?
    @State private var showLiveCenter = false
    @State private var consoleExpanded = true
    @State private var expandedConsoleSections: Set<CaptureConsoleSection> = [.mode]
    @State private var tacticalGrid = false
    @State private var smartFraming = false
    @State private var poseTracking = true
    @State private var lockedCourtBox: CGRect?
    @State private var scoreHome = 0
    @State private var scoreAway = 0
    @State private var scoreVisible = false
    @State private var movementTrail: [CGPoint] = []
    @State private var lastSnapshotURL: URL?
    @State private var transientNotice: String?
    @State private var batteryLevel: Int?
    @State private var freeStorage = "--"
    @State private var analysisReady = false
    @State private var insightExpanded = true

    init(
        source: CaptureSourceDescriptor,
        courtName: String,
        mode: RecordingCaptureMode,
        localRecorder: CameraRecorder? = nil,
        openReplay: @escaping (Recording.ID) -> Void
    ) {
        self.courtName = courtName
        self.openReplay = openReplay
        _controller = StateObject(wrappedValue: ProfessionalCaptureController(source: source))
        #if DEBUG
        let cameraMode: CameraRecorder.OperatingMode = ProcessInfo.processInfo.environment["KWILS_UI_TEST_PRO_CAPTURE"] == "1"
            ? .simulatedUITest : .live
        #else
        let cameraMode: CameraRecorder.OperatingMode = .live
        #endif
        _localRecorder = ObservedObject(wrappedValue: localRecorder ?? CameraRecorder(mode: cameraMode))
        _mode = State(initialValue: mode)
    }

    var body: some View {
        GeometryReader { proxy in
            let previewHeight = max(370, proxy.size.height * (consoleExpanded ? 0.47 : 0.69))
            VStack(spacing: 0) {
                immersivePreview
                    .frame(height: previewHeight)
                cameraControlDeck
                    .frame(maxHeight: .infinity)
            }
            .background(Color.black)
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .task {
            localRecorder.onRecordingFinished = { url in
                Task { await importLocalRecording(url) }
            }
            await Task.yield()
            localRecorder.activatePreview()
            if selectedLocalSlotID == nil,
               let slot = localRecorder.availableSlots.first(where: { $0.id == localRecorder.activeSlotID })
                    ?? localRecorder.availableSlots.first {
                selectedLocalSlotID = slot.id
            }
            UIDevice.current.isBatteryMonitoringEnabled = true
            let level = UIDevice.current.batteryLevel
            batteryLevel = level < 0 ? nil : Int((level * 100).rounded())
            freeStorage = await Self.loadFreeStorageText()
            if controller.source.controlBaseURL != nil {
                await controller.connect()
            }
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            analysisReady = true
            syncLiveAnalysis()
        }
        .onChange(of: localRecorder.availableSlots) { _, slots in
            guard selectedLocalSlotID == nil,
                  let slot = slots.first(where: { $0.id == localRecorder.activeSlotID }) ?? slots.first
            else { return }
            selectedLocalSlotID = slot.id
        }
        .onChange(of: playerTracking) { _, _ in syncLiveAnalysis() }
        .onChange(of: shuttleTracking) { _, _ in syncLiveAnalysis() }
        .onChange(of: poseTracking) { _, _ in syncLiveAnalysis() }
        .onChange(of: selectedLocalSlotID) { _, _ in syncLiveAnalysis() }
        .onChange(of: localRecorder.subjectBox) { _, box in
            guard let box else { return }
            movementTrail.append(CGPoint(x: box.midX, y: box.midY))
            if movementTrail.count > 72 { movementTrail.removeFirst(movementTrail.count - 72) }
        }
        .sheet(isPresented: $showPairing) { pairingSheet }
        .onChange(of: controller.phase) { _, phase in
            if phase == .pairing { showPairing = true }
            if phase == .ready { showPairing = false }
        }
        .onChange(of: controller.preview) { _, preview in
            player?.pause()
            player = preview.map { AVPlayer(url: $0.streamURL) }
            player?.play()
        }
        .onDisappear {
            analysisReady = false
            player?.pause()
            localRecorder.suspendPreview()
        }
        .sheet(isPresented: $showLiveCenter) {
            LiveCenterSheet(recorder: localRecorder)
        }
        .interactiveDismissDisabled(isCaptureActive || isFinalizing)
        .overlay(alignment: .topLeading) {
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityElement(children: .ignore)
                .accessibilityIdentifier("kwils.professional.capture.workspace")
        }
    }

    private var immersivePreview: some View {
        ZStack {
            Color.black
            if selectedLocalSlotID != nil {
                CameraPreview(session: localRecorder.session)
            } else if let player {
                VideoPlayer(player: player)
            } else {
                CourtLines()
                    .stroke(.white.opacity(0.16), lineWidth: 1)
                    .padding(38)
                VStack(spacing: 10) {
                    ProgressView().tint(Brand.lime)
                    Text(previewPlaceholder)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.72))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 44)
                }
            }

            LinearGradient(colors: [.black.opacity(0.68), .clear, .black.opacity(0.62)], startPoint: .top, endPoint: .bottom)

            if selectedLocalSlotID != nil {
                if tacticalGrid { LevelingGrid() }
                CourtBoxOverlay(
                    box: lockedCourtBox ?? localRecorder.courtStatus?.box,
                    locked: lockedCourtBox != nil,
                    scanning: false
                )
                if playerTracking { SubjectTracker(box: localRecorder.subjectBox) }
                if shuttleTracking { ShuttleTrailOverlay(points: localRecorder.trajectoryPoints) }
                if poseTracking { PoseSkeletonOverlay(segments: localRecorder.bodyPoseSegments) }
                if smartFraming { FramingReticle(box: localRecorder.subjectBox, fullCourt: false) }
            }

            VStack(spacing: 0) {
                cameraHeader
                HStack(spacing: 8) {
                    Text(courtName).lineLimit(1)
                    Text("·")
                    Text(mode.shortLabel)
                    Spacer(minLength: 8)
                    Text("剩余 \(freeStorageText)")
                }
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white.opacity(0.78))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(maxWidth: 185)
                .frame(height: 35)
                .background(.black.opacity(0.58), in: RoundedRectangle(cornerRadius: 11))
                .overlay { RoundedRectangle(cornerRadius: 11).stroke(.white.opacity(0.14)) }
                .padding(.top, 5)
                HStack(alignment: .top, spacing: 8) {
                    if selectedLocalSlotID != nil {
                        leftToolRail
                        Spacer(minLength: 0)
                        rightInsightPanel
                    } else {
                        Spacer(minLength: 0)
                    }
                }
                Spacer(minLength: 4)
                previewZoomPicker
            }
            .padding(.horizontal, 9)
            .padding(.top, 10)
            .padding(.bottom, 8)

            if scoreVisible {
                scoreOverlay
                    .transition(.scale.combined(with: .opacity))
            }

            if let transientNotice {
                Text(transientNotice)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.78), in: Capsule())
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .clipped()
    }

    private var cameraHeader: some View {
        HStack(spacing: 9) {
            Text("Kwils")
                .font(.system(size: 23, weight: .black, design: .rounded).italic())
                .foregroundStyle(.white)

            if isCaptureActive {
                Circle().fill(Brand.danger).frame(width: 8, height: 8)
                Text(durationText(TimeInterval(localRecorder.elapsedSeconds)))
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(.white)
            } else {
                statusPill
            }

            Spacer(minLength: 4)

            Text(activeFormatText)
                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .frame(height: 28)
                .background(.black.opacity(0.5), in: Capsule())

            Image(systemName: media.isOnline ? "wifi" : "wifi.slash")
                .foregroundStyle(media.isOnline ? Brand.lime : Brand.amber)
            if let batteryLevel {
                Text("\(batteryLevel)%")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(batteryLevel < 20 ? Brand.danger : Brand.lime)
            }
            Text("\(availableCameraCount)")
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.82))
                .padding(7)
                .background(.black.opacity(0.5), in: Circle())

            Button { withAnimation(.snappy) { consoleExpanded.toggle() } } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)

            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(.black.opacity(0.5), in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(isCaptureActive || isFinalizing)
            .accessibilityLabel("关闭录像")
        }
    }

    private var leftToolRail: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 2) {
                toolButton("scope", "AI追踪", playerTracking) { playerTracking.toggle() }
                toolButton("dot.scope", "羽球检测", shuttleTracking) { shuttleTracking.toggle() }
                toolButton("figure.run", "动作骨架", poseTracking) { poseTracking.toggle() }
                toolButton("viewfinder", "自动构图", smartFraming) { smartFraming.toggle() }
                toolButton("camera.metering.matrix", "球场校准", lockedCourtBox != nil) { calibrateCourt() }
                toolButton("grid", "战术网格", tacticalGrid) { tacticalGrid.toggle() }
                toolButton("star.fill", "精彩标记", false, enabled: localRecorder.state == .recording) {
                    localRecorder.addMarker(kind: "精彩标记", icon: "star.fill")
                    showNotice("已记录精彩标记")
                }
                toolButton("gauge.with.dots.needle.33percent", "慢动作书签", false, enabled: localRecorder.state == .recording) {
                    localRecorder.addMarker(kind: "慢动作书签", icon: "slowmo")
                    showNotice("已记录慢动作书签")
                }
                toolButton("number.square", "比分叠加", scoreVisible) { scoreVisible.toggle() }
            }
        }
        .frame(width: 44, height: 245)
        .opacity(selectedLocalSlotID == nil ? 0.42 : 1)
        .allowsHitTesting(selectedLocalSlotID != nil)
    }

    private func toolButton(
        _ icon: String,
        _ title: String,
        _ active: Bool,
        enabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 5.8, weight: .bold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .foregroundStyle(active ? Brand.lime : .white.opacity(enabled ? 0.8 : 0.35))
            .frame(width: 42, height: 25)
            .background(.black.opacity(0.66), in: RoundedRectangle(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .stroke(active ? Brand.lime.opacity(0.8) : .white.opacity(0.14))
            }
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(title)
        .accessibilityValue(active ? "已开启" : "已关闭")
    }

    private var rightInsightPanel: some View {
        VStack(spacing: 6) {
            Button { insightExpanded.toggle() } label: {
                HStack {
                    Text("实时洞察").font(.system(size: 9.5, weight: .bold))
                    Spacer()
                    Image(systemName: insightExpanded
                        ? "arrow.down.right.and.arrow.up.left"
                        : "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 8))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("kwils.capture.insight.toggle")
            .accessibilityLabel(insightExpanded ? "收起实时洞察" : "展开实时洞察")

            if insightExpanded {
                MiniCourtMap(playerTrail: movementTrail, shuttleTrail: localRecorder.trajectoryPoints ?? [])
                    .frame(height: 76)
                insightRow("video.fill", "多机位", "\(availableCameraCount) 路")
                insightRow("scope", "击球热区", "\(localRecorder.liveShotCount) 次")
                insightRow("figure.run", "动作骨架", localRecorder.bodyPoseSegments.isEmpty ? "等待" : "跟踪中")
                insightRow("flame.fill", "移动热力", movementIntensityText)
            }
        }
        .foregroundStyle(.white)
        .padding(8)
        .frame(width: 88)
        .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 13))
        .overlay { RoundedRectangle(cornerRadius: 13).stroke(Brand.lime.opacity(0.45)) }
        .opacity(selectedLocalSlotID == nil ? 0 : 1)
    }

    private func insightRow(_ icon: String, _ title: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Brand.lime)
                .frame(width: 22, height: 22)
                .background(.white.opacity(0.08), in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 7.5, weight: .semibold))
                Text(value)
                    .font(.system(size: 7, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.64))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 5)
        .frame(height: 34)
        .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }

    private var previewZoomPicker: some View {
        HStack(spacing: 8) {
            Text(String(format: "%.1fx", localRecorder.zoomFactor))
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(.black)
                .frame(width: 42, height: 29)
                .background(Brand.lime, in: Capsule())
            Slider(
                value: Binding(
                    get: { Double(localRecorder.zoomFactor) },
                    set: { localRecorder.setZoomFactor(CGFloat($0)) }
                ),
                in: Double(localRecorder.minimumZoomFactor)...Double(max(localRecorder.minimumZoomFactor, localRecorder.maximumZoomFactor))
            )
            .tint(Brand.lime)
            .frame(width: 112)
            .accessibilityIdentifier("kwils.capture.digital.zoom")
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .background(.black.opacity(0.65), in: Capsule())
        .opacity(selectedLocalSlotID == nil ? 0 : 1)
    }

    private var cameraControlDeck: some View {
        VStack(spacing: 7) {
            transportBar
            cameraSourceStrip
            Button { consoleExpanded.toggle() } label: {
                ZStack {
                    Capsule()
                        .fill(.white.opacity(0.34))
                        .frame(width: 44, height: 4)
                    HStack {
                        Spacer()
                        Text(consoleExpanded ? "收起" : "展开")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.5))
                        Image(systemName: consoleExpanded ? "chevron.down" : "chevron.up")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white.opacity(0.58))
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .frame(height: 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("kwils.capture.console.toggle")
            .accessibilityLabel(consoleExpanded ? "收起控制台" : "展开控制台")

            if consoleExpanded {
                captureConsole
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 9)
        .padding(.top, 7)
        .padding(.bottom, 8)
        .background(Color(red: 0.025, green: 0.035, blue: 0.035))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14))
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.08)).frame(height: 0.5) }
    }

    private var transportBar: some View {
        HStack(spacing: 11) {
            transportButton("arrow.counterclockwise.circle", "回放", enabled: savedRecordingID != nil) {
                guard let savedRecordingID else { return }
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { openReplay(savedRecordingID) }
            }
            transportButton("star", "标记", enabled: localRecorder.state == .recording) {
                localRecorder.addMarker(kind: "精彩标记", icon: "star.fill")
                showNotice("已记录精彩标记")
            }

            cameraShutterControls

            transportButton(isPaused ? "play.fill" : "pause.fill", isPaused ? "继续" : "暂停", enabled: isCaptureActive) {
                togglePause()
            }
            .accessibilityIdentifier("kwils.professional.capture.pause-resume")
            if selectedLocalSlotID != nil {
                transportButton("camera", "快照", enabled: selectedInputReady) {
                    takeSnapshot()
                }
                .accessibilityIdentifier("kwils.professional.capture.snapshot")
            } else {
                Color.clear.frame(width: 40, height: 48)
            }
        }
        .frame(height: 64)
    }

    private func transportButton(_ icon: String, _ title: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                Text(title).font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(.white.opacity(enabled ? 0.9 : 0.3))
            .frame(width: 40, height: 48)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private var cameraSourceStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(localRecorder.availableSlots) { slot in
                    compactLocalCameraButton(slot)
                }
                ForEach(controller.cameras) { camera in
                    compactExternalCameraButton(camera)
                }
            }
            .padding(.horizontal, 4)
        }
        .frame(height: 51)
    }

    private func compactLocalCameraButton(_ slot: CameraSlot) -> some View {
        let selected = selectedLocalSlotID == slot.id
        return Button {
            selectedLocalSlotID = slot.id
            localRecorder.switchCamera(to: slot)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: slot.position == .front ? "iphone" : "camera.fill")
                    .font(.caption)
                VStack(alignment: .leading, spacing: 2) {
                    Text(slot.name).font(.system(size: 9, weight: .bold)).lineLimit(1)
                    Text(slot.zoomLabel).font(.system(size: 8, weight: .medium))
                }
            }
            .foregroundStyle(selected ? .black : .white)
            .padding(.horizontal, 10)
            .frame(height: 43)
            .background(selected ? Brand.lime : .white.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).stroke(selected ? Brand.lime : .white.opacity(0.12)) }
        }
        .buttonStyle(.plain)
        .disabled(isCaptureActive || isStarting || isFinalizing)
        .accessibilityLabel("本机 \(slot.name)")
        .accessibilityIdentifier("kwils.local.camera.\(slot.id)")
        .accessibilityValue(selected ? "已选择" : "未选择")
    }

    private func compactExternalCameraButton(_ camera: EdgeGatewayCamera) -> some View {
        let selected = selectedLocalSlotID == nil && controller.selectedCameraID == camera.id
        return Button {
            selectedLocalSlotID = nil
            Task { await controller.selectCamera(camera.id) }
        } label: {
            HStack(spacing: 7) {
                Circle()
                    .fill(camera.status == .ready ? Brand.lime : Brand.textTertiary)
                    .frame(width: 6, height: 6)
                VStack(alignment: .leading, spacing: 2) {
                    Text(camera.name).font(.system(size: 9, weight: .bold)).lineLimit(1)
                    Text("\(camera.resolution) · \(camera.framesPerSecond)FPS").font(.system(size: 8))
                }
            }
            .foregroundStyle(selected ? .black : .white)
            .padding(.horizontal, 10)
            .frame(height: 43)
            .background(selected ? Brand.lime : .white.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).stroke(selected ? Brand.lime : .white.opacity(0.12)) }
        }
        .buttonStyle(.plain)
        .disabled(camera.status != .ready || isCaptureActive || isStarting || isFinalizing)
        .accessibilityIdentifier("kwils.professional.camera.\(camera.id)")
        .accessibilityValue(selected ? "已选择" : "未选择")
    }

    @ViewBuilder
    private var cameraShutterControls: some View {
        if isFinalizing || isStarting {
            ProgressView().tint(Brand.lime).frame(width: 60, height: 60)
        } else if selectedInputReady || isCaptureActive {
            Button {
                if isCaptureActive { stopSelectedCapture() }
                else { startSelectedCapture() }
            } label: {
                ZStack {
                    Circle().stroke(Brand.lime.opacity(0.62), lineWidth: 2).frame(width: 60, height: 60)
                    Circle().fill(.white).frame(width: 50, height: 50)
                    if isCaptureActive {
                        RoundedRectangle(cornerRadius: 5).fill(Brand.danger).frame(width: 22, height: 22)
                    } else {
                        Circle().fill(mode == .live ? Brand.danger : Brand.lime).frame(width: 38, height: 38)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isCaptureActive ? "停止并保存" : (mode == .live ? "开始直播" : "开始录像"))
            .accessibilityIdentifier(isCaptureActive ? "kwils.professional.capture.stop" : "kwils.professional.capture.start")
        } else {
            Button {
                if selectedLocalSlotID != nil { localRecorder.retryPreparation() }
                else { Task { await controller.connect() } }
            } label: {
                Label("重新连接", systemImage: "arrow.clockwise")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(height: 48)
            }
            .buttonStyle(.plain)
        }
    }

    private var captureConsole: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 8) {
                consoleSection(.mode) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(RecordingCaptureMode.allCases, id: \.self) { item in
                                Button {
                                    mode = item
                                } label: {
                                    Label(item.label, systemImage: item.iconName)
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(mode == item ? .black : .white.opacity(0.78))
                                        .frame(width: 84, height: 36)
                                        .background(mode == item ? Brand.lime : .white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                                }
                                .buttonStyle(.plain)
                                .disabled(isCaptureActive || isStarting || isFinalizing)
                            }
                        }
                    }
                }

                if selectedLocalSlotID != nil {
                    consoleSection(.ai) {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 7) {
                            consoleToggle("球员追踪", icon: "scope", value: $playerTracking)
                            consoleToggle("羽球检测", icon: "dot.scope", value: $shuttleTracking)
                            consoleToggle("动作骨架", icon: "figure.run", value: $poseTracking)
                            consoleToggle("自动构图", icon: "viewfinder", value: $smartFraming)
                            consoleToggle("战术网格", icon: "grid", value: $tacticalGrid)
                            consoleToggle("比分叠加", icon: "number.square", value: $scoreVisible)
                        }
                    }

                    consoleSection(.camera) {
                        VStack(spacing: 10) {
                            HStack(spacing: 8) {
                                realCameraToggle(
                                    "曝光锁定",
                                    icon: "sun.max",
                                    value: localRecorder.exposureLocked,
                                    action: localRecorder.setExposureLocked
                                )
                                realCameraToggle(
                                    "白平衡锁定",
                                    icon: "circle.lefthalf.filled",
                                    value: localRecorder.whiteBalanceLocked,
                                    action: localRecorder.setWhiteBalanceLocked
                                )
                            }
                            Text("镜头格式 \(activeFormatText) · 麦克风已授权 · 系统防抖自动")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.white.opacity(0.55))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    consoleSection(.metrics) {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 7) {
                            metricTile("录制时长", durationText(TimeInterval(localRecorder.elapsedSeconds)))
                            metricTile("击球轨迹", "\(localRecorder.liveShotCount)")
                            metricTile("球员", localRecorder.subjectBox == nil ? "等待" : "已识别")
                            metricTile("动作骨架", localRecorder.bodyPoseSegments.isEmpty ? "等待" : "跟踪中")
                            metricTile("移动强度", movementIntensityText)
                            metricTile("可用存储", freeStorageText)
                        }
                    }
                }

                consoleSection(.workflow) {
                    VStack(alignment: .leading, spacing: 9) {
                        if let savedRecordingID,
                           let pipeline = media.recordingPipelinePresentation(for: savedRecordingID) {
                            HStack(spacing: 9) {
                                Image(systemName: pipeline.phase == .ready ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath")
                                    .foregroundStyle(pipeline.phase == .ready ? Brand.lime : Brand.cyanBrand)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(pipeline.title).font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                                    Text(pipeline.detail).font(.system(size: 8)).foregroundStyle(.white.opacity(0.56)).lineLimit(2)
                                }
                            }
                            if let progress = pipeline.progress {
                                ProgressView(value: progress).tint(Brand.lime)
                            }
                        } else {
                            Text("录像停止后会真实保存到本机，并自动进入上传、球场识别、回合切分与高光处理队列。")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.white.opacity(0.58))
                        }
                        HStack(spacing: 8) {
                            if let savedRecordingID {
                                workflowButton("查看回放", icon: "play.rectangle.fill") {
                                    dismiss()
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { openReplay(savedRecordingID) }
                                }
                            }
                            if let lastSnapshotURL {
                                ShareLink(item: lastSnapshotURL) {
                                    Label("分享快照", systemImage: "square.and.arrow.up")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(.black)
                                        .frame(maxWidth: .infinity, minHeight: 34)
                                        .background(Brand.lime, in: RoundedRectangle(cornerRadius: 8))
                                }
                            }
                        }
                    }
                }
            }
        }
        .frame(maxHeight: 325)
        .accessibilityIdentifier("kwils.capture.console")
    }

    private func consoleSection<Content: View>(
        _ section: CaptureConsoleSection,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.snappy) {
                    if expandedConsoleSections.contains(section) { expandedConsoleSections.remove(section) }
                    else { expandedConsoleSections.insert(section) }
                }
            } label: {
                HStack(spacing: 8) {
                    Circle()
                        .stroke(Brand.lime.opacity(0.75), lineWidth: 1)
                        .frame(width: 18, height: 18)
                        .overlay {
                            Text("\(section.number)")
                                .font(.system(size: 9, weight: .black, design: .monospaced))
                                .foregroundStyle(Brand.lime)
                        }
                    Text(section.rawValue).font(.system(size: 11, weight: .bold))
                    Spacer()
                    Image(systemName: expandedConsoleSections.contains(section) ? "chevron.up" : "chevron.down")
                        .font(.caption2)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .frame(height: 36)
            }
            .buttonStyle(.plain)
            if expandedConsoleSections.contains(section) {
                content()
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
            }
        }
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.08)) }
    }

    private func consoleToggle(_ title: String, icon: String, value: Binding<Bool>) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).foregroundStyle(value.wrappedValue ? Brand.lime : .white.opacity(0.45))
            Text(title).font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
            Spacer()
            Toggle("", isOn: value).labelsHidden().tint(Brand.lime).scaleEffect(0.72)
        }
        .padding(.horizontal, 8)
        .frame(height: 36)
        .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 8))
    }

    private func realCameraToggle(_ title: String, icon: String, value: Bool, action: @escaping (Bool) -> Void) -> some View {
        Button { action(!value) } label: {
            HStack(spacing: 7) {
                Image(systemName: icon).foregroundStyle(value ? Brand.lime : .white.opacity(0.46))
                Text(title).font(.system(size: 9, weight: .bold))
                Spacer()
                Text(value ? "已锁定" : "自动").font(.system(size: 8, weight: .bold)).foregroundStyle(value ? Brand.lime : .white.opacity(0.48))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }

    private func metricTile(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 8)).foregroundStyle(.white.opacity(0.48))
            Text(value).font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(.white).lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 43, alignment: .leading)
        .padding(.horizontal, 8)
        .background(.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 8))
    }

    private func workflowButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, minHeight: 34)
                .background(Brand.lime, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }

    private var scoreOverlay: some View {
        HStack(spacing: 12) {
            Button { scoreHome = max(0, scoreHome - 1) } label: { Image(systemName: "minus.circle") }
            Button { scoreHome += 1 } label: { Text("\(scoreHome)") }
            Text(":").foregroundStyle(.white.opacity(0.5))
            Button { scoreAway += 1 } label: { Text("\(scoreAway)") }
            Button { scoreAway = max(0, scoreAway - 1) } label: { Image(systemName: "minus.circle") }
        }
        .font(.title3.monospacedDigit().weight(.black))
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .frame(height: 42)
        .background(.black.opacity(0.76), in: Capsule())
        .overlay { Capsule().stroke(Brand.lime.opacity(0.6)) }
    }

    private var activeFormatText: String {
        if selectedLocalSlotID != nil { return localRecorder.activeFormatLabel }
        if let camera = controller.selectedCamera { return "\(camera.resolution)/\(camera.framesPerSecond)" }
        return "--"
    }

    private var availableCameraCount: Int {
        localRecorder.availableSlots.count + controller.cameras.filter { $0.status == .ready }.count
    }

    private var movementIntensity: Double {
        guard movementTrail.count > 1 else { return 0 }
        let distances = zip(movementTrail.dropFirst(), movementTrail).map { current, previous in
            hypot(Double(current.x - previous.x), Double(current.y - previous.y))
        }
        return min(1, distances.reduce(0, +) / Double(max(1, distances.count)) * 18)
    }

    private var movementIntensityText: String {
        switch movementIntensity {
        case 0: "等待"
        case ..<0.22: "低"
        case ..<0.5: "中"
        default: "高"
        }
    }

    private var freeStorageText: String {
        freeStorage
    }

    nonisolated private static func loadFreeStorageText() async -> String {
        await Task.detached(priority: .utility) {
            let values = try? FileManager.default.url(
                for: .documentDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            ).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            guard let bytes = values?.volumeAvailableCapacityForImportantUsage else { return "--" }
            return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        }.value
    }

    private func calibrateCourt() {
        if lockedCourtBox != nil {
            lockedCourtBox = nil
            showNotice("球场校准已解除")
            return
        }
        localRecorder.setAnalyzing(true)
        Task {
            let detected = await localRecorder.detectCourtOnce()
            if detected != nil, let box = localRecorder.courtStatus?.box, !box.isEmpty {
                lockedCourtBox = box
                showNotice("球场区域已校准")
            } else {
                showNotice("当前画面未识别到完整球场线")
            }
        }
    }

    private func takeSnapshot() {
        Task {
            if let url = await localRecorder.captureSnapshot() {
                lastSnapshotURL = url
                showNotice("快照已保存")
            } else {
                showNotice("当前画面尚未准备完成")
            }
        }
    }

    private func togglePause() {
        Task {
            if selectedLocalSlotID != nil {
                if localRecorder.isPaused { localRecorder.resumeRecording() }
                else { localRecorder.pauseRecording() }
            } else if controller.phase == .paused {
                await controller.resume()
            } else {
                await controller.pause()
            }
        }
    }

    private func stopSelectedCapture() {
        Task {
            if selectedLocalSlotID != nil {
                localRecorder.stopRecording()
            } else {
                await controller.stopAndDownload()
                await importCompletedRecording()
            }
        }
    }

    private func showNotice(_ message: String) {
        withAnimation(.snappy) { transientNotice = message }
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            if transientNotice == message {
                withAnimation(.easeOut) { transientNotice = nil }
            }
        }
    }

    private var selectedCameraTitle: String {
        if let selectedLocalSlot { return "本机 · \(selectedLocalSlot.name)" }
        if let camera = controller.selectedCamera { return camera.name }
        return "正在准备镜头"
    }

    private var previewCard: some View {
        ZStack {
            Brand.graphite
            if selectedLocalSlotID != nil {
                CameraPreview(session: localRecorder.session)
            } else if let player {
                VideoPlayer(player: player)
            } else {
                CourtLines().stroke(.white.opacity(0.12), lineWidth: 1).padding(26)
                VStack(spacing: 10) {
                    Image(systemName: "video.badge.waveform.fill")
                        .font(.title2)
                        .foregroundStyle(Brand.cyanBrand)
                    Text(previewPlaceholder)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.72))
                }
            }
            VStack {
                HStack {
                    statusPill
                    Spacer()
                    if let slot = selectedLocalSlot {
                        Text("本机 · \(slot.zoomLabel)")
                            .font(.caption2.monospacedDigit().weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9).padding(.vertical, 6)
                            .background(.black.opacity(0.55), in: Capsule())
                    } else if let camera = controller.selectedCamera {
                        Text("\(camera.resolution) · \(camera.framesPerSecond) FPS")
                            .font(.caption2.monospacedDigit().weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9).padding(.vertical, 6)
                            .background(.black.opacity(0.55), in: Capsule())
                    }
                }
                Spacer()
            }
            .padding(12)
        }
        .frame(height: 238)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).stroke(Brand.hairline) }
    }

    private var statusCard: some View {
        HStack(spacing: 12) {
            Image(systemName: statusIcon)
                .font(.headline)
                .foregroundStyle(statusColor)
                .frame(width: 42, height: 42)
                .background(statusColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 3) {
                Text(statusTitle).font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                Text(statusDetail).font(.caption).foregroundStyle(Brand.textSecondary)
            }
            Spacer()
            if isConnecting || isStarting || isFinalizing {
                ProgressView().tint(Brand.primary)
            }
        }
        .padding(14)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).stroke(Brand.hairline) }
    }

    private var pairingSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Label("首次连接授权", systemImage: "lock.shield.fill")
                    .font(.headline.weight(.heavy))
                Text("输入采集设备屏幕上的 6 位配对码。授权只保存在本机 Keychain，之后会直接进入录像界面。")
                    .font(.caption)
                    .foregroundStyle(Brand.textSecondary)
                SecureField("6 位配对码", text: $pairingCode)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                    .padding(13)
                    .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: 10))
                Button {
                    Task { await controller.pair(code: pairingCode) }
                } label: {
                    Label("连接设备", systemImage: "link")
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(Brand.graphite)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Brand.lime, in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(BentoPress())
                .disabled(pairingCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(18)
            .navigationTitle("连接录像设备")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.height(330)])
        .interactiveDismissDisabled(controller.phase == .pairing)
    }

    private var cameraCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionTitle(kicker: "CAMERA SOURCE", title: "多机位镜头")
                Spacer()
                Text("\(localRecorder.availableSlots.count + controller.cameras.filter { $0.status == .ready }.count) 个可用")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Brand.textSecondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(localRecorder.availableSlots) { slot in
                        localCameraButton(slot)
                    }
                    ForEach(controller.cameras) { camera in
                        cameraButton(camera)
                    }
                }
            }
            Text(isCaptureActive ? "采集中已锁定当前写入镜头，停止后可切换下一机位。" : "在此选择任意可用镜头，主预览会立即切换。")
                .font(.caption2)
                .foregroundStyle(Brand.textSecondary)
        }
        .padding(14)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).stroke(Brand.hairline) }
    }

    private var modeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(kicker: "CAPTURE MODE", title: "选择工作模式")
            Picker("工作模式", selection: $mode) {
                Label("录像", systemImage: "record.circle").tag(RecordingCaptureMode.record)
                Label("直播", systemImage: "dot.radiowaves.left.and.right").tag(RecordingCaptureMode.live)
            }
            .pickerStyle(.segmented)
            .disabled(isCaptureActive || isStarting || isFinalizing)
            .accessibilityIdentifier("kwils.professional.capture.mode")
            Text(mode == .live ? "直播模式会建立实时输出，并同步保留本场录像。" : "录像模式会在采集设备完成原片封装，再进入回放和 AI 处理。")
                .font(.caption2)
                .foregroundStyle(Brand.textSecondary)
        }
        .padding(14)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).stroke(Brand.hairline) }
    }

    private var sportAssistCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(kicker: "SPORT AI", title: "运动录像功能")
            HStack(spacing: 0) {
                assistToggle("person.crop.rectangle", "球员识别", $playerTracking)
                assistToggle("scope", "击球检测", $shuttleTracking)
                assistStatus("number.square", "比分识别", "未接入")
                assistStatus("sparkles", "精彩时刻", "保存后分析")
            }
            Text(selectedLocalSlotID == nil
                 ? "外部镜头原片保存后进入真实 AI 队列；实时识别只在本机镜头画面启用。"
                 : "球员与击球检测在本机实时运行；精彩时刻在录像保存后进入 AI 队列。")
                .font(.caption2)
                .foregroundStyle(Brand.textSecondary)
        }
        .padding(14)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).stroke(Brand.hairline) }
    }

    private func assistToggle(_ icon: String, _ title: String, _ value: Binding<Bool>) -> some View {
        VStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(value.wrappedValue ? Brand.lime : Brand.textTertiary)
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(1)
            Toggle("", isOn: value)
                .labelsHidden()
                .tint(Brand.lime)
                .scaleEffect(0.72)
        }
        .frame(maxWidth: .infinity)
        .disabled(selectedLocalSlotID == nil)
    }

    private func assistStatus(_ icon: String, _ title: String, _ status: String) -> some View {
        VStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Brand.textTertiary)
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(1)
            Text(status)
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(Brand.textSecondary)
                .padding(.horizontal, 6)
                .frame(height: 20)
                .background(Brand.surfaceAlt, in: Capsule())
        }
        .frame(maxWidth: .infinity)
    }

    private func syncLiveAnalysis() {
        let localReady = analysisReady && selectedLocalSlotID != nil
        localRecorder.setAnalysisFeatures(
            court: localReady,
            player: localReady && playerTracking,
            shuttle: localReady && shuttleTracking,
            pose: localReady && poseTracking
        )
    }

    private func cameraButton(_ camera: EdgeGatewayCamera) -> some View {
        let selected = selectedLocalSlotID == nil && controller.selectedCameraID == camera.id
        return Button {
            selectedLocalSlotID = nil
            Task { await controller.selectCamera(camera.id) }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8).fill(Brand.graphite)
                    CourtLines().stroke(.white.opacity(0.16), lineWidth: 0.8).padding(10)
                    Image(systemName: "video.fill")
                        .font(.headline)
                        .foregroundStyle(selected ? Brand.lime : .white.opacity(0.72))
                }
                .frame(width: 132, height: 76)
                .overlay(alignment: .topTrailing) {
                    Circle()
                        .fill(camera.status == .ready ? Brand.lime : Brand.textTertiary)
                        .frame(width: 7, height: 7)
                        .padding(8)
                }
                Text(camera.name)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Brand.textPrimary)
                    .lineLimit(1)
                Text("\(camera.resolution) · \(camera.framesPerSecond) FPS")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Brand.textSecondary)
            }
            .padding(8)
            .background(selected ? Brand.lime.opacity(0.12) : Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(selected ? Brand.lime : Brand.hairline, lineWidth: selected ? 2 : 1)
            }
        }
        .buttonStyle(.plain)
        .disabled(camera.status != .ready || isCaptureActive || isStarting || isFinalizing)
        .accessibilityIdentifier("kwils.professional.camera.\(camera.id)")
        .accessibilityValue(selected ? "已选择" : "未选择")
    }

    private func localCameraButton(_ slot: CameraSlot) -> some View {
        let selected = selectedLocalSlotID == slot.id
        return Button {
            selectedLocalSlotID = slot.id
            localRecorder.switchCamera(to: slot)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8).fill(Brand.graphite)
                    CourtLines().stroke(.white.opacity(0.16), lineWidth: 0.8).padding(10)
                    Image(systemName: slot.position == .front ? "person.crop.rectangle" : "iphone.gen3")
                        .font(.headline)
                        .foregroundStyle(selected ? Brand.lime : .white.opacity(0.72))
                }
                .frame(width: 132, height: 76)
                .overlay(alignment: .topTrailing) {
                    Circle().fill(Brand.lime).frame(width: 7, height: 7).padding(8)
                }
                Text(slot.name)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Brand.textPrimary)
                    .lineLimit(1)
                Text("本机 · \(slot.zoomLabel)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Brand.textSecondary)
            }
            .padding(8)
            .background(selected ? Brand.lime.opacity(0.12) : Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(selected ? Brand.lime : Brand.hairline, lineWidth: selected ? 2 : 1)
            }
        }
        .buttonStyle(.plain)
        .disabled(isCaptureActive || isStarting || isFinalizing)
        .accessibilityIdentifier("kwils.local.camera.\(slot.id)")
        .accessibilityValue(selected ? "已选择" : "未选择")
    }

    private var isCaptureActive: Bool {
        localRecorder.isCaptureActive || controller.phase == .recording || controller.phase == .paused
    }

    private var selectedLocalSlot: CameraSlot? {
        localRecorder.availableSlots.first { $0.id == selectedLocalSlotID }
    }

    private var selectedInputReady: Bool {
        if selectedLocalSlotID != nil {
            return localRecorder.state == .ready
        }
        return controller.phase == .ready
    }

    private var isPaused: Bool {
        selectedLocalSlotID != nil ? localRecorder.isPaused : controller.phase == .paused
    }

    private var isConnecting: Bool {
        if selectedLocalSlotID != nil {
            return localRecorder.state == .requestingPermission || localRecorder.state == .configuring
        }
        return controller.phase == .connecting
    }

    private var isStarting: Bool {
        selectedLocalSlotID != nil ? localRecorder.state == .starting : controller.phase == .starting
    }

    private var isFinalizing: Bool {
        selectedLocalSlotID != nil ? localRecorder.state == .finalizing : controller.phase == .finalizing
    }

    private var captureCompleted: Bool {
        savedRecordingID != nil || controller.phase == .completed
    }

    private var readyDescription: String {
        if selectedLocalSlotID != nil {
            return mode == .live
                ? "使用本机镜头进入真实直播中心，推流地址与密钥仅保存在本机。"
                : "使用本机摄像头录制，停止后原片直接进入回放和 AI 处理。"
        }
        return mode == .live
            ? "由所选外部镜头启动直播，并同步保留本场录像。"
            : "录像保存在采集设备，停止后自动封装并进入回放。"
    }

    private func startSelectedCapture() {
        savedRecordingID = nil
        if selectedLocalSlotID != nil {
            if mode == .live {
                showLiveCenter = true
            } else {
                localRecorder.startRecording()
            }
            return
        }
        Task { await controller.start(courtName: courtName, mode: mode) }
    }

    private var readyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(mode.label) · \(courtName)").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                    Text(readyDescription)
                        .font(.caption).foregroundStyle(Brand.textSecondary)
                }
                Spacer()
            }
            Button {
                startSelectedCapture()
            } label: {
                Label(mode == .live ? "开始直播" : "开始录像", systemImage: mode == .live ? "dot.radiowaves.left.and.right" : "record.circle")
                    .font(.headline.weight(.heavy)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 15)
                    .background(Brand.graphite, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(alignment: .top) { Rectangle().fill(Brand.cyanBrand).frame(height: 2) }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(BentoPress())
            .accessibilityIdentifier("kwils.professional.capture.start")
        }
        .padding(14)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).stroke(Brand.hairline) }
    }

    private var transportCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isPaused ? "采集已暂停" : (mode == .live ? "正在直播" : "正在录像"))
                        .font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                    Text(selectedLocalSlotID != nil
                         ? "原始文件保存在本机，结束后自动进入回放。"
                         : "原始文件保留在采集设备，结束后自动进入回放。")
                        .font(.caption).foregroundStyle(Brand.textSecondary)
                }
                Spacer()
            }
            HStack(spacing: 10) {
                Button {
                    Task {
                        if selectedLocalSlotID != nil {
                            if localRecorder.isPaused { localRecorder.resumeRecording() }
                            else { localRecorder.pauseRecording() }
                        } else if controller.phase == .paused {
                            await controller.resume()
                        } else {
                            await controller.pause()
                        }
                    }
                } label: {
                    Label(isPaused ? "继续" : "暂停", systemImage: isPaused ? "play.fill" : "pause.fill")
                        .font(.subheadline.weight(.bold)).foregroundStyle(Brand.textPrimary)
                        .frame(maxWidth: .infinity).padding(.vertical, 13)
                        .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: 8))
                }
                .accessibilityIdentifier("kwils.professional.capture.pause-resume")
                Button {
                    Task {
                        if selectedLocalSlotID != nil {
                            localRecorder.stopRecording()
                        } else {
                            await controller.stopAndDownload()
                            await importCompletedRecording()
                        }
                    }
                } label: {
                    Label("停止并保存", systemImage: "stop.fill")
                        .font(.subheadline.weight(.bold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 13)
                        .background(Brand.danger, in: RoundedRectangle(cornerRadius: 8))
                }
                .accessibilityIdentifier("kwils.professional.capture.stop")
            }
            .buttonStyle(BentoPress())
        }
        .padding(14)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).stroke(Brand.hairline) }
    }

    private var completedCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("录像已安全进入回放", systemImage: "checkmark.seal.fill")
                .font(.subheadline.weight(.heavy)).foregroundStyle(Brand.teal)
            if selectedLocalSlotID != nil {
                Text("本机原片已保存，并已进入回放与媒体处理队列。")
                    .font(.caption).foregroundStyle(Brand.textSecondary)
            } else if let manifest = controller.manifest {
                Text("\(durationText(manifest.durationSeconds)) · \(byteText(manifest.byteSize)) · 已完成文件校验清单")
                    .font(.caption).foregroundStyle(Brand.textSecondary)
            }
            Button {
                guard let savedRecordingID else { return }
                dismiss()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { openReplay(savedRecordingID) }
            } label: {
                Label("在 Replay 查看", systemImage: "play.rectangle.fill")
                    .font(.subheadline.weight(.heavy)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).padding(.vertical, 13)
                    .background(Brand.primary, in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(BentoPress())
            .disabled(savedRecordingID == nil)
        }
        .padding(14)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).stroke(Brand.teal.opacity(0.5)) }
    }

    private var retryCard: some View {
        Button {
            if selectedLocalSlotID != nil {
                localRecorder.retryPreparation()
            } else {
                Task { await controller.connect() }
            }
        } label: {
                Label(selectedLocalSlotID != nil ? "重新启用本机摄像头" : "重新连接采集设备", systemImage: "arrow.clockwise")
                .font(.subheadline.weight(.bold)).foregroundStyle(Brand.primary)
                .frame(maxWidth: .infinity).padding(.vertical, 12)
                .background(Brand.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(BentoPress())
    }

    @MainActor
    private func importCompletedRecording() async {
        guard
            savedRecordingID == nil,
            controller.phase == .completed,
            let url = controller.localRecordingURL,
            let manifest = controller.manifest
        else { return }
        let cameraName = controller.selectedCamera?.name ?? controller.source.name
        let recordingID = store.addRecording(
            url: url,
            source: .professionalCamera,
            duration: manifest.durationSeconds,
            courtName: courtName,
            title: "\(mode.label) · \(courtName)",
            tags: [mode.label, "专业设备", cameraName],
            reviewNotes: "由 \(controller.source.name) 完成采集与文件封装。",
            captureMode: mode,
            syncOwner: .mediaPipeline
        )
        savedRecordingID = recordingID
        await store.generateCover(for: recordingID)
        if let recording = store.recording(id: recordingID) {
            _ = media.startReleasePipeline(for: recording)
        }
    }

    @MainActor
    private func importLocalRecording(_ url: URL) async {
        let asset = AVURLAsset(url: url)
        let duration: TimeInterval
        if let loadedDuration = try? await asset.load(.duration) {
            duration = CMTimeGetSeconds(loadedDuration)
        } else {
            duration = 0
        }
        let slotName = selectedLocalSlot?.name ?? "本机镜头"
        let markers = localRecorder.liveMarkers.map { RecordingMarker(second: $0.second, kind: $0.kind) }
        let recordingID = store.addRecording(
            url: url,
            source: .camera,
            duration: duration,
            courtName: courtName,
            title: "\(mode.label) · \(courtName)",
            tags: [mode.label, "本机摄像头", slotName],
            reviewNotes: "由 \(slotName) 完成真实本机采集。",
            captureMode: mode,
            motionReport: localRecorder.lastMotionReport,
            liveMarkers: markers.isEmpty ? nil : markers,
            syncOwner: .mediaPipeline
        )
        savedRecordingID = recordingID
        if !localRecorder.isSimulatedUITest {
            await store.generateCover(for: recordingID)
        }
        if let recording = store.recording(id: recordingID) {
            _ = media.startReleasePipeline(for: recording)
        }
    }

    private var statusPill: some View {
        HStack(spacing: 6) {
            Circle().fill(statusColor).frame(width: 7, height: 7)
            Text(statusShortLabel).font(.caption2.weight(.heavy))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 9).padding(.vertical, 6)
        .background(.black.opacity(0.55), in: Capsule())
    }

    private var previewPlaceholder: String {
        if selectedLocalSlotID != nil {
            switch localRecorder.state {
            case .requestingPermission: return "正在请求摄像头与麦克风权限"
            case .configuring: return "正在启动本机实时画面"
            case .denied(let message), .failed(let message): return message
            default: return "等待本机实时画面"
            }
        }
        switch controller.phase {
        case .connecting: return "正在建立设备安全会话"
        case .pairing: return "完成首次授权后加载机位预览"
        case .unsupported: return "设备控制协议不可用"
        default: return "等待机位实时画面"
        }
    }

    private var statusShortLabel: String {
        if selectedLocalSlotID != nil {
            switch localRecorder.state {
            case .recording: return "REC"
            case .paused: return "PAUSED"
            case .finalizing: return "FINALIZING"
            case .ready: return savedRecordingID == nil ? "READY" : "SAVED"
            default: return "CONNECTING"
            }
        }
        switch controller.phase {
        case .recording: return "REC"
        case .paused: return "PAUSED"
        case .finalizing: return "FINALIZING"
        case .completed: return "SAVED"
        case .ready: return "READY"
        default: return "CONNECTING"
        }
    }

    private var statusTitle: String {
        if selectedLocalSlotID != nil {
            switch localRecorder.state {
            case .idle: return "正在启用本机摄像头"
            case .requestingPermission: return "等待摄像头授权"
            case .configuring: return "正在准备实时画面"
            case .ready: return savedRecordingID == nil ? "本机镜头已就绪" : "录像已保存"
            case .starting: return "正在开始录像"
            case .recording: return "本机镜头正在录像"
            case .pausing: return "正在暂停录像"
            case .paused: return "录像已暂停"
            case .resuming: return "正在继续录像"
            case .finalizing: return "正在封装本机录像"
            case .denied: return "需要摄像头权限"
            case .failed: return "本机摄像头暂不可用"
            }
        }
        switch controller.phase {
        case .idle: return "等待连接"
        case .connecting: return "正在连接采集设备"
        case .pairing: return "需要安全配对"
        case .ready: return "录像设备已就绪"
        case .starting: return "正在创建录制会话"
        case .recording: return mode == .live ? "镜头正在直播" : "镜头正在录像"
        case .paused: return "录制已暂停"
        case .finalizing: return "正在封装并校验录像"
        case .completed: return "录像交接完成"
        case .unsupported: return "设备协议信息不完整"
        case .failed: return "录像设备暂不可用"
        }
    }

    private var statusDetail: String {
        if selectedLocalSlotID != nil {
            switch localRecorder.state {
            case .denied(let message), .failed(let message): return message
            case .ready: return "\(localRecorder.availableSlots.count) 个本机镜头可选 · 原片保存在本机"
            case .finalizing: return "正在安全写入录像文件，请不要关闭页面。"
            default: return selectedLocalSlot?.detail ?? "使用本机真实摄像头与麦克风"
            }
        }
        switch controller.phase {
        case .unsupported(let message), .failed(let message): return message
        case .pairing: return "授权后可控制机位、录像和文件交接。"
        case .ready: return "\(controller.cameras.count) 个机位可选 · 协议 v\(controller.gateway?.protocolVersion ?? "-")"
        case .finalizing: return "请保持在同一局域网，完成前不要关闭页面。"
        case .completed: return "已生成本地媒体资产并启动标准处理队列。"
        default: return controller.source.detail ?? "录像设备采集"
        }
    }

    private var statusIcon: String {
        if selectedLocalSlotID != nil {
            switch localRecorder.state {
            case .ready: return "checkmark.circle.fill"
            case .recording: return "record.circle"
            case .paused: return "pause.circle.fill"
            case .denied, .failed: return "exclamationmark.triangle.fill"
            default: return "iphone.gen3"
            }
        }
        switch controller.phase {
        case .ready, .completed: return "checkmark.circle.fill"
        case .recording: return "record.circle"
        case .paused: return "pause.circle.fill"
        case .failed, .unsupported: return "exclamationmark.triangle.fill"
        case .pairing: return "lock.fill"
        default: return "antenna.radiowaves.left.and.right"
        }
    }

    private var statusColor: Color {
        if selectedLocalSlotID != nil {
            switch localRecorder.state {
            case .ready: return Brand.teal
            case .recording: return Brand.danger
            case .paused: return Brand.amber
            case .denied, .failed: return Brand.danger
            default: return Brand.primary
            }
        }
        switch controller.phase {
        case .ready, .completed: return Brand.teal
        case .recording: return Brand.danger
        case .paused: return Brand.amber
        case .failed, .unsupported: return Brand.danger
        default: return Brand.primary
        }
    }

    private func durationText(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    private func byteText(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

private struct PoseSkeletonOverlay: View {
    let segments: [PoseSegment]

    var body: some View {
        GeometryReader { proxy in
            Path { path in
                for segment in segments {
                    path.move(to: CGPoint(x: segment.start.x * proxy.size.width, y: segment.start.y * proxy.size.height))
                    path.addLine(to: CGPoint(x: segment.end.x * proxy.size.width, y: segment.end.y * proxy.size.height))
                }
            }
            .stroke(Brand.cyanBrand, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            .shadow(color: Brand.cyanBrand.opacity(0.75), radius: 4)
        }
        .allowsHitTesting(false)
    }
}

private struct MiniCourtMap: View {
    let playerTrail: [CGPoint]
    let shuttleTrail: [CGPoint]

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(.black.opacity(0.5))
                Path { path in
                    let rect = proxy.frame(in: .local).insetBy(dx: 7, dy: 6)
                    path.addRect(rect)
                    path.move(to: CGPoint(x: rect.midX, y: rect.minY))
                    path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
                    path.move(to: CGPoint(x: rect.minX, y: rect.midY))
                    path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
                }
                .stroke(.white.opacity(0.35), lineWidth: 0.7)

                ForEach(Array(playerTrail.suffix(18).enumerated()), id: \.offset) { index, point in
                    Circle()
                        .fill(Brand.lime.opacity(0.25 + Double(index) / 24))
                        .frame(width: 4, height: 4)
                        .position(x: point.x * proxy.size.width, y: point.y * proxy.size.height)
                }
                ForEach(Array(shuttleTrail.suffix(8).enumerated()), id: \.offset) { _, point in
                    Circle()
                        .fill(Brand.cyanBrand)
                        .frame(width: 3, height: 3)
                        .position(x: point.x * proxy.size.width, y: point.y * proxy.size.height)
                }
            }
        }
    }
}

#if DEBUG
private actor MockEdgeGatewayService: EdgeGatewayServicing {
    func gatewayInfo() async throws -> EdgeGatewayInfo {
        EdgeGatewayInfo(
            gatewayID: "ui-test-gateway",
            name: "自动化测试镜头",
            protocolVersion: "1.0",
            status: .ready,
            pairingRequired: false
        )
    }

    func pair(code: String, clientName: String) async throws -> EdgeGatewayPairingResult {
        EdgeGatewayPairingResult(gatewayID: "ui-test-gateway", accessToken: "ui-test-only")
    }

    func cameras(gatewayID: String) async throws -> [EdgeGatewayCamera] {
        [
            EdgeGatewayCamera(id: "court-01", name: "Court 01", model: "测试专业镜头", resolution: "4K", framesPerSecond: 60, status: .ready),
            EdgeGatewayCamera(id: "court-02", name: "Court 02", model: "测试专业镜头", resolution: "4K", framesPerSecond: 60, status: .ready),
            EdgeGatewayCamera(id: "court-03", name: "Court 03", model: "测试专业镜头", resolution: "1080P", framesPerSecond: 120, status: .ready)
        ]
    }

    func preview(cameraID: String, gatewayID: String) async throws -> EdgeGatewayPreview {
        throw EdgeGatewayError.transport("自动化环境不加载视频流。")
    }

    func createSession(cameraID: String, courtName: String, mode: RecordingCaptureMode, gatewayID: String) async throws -> EdgeGatewayRecordingSession {
        EdgeGatewayRecordingSession(id: "ui-session", cameraID: cameraID, state: .created, startedAt: nil, elapsedSeconds: 0)
    }

    func command(_ command: EdgeGatewayClient.Command, sessionID: String, gatewayID: String) async throws -> EdgeGatewayRecordingSession {
        let state: EdgeGatewayRecordingState = switch command {
        case .start, .resume: .recording
        case .pause: .paused
        case .stop: .finalized
        }
        return EdgeGatewayRecordingSession(id: sessionID, cameraID: "court-01", state: state, startedAt: .now, elapsedSeconds: 12)
    }

    func manifest(sessionID: String, gatewayID: String) async throws -> EdgeGatewayRecordingManifest {
        EdgeGatewayRecordingManifest(
            sessionID: sessionID,
            fileName: "ui-test.mp4",
            fileURL: URL(fileURLWithPath: "/tmp/ui-test.mp4"),
            mimeType: "video/mp4",
            byteSize: 0,
            durationSeconds: 12,
            checksumSHA256: nil,
            finalized: true
        )
    }

    func download(_ manifest: EdgeGatewayRecordingManifest, gatewayID: String) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")
        try Data().write(to: url)
        return url
    }
}
#endif
