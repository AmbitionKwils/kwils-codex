import SwiftUI

// ============================================================================
// Media Workbench — 媒体工作台(素材库 + 总览 + 全链路导航中枢)
// 录 → 库 → 播放器 → 剪辑器 → AI 任务 → 上传同步,统一入口。
// ============================================================================

enum MediaRoute: Hashable {
    case asset(UUID), player(UUID), playerAt(UUID, TimeInterval), editor(UUID), aiJobs, sync, fieldQA, legacyLibrary
}

struct MediaWorkbenchView: View {
    @Environment(MediaStore.self) private var media
    @Environment(AppStore.self) private var app
    var openRecord: () -> Void = {}
    @Binding var requestedRoute: MediaRoute?
    @State private var path: [MediaRoute] = []
    @State private var filter: ReplayAssetFilter = .all
    @State private var searchText = ""

    init(
        openRecord: @escaping () -> Void = {},
        requestedRoute: Binding<MediaRoute?> = .constant(nil)
    ) {
        self.openRecord = openRecord
        _requestedRoute = requestedRoute
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    replayHeader
                    replayIntro
                    if media.pendingRemoteTerminationCount > 0 { remoteCleanupBanner }
                    if let latestAsset { featuredReplay(latestAsset) }
                    filterBar
                    library
                    operations
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 28)
            }
            .background(Color.white.ignoresSafeArea())
            .navigationTitle("回放")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "搜索比赛、训练或场馆")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { path.append(.aiJobs) } label: { Label("AI 任务", systemImage: "sparkles") }
                        Button { path.append(.sync) } label: { Label("同步中心", systemImage: "arrow.triangle.2.circlepath") }
                        Button { path.append(.fieldQA) } label: { Label("发布诊断", systemImage: "checklist.checked") }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("更多回放工具")
                }
            }
            .task {
                media.bridgeRecordings(app.recordings)
                await media.refreshRemoteAIJobs()
            }
            .refreshable {
                media.bridgeRecordings(app.recordings)
                await media.refreshRemoteAIJobs()
            }
            .navigationDestination(for: MediaRoute.self) { route in
                switch route {
                case .asset(let id):
                    AssetDetailView(assetID: id) { seconds in
                        path.append(.playerAt(id, seconds))
                    }
                case .player(let id):
                    if let a = media.asset(id) { KwilsPlayerView(asset: a, sources: playbackSources(a)) }
                case .playerAt(let id, let seconds):
                    if let a = media.asset(id) {
                        KwilsPlayerView(asset: a, sources: playbackSources(a), initialSeekTime: seconds)
                    }
                case .editor(let id): KwilsEditorView(assetID: id)
                case .aiJobs: AIJobsCenterView()
                case .sync: SyncCenterView()
                case .fieldQA: FieldReleaseQACenterView()
                case .legacyLibrary: LibraryView(openRecord: openRecord)
                }
            }
            .onAppear { consumeRequestedRoute() }
            .onChange(of: requestedRoute) { _, _ in consumeRequestedRoute() }
        }
    }

    private func consumeRequestedRoute() {
        guard let route = requestedRoute else { return }
        if path.last != route { path.append(route) }
        requestedRoute = nil
    }

    private var sortedAssets: [RecordingAsset] {
        media.assets.sorted { $0.createdAt > $1.createdAt }
    }

    private var latestAsset: RecordingAsset? { sortedAssets.first }

    private var replayHeader: some View {
        HStack(spacing: 10) {
            Text("回放")
                .font(.system(size: 30, weight: .black))
                .foregroundStyle(ReferenceDesign.ink)
            Text("Replay")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(ReferenceDesign.limeDark)
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(ReferenceDesign.lime.opacity(0.18), in: Capsule())
            Spacer()
        }
        .padding(.top, 8)
    }

    private var visibleAssets: [RecordingAsset] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        return sortedAssets.filter { asset in
            let matchesQuery = query.isEmpty
                || asset.title.localizedCaseInsensitiveContains(query)
                || asset.courtName.localizedCaseInsensitiveContains(query)
            guard matchesQuery else { return false }
            let pipeline = media.recordingPipelinePresentation(for: asset.id)
            switch filter {
            case .all: return true
            case .highlights: return !asset.highlights.isEmpty
            case .processing: return pipeline?.tone == .active || pipeline?.tone == .warning
            case .needsAttention: return pipeline?.tone == .error || pipeline?.recovery != nil
            }
        }
    }

    private var replayIntro: some View {
        let snap = media.dashboardSnapshot()
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("比赛与训练回放")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(ReferenceDesign.ink)
                Text("从完整录像到 AI 高光，所有进度和结果都在这里。")
                    .font(.system(size: 12))
                    .foregroundStyle(ReferenceDesign.secondary)
            }
            HStack(spacing: 0) {
                replayMetric("\(snap.totalAssets)", "条回放")
                replayMetric("\(snap.activeAIJobs + snap.activeUploads)", "处理中")
                replayMetric(byteText(snap.storageBytes), "素材容量")
                if snap.failedJobs > 0 { replayMetric("\(snap.failedJobs)", "需处理", tone: Brand.danger) }
            }
            .padding(.vertical, 14)
            .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func replayMetric(_ value: String, _ label: String, tone: Color = Brand.textPrimary) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(value).font(.headline.monospacedDigit().weight(.black)).foregroundStyle(tone)
            Text(label).font(.caption2).foregroundStyle(ReferenceDesign.tertiary)
        }
        .frame(maxWidth: .infinity)
    }

    private var remoteCleanupBanner: some View {
        let active = media.remoteTerminationTasks.filter { $0.state != .completed }
        let needsRetry = active.contains { $0.state == .partialFailure }
        let tone = needsRetry ? Brand.amber : Brand.cyanBrand
        return NavigationLink(value: MediaRoute.sync) {
            HStack(spacing: 12) {
                Image(systemName: needsRetry ? "exclamationmark.arrow.triangle.2.circlepath" : "arrow.triangle.2.circlepath")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(tone)
                    .frame(width: 36, height: 36)
                    .background(tone.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 3) {
                    Text(needsRetry ? "有删除任务需要完成收尾" : "正在确认删除任务")
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(Brand.textPrimary)
                    Text("\(active.count) 项远端上传或 AI 任务待服务器确认，云端录像不会删除。")
                        .font(.caption)
                        .foregroundStyle(Brand.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Brand.textTertiary)
            }
            .padding(14)
            .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Radius.md, style: .continuous).stroke(tone.opacity(0.32)) }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("kwils.replay.remote-cleanup")
    }

    private func featuredReplay(_ asset: RecordingAsset) -> some View {
        NavigationLink(value: MediaRoute.asset(asset.id)) {
            ZStack(alignment: .bottomLeading) {
                assetCover(asset)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(16 / 9, contentMode: .fill)
                    .clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 7) {
                    Text("最近回放")
                        .font(.caption2.weight(.heavy)).tracking(1.1)
                        .foregroundStyle(.white.opacity(0.78))
                    Text(asset.title)
                        .font(.title3.weight(.black)).foregroundStyle(.white).lineLimit(2)
                    HStack(spacing: 7) {
                        Text(asset.courtName).lineLimit(1)
                        Text("·")
                        Text(asset.durationText).monospacedDigit()
                        Spacer(minLength: 8)
                        Image(systemName: "play.fill")
                            .frame(width: 34, height: 34)
                            .background(.white, in: Circle())
                            .foregroundStyle(Brand.ink)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                }
                .padding(16)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(ReferenceDesign.line) }
        }
        .buttonStyle(BentoPress())
        .accessibilityLabel("打开最近回放，\(asset.title)")
    }

    private var filterBar: some View {
        Picker("回放筛选", selection: $filter) {
            ForEach(ReplayAssetFilter.allCases) { item in Text(item.label).tag(item) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("kwils.replay.filter")
    }

    private var library: some View {
        LazyVStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(filter == .all ? "全部回放" : filter.label)
                    .font(.headline.weight(.heavy)).foregroundStyle(ReferenceDesign.ink)
                Spacer()
                Text("\(visibleAssets.count) 条").font(.caption.weight(.bold)).foregroundStyle(Brand.textTertiary)
            }
            if visibleAssets.isEmpty {
                VStack(spacing: 10) {
                    if searchText.isEmpty && media.assets.isEmpty {
                        Image("FlowEmptyCourt")
                            .resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity)
                            .frame(height: 150)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .accessibilityLabel("羽毛球场地空景，开始录制后这里会显示你的回放")
                    } else {
                        Image(systemName: searchText.isEmpty ? "play.rectangle.on.rectangle" : "magnifyingglass")
                            .font(.largeTitle).foregroundStyle(Brand.textTertiary)
                            .accessibilityHidden(true)
                    }
                    Text(searchText.isEmpty ? "当前分类还没有回放" : "没有找到相关回放")
                        .font(.subheadline.weight(.bold)).foregroundStyle(Brand.textSecondary)
                    if media.assets.isEmpty {
                        Button { openRecord() } label: {
                            Label("开始录像", systemImage: "video.fill")
                                .font(.caption.weight(.bold)).foregroundStyle(Brand.ink)
                                .padding(.horizontal, 16).padding(.vertical, 9)
                                .background(Brand.lime, in: Capsule())
                        }.buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 34)
            } else {
                ForEach(visibleAssets) { asset in
                    NavigationLink(value: MediaRoute.asset(asset.id)) { assetRow(asset) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("kwils.replay.asset.\(asset.id.uuidString.lowercased())")
                }
            }
        }
    }

    private var operations: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("回放工具").font(.headline.weight(.heavy)).foregroundStyle(ReferenceDesign.ink)
            HStack(spacing: 10) {
                operationButton("AI 剪辑", "sparkles", ReferenceDesign.limeDark, .aiJobs)
                operationButton("云同步", "arrow.triangle.2.circlepath", ReferenceDesign.limeDark, .sync)
                Button { openRecord() } label: {
                    operationLabel("采集台", "video.fill", ReferenceDesign.limeDark)
                }.buttonStyle(.plain)
            }
        }
    }

    private func operationButton(_ title: String, _ icon: String, _ tone: Color, _ route: MediaRoute) -> some View {
        NavigationLink(value: route) { operationLabel(title, icon, tone) }.buttonStyle(.plain)
    }

    private func operationLabel(_ title: String, _ icon: String, _ tone: Color) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon).foregroundStyle(tone)
            Text(title).foregroundStyle(Brand.textPrimary)
        }
        .font(.caption.weight(.bold))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 11)
        .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(ReferenceDesign.line) }
    }

    private func assetRow(_ asset: RecordingAsset) -> some View {
        HStack(spacing: 12) {
            assetCover(asset, maxPixel: 240)
                .frame(width: 92, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(asset.title).font(.subheadline.weight(.bold)).foregroundStyle(Brand.textPrimary).lineLimit(1)
                Text("\(asset.courtName) · \(asset.durationText)").font(.caption2).foregroundStyle(Brand.textTertiary).lineLimit(1)
                HStack(spacing: 6) {
                    if let pipeline = media.recordingPipelinePresentation(for: asset.id) {
                        RecordingPipelineStatusBadge(presentation: pipeline)
                    } else {
                        uploadBadge(asset)
                    }
                    if !asset.highlights.isEmpty { badge("\(asset.highlights.count) 高光", Brand.lime) }
                }
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Brand.textTertiary)
        }
        .padding(12).background(Color.white, in: RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).stroke(ReferenceDesign.line) }
        .shadow(color: Color.black.opacity(0.035), radius: 8, y: 3)
    }

    @ViewBuilder
    private func assetCover(_ asset: RecordingAsset, maxPixel: CGFloat = 640) -> some View {
        if let recording = app.recording(id: asset.id) {
            RecordingCover(recording: recording, maxPixel: maxPixel)
        } else {
            SportCover(seed: asset.title.hashValue, glyph: asset.highlights.isEmpty ? "figure.badminton" : "sparkles")
        }
    }

    private func badge(_ t: String, _ c: Color) -> some View {
        Text(t).font(.system(size: 9, weight: .heavy)).foregroundStyle(c)
            .padding(.horizontal, 6).padding(.vertical, 2).background(c.opacity(0.12), in: Capsule())
    }

    /// 上传状态徽章:只有真的拿到云端 remoteID 才叫「已上传」。无本地文件的演示素材走
    /// 模拟上传(ChunkedUploadService),也会把 uploadState 推到 completed,但云端什么都
    /// 没有——之前两者都显示「已上传」,把"演示"说成了"云端完成"。
    @ViewBuilder
    private func uploadBadge(_ asset: RecordingAsset) -> some View {
        if asset.uploadState == .completed {
            if asset.remoteID != nil {
                badge("已上传", Brand.sport)
            } else {
                badge("演示上传 · 未入云", Brand.amber)
            }
        } else {
            badge("待上传", Brand.textTertiary)
        }
    }

    private func byteText(_ b: Int64) -> String {
        let mb = Double(b) / 1024 / 1024
        return mb >= 1024 ? String(format: "%.1fG", mb/1024) : String(format: "%.0fM", mb)
    }
}

