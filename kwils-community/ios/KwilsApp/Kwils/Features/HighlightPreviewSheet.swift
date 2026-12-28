import AVFoundation
import AVKit
import SwiftUI

struct HighlightPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @Environment(MediaStore.self) private var media

    let recording: Recording
    let moment: HighlightMoment

    @State private var player: AVPlayer?
    @State private var timeObserver: Any?
    @State private var isComposingDraft = false
    @State private var exportState: ClipExportState = .idle
    @State private var creatorEntry: CreatorStudioEntry?
    @State private var showCommunityPrivacyConfirmation = false

    var body: some View {
        NavigationStack {
            ZStack {
                ScreenBackground()
                VStack(alignment: .leading, spacing: 18) {
                    previewStage
                    clipMetadata
                    exportPanel
                    Button {
                        showCommunityPrivacyConfirmation = true
                    } label: {
                        Label("进入 Creator Studio", systemImage: "slider.horizontal.3")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Brand.primary)
                    .disabled(recording.localURL == nil || recording.source == .demo)
                    .accessibilityIdentifier("kwils.highlight.creator")
                    Button {
                        isComposingDraft = true
                    } label: {
                        Label("准备本机分享草稿", systemImage: "square.and.pencil")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Brand.primary)
                    .foregroundStyle(Brand.onPrimary)
                    Spacer()
                }
                .padding(18)
            }
            .navigationTitle("高光片段预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear {
                restoreExistingExport()
                startPreviewIfPossible()
            }
            .onDisappear { stopPreview() }
            .sheet(isPresented: $isComposingDraft) {
                HighlightShareComposer(recording: recording, moment: moment)
            }
            .sheet(isPresented: Binding(
                get: { creatorEntry != nil },
                set: { if !$0 { creatorEntry = nil } }
            )) {
                if let creatorEntry {
                    CreatorStudioView(entry: creatorEntry)
                }
            }
            .alert("确认使用派生版本", isPresented: $showCommunityPrivacyConfirmation) {
                Button("取消", role: .cancel) {}
                Button("进入 Creator Studio") { openCreatorStudio() }
                    .accessibilityIdentifier("kwils.highlight.creator.confirm")
            } message: {
                Text("将编辑并发布 Highlight / Export，不会公开 Original Recording。原始录像保持私有，删除社区 Post 也不会删除原片。")
            }
        }
    }

    @ViewBuilder
    private var previewStage: some View {
        if recording.localURL != nil {
            VideoPlayer(player: player)
                .frame(height: 230)
                .background(.black, in: RoundedRectangle(cornerRadius: 20))
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .overlay(alignment: .topLeading) {
                    ProductStateBadge(text: "本机定位预览")
                        .padding(12)
                }
        } else {
            ContentUnavailableView(
                "演示录像没有本地文件",
                systemImage: "video.slash",
                description: Text("时间点和草稿流程可体验。录制或导入本机视频后，片段会从对应位置开始播放。")
            )
            .frame(maxWidth: .infinity)
            .frame(height: 230)
            .background(Brand.panel, in: RoundedRectangle(cornerRadius: 20))
            .overlay { RoundedRectangle(cornerRadius: 20).stroke(Brand.line) }
        }
    }

    private var clipMetadata: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                ProductStateBadge(text: "高光片段", tone: Brand.cyan)
                Spacer()
                Text("\(moment.timestampText) · \(Int(moment.duration))s")
                    .font(.caption.monospacedDigit().weight(.black))
                    .foregroundStyle(Brand.primary)
            }
            Text(moment.title)
                .font(.title3.weight(.black))
            Text(moment.reason)
                .font(.footnote)
                .foregroundStyle(Brand.muted)
            Text(momentSourceText)
                .font(.caption)
                .foregroundStyle(Brand.orange)
        }
        .padding(16)
        .background(Brand.panel, in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).stroke(Brand.line) }
    }

    private var exportPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("本机片段导出")
                    .font(.headline.weight(.black))
                Spacer()
                ProductStateBadge(text: exportState.label, tone: exportState.tone)
            }
            if recording.localURL == nil || recording.source == .demo {
                Text("演示录像没有本地文件，因此不能导出。录制或导入视频后，可以裁剪真实片段并由你主动打开系统分享面板。")
                    .font(.caption)
                    .foregroundStyle(Brand.muted)
            } else {
                exportContent
            }
        }
        .padding(16)
        .background(Brand.panel, in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).stroke(Brand.line) }
    }

    @ViewBuilder
    private var exportContent: some View {
        switch exportState {
        case .idle:
            Text("只裁剪当前高光时间范围，原始录像保留在本机。导出后由你决定是否分享。")
                .font(.caption)
                .foregroundStyle(Brand.muted)
            Button {
                Task { await exportClip() }
            } label: {
                Label("导出本机高光片段", systemImage: "scissors")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(Brand.primary)
        case .exporting:
            HStack(spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                Text("正在本机裁剪片段，不会上传视频…")
                    .font(.caption)
                    .foregroundStyle(Brand.muted)
            }
        case .ready(let clipExport):
            Label("片段已保存在 App 沙盒中 · \(fileSizeText(for: clipExport.localURL))", systemImage: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(Brand.primary)
            ShareLink(
                item: ShareableHighlightClip(url: clipExport.localURL),
                subject: Text(moment.title),
                message: Text("Kwils 本机高光片段 · \(moment.timestampText)"),
                preview: SharePreview(Text(moment.title))
            ) {
                Label("打开系统分享面板", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Brand.primary)
            .foregroundStyle(Brand.onPrimary)
        case .failed(let message):
            Text(message)
                .font(.caption)
                .foregroundStyle(Brand.danger)
            Button {
                Task { await exportClip() }
            } label: {
                Label("重新导出", systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(Brand.primary)
        }
    }

    private func startPreviewIfPossible() {
        guard let url = recording.localURL else { return }
        let start = CMTime(seconds: moment.timestamp, preferredTimescale: 600)
        let endSeconds = moment.timestamp + moment.duration
        let previewPlayer = AVPlayer(url: url)
        player = previewPlayer
        previewPlayer.seek(to: start, toleranceBefore: .zero, toleranceAfter: .zero) { finished in
            if finished {
                previewPlayer.play()
            }
        }
        timeObserver = previewPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.2, preferredTimescale: 600),
            queue: .main
        ) { time in
            if time.seconds >= endSeconds {
                previewPlayer.pause()
            }
        }
    }

    private func stopPreview() {
        player?.pause()
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        player = nil
    }

    private func restoreExistingExport() {
        if let existing = store.clipExport(recordingID: recording.id, momentID: moment.id) {
            exportState = .ready(existing)
        }
    }

    @MainActor
    private func exportClip() async {
        exportState = .exporting
        do {
            let clipExport = try await ensureClipExport()
            exportState = .ready(clipExport)
        } catch is CancellationError {
            exportState = .idle
        } catch {
            exportState = .failed(error.localizedDescription)
        }
    }

    @MainActor
    private func openCreatorStudio() {
        let sourceAsset = media.ingest(recording: recording)
        creatorEntry = .highlight(
            asset: sourceAsset,
            id: moment.id,
            title: moment.title,
            start: moment.timestamp,
            end: min(recording.duration, moment.timestamp + moment.duration)
        )
    }

    @MainActor
    private func ensureClipExport() async throws -> LocalHighlightExport {
        if let existing = store.clipExport(recordingID: recording.id, momentID: moment.id),
           FileManager.default.fileExists(atPath: existing.localURL.path) {
            return existing
        }
        let localURL = try await LocalHighlightExporter().export(recording: recording, moment: moment)
        guard let clipExport = store.registerClipExport(
            recordingID: recording.id,
            momentID: moment.id,
            localURL: localURL,
            duration: moment.duration
        ) else {
            try? FileManager.default.removeItem(at: localURL)
            throw CreatorStudioRenderError.exportFailed("导出文件未能登记到本机录像库。")
        }
        return clipExport
    }

    private func fileSizeText(for url: URL) -> String {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let bytes = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private var momentSourceText: String {
        if recording.source == .demo {
            return "当前时间点来自本机演示任务，不代表真实动作识别结果。"
        }
        return "当前时间点来自视频 AI 候选片段，由你预览确认后再导出或分享。"
    }
}

private enum ClipExportState {
    case idle
    case exporting
    case ready(LocalHighlightExport)
    case failed(String)

    var label: String {
        switch self {
        case .idle: "待导出"
        case .exporting: "导出中"
        case .ready: "已就绪"
        case .failed: "导出失败"
        }
    }

    var tone: Color {
        switch self {
        case .idle: Brand.orange
        case .exporting: Brand.cyan
        case .ready: Brand.primary
        case .failed: Brand.danger
        }
    }
}

struct HighlightShareComposer: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store

    let recording: Recording
    let moment: HighlightMoment

    @State private var title: String
    @State private var caption: String

    init(recording: Recording, moment: HighlightMoment) {
        self.recording = recording
        self.moment = moment
        _title = State(initialValue: moment.title)
        _caption = State(initialValue: "这一拍值得复盘：\(moment.reason.replacingOccurrences(of: "演示标签 · ", with: ""))")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("来源片段") {
                    LabeledContent("录像", value: recording.title)
                    LabeledContent("时间点", value: "\(moment.timestampText) · \(Int(moment.duration)) 秒")
                    Text("当前只保存草稿元数据，不会导出、上传或公开发布视频。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Section("分享标题") {
                    TextField("标题", text: $title)
                    VideoTitleAIButton(
                        title: $title,
                        type: "highlight",
                        tags: recording.tags + [moment.title],
                        note: moment.reason
                    )
                }
                Section("分享文案") {
                    TextEditor(text: $caption)
                        .frame(minHeight: 120)
                    CommunityCaptionAIButton(
                        caption: $caption,
                        title: title,
                        tags: recording.tags + [moment.title]
                    )
                    Text("AI 只会根据标题、标签和片段说明生成可编辑文案。保存草稿前仍由你确认。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("高光分享草稿")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        store.createShareDraft(
                            recordingID: recording.id,
                            momentID: moment.id,
                            title: title,
                            caption: caption
                        )
                        dismiss()
                    }
                    .disabled(
                        title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                        caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                }
            }
        }
    }
}
