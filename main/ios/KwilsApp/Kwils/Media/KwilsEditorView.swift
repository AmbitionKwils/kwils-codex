import SwiftUI

// ============================================================================
// Kwils Editor — 自有剪辑器(时间线 + Inspector + 导出)
// trim / split / delete / duplicate / reorder / speed / 静音 / 插入AI高光 /
// 比例 / 封面 / 撤销重做 / 导出预设 → 真实导出(DefaultExportService)。
// ============================================================================

struct KwilsEditorView: View {
    @Environment(MediaStore.self) private var media
    let assetID: UUID

    @State private var draft: TimelineDraft?
    @State private var selectedClipID: UUID?
    @State private var playhead: TimeInterval = 0
    @State private var undoStack: [TimelineDraft] = []
    @State private var redoStack: [TimelineDraft] = []
    @State private var showExport = false

    private let pxPerSecond: CGFloat = 26

    private var asset: RecordingAsset? { media.asset(assetID) }
    private var exportTask: ExportTask? {
        guard let d = draft else { return nil }
        return media.exportTasks.filter { $0.timelineID == d.id }.max { $0.createdAt < $1.createdAt }
    }

    var body: some View {
        Group {
            if let draft {
                content(draft)
            } else {
                ProgressView("准备时间线…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Brand.background.ignoresSafeArea())
        .navigationTitle("Kwils 剪辑器")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { undo() } label: { Image(systemName: "arrow.uturn.backward") }.disabled(undoStack.isEmpty)
                Button { redo() } label: { Image(systemName: "arrow.uturn.forward") }.disabled(redoStack.isEmpty)
            }
        }
        .onAppear(perform: loadDraft)
        .sheet(isPresented: $showExport) { exportSheet }
    }

    @ViewBuilder
    private func content(_ draft: TimelineDraft) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                preview(draft)
                transport(draft)
                timeline(draft)
                aiCandidates(draft)
                if let clip = selectedClip(draft) { inspector(draft, clip) }
                exportRow(draft)
            }
            .padding(16)
        }
    }

    // MARK: 预览(占位:显示当前 playhead 信息;真实帧由 KwilsPlayer 提供)
    private func preview(_ draft: TimelineDraft) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: Radius.lg).fill(.black)
            VStack(spacing: 6) {
                Image(systemName: "rectangle.3.group").font(.largeTitle).foregroundStyle(.white.opacity(0.6))
                Text("\(asset?.title ?? "时间线") · \(timeText(draft.totalDuration))")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                Text("\(draft.exportPreset.canonicalAspectRatio.rawValue) · \(draft.exportPreset.label) · v\(draft.version)")
                    .font(.caption2).foregroundStyle(.white.opacity(0.6))
            }
        }
        .frame(height: 150)
    }

    private func transport(_ draft: TimelineDraft) -> some View {
        VStack(spacing: 6) {
            HStack {
                Text("播放头 \(timeText(playhead))").font(.caption.weight(.bold)).foregroundStyle(Brand.textSecondary)
                Spacer()
                Text("总时长 \(timeText(draft.totalDuration))").font(.caption.monospacedDigit()).foregroundStyle(Brand.textTertiary)
            }
            Slider(value: $playhead, in: 0...max(1, draft.totalDuration))
                .tint(Brand.lime)
        }
    }

    // MARK: 时间线轨道
    private func timeline(_ draft: TimelineDraft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("视频轨").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 3) {
                    ForEach(videoClips(draft)) { clip in
                        clipBlock(clip)
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(height: 64)
            HStack(spacing: 10) {
                toolButton("不规则裁剪", "scissors") { splitAtPlayhead(draft) }
                toolButton("复制", "plus.square.on.square") { if let id = selectedClipID { apply(media.editor.duplicate(draft, clipID: id)) } }
                toolButton("删除", "trash") { if let id = selectedClipID { apply(media.editor.delete(draft, clipID: id)); selectedClipID = nil } }
            }
        }
    }

    private func clipBlock(_ clip: TimelineClip) -> some View {
        let selected = clip.id == selectedClipID
        return Button { selectedClipID = clip.id } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(clip.title ?? "片段").font(.system(size: 10, weight: .bold)).lineLimit(1)
                Spacer()
                HStack(spacing: 3) {
                    if clip.speed != 1 { Text("\(clip.speed, specifier: "%.2g")x").font(.system(size: 8, weight: .heavy)) }
                    if clip.muted { Image(systemName: "speaker.slash.fill").font(.system(size: 7)) }
                    Spacer()
                    Text(timeText(clip.playbackDuration)).font(.system(size: 8).monospacedDigit())
                }
            }
            .padding(6)
            .frame(width: max(46, CGFloat(clip.playbackDuration) * pxPerSecond), height: 56, alignment: .topLeading)
            .background(selected ? Brand.lime.opacity(0.85) : Brand.sport.opacity(0.8), in: RoundedRectangle(cornerRadius: 8))
            .foregroundStyle(selected ? Brand.ink : .white)
            .overlay { RoundedRectangle(cornerRadius: 8).stroke(selected ? Brand.ink : .clear, lineWidth: 2) }
        }.buttonStyle(.plain)
    }

    // MARK: AI 候选轨
    private func aiCandidates(_ draft: TimelineDraft) -> some View {
        let candidates = asset?.highlights ?? []
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("AI 高光候选 (\(candidates.count))").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                Spacer()
                if !candidates.isEmpty {
                    Button("全部插入") { if let a = asset { apply(media.editor.insertHighlights(draft, candidates, asset: a)) } }
                        .font(.caption.weight(.bold)).foregroundStyle(Brand.cyanBrand)
                }
            }
            if candidates.isEmpty {
                Button {
                    media.enqueueAIJob(type: .highlightLocal, assetID: assetID)
                } label: {
                    Label("用 AI 生成高光候选", systemImage: "sparkles")
                        .font(.caption.weight(.bold)).foregroundStyle(Brand.ink)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background(Brand.lime, in: Capsule())
                }.buttonStyle(.plain)
            } else {
                ForEach(candidates) { h in
                    HStack(spacing: 10) {
                        Image(systemName: "sparkles").foregroundStyle(Brand.cyanBrand)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(h.title).font(.caption.weight(.semibold)).foregroundStyle(Brand.textPrimary)
                            Text("\(timeText(h.start)) · \(Int(h.duration))s · 评分 \(Int(h.score*100))").font(.caption2).foregroundStyle(Brand.textTertiary)
                        }
                        Spacer()
                        if let a = asset {
                            Button("插入") { apply(media.editor.insertHighlights(draft, [h], asset: a)) }
                                .font(.caption2.weight(.bold)).foregroundStyle(Brand.sport)
                        }
                    }
                    .padding(10).background(Brand.surface, in: RoundedRectangle(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).stroke(Brand.hairline) }
                }
            }
        }
    }

    // MARK: Inspector
    private func inspector(_ draft: TimelineDraft, _ clip: TimelineClip) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Inspector · \(clip.title ?? "片段")").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
            HStack {
                Text("源区间").font(.caption).foregroundStyle(Brand.textSecondary)
                Spacer()
                Text("\(timeText(clip.sourceIn)) – \(timeText(clip.sourceOut))").font(.caption.monospacedDigit()).foregroundStyle(Brand.textTertiary)
            }
            HStack(spacing: 8) {
                Button("剪入 = 播放头") { apply(media.editor.trim(draft, clipID: clip.id, sourceIn: playhead, sourceOut: clip.sourceOut)) }
                Button("剪出 = 播放头") { apply(media.editor.trim(draft, clipID: clip.id, sourceIn: clip.sourceIn, sourceOut: max(clip.sourceIn + 0.5, playhead))) }
            }.font(.caption).buttonStyle(.bordered)
            HStack {
                Text("速度").font(.caption).foregroundStyle(Brand.textSecondary)
                ForEach([0.5, 1.0, 1.5, 2.0], id: \.self) { sp in
                    Button("\(sp, specifier: "%.2g")x") { apply(media.editor.setSpeed(draft, clipID: clip.id, speed: sp)) }
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(clip.speed == sp ? Brand.ink : Brand.textSecondary)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(clip.speed == sp ? Brand.lime : Brand.surfaceAlt, in: Capsule())
                }
            }
            Toggle("静音此片段", isOn: Binding(
                get: { clip.muted },
                set: { newValue in
                    var d = draft
                    if let ti = d.tracks.firstIndex(where: { $0.kind == .video }),
                       let ci = d.tracks[ti].clips.firstIndex(where: { $0.id == clip.id }) {
                        d.tracks[ti].clips[ci].muted = newValue; apply(d)
                    }
                }))
            .font(.caption.weight(.semibold))
        }
        .padding(14)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg).stroke(Brand.hairline) }
    }

    // MARK: 导出
    private func exportRow(_ draft: TimelineDraft) -> some View {
        VStack(spacing: 10) {
            if let task = exportTask, !task.state.isTerminal {
                HStack(spacing: 10) {
                    ProgressView(value: task.progress) { Text("导出中 · \(task.state.label)").font(.caption) }
                        .tint(Brand.lime)
                    Button { media.cancelExport(task.id) } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("取消导出")
                }
            } else if let task = exportTask, task.state == .completed {
                Label("导出完成 · 已保存到本机", systemImage: "checkmark.seal.fill").font(.caption.weight(.bold)).foregroundStyle(Brand.sport)
            } else if let task = exportTask, task.state == .failed {
                Label(task.error?.message ?? "导出失败", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(Brand.danger)
            } else if exportTask?.state == .cancelled {
                Label("导出已取消，可重新开始", systemImage: "xmark.circle").font(.caption).foregroundStyle(Brand.textSecondary)
            }
            Button { showExport = true } label: {
                Label("导出 / 分享设置", systemImage: "square.and.arrow.up")
                    .font(.subheadline.weight(.heavy)).foregroundStyle(Brand.ink)
                    .frame(maxWidth: .infinity).padding(.vertical, 13)
                    .background(Brand.lime, in: RoundedRectangle(cornerRadius: 14))
            }.buttonStyle(.plain)
        }
    }

    private var exportSheet: some View {
        NavigationStack {
            Form {
                if let d = draft {
                    Section("成片规格") {
                        Picker("预设", selection: presetBinding(d)) {
                            ForEach(ExportPreset.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        LabeledContent("画面比例", value: d.exportPreset.canonicalAspectRatio.rawValue)
                    }
                    Section {
                        Button {
                            media.export(timelineID: d.id)
                            showExport = false
                        } label: { Text("开始导出").frame(maxWidth: .infinity) }
                        .disabled(d.totalDuration <= 0)
                    } footer: {
                        Text("将按时间线拼接、变速、静音设置渲染为 MP4(AVMutableComposition)。")
                    }
                }
            }
            .navigationTitle("导出").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { showExport = false } } }
        }
        .presentationDetents([.medium])
    }

    // MARK: 逻辑
    private func loadDraft() {
        if let existing = media.timelines.first(where: { $0.assetIDs.contains(assetID) }) {
            draft = existing
        } else {
            draft = media.createDraft(assetID: assetID)
        }
    }

    private func apply(_ newDraft: TimelineDraft) {
        if let d = draft { undoStack.append(d); if undoStack.count > 40 { undoStack.removeFirst() } }
        redoStack.removeAll()
        draft = newDraft
        media.updateDraft(newDraft)
    }

    private func splitAtPlayhead(_ d: TimelineDraft) {
        guard let id = selectedClipID ?? videoClips(d).first?.id else { return }
        apply(media.editor.split(d, clipID: id, at: playhead))
    }

    private func undo() {
        guard let last = undoStack.popLast(), let cur = draft else { return }
        redoStack.append(cur); draft = last; media.updateDraft(last)
    }
    private func redo() {
        guard let next = redoStack.popLast(), let cur = draft else { return }
        undoStack.append(cur); draft = next; media.updateDraft(next)
    }

    private func videoClips(_ d: TimelineDraft) -> [TimelineClip] { d.tracks.first(where: { $0.kind == .video })?.clips ?? [] }
    private func selectedClip(_ d: TimelineDraft) -> TimelineClip? { videoClips(d).first { $0.id == selectedClipID } }

    private func presetBinding(_ d: TimelineDraft) -> Binding<ExportPreset> {
        Binding(get: { d.exportPreset }, set: {
            var n = d
            n.exportPreset = $0
            n.aspectRatio = $0.canonicalAspectRatio
            draft = n
            media.updateDraft(n)
        })
    }

    private func toolButton(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.caption.weight(.bold)).foregroundStyle(Brand.textPrimary)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Brand.surface, in: Capsule()).overlay { Capsule().stroke(Brand.hairline) }
        }.buttonStyle(.plain)
    }

    private func timeText(_ t: TimeInterval) -> String { let s = max(0, Int(t.rounded())); return String(format: "%02d:%02d", s/60, s%60) }
}