private enum ReplayAssetFilter: String, CaseIterable, Identifiable {
    case all, highlights, processing, needsAttention

    var id: String { rawValue }
    var label: String {
        switch self {
        case .all: "全部"
        case .highlights: "高光"
        case .processing: "处理中"
        case .needsAttention: "需处理"
        }
    }
}

func playbackSources(_ asset: RecordingAsset) -> [MediaPlaybackSource] {
    var arr: [MediaPlaybackSource] = []
    if let p = asset.localPath {
        arr.append(MediaPlaybackSource(id: UUID(), assetID: asset.id, transport: .localFile,
                                       url: URL(fileURLWithPath: p).absoluteString, qualityLabel: "原画",
                                       bitrateKbps: nil, angleID: "主机位", isDefault: true))
    }
    return arr
}

// MARK: - 素材详情

struct AssetDetailView: View {
    @Environment(MediaStore.self) private var media
    @Environment(AppStore.self) private var app
    @Environment(\.dismiss) private var dismiss
    let assetID: UUID
    private let analysisReader: any SessionAnalysisReading
    private let onJumpToTime: ((TimeInterval) -> Void)?

    @State private var selectedHighlightType = "自动"
    @State private var selectedTemplate: ExportPreset = .hd1080p30
    @State private var notice: String?
    @State private var showingDeleteConfirmation = false
    @State private var creatorEntry: CreatorStudioEntry?
    @State private var scoreTimelineState: ReplayScoreTimelineLoadState = .loading
    @State private var rallyListState: ReplayRallyListLoadState = .loading
    @State private var rallyStatisticsState: ReplayRallyStatisticsLoadState = .loading

