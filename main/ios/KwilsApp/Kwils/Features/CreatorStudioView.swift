import Observation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

enum CreatorStudioEntry: Hashable, Sendable {
    case recordingSession(RecordingSession)
    case mediaAsset(RecordingAsset)
    case highlight(asset: RecordingAsset, id: UUID, title: String, start: TimeInterval, end: TimeInterval)
}

@MainActor
@Observable
final class CreatorStudioRenderQueue {
    static let shared = CreatorStudioRenderQueue()

    private(set) var progress: [UUID: Double] = [:]
    private(set) var projects: [UUID: EditProject] = [:]
    private var tasks: [UUID: Task<Void, Never>] = [:]

    func isRendering(_ projectID: UUID) -> Bool { tasks[projectID] != nil }

    func start(
        project input: EditProject,
        assets: [RecordingAsset],
        mediaStore: MediaStore,
        repository: EditProjectRepository
    ) {
        guard tasks[input.id] == nil else { return }
        var project = input
        project.status = .rendering
        project.errorMessage = nil
        if let sourceAssetID = project.sourceAssetIds.first {
            project.renderJob = MediaProcessingJob(
                type: .communityTranscode,
                idempotencyKey: "creator:\(project.id.uuidString.lowercased()):v\(project.timeline.version)",
                inputAssetId: sourceAssetID,
                processorVersion: "default-export-v2",
                status: .processing,
                progress: 0,
                createdAt: project.createdAt,
                startedAt: Date()
            )
        }
        projects[project.id] = project
        progress[project.id] = 0
        Task { try? await repository.save(project) }
        let renderInput = project
        let projectID = project.id

        tasks[project.id] = Task { [weak self] in
            do {
                guard let source = assets.first(where: { $0.id == renderInput.sourceAssetIds.first }) else {
                    throw CreatorStudioRenderError.sourceMissing
                }
                async let poster = CreatorPosterService().render(project: renderInput, sourceAsset: source)
                let result = try await CreatorStudioRenderCoordinator().render(
                    project: renderInput,
                    assets: assets
                ) { value in
                    Task { @MainActor in CreatorStudioRenderQueue.shared.setProgress(value, projectID: projectID) }
                }
                guard let path = result.rendition.localPath,
                      let playbackAsset = mediaStore.registerCommunityPlayback(
                        sourceAssetID: source.id,
                        localURL: URL(fileURLWithPath: path),
                        duration: result.rendition.duration
                      ) else {
                    throw CreatorStudioRenderError.exportFailed("社区播放版本未能登记。")
                }
                project.renderJob = result.job
                project.playbackRendition = result.rendition
                project.posterRendition = try await poster
                project.cover.posterRenditionId = project.posterRendition?.id
                project.registeredPlaybackAssetId = playbackAsset.id
                project.status = .rendered
                project.updatedAt = Date()
                try await repository.save(project)
                self?.projects[project.id] = project
                self?.progress[project.id] = 1
            } catch is CancellationError {
                project.status = .draft
                project.errorMessage = "渲染已取消，编辑草稿仍保留。"
                try? await repository.save(project)
                self?.projects[project.id] = project
            } catch {
                project.status = .failed
                project.errorMessage = error.localizedDescription
                try? await repository.save(project)
                self?.projects[project.id] = project
            }
            self?.tasks[project.id] = nil
        }
    }

    private func setProgress(_ value: Double, projectID: UUID) {
        progress[projectID] = min(max(value, 0), 1)
    }
}

struct CreatorStudioView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(MediaStore.self) private var media

    let entry: CreatorStudioEntry
    private let repository: EditProjectRepository
    private let analysisReader: any SessionAnalysisReading
    /// 由组合根（AppShell）传入时，渲染完成后把社区播放版本交回调用方，
    /// 不再在 Creator 内部打开社区发布流程。为 nil 时保持原有行为。
    private let onResult: ((CommunityCreatorResult) -> Void)?

    @State private var project: EditProject?
    @State private var sourceAsset: RecordingAsset?
    @State private var sessionAnalysis: SessionAnalysis?
    @State private var selectedClipID: UUID?
    @State private var draggedClipID: UUID?
    @State private var coverImageItem: PhotosPickerItem?
    @State private var publishDraft: CommunityComposerDraftForm?
    @State private var publishPrefill: CommunityHighlightPrefill?
    @State private var queue = CreatorStudioRenderQueue.shared
    @State private var loadError: String?

    init(
        entry: CreatorStudioEntry,
        repository: EditProjectRepository = EditProjectRepository(),
        analysisReader: any SessionAnalysisReading = LocalSessionAnalysisReader(),
        onResult: ((CommunityCreatorResult) -> Void)? = nil
    ) {
        self.entry = entry
        self.repository = repository
        self.analysisReader = analysisReader
        self.onResult = onResult
    }

    var body: some View {
        NavigationStack {
            Group {
                if let project, let sourceAsset {
                    editor(project: project, sourceAsset: sourceAsset)
                } else if let loadError {
                    ContentUnavailableView("无法打开 Creator Studio", systemImage: "exclamationmark.triangle", description: Text(loadError))
                } else {
                    ProgressView("正在恢复编辑工程…")
                }
            }
            .background(ReferenceDesign.canvas)
            .navigationTitle("Creator Studio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        onResult?(.cancelled)
                        dismiss()
                    }
                }
            }
        }
        .task { await restoreProject() }
        .onChange(of: project) { _, value in
            guard let value else { return }
            Task { try? await repository.save(value) }
        }
        .onChange(of: queue.projects) { _, projects in
            guard let id = project?.id, let updated = projects[id] else { return }
            project = updated
        }
        .onChange(of: coverImageItem) { _, item in
            guard let item else { return }
            Task { await importCover(item) }
        }
        .sheet(isPresented: Binding(
            get: { publishDraft != nil },
            set: {
                if !$0 {
                    publishDraft = nil
                    publishPrefill = nil
                }
            }
        )) {
            if let publishDraft {
                ReferenceCommunityPublishFlow(
                    initialDraft: publishDraft,
                    initialPrefill: publishPrefill,
                    analysisReader: analysisReader
                ) { _ in
                    self.publishDraft = nil
                    self.publishPrefill = nil
                    dismiss()
                }
            }
        }
    }

    private func editor(project: EditProject, sourceAsset: RecordingAsset) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                statusCard(project)
                timelineSection(project, sourceAsset: sourceAsset)
                aspectSection(project)
                coverSection(project, sourceAsset: sourceAsset)
                textSection(project)
                matchSection(project)
                renderSection(project, sourceAsset: sourceAsset)
            }
            .padding(18)
        }
        .accessibilityIdentifier("kwils.creator.studio")
    }

    private func statusCard(_ project: EditProject) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(statusTitle(project))
                .font(.headline.weight(.bold))
                .foregroundStyle(Brand.textPrimary)
            if queue.isRendering(project.id) {
                ProgressView(value: queue.progress[project.id] ?? 0)
                    .tint(Brand.sport)
                Text("渲染可在离开页面后继续。上传完成不等于发布完成。")
                    .font(.caption)
                    .foregroundStyle(ReferenceDesign.secondary)
            } else if let message = project.errorMessage {
                Text(message).font(.caption).foregroundStyle(Brand.statusCritical)
            } else {
                Text("原始录像保持私有；这里只编辑和发布派生版本。")
                    .font(.caption)
                    .foregroundStyle(ReferenceDesign.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .kwilsLiquidGlass(cornerRadius: Radius.md, style: .floatingCard)
    }

    private func timelineSection(_ project: EditProject, sourceAsset: RecordingAsset) -> some View {
        let clips = videoClips(project)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: Space.xs) {
                Text("高光片段顺序")
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Brand.textPrimary)
                Spacer(minLength: Space.xs)
                if clips.count > 1 {
                    Label("长按拖拽排序", systemImage: "hand.draw")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Brand.sport)
                        .padding(.horizontal, Space.sm)
                        .padding(.vertical, 4)
                        .background(Brand.lime.opacity(0.18), in: Capsule())
                }
            }

            ForEach(clips) { clip in
                timelineClipRow(clip: clip, clips: clips, sourceAsset: sourceAsset)
            }

            if clips.isEmpty {
                Text("时间线为空，请返回选择至少一段高光回合。")
                    .font(.caption)
                    .foregroundStyle(Brand.statusCritical)
            }
        }
        .creatorPanel()
    }

    @ViewBuilder
    private func timelineClipRow(
        clip: TimelineClip,
        clips: [TimelineClip],
        sourceAsset: RecordingAsset
    ) -> some View {
        let isSelected = selectedClipID == clip.id || (selectedClipID == nil && clips.first?.id == clip.id)
        let isDragged = draggedClipID == clip.id
        let canMoveEarlier = KwilsReorderEngine.canMove(in: clips, id: clip.id, delta: -1)
        let canMoveLater = KwilsReorderEngine.canMove(in: clips, id: clip.id, delta: 1)

        let rowCard = VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                if clips.count > 1 {
                    Image(systemName: "line.3.horizontal")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(isDragged ? Brand.sport : Brand.textTertiary)
                        .accessibilityHidden(true)
                }

                Button {
                    KwilsMotion.perform(KwilsMotion.springLayout, reduceMotion: reduceMotion) {
                        selectedClipID = clip.id
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(clip.title ?? sourceAsset.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ReferenceDesign.ink)
                            .lineLimit(1)
                        Text("\(time(clip.sourceIn)) → \(time(clip.sourceOut))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(ReferenceDesign.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if clips.count > 1 {
                    Button {
                        moveClip(clip.id, delta: -1)
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(canMoveEarlier ? Brand.textPrimary : Brand.textTertiary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(KwilsPressButtonStyle())
                    .disabled(!canMoveEarlier)
                    .accessibilityLabel("前移片段 \(clip.title ?? sourceAsset.title)")

                    Button {
                        moveClip(clip.id, delta: 1)
                    } label: {
                        Image(systemName: "arrow.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(canMoveLater ? Brand.textPrimary : Brand.textTertiary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(KwilsPressButtonStyle())
                    .disabled(!canMoveLater)
                    .accessibilityLabel("后移片段 \(clip.title ?? sourceAsset.title)")
                }

                Button(role: .destructive) {
                    KwilsMotion.perform(KwilsMotion.springLayout, reduceMotion: reduceMotion) {
                        deleteClip(clip.id)
                    }
                } label: {
                    Image(systemName: "trash")
                        .font(.caption.weight(.bold))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(KwilsPressButtonStyle())
                .accessibilityLabel("删除片段 \(clip.title ?? sourceAsset.title)")
            }

            if isSelected {
                VStack(alignment: .leading, spacing: 8) {
                    Text("起点").font(.caption)
                    Slider(value: clipBinding(clip.id, edge: .start), in: 0...max(0.1, clip.sourceOut - 0.1))
                        .tint(Brand.sport)
                        .accessibilityIdentifier("kwils.creator.trim.start")
                    Text("终点").font(.caption)
                    Slider(
                        value: clipBinding(clip.id, edge: .end),
                        in: min(sourceAsset.duration, clip.sourceIn + 0.1)...max(sourceAsset.duration, clip.sourceIn + 0.1)
                    )
                    .tint(Brand.sport)
                    .accessibilityIdentifier("kwils.creator.trim.end")
                }
                .transition(reduceMotion ? .identity : .opacity)
            }
        }
        .padding(12)
        .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                .stroke(
                    isDragged ? Brand.sport : (isSelected ? Brand.sport.opacity(0.45) : Brand.hairline),
                    lineWidth: isDragged ? 1.5 : 1
                )
        }
        .scaleEffect((!reduceMotion && isDragged) ? 1.015 : 1.0)
        .animation(
            KwilsMotion.resolve(KwilsMotion.springDrag, reduceMotion: reduceMotion),
            value: isDragged
        )

        if clips.count > 1 {
            rowCard
                .onDrag {
                    draggedClipID = clip.id
                    return NSItemProvider(object: clip.id.uuidString as NSString)
                }
                .onDrop(
                    of: [UTType.plainText],
                    delegate: KwilsReorderDropDelegate(
                        targetItem: clip,
                        items: clips,
                        draggedID: $draggedClipID,
                        reduceMotion: reduceMotion
                    ) { reorderedClips in
                        applyClipOrder(reorderedClips.map(\.id))
                    }
                )
        } else {
            rowCard
        }
    }

    private func aspectSection(_ project: EditProject) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("画幅").font(.headline.weight(.bold))
            Picker("画幅", selection: aspectBinding) {
                Text("16:9").tag(AspectRatio.landscape16x9)
                Text("9:16").tag(AspectRatio.portrait9x16)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("kwils.creator.aspect")
            if project.aspectRatio == .portrait9x16 {
                Text(project.hasDirectorFraming
                     ? "将使用智能导播的动态取景路径生成 9:16，不会回退为固定中央裁切。"
                     : "当前没有可用的自动导播取景数据。请手动选择横向取景，避免固定中央裁切。")
                    .font(.caption)
                    .foregroundStyle(ReferenceDesign.secondary)
                if !project.hasDirectorFraming {
                    HStack {
                        Text("左")
                        Slider(value: framingBinding, in: 0...1)
                            .accessibilityIdentifier("kwils.creator.framing")
                        Text("右")
                    }
                    .font(.caption)
                }
            }
        }
        .creatorPanel()
    }

    private func coverSection(_ project: EditProject, sourceAsset: RecordingAsset) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("封面").font(.headline.weight(.bold))
            Picker("封面来源", selection: coverSourceBinding) {
                Text("推荐帧").tag(EditProjectCoverSource.recommendedFrame)
                Text("手动选帧").tag(EditProjectCoverSource.selectedFrame)
                Text("上传图片").tag(EditProjectCoverSource.uploadedImage)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("kwils.creator.cover.source")
            if project.cover.source == .selectedFrame {
                Slider(value: coverTimeBinding, in: 0...max(0.1, sourceAsset.duration))
                    .accessibilityIdentifier("kwils.creator.cover.time")
                Text("封面时间 \(time(project.cover.frameTime ?? 0))")
                    .font(.caption.monospacedDigit())
            } else if project.cover.source == .uploadedImage {
                PhotosPicker(selection: $coverImageItem, matching: .images) {
                    Label(project.cover.uploadedImagePath == nil ? "选择封面图片" : "重新选择封面", systemImage: "photo")
                        .frame(minHeight: 44)
                }
            }
        }
        .creatorPanel()
    }

    private func textSection(_ project: EditProject) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("文字").font(.headline.weight(.bold))
                Spacer()
                Menu("添加模板") {
                    Button("简洁标题") { addText(style: .clean, position: .bottom) }
                    Button("比分强调") { addText(style: .scoreboard, position: .top) }
                    Button("极简注释") { addText(style: .minimal, position: .center) }
                }
                .frame(minHeight: 44)
            }
            ForEach(project.textLayers) { layer in
                HStack {
                    TextField("文字内容", text: textBinding(layer.id))
                    Button(role: .destructive) { removeText(layer.id) } label: {
                        Image(systemName: "xmark")
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            if project.textLayers.isEmpty {
                Text("仅提供三种稳定模板。文字会按时间范围写入导出视频。")
                    .font(.caption)
                    .foregroundStyle(ReferenceDesign.secondary)
            }
        }
        .creatorPanel()
    }

    private func matchSection(_ project: EditProject) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("加入比赛信息", isOn: animatedMatchEnabledBinding)
                .font(.headline.weight(.bold))
                .toggleStyle(.kwilsBouncy)
                .accessibilityIdentifier("kwils.creator.match.toggle")

            if let overlay = project.scoreOverlay {
                VStack(alignment: .leading, spacing: 12) {
                    Text("仅填写你明确希望公开的信息；不会读取私人球局字段。")
                        .font(.caption)
                        .foregroundStyle(ReferenceDesign.secondary)
                    TextField("场馆（可选）", text: matchVenueBinding)
                        .textFieldStyle(.roundedBorder)
                    TextField("球员姓名，用逗号分隔（可选）", text: playerNamesBinding)
                        .textFieldStyle(.roundedBorder)

                    HStack(spacing: Space.sm) {
                        scoreStepperControl(
                            teamLabel: "我方",
                            score: overlay.score?.homeScore ?? 0,
                            binding: homeScoreBinding
                        )
                        scoreStepperControl(
                            teamLabel: "对方",
                            score: overlay.score?.awayScore ?? 0,
                            binding: awayScoreBinding
                        )
                    }
                }
                .transition(reduceMotion ? .identity : .opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(
            KwilsMotion.resolve(KwilsMotion.springLayout, reduceMotion: reduceMotion),
            value: project.scoreOverlay != nil
        )
        .creatorPanel()
    }

    private func scoreStepperControl(
        teamLabel: String,
        score: Int,
        binding: Binding<Int>
    ) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(teamLabel)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Brand.textSecondary)
                KwilsRollingNumberText(value: score)
                    .font(.title3.weight(.black))
                    .fontDesign(.rounded)
                    .foregroundStyle(Brand.textPrimary)
            }
            Spacer(minLength: 4)
            Button {
                guard score > 0 else { return }
                KwilsMotionHaptics.selection()
                binding.wrappedValue = max(0, score - 1)
            } label: {
                Image(systemName: "minus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(score > 0 ? Brand.textSecondary : Brand.textTertiary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(KwilsPressButtonStyle())
            .disabled(score <= 0)
            .accessibilityLabel("\(teamLabel)减一分，当前 \(score) 分")

            Button {
                guard score < 99 else { return }
                KwilsMotionHaptics.selection()
                binding.wrappedValue = min(99, score + 1)
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(score < 99 ? Brand.sport : Brand.textTertiary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(KwilsPressButtonStyle())
            .disabled(score >= 99)
            .accessibilityLabel("\(teamLabel)加一分，当前 \(score) 分")
        }
        .padding(.horizontal, Space.sm)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                .stroke(Brand.hairline, lineWidth: 1)
        }
    }

    private func renderSection(_ project: EditProject, sourceAsset: RecordingAsset) -> some View {
        VStack(spacing: 10) {
            if project.status == .rendered, project.registeredPlaybackAssetId != nil, let onResult {
                Button("使用此版本") {
                    guard let reference = makeMediaReference(project, sourceAsset: sourceAsset) else { return }
                    onResult(.rendered(reference))
                    dismiss()
                }
                    .buttonStyle(.borderedProminent)
                    .tint(ReferenceDesign.ink)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("kwils.creator.use-rendition")
            } else if project.status == .rendered, project.registeredPlaybackAssetId != nil {
                Button("继续填写并发布") {
                    publishPrefill = currentPrefill(project, sourceAsset: sourceAsset)
                    publishDraft = makePublishDraft(project, sourceAsset: sourceAsset)
                }
                    .buttonStyle(.borderedProminent)
                    .tint(ReferenceDesign.ink)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("kwils.creator.publish")
            } else {
                Button(queue.isRendering(project.id) ? "正在渲染" : "开始渲染") { startRender(project) }
                    .buttonStyle(.borderedProminent)
                    .tint(ReferenceDesign.ink)
                    .disabled(queue.isRendering(project.id) || project.requiresManualFraming || videoClips(project).isEmpty)
                    .accessibilityIdentifier("kwils.creator.render")
            }
            Text("完成后生成 communityPlayback MP4。服务端 HLS Worker 未启用时，Feed 会使用该优化代理文件。")
                .font(.caption)
                .foregroundStyle(ReferenceDesign.secondary)
        }
        .creatorPanel()
    }

    private enum ClipEdge { case start, end }

    private func videoClips(_ project: EditProject) -> [TimelineClip] {
        project.timeline.tracks.first(where: { $0.kind == .video })?.clips ?? []
    }

    private var aspectBinding: Binding<AspectRatio> {
        Binding(get: { project?.aspectRatio ?? .landscape16x9 }, set: { value in
            KwilsMotion.perform(KwilsMotion.springLayout, reduceMotion: reduceMotion) {
                project?.aspectRatio = value
                project?.timeline.aspectRatio = value
                project?.timeline.exportPreset = value == .portrait9x16 ? .social9x16 : .hd720p30
                if value == .landscape16x9 { project?.manualFramingX = nil }
            }
        })
    }

    private var framingBinding: Binding<Double> {
        Binding(get: { project?.manualFramingX ?? 0.5 }, set: { project?.manualFramingX = $0 })
    }

    private var coverSourceBinding: Binding<EditProjectCoverSource> {
        Binding(get: { project?.cover.source ?? .recommendedFrame }, set: { value in
            KwilsMotion.perform(KwilsMotion.springLayout, reduceMotion: reduceMotion) {
                project?.cover.source = value
            }
        })
    }

    private var coverTimeBinding: Binding<Double> {
        Binding(get: { project?.cover.frameTime ?? 0 }, set: { project?.cover.frameTime = $0 })
    }

    private var animatedMatchEnabledBinding: Binding<Bool> {
        Binding(
            get: { matchEnabledBinding.wrappedValue },
            set: { enabled in
                KwilsMotion.perform(KwilsMotion.springLayout, reduceMotion: reduceMotion) {
                    matchEnabledBinding.wrappedValue = enabled
                }
            }
        )
    }

    private var matchEnabledBinding: Binding<Bool> {
        Binding(get: { project?.scoreOverlay != nil }, set: { enabled in
            guard enabled else {
                project?.scoreOverlay = nil
                return
            }
            let prefill: CommunityHighlightPrefill?
            if let currentProject = project, let currentAsset = sourceAsset {
                prefill = currentPrefill(currentProject, sourceAsset: currentAsset)
            } else {
                prefill = nil
            }
            project?.scoreOverlay = MatchOverlay(
                score: prefill?.matchOverlayScore ?? ScoreOverlay(homeScore: 0, awayScore: 0),
                venue: prefill?.suggestedLocation,
                date: nil,
                playerNames: []
            )
        })
    }

    private var matchVenueBinding: Binding<String> {
        Binding(get: { project?.scoreOverlay?.venue ?? "" }, set: { project?.scoreOverlay?.venue = $0 })
    }

    private var playerNamesBinding: Binding<String> {
        Binding(get: { project?.scoreOverlay?.playerNames.joined(separator: ", ") ?? "" }, set: { value in
            project?.scoreOverlay?.playerNames = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        })
    }

    private var homeScoreBinding: Binding<Int> {
        Binding(get: { project?.scoreOverlay?.score?.homeScore ?? 0 }, set: { project?.scoreOverlay?.score?.homeScore = $0 })
    }

    private var awayScoreBinding: Binding<Int> {
        Binding(get: { project?.scoreOverlay?.score?.awayScore ?? 0 }, set: { project?.scoreOverlay?.score?.awayScore = $0 })
    }

    private func clipBinding(_ id: UUID, edge: ClipEdge) -> Binding<Double> {
        Binding(get: {
            guard let clip = project.map(videoClips)?.first(where: { $0.id == id }) else { return 0 }
            return edge == .start ? clip.sourceIn : clip.sourceOut
        }, set: { value in
            guard var current = project,
                  let clip = videoClips(current).first(where: { $0.id == id }) else { return }
            let start = edge == .start ? min(value, clip.sourceOut - 0.1) : clip.sourceIn
            let end = edge == .end ? max(value, clip.sourceIn + 0.1) : clip.sourceOut
            current.timeline = DefaultEditorService().trim(current.timeline, clipID: id, sourceIn: start, sourceOut: end)
            project = current
        })
    }

    private func moveClip(_ id: UUID, delta: Int) {
        guard let current = project,
              let track = current.timeline.tracks.first(where: { $0.kind == .video }) else { return }
        let reordered = KwilsReorderEngine.moveByOffset(in: track.clips, id: id, delta: delta)
        guard reordered.map(\.id) != track.clips.map(\.id) else { return }
        KwilsMotionHaptics.selection()
        KwilsMotion.perform(KwilsMotion.springDrag, reduceMotion: reduceMotion) {
            applyClipOrder(reordered.map(\.id))
        }
    }

    private func applyClipOrder(_ orderedIDs: [UUID]) {
        guard var current = project,
              let track = current.timeline.tracks.first(where: { $0.kind == .video }) else { return }
        current.timeline = DefaultEditorService().reorder(current.timeline, trackID: track.id, clipIDs: orderedIDs)
        project = current
    }

    private func deleteClip(_ id: UUID) {
        guard var current = project else { return }
        current.timeline = DefaultEditorService().delete(current.timeline, clipID: id)
        project = current
    }

    private func addText(style: TextOverlayStyle, position: TextOverlayPosition) {
        guard var current = project else { return }
        current.textLayers.append(TextOverlay(
            content: "",
            position: position,
            style: style,
            timeRange: 0...max(0.1, current.timeline.totalDuration)
        ))
        project = current
    }

    private func textBinding(_ id: UUID) -> Binding<String> {
        Binding(get: { project?.textLayers.first(where: { $0.id == id })?.content ?? "" }, set: { value in
            guard let index = project?.textLayers.firstIndex(where: { $0.id == id }) else { return }
            project?.textLayers[index].content = value
        })
    }

    private func removeText(_ id: UUID) { project?.textLayers.removeAll { $0.id == id } }

    private func startRender(_ project: EditProject) {
        let assets = project.sourceAssetIds.compactMap(media.asset)
        queue.start(project: project, assets: assets, mediaStore: media, repository: repository)
    }

    private func currentPrefill(_ project: EditProject, sourceAsset: RecordingAsset) -> CommunityHighlightPrefill {
        let input = CommunityHighlightPrefillInput.from(
            asset: sourceAsset,
            analysis: sessionAnalysis,
            project: project
        )
        return CommunityHighlightPrefillBuilder.build(input)
    }

    private func makePublishDraft(_ project: EditProject, sourceAsset: RecordingAsset) -> CommunityComposerDraftForm? {
        guard let reference = makeMediaReference(project, sourceAsset: sourceAsset),
              let localPath = reference.localPath else { return nil }
        let prefill = currentPrefill(project, sourceAsset: sourceAsset)
        let explicitType: CommunityContentType = (project.sourceHighlightId != nil || sourceAsset.captureMode == .highlight)
            ? .highlight
            : .video
        return prefill.makeDraftForm(
            type: explicitType,
            videoPath: localPath,
            visibility: .private,
            mediaReference: reference
        )
    }

    private func makeMediaReference(_ project: EditProject, sourceAsset: RecordingAsset) -> CommunityMediaReference? {
        guard let playbackAssetID = project.registeredPlaybackAssetId,
              let playback = media.asset(playbackAssetID),
              let localPath = playback.localPath else { return nil }
        return CommunityMediaReference(
            sourceAssetID: sourceAsset.id,
            playbackAssetID: playback.id,
            sourceSessionID: sourceAsset.sessionID,
            sourceHighlightID: project.sourceHighlightId,
            variant: .communityPlayback,
            localPath: localPath,
            remoteVideoID: playback.remoteID,
            duration: playback.duration,
            thumbnailPath: project.posterRendition?.localPath,
            sport: "badminton"
        )
    }

    private func restoreProject() async {
        guard let resolved = resolveEntry() else {
            loadError = "入口没有可用的本地 RecordingAsset。"
            return
        }
        sourceAsset = resolved.asset
        let reader = analysisReader
        let targetAsset = resolved.asset
        async let analysisLookup = reader.loadAnalysis(for: targetAsset)
        let existingProject = await repository.latest(sourceAssetID: targetAsset.id, sourceHighlightID: resolved.highlightID)
        if case .loaded(let loadedAnalysis, _) = await analysisLookup {
            sessionAnalysis = loadedAnalysis
        } else {
            sessionAnalysis = nil
        }
        if var existing = existingProject {
            if existing.status == .rendering && !queue.isRendering(existing.id) {
                existing.status = .failed
                existing.errorMessage = "上次渲染在 App 退出时中断，草稿已恢复，可重新渲染。"
            }
            project = existing
            selectedClipID = videoClips(existing).first?.id
        } else {
            let created = EditProject.make(
                asset: resolved.asset,
                title: resolved.title,
                sourceIn: resolved.start,
                sourceOut: resolved.end,
                highlightID: resolved.highlightID
            )
            project = created
            selectedClipID = videoClips(created).first?.id
            try? await repository.save(created)
        }
    }

    private func resolveEntry() -> (asset: RecordingAsset, highlightID: UUID?, title: String, start: TimeInterval, end: TimeInterval)? {
        switch entry {
        case .mediaAsset(let asset):
            return (asset, nil, asset.title, 0, asset.duration)
        case .recordingSession(let session):
            guard let id = session.producedAssetID, let asset = media.asset(id) else { return nil }
            return (asset, nil, asset.title, 0, asset.duration)
        case .highlight(let asset, let id, let title, let start, let end):
            return (asset, id, title, start, end)
        }
    }

    private func importCover(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        do {
            let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("KwilsCreatorStudio/CoverImports", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let url = root.appendingPathComponent("cover-\(UUID().uuidString)").appendingPathExtension("jpg")
            try data.write(to: url, options: .atomic)
            project?.cover.uploadedImagePath = url.path
        } catch {
            project?.errorMessage = error.localizedDescription
        }
    }

    private func statusTitle(_ project: EditProject) -> String {
        switch project.status {
        case .draft: "编辑草稿"
        case .rendering: "正在渲染 \(Int((queue.progress[project.id] ?? 0) * 100))%"
        case .rendered: "社区播放版本已就绪"
        case .failed: "渲染未完成"
        }
    }

    private func time(_ seconds: TimeInterval) -> String {
        let value = max(0, Int(seconds.rounded()))
        return String(format: "%02d:%02d", value / 60, value % 60)
    }
}

private extension View {
    func creatorPanel() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(ReferenceDesign.line) }
    }
}