    init(
        assetID: UUID,
        analysisReader: any SessionAnalysisReading = LocalSessionAnalysisReader(),
        onJumpToTime: ((TimeInterval) -> Void)? = nil
    ) {
        self.assetID = assetID
        self.analysisReader = analysisReader
        self.onJumpToTime = onJumpToTime
    }

    private var asset: RecordingAsset? { media.asset(assetID) }
    private var latestExportTask: ExportTask? {
        let timelineIDs = Set(media.timelines.filter { $0.assetIDs.contains(assetID) }.map(\.id))
        return media.exportTasks
            .filter { timelineIDs.contains($0.timelineID) }
            .max { $0.createdAt < $1.createdAt }
    }
    private var shareableExportURL: URL? {
        guard let task = latestExportTask,
              task.state == .completed,
              let path = task.outputPath,
              FileManager.default.fileExists(atPath: path) else { return nil }
        return URL(fileURLWithPath: path)
    }

    var body: some View {
        ScrollView {
            if let asset {
                LazyVStack(alignment: .leading, spacing: 16) {
                    hero(asset)
                    if let pipeline = media.recordingPipelinePresentation(for: assetID) {
                        RecordingPipelineStatusPanel(presentation: pipeline, perform: performRecovery)
                    }
                    if let notice {
                        Label(notice, systemImage: "checkmark.seal.fill")
                            .font(.caption.weight(.bold)).foregroundStyle(ReferenceDesign.limeDark)
                            .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                            .background(ReferenceDesign.lime.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                    }

                    HStack(spacing: 8) {
                        actionTile("播放", "play.fill", ReferenceDesign.limeDark, .player(assetID))
                        Button { creatorEntry = .mediaAsset(asset) } label: {
                            tile("创作", "slider.horizontal.below.rectangle", ReferenceDesign.limeDark)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("kwils.replay.creator")
                        Button {
                            let jobs = media.enqueueReleaseJobs(assetID: assetID)
                            notice = jobs.isEmpty ? "发布候选任务已在队列中" : "已排队 \(jobs.count) 个发布候选任务"
                        } label: {
                            tile("AI 高光", "sparkles", ReferenceDesign.limeDark)
                        }.buttonStyle(.plain)
                        Button { media.startUpload(assetID: assetID) } label: {
                            tile("上传", "arrow.up.circle.fill", ReferenceDesign.limeDark)
                        }.buttonStyle(.plain).disabled(asset.uploadState == .completed)
                    }

                    releaseControls(asset)
                    aiProgressSection(asset)
                    highlightTimeline(asset)
                    ReplayRallyStatisticsSection(state: rallyStatisticsState, isOnline: media.isOnline) {
                        Task { await loadScoreTimeline() }
                    }
                    rallyListSection(asset)
                    scoreTimelineSection(asset)
                    rallyTimeline(asset)
                    playerDetailSection(asset)
                    infoSection(asset)
                }
                .padding(16)
            } else {
                Text("素材不存在").foregroundStyle(Brand.textTertiary).padding(40)
            }
        }
        .background(Brand.background.ignoresSafeArea())
        .navigationTitle("素材详情").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) { showingDeleteConfirmation = true } label: {
                    Image(systemName: "trash")
                }
                .disabled(asset == nil)
                .accessibilityLabel("从本机删除录像")
                .accessibilityIdentifier("kwils.replay.delete")
            }
        }
        .alert("从本机删除这条录像？", isPresented: $showingDeleteConfirmation) {
            Button("取消", role: .cancel) {}
            Button(deletionImpact?.hasLocalFile == true ? "删除本机录像" : "移除本机记录", role: .destructive) {
                deleteAsset()
            }
        } message: {
            Text(deletionMessage)
        }
        .sheet(isPresented: Binding(
            get: { creatorEntry != nil },
            set: { if !$0 { creatorEntry = nil } }
        )) {
            if let creatorEntry {
                CreatorStudioView(entry: creatorEntry)
            }
        }
        .task(id: assetID) {
            await loadScoreTimeline()
        }
        .task(id: notice) {
            guard notice != nil else { return }
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { notice = nil }
        }
    }

    private var deletionImpact: MediaAssetDeletionImpact? {
        media.deletionImpact(assetID: assetID)
    }

    private var deletionMessage: String {
        guard let impact = deletionImpact else { return "这条录像已经不存在。" }
        var parts: [String] = []
        if impact.hasLocalFile {
            parts.append("本机原始文件（\(ByteCountFormatter.string(fromByteCount: impact.localBytes, countStyle: .file))）")
        }
        if impact.timelineCount > 0 { parts.append("\(impact.timelineCount) 个剪辑草稿") }
        if impact.aiJobCount > 0 { parts.append("\(impact.aiJobCount) 个 AI 任务记录") }
        if impact.uploadTaskCount > 0 { parts.append("\(impact.uploadTaskCount) 个上传任务") }
        if impact.exportTaskCount > 0 { parts.append("\(impact.exportTaskCount) 个导出任务及其本机文件") }
        if parts.isEmpty { parts.append("这条本机资料库记录") }
        var remoteNotes: [String] = []
        if impact.remoteTerminationRequestCount > 0 {
            remoteNotes.append("将向服务器请求终止 \(impact.remoteTerminationRequestCount) 个进行中的上传或 AI 任务")
        }
        remoteNotes.append(impact.hasRemoteCopy ? "云端录像副本不会删除" : "此操作无法撤销")
        return "将移除" + parts.joined(separator: "、") + "。" + remoteNotes.joined(separator: "；") + "。"
    }

    private func deleteAsset() {
        guard media.removeAsset(assetID) != nil else { return }
        if app.recording(id: assetID) != nil { app.removeRecording(assetID) }
        dismiss()
    }

    private func hero(_ asset: RecordingAsset) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            NavigationLink(value: MediaRoute.player(asset.id)) {
                ZStack {
                    assetCover(asset)
                        .frame(maxWidth: .infinity)
                        .aspectRatio(16 / 9, contentMode: .fill)
                        .clipped()
                    LinearGradient(colors: [.clear, .black.opacity(0.58)], startPoint: .center, endPoint: .bottom)
                    Image(systemName: "play.fill")
                        .font(.title3.weight(.black))
                        .foregroundStyle(Brand.ink)
                        .frame(width: 54, height: 54)
                        .background(.white, in: Circle())
                        .shadow(color: .black.opacity(0.18), radius: 10, y: 5)
                    Text("播放完整回放")
                        .font(.caption.weight(.bold)).foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.black.opacity(0.48), in: Capsule())
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .padding(12)
                }
                .clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            }
            .buttonStyle(BentoPress())
            .accessibilityLabel("播放 \(asset.title)")

            Text(asset.title).font(.title2.weight(.black)).foregroundStyle(Brand.textPrimary)
            HStack(spacing: 6) {
                Label(asset.courtName, systemImage: "mappin.and.ellipse")
                Text("·")
                Text(asset.durationText).monospacedDigit()
                Text("·")
                Text(asset.resolution.rawValue)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Brand.textSecondary)
            .lineLimit(1)
        }
    }

    private func performRecovery(_ action: RecordingPipelineRecovery.Action) {
        if action == .requestAuthentication {
            app.requestAuthentication("登录后将从断点继续同步录像，并自动恢复视频 AI。")
        } else {
            media.performRecordingPipelineRecovery(action)
        }
    }

    private func releaseControls(_ asset: RecordingAsset) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("剪辑与导出").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                Spacer()
                if let task = latestExportTask {
                    Text(task.state.label)
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(exportTone(task))
                }
            }
            Menu {
                ForEach(["自动", "杀球", "多拍", "防守", "训练", "比赛集锦"], id: \.self) { type in
                    Button(type) { selectedHighlightType = type }
                }
            } label: {
                rowButton("高光类型", selectedHighlightType, "line.3.horizontal.decrease.circle")
            }
            Picker("导出模板", selection: $selectedTemplate) {
                ForEach(ExportPreset.allCases, id: \.self) { preset in
                    Text(preset.label).tag(preset)
                }
            }
            .pickerStyle(.menu)
            if let task = latestExportTask, !task.state.isTerminal {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(task.state == .queued ? "正在准备导出" : "正在生成成片")
                        Spacer()
                        Text("\(Int(task.progress * 100))%")
                    }
                    .font(.caption.weight(.semibold)).foregroundStyle(Brand.textSecondary)
                    ProgressView(value: task.progress).tint(Brand.lime)
                    Button("取消导出") { media.cancelExport(task.id) }
                        .font(.caption2.weight(.bold))
                        .buttonStyle(.bordered)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("导出进度")
                .accessibilityValue("\(Int(task.progress * 100))%")
            } else if let task = latestExportTask, task.state == .failed {
                Label(task.error?.message ?? "导出失败，请重试", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(Brand.danger)
            } else if latestExportTask?.state == .cancelled {
                Label("导出已取消，可重新生成", systemImage: "xmark.circle")
                    .font(.caption).foregroundStyle(Brand.textSecondary)
            } else if latestExportTask?.state == .completed, shareableExportURL == nil {
                Label("导出文件已不存在，请重新生成", systemImage: "doc.badge.exclamationmark")
                    .font(.caption).foregroundStyle(Brand.amber)
            }
            HStack(spacing: 10) {
                Button {
                    _ = media.createDraft(assetID: asset.id, name: "\(asset.title) · \(selectedHighlightType)草稿")
                    notice = "剪辑草稿已保存"
                } label: {
                    Label("保存草稿", systemImage: "tray.and.arrow.down")
                }
                .buttonStyle(.bordered)

                if let shareableExportURL {
                    ShareLink(item: shareableExportURL) {
                        Label("分享成片", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Brand.lime)
                } else {
                    Button {
                        exportSelectedTemplate(asset)
                    } label: {
                        Label(latestExportTask?.state == .failed ? "重新导出" : "生成成片", systemImage: "arrow.down.to.line.compact")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Brand.lime)
                    .disabled(latestExportTask.map { !$0.state.isTerminal } ?? false || asset.localPath == nil)
                }
            }
            .font(.caption.weight(.bold))
            if asset.localPath == nil {
                Text("源文件不在本机，下载或恢复同步后才能剪辑和导出。")
                    .font(.caption2).foregroundStyle(Brand.textTertiary)
            }
        }
        .padding(14).background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg).stroke(Brand.hairline) }
    }

    private func aiProgressSection(_ asset: RecordingAsset) -> some View {
        let jobs = media.aiJobs.filter { $0.assetID == asset.id }.sorted { $0.createdAt > $1.createdAt }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("AI 进度 / 结果").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                Spacer()
                NavigationLink(value: MediaRoute.aiJobs) {
                    Text("任务中心").font(.caption.weight(.bold)).foregroundStyle(Brand.cyanBrand)
                }
            }
            if jobs.isEmpty {
                Text("尚未运行 AI。点“一键高光”会排队画质评分、球场识别、本地高光、回合切分和回放生成。")
                    .font(.caption).foregroundStyle(Brand.textTertiary)
            } else {
                ForEach(Array(jobs.prefix(6))) { job in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Circle().fill(jobTone(job)).frame(width: 8, height: 8)
                            Text(job.type.label).font(.caption.weight(.bold)).foregroundStyle(Brand.textPrimary)
                            Spacer()
                            Text(job.state.label).font(.caption2.weight(.heavy)).foregroundStyle(jobTone(job))
                        }
                        ProgressView(value: job.progress).tint(jobTone(job))
                        if let summary = job.resultSummary {
                            Text(summary).font(.caption2).foregroundStyle(Brand.textSecondary)
                        } else if let error = job.error {
                            HStack {
                                Text(error.message).font(.caption2).foregroundStyle(Brand.danger)
                                Spacer()
                                if job.state == .failed || job.state == .waitingRetry {
                                    Button("重试") { media.retryJob(job.id) }
                                        .font(.caption2.weight(.bold)).foregroundStyle(Brand.sport)
                                }
                            }
                        } else if job.state.isActive {
                            HStack {
                                Text(job.executedLocally ? "本地处理" : "云端队列 · Beta")
                                    .font(.caption2).foregroundStyle(Brand.textTertiary)
                                Spacer()
                                Button("取消") { media.cancelJob(job.id) }
                                    .font(.caption2.weight(.bold)).foregroundStyle(Brand.danger)
                            }
                        }
                    }
                    .padding(10)
                    .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
        .padding(14).background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg).stroke(Brand.hairline) }
    }

    private func highlightTimeline(_ asset: RecordingAsset) -> some View {
        let highlights = selectedHighlightType == "自动"
            ? asset.highlights
            : asset.highlights.filter { $0.title.contains(selectedHighlightType) || $0.reason.contains(selectedHighlightType) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("高光时间线").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                Spacer()
                Text("\(asset.markers.count + highlights.count) 个点").font(.caption2.weight(.bold)).foregroundStyle(Brand.textTertiary)
            }
            if asset.markers.isEmpty && highlights.isEmpty {
                emptyLine("录制中打点和 AI 高光候选会出现在这里。")
            } else {
                ForEach(asset.markers) { marker in
                    markerCreatorRow(marker, asset: asset)
                }
                ForEach(highlights) { h in
                    highlightCreatorRow(h, asset: asset)
                }
            }
        }
        .padding(14).background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg).stroke(Brand.hairline) }
    }

    private func rallyListSection(_ asset: RecordingAsset) -> some View {
        ReplayRallyListSectionView(
            state: rallyListState,
            initialVisibleLimit: 6,
            onSelectRally: { rally in
                onJumpToTime?(rally.playbackSeekSeconds)
            },
            onRetry: {
                Task { await loadScoreTimeline() }
            }
        )
    }

    private func scoreTimelineSection(_ asset: RecordingAsset) -> some View {
        ReplayScoreTimelineSectionView(
            state: scoreTimelineState,
            initialVisibleLimit: 6,
            onSelectEvent: { item in
                onJumpToTime?(item.timestampSeconds)
            },
            onSelectRun: { run in
                onJumpToTime?(run.startSeconds)
            },
            onRetry: {
                Task { await loadScoreTimeline() }
            }
        )
    }

    private func loadScoreTimeline() async {
        guard let asset else {
            scoreTimelineState = .loaded(.empty)
            rallyListState = .loaded(.empty)
            rallyStatisticsState = .empty
            return
        }
        scoreTimelineState = .loading
        rallyListState = .loading
        rallyStatisticsState = .loading
        let outcome = await analysisReader.loadAnalysis(for: asset)
        guard !Task.isCancelled else { return }
        switch outcome {
        case .loaded(let analysis, _):
            let events = analysis.replayEvents(for: asset.sessionID)
            let timeline = ReplayScoreTimelineBuilder.build(from: events)
            let statistics = ReplayRallyStatistics.summarize(sessionID: analysis.sessionId, events: events)
            scoreTimelineState = .loaded(timeline)
            rallyListState = .loaded(
                ReplayRallyListBuilder.build(from: timeline, events: events, statistics: statistics)
            )
            rallyStatisticsState = .loaded(statistics)
        case .missing:
            scoreTimelineState = .loaded(.empty)
            rallyListState = .loaded(.empty)
            rallyStatisticsState = .empty
        case .failed(let error):
            let message = error.errorDescription ?? "无法读取本场记分记录，请稍后重试。"
            scoreTimelineState = .failed(message)
            rallyListState = .failed(message)
            rallyStatisticsState = .failed
        }
    }

    private func rallyTimeline(_ asset: RecordingAsset) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("回合时间线").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                Spacer()
                betaPill("云端切分 Beta")
            }
            if asset.segments.isEmpty {
                emptyLine("回合切分会在云端任务完成后显示；离线时保持排队或失败可重试状态。")
            } else {
                ForEach(asset.segments) { segment in
                    timelineRow("\(timeText(segment.start)) - \(timeText(segment.end))",
                                segment.title,
                                segment.origin == .ai ? "AI · \(Int((segment.confidence ?? 0) * 100))%" : segment.origin.rawValue,
                                Brand.sport)
                }
            }
        }
        .padding(14).background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg).stroke(Brand.hairline) }
    }

    private func playerDetailSection(_ asset: RecordingAsset) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("球员 / 机位详情").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                Spacer()
                betaPill("Player Detail Beta")
            }
            row("主机位", asset.localPath == nil ? "云端素材" : "本机录像")
            row("球员识别", "端侧预览中；精细身份绑定待真实数据集")
            row("多机位", "可见状态已预留，生产重构需真实设备与云任务")
            row("本地文件", asset.localPath == nil ? "无" : "已保存")
        }
        .padding(14).background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg).stroke(Brand.hairline) }
    }

    private func infoSection(_ asset: RecordingAsset) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            row("上传状态", asset.uploadState.label)
            row("AI 状态", asset.aiState?.label ?? "未运行")
            row("标记", "\(asset.markers.count) 个")
            row("回合切分", "\(asset.segments.count) 段")
            row("高光候选", "\(asset.highlights.count) 条")
        }
        .padding(14).background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg).stroke(Brand.hairline) }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k).font(.caption).foregroundStyle(Brand.textSecondary); Spacer(); Text(v).font(.caption.weight(.semibold)).foregroundStyle(Brand.textPrimary) }
    }

    private func rowButton(_ k: String, _ v: String, _ icon: String) -> some View {
        HStack {
            Label(k, systemImage: icon).font(.caption.weight(.bold)).foregroundStyle(Brand.textPrimary)
            Spacer()
            Text(v).font(.caption.weight(.heavy)).foregroundStyle(Brand.cyanBrand)
            Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(Brand.textTertiary)
        }
        .padding(10)
        .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: 12))
    }

    private func betaPill(_ text: String) -> some View {
        Text(text).font(.system(size: 9, weight: .heavy)).foregroundStyle(Brand.primary)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Brand.primary.opacity(0.1), in: Capsule())
    }

    private func emptyLine(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(Brand.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: 12))
    }

    private func timelineRow(_ time: String, _ title: String, _ meta: String, _ color: Color) -> some View {
        HStack(spacing: 10) {
            Text(time).font(.caption.monospacedDigit().weight(.heavy)).foregroundStyle(color)
                .frame(width: 72, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption.weight(.bold)).foregroundStyle(Brand.textPrimary).lineLimit(1)
                Text(meta).font(.caption2).foregroundStyle(Brand.textTertiary).lineLimit(1)
            }
            Spacer()
        }
        .padding(10)
        .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: 12))
    }

    private func markerCreatorRow(_ marker: MediaMarker, asset: RecordingAsset) -> some View {
        Button {
            creatorEntry = markerCreatorEntry(marker, asset: asset)
        } label: {
            timelineRow(
                timeText(marker.time),
                marker.label,
                "\(marker.kind.label) · 进入 Creator Studio",
                Brand.lime
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("kwils.replay.marker-creator.\(marker.id.uuidString.lowercased())")
    }

    private func highlightCreatorRow(_ highlight: HighlightSuggestion, asset: RecordingAsset) -> some View {
        Button {
            creatorEntry = .highlight(
                asset: asset,
                id: highlight.id,
                title: highlight.title,
                start: highlight.start,
                end: min(asset.duration, highlight.start + highlight.duration)
            )
        } label: {
            timelineRow(
                timeText(highlight.start),
                highlight.title,
                "评分 \(Int(highlight.score * 100)) · \(highlight.source) · 进入 Creator Studio",
                Brand.cyanBrand
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("kwils.replay.highlight-creator.\(highlight.id.uuidString.lowercased())")
    }

    private func markerCreatorEntry(_ marker: MediaMarker, asset: RecordingAsset) -> CreatorStudioEntry {
        let clipDuration = min(12, max(0.1, asset.duration))
        let start = min(max(0, marker.time - clipDuration / 2), max(0, asset.duration - clipDuration))
        return .highlight(
            asset: asset,
            id: marker.id,
            title: marker.label,
            start: start,
            end: min(asset.duration, start + clipDuration)
        )
    }

    private func exportSelectedTemplate(_ asset: RecordingAsset) {
        guard var draft = media.timelines.first(where: { $0.assetIDs.contains(asset.id) })
                ?? media.createDraft(assetID: asset.id, name: "\(asset.title) · \(selectedHighlightType)导出") else {
            notice = "无法创建导出草稿"
            return
        }
        draft.exportPreset = selectedTemplate
        draft.aspectRatio = selectedTemplate.canonicalAspectRatio
        media.updateDraft(draft)
        _ = media.export(timelineID: draft.id)
        notice = "导出任务已创建"
    }

    @ViewBuilder
    private func assetCover(_ asset: RecordingAsset) -> some View {
        if let recording = app.recording(id: asset.id) {
            RecordingCover(recording: recording)
        } else {
            SportCover(seed: asset.title.hashValue, glyph: asset.highlights.isEmpty ? "figure.badminton" : "sparkles")
        }
    }

    private func exportTone(_ task: ExportTask) -> Color {
        switch task.state {
        case .completed: Brand.sport
        case .failed, .cancelled: Brand.danger
        case .queued, .rendering, .writing: Brand.cyanBrand
        }
    }

    private func jobTone(_ job: AIJob) -> Color {
        switch job.state {
        case .completed: Brand.sport
        case .failed, .cancelled: Brand.danger
        case .waitingRetry, .waitingModel: Brand.amber
        default: job.executedLocally ? Brand.lime : Brand.cyanBrand
        }
    }

    private func actionTile(_ t: String, _ i: String, _ c: Color, _ route: MediaRoute) -> some View {
        NavigationLink(value: route) { tile(t, i, c) }.buttonStyle(.plain)
    }
    private func tile(_ t: String, _ i: String, _ c: Color) -> some View {
        VStack(spacing: 7) {
            Image(systemName: i)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(c)
            Text(t)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ReferenceDesign.ink)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).stroke(ReferenceDesign.line) }
    }

    private func timeText(_ t: TimeInterval) -> String {
        let s = max(0, Int(t.rounded()))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }
}
