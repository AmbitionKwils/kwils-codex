import AVKit
import CoreImage
import PhotosUI
import SwiftUI
import UIKit

struct RecordingReviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.aiService) private var aiService
    @Environment(AppStore.self) private var store
    @Environment(MediaStore.self) private var media

    let recordingID: Recording.ID

    @State private var notes = ""
    @State private var detailTab: VideoDetailTab = .multicam
    @State private var sheetDestination: ReviewSheetDestination?
    @State private var futureAIMessage: String?
    @State private var loadingFutureStage: FutureAIStage?
    @State private var latestVideoAIResult: FutureAIResult?
    @State private var latestAIJob: RemoteAIJob?
    @State private var lastAutoEditResult: VideoAIStageResponse?
    @State private var autoEditPreviewClip: AutoEditPreviewClip?
    @State private var autoEditPreviewPlayer: AVPlayer?
    @State private var savedAIHighlightID: Recording.ID?
    @State private var isPreparingAIHighlightPreview = false
    @State private var isSavingAIHighlight = false
    @State private var isOpeningCreatorStudio = false
    @State private var selectedHighlightDuration = 15
    @State private var showEditor = false
    @State private var creatorEntry: CreatorStudioEntry?

    private var busy: Bool {
        isPreparingAIHighlightPreview || isSavingAIHighlight || isOpeningCreatorStudio || loadingFutureStage != nil
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Brand.background.ignoresSafeArea()
                if let recording = store.recording(id: recordingID) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            heroCard(recording)
                            if let pipeline = media.recordingPipelinePresentation(for: recording.id) {
                                RecordingPipelineStatusPanel(presentation: pipeline, perform: performRecovery)
                            }
                            detailTabBar
                            switch detailTab {
                            case .multicam:
                                MultiCamBar()
                                editorEntry(recording)
                            case .timeline:
                                ReplayTimeline(recording: recording)
                                notesEditor(recording)
                            case .segments:
                                highlightStudio(recording)
                            case .data:
                                if let m = recording.motionReport, m.hasSignal {
                                    motionCard(m)
                                    if m.heatGrid != nil { heatmapCard(m) }
                                } else {
                                    EmptyStateCard(icon: "chart.bar.xaxis", title: "暂无运动数据",
                                                   message: "用本机录像并开启 AI 辅助，即可生成跑动与热区数据")
                                }
                                textAIReview(recording)
                            }
                        }
                        .padding(18)
                        .padding(.bottom, 28)
                        .animation(.snappy(duration: 0.2), value: detailTab)
                    }
                } else {
                    ContentUnavailableView("录像已移除", systemImage: "video.slash")
                }
            }
            .navigationTitle("视频详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
            .onAppear { notes = store.recording(id: recordingID)?.reviewNotes ?? "" }
            .onDisappear { autoEditPreviewPlayer?.pause() }
            .sheet(item: $sheetDestination) { destination in
                switch destination {
                case .playback(let recording): PlaybackSheet(recording: recording)
                case .highlight(let recording, let moment): HighlightPreviewSheet(recording: recording, moment: moment)
                }
            }
            .sheet(isPresented: Binding(
                get: { creatorEntry != nil },
                set: { if !$0 { creatorEntry = nil } }
            )) {
                if let creatorEntry {
                    CreatorStudioView(entry: creatorEntry)
                }
            }
            .fullScreenCover(isPresented: $showEditor) {
                if let recording = store.recording(id: recordingID) {
                    VideoEditorView(recording: recording)
                }
            }
        }
    }

    // MARK: - Editor entry (剪映-style)

    @ViewBuilder
    private func motionCard(_ m: MotionReport) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 8) {
                Image(systemName: "figure.run.circle.fill").foregroundStyle(Brand.primary)
                Text("本场运动数据").font(.headline.weight(.black))
                Spacer()
                Text(m.intensityLabel)
                    .font(.caption.weight(.black)).foregroundStyle(Brand.onPrimary)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Brand.primary, in: Capsule())
            }
            Text("录制时设备端 Vision 实时追踪 · 全程本机计算")
                .font(.caption).foregroundStyle(Brand.muted)
            let cols = [GridItem(.flexible()), GridItem(.flexible())]
            LazyVGrid(columns: cols, spacing: 10) {
                motionStat("跑动强度", "\(Int(m.movementIndex.rounded()))", "/100", Brand.primary)
                motionStat("活跃移动", "\(Int((m.activityRate*100).rounded()))", "%", Brand.cyan)
                motionStat("横向覆盖", "\(Int((m.horizontalRange*100).rounded()))", "%", Brand.orange)
                motionStat("纵向覆盖", "\(Int((m.verticalRange*100).rounded()))", "%", Brand.teal)
                if let shots = m.shotCount, shots > 0 {
                    motionStat("击球次数", "\(shots)", "次", Brand.primary)
                }
                if let spd = m.topSpeedIndex, spd > 0 {
                    motionStat("球速指数", "\(Int(spd.rounded()))", "/100", Brand.danger)
                }
            }
            HStack(spacing: 6) {
                Image(systemName: "location.fill").font(.caption2).foregroundStyle(Brand.muted)
                Text("站位：左 \(Int((m.leftRatio*100).rounded()))% · 中 \(Int((m.midRatio*100).rounded()))% · 右 \(Int((m.rightRatio*100).rounded()))%（主要\(m.dominantStance)）")
                    .font(.caption).foregroundStyle(Brand.muted)
            }
            if let shots = m.shotCount, shots > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "scope").font(.caption2).foregroundStyle(Brand.lime)
                    Text("球路追踪基于 Apple Vision 轨迹识别，清晰挥拍/高远球识别最准，快速平抽可能漏检。")
                        .font(.caption2).foregroundStyle(Brand.muted)
                }
            }
        }
        .padding(16)
        .background(Brand.panel, in: RoundedRectangle(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).stroke(Brand.primary.opacity(0.3)) }
    }

    @ViewBuilder private func heatmapCard(_ m: MotionReport) -> some View {
        if let grid = m.heatGrid {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "flame.fill").foregroundStyle(Brand.orange)
                    Text("跑动热区").font(.headline.weight(.black))
                    Spacer()
                }
                Text("录制时你在画面中的位置密度 · 越红停留越久")
                    .font(.caption).foregroundStyle(Brand.muted)
                HeatmapGrid(cols: grid.cols, rows: grid.rows, cells: grid.cells)
                    .frame(height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay { RoundedRectangle(cornerRadius: 14).stroke(Brand.line) }
                HStack(spacing: 6) {
                    Text("低").font(.caption2).foregroundStyle(Brand.muted)
                    LinearGradient(colors: [HeatmapGrid.color(0.05), HeatmapGrid.color(0.4), HeatmapGrid.color(0.7), HeatmapGrid.color(1)],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(height: 8).clipShape(Capsule())
                    Text("高").font(.caption2).foregroundStyle(Brand.muted)
                }
            }
            .padding(16)
            .background(Brand.panel, in: RoundedRectangle(cornerRadius: 20))
            .overlay { RoundedRectangle(cornerRadius: 20).stroke(Brand.orange.opacity(0.3)) }
        }
    }

    private func motionStat(_ label: String, _ value: String, _ unit: String, _ tone: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption2.weight(.bold)).foregroundStyle(Brand.muted)
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(value).font(.title2.weight(.black)).foregroundStyle(tone)
                Text(unit).font(.caption.weight(.bold)).foregroundStyle(Brand.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Brand.elevated, in: RoundedRectangle(cornerRadius: 14))
    }

    private func editorEntry(_ recording: Recording) -> some View {
        Button { showEditor = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "timeline.selection").font(.title3).foregroundStyle(.white)
                    .frame(width: 44, height: 44).background(Brand.brandGradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("剪辑视频").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                    Text(recording.localURL == nil ? "本地文件不可用，无法剪辑" : "裁剪 · 变速慢动作 · 文字 · AI 高光（本机处理）")
                        .font(.caption).foregroundStyle(Brand.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Brand.textTertiary)
            }
            .kwilsCard()
        }
        .buttonStyle(.plain)
        .disabled(recording.localURL == nil)
        .opacity(recording.localURL == nil ? 0.6 : 1)
    }

    // MARK: - Hero

    private var detailTabBar: some View {
        HStack(spacing: 0) {
            ForEach(VideoDetailTab.allCases) { t in
                let active = detailTab == t
                Button { detailTab = t } label: {
                    VStack(spacing: 6) {
                        Text(t.label)
                            .font(active ? .subheadline.weight(.black) : .subheadline.weight(.medium))
                            .foregroundStyle(active ? Brand.textPrimary : Brand.textSecondary)
                        Capsule().fill(active ? Brand.primary : .clear).frame(width: 20, height: 3)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("kwils.replay.detail.\(t.rawValue)")
            }
        }
    }

    @ViewBuilder
    private func heroCard(_ recording: Recording) -> some View {
        Button { sheetDestination = .playback(recording) } label: {
            ZStack(alignment: .bottomLeading) {
                RecordingCover(recording: recording)
                .frame(height: 230).frame(maxWidth: .infinity).clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 6) {
                    if recording.isHighlight { TagChip(text: "AI 高光", tone: .white).background(.white.opacity(0.18), in: Capsule()) }
                    Text(recording.title).font(.title3.weight(.heavy)).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading)
                    HStack(spacing: 6) {
                        Image(systemName: "mappin.and.ellipse").font(.caption2)
                        Text(recording.courtName).font(.caption.weight(.semibold)).lineLimit(1)
                        Text("·")
                        Text(recording.durationText).font(.caption.monospacedDigit().weight(.bold))
                    }.foregroundStyle(.white.opacity(0.9))
                }.padding(16)
                Image(systemName: recording.localURL == nil ? "video.slash.fill" : "play.circle.fill")
                    .font(.system(size: 50)).foregroundStyle(.white.opacity(0.92)).shadow(radius: 6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(height: 230)
            .clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            .shadow(color: Color(hex: 0x0B1220).opacity(0.08), radius: 16, y: 10)
        }
        .buttonStyle(.plain)
    }

    private func performRecovery(_ action: RecordingPipelineRecovery.Action) {
        if action == .requestAuthentication {
            store.requestAuthentication("登录后将从断点继续同步录像，并自动恢复视频 AI。")
        } else {
            media.performRecordingPipelineRecovery(action)
        }
    }

    // MARK: - AI highlight studio

    @ViewBuilder
    private func highlightStudio(_ recording: Recording) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "wand.and.stars").font(.title3).foregroundStyle(Brand.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("AI 高光").font(.headline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                    Text("自动剪出最精彩的片段").font(.caption).foregroundStyle(Brand.textSecondary)
                }
                Spacer()
            }
            Picker("时长", selection: $selectedHighlightDuration) {
                Text("15 秒").tag(15); Text("30 秒").tag(30); Text("60 秒").tag(60)
            }
            .pickerStyle(.segmented)
            .disabled(busy)

            let markerMoments = RecordingMarkerHighlightMapper.moments(for: recording)
            if !markerMoments.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("录制标记")
                        .font(.caption.weight(.black))
                        .foregroundStyle(Brand.text)
                    ForEach(Array(markerMoments.enumerated()), id: \.element.id) { index, moment in
                        Button {
                            sheetDestination = .highlight(recording, moment)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "flag.fill")
                                    .foregroundStyle(Brand.primary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(moment.title)
                                        .font(.caption.weight(.black))
                                        .foregroundStyle(Brand.text)
                                    Text("\(moment.timestampText) · \(Int(moment.duration.rounded()))s")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(Brand.muted)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.black))
                                    .foregroundStyle(Brand.muted)
                            }
                            .padding(10)
                            .background(Brand.panel.opacity(0.72), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("kwils.replay.marker-highlight.\(index)")
                    }
                }
            }

            if let preview = autoEditPreviewClip {
                autoEditPreviewCard(preview)
                HStack(spacing: 10) {
                    Button {
                        if let r = lastAutoEditResult { Task { await saveAIHighlight(r, sourceRecording: recording) } }
                    } label: {
                        Label(isSavingAIHighlight ? "保存中…" : "保存到资料库", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(KwilsPrimaryButtonStyle()).disabled(busy)
                    Button {
                        if let r = lastAutoEditResult { Task { await openAIHighlightInCreatorStudio(r, sourceRecording: recording) } }
                    } label: {
                        Label(isOpeningCreatorStudio ? "准备编辑中…" : "编辑并发布", systemImage: "slider.horizontal.3")
                    }
                    .buttonStyle(KwilsSecondaryButtonStyle()).disabled(busy)
                    .accessibilityIdentifier("kwils.replay.ai-highlight.creator")
                }
                Button { Task { await requestFutureStage(.autoEdit, recording: recording) } } label: {
                    Text("重新生成").font(.caption.weight(.semibold)).foregroundStyle(Brand.textSecondary)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain).disabled(busy)
            } else {
                Button { Task { await requestFutureStage(.autoEdit, recording: recording) } } label: {
                    HStack(spacing: 8) {
                        if loadingFutureStage == .autoEdit { ProgressView().tint(.white) } else { Image(systemName: "wand.and.stars") }
                        Text(loadingFutureStage == .autoEdit ? "正在生成…" : "生成 AI 高光")
                    }
                }
                .buttonStyle(KwilsPrimaryButtonStyle()).disabled(busy)
            }

            if let futureAIMessage {
                Text(futureAIMessage).font(.caption).foregroundStyle(Brand.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .kwilsCard()
    }

    // MARK: - AI insights

    @ViewBuilder
    private func insightSection(_ recording: Recording) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "rectangle.3.group.fill").font(.title3).foregroundStyle(Brand.teal)
                VStack(alignment: .leading, spacing: 2) {
                    Text("AI 洞察").font(.headline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                    Text("球场识别与精彩瞬间分析").font(.caption).foregroundStyle(Brand.textSecondary)
                }
                Spacer()
            }
            HStack(spacing: 10) {
                insightButton(.courtDetect, "球场识别", "sportscourt", recording)
                insightButton(.videoAnalyze, "智能分析", "film.stack", recording)
            }
            if let r = latestVideoAIResult, r.stage == .courtDetect || r.stage == .videoAnalyze {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: r.stage.icon).foregroundStyle(r.stage.tone)
                    Text(r.stage.successMessage(from: r.response))
                        .font(.caption).foregroundStyle(Brand.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(12)
                .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
            }
        }
        .kwilsCard()
    }

    private func insightButton(_ stage: FutureAIStage, _ title: String, _ icon: String, _ recording: Recording) -> some View {
        Button { Task { await requestFutureStage(stage, recording: recording) } } label: {
            HStack(spacing: 8) {
                if loadingFutureStage == stage { ProgressView().tint(Brand.primary) } else { Image(systemName: icon) }
                Text(title).font(.subheadline.weight(.bold))
            }
            .foregroundStyle(Brand.primary)
            .frame(maxWidth: .infinity).padding(.vertical, 12)
            .background(Brand.primary.opacity(0.10), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        }
        .buttonStyle(.plain).disabled(busy)
    }

    private func textAIReview(_ recording: Recording) -> some View {
        NavigationLink {
            AIReviewView(initialText: recording.reviewNotes)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "text.badge.star")
                    .font(.title2)
                    .foregroundStyle(Brand.primary)
                VStack(alignment: .leading, spacing: 4) {
                    Text("生成文字 AI 训练复盘")
                        .font(.subheadline.weight(.black))
                        .foregroundStyle(Brand.text)
                    Text("使用你的文字描述生成建议，不会上传视频。")
                        .font(.caption)
                        .foregroundStyle(Brand.muted)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(Brand.muted)
            }
            .padding(16)
            .background(Brand.panel, in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).stroke(Brand.line) }
        }
        .buttonStyle(.plain)
    }

    private func reviewHeader(_ recording: Recording) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                ProductStateBadge(text: recording.source.label, tone: recording.source == .demo ? Brand.cyan : Brand.primary)
                Spacer()
                Text(recording.durationText)
                    .font(.caption.monospacedDigit().weight(.black))
                    .foregroundStyle(Brand.primary)
            }
            Text(recording.title)
                .font(.title2.weight(.black))
            Label(recording.courtName, systemImage: "mappin.and.ellipse")
                .font(.footnote)
                .foregroundStyle(Brand.muted)
            HStack {
                Label(recording.scoreline, systemImage: "sportscourt")
                Spacer()
                Text(recording.createdAt.kwilsShortText)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(Brand.muted)
        }
        .padding(18)
        .background(Brand.panel, in: RoundedRectangle(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).stroke(Brand.line) }
    }

    private func replayAction(_ recording: Recording) -> some View {
        Button {
            sheetDestination = .playback(recording)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: recording.localURL == nil ? "video.slash" : "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Brand.primary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(recording.localURL == nil ? "演示录像没有本地文件" : "播放本机录像")
                        .font(.subheadline.weight(.black))
                    Text(recording.localURL == nil ? "录制或导入新视频后可直接回看" : "使用系统播放器进行完整回放")
                        .font(.caption)
                        .foregroundStyle(Brand.muted)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(Brand.muted)
            }
            .padding(16)
            .background(Brand.panel, in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).stroke(Brand.line) }
        }
        .buttonStyle(.plain)
    }

    private func futureAIWorkbench(_ recording: Recording) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(
                eyebrow: "Video AI",
                title: "视频 AI 工作台",
                subtitle: "调用后端真实处理已同步录像；无网络或未同步时显示提示，不模拟成功。"
            )

            VStack(alignment: .leading, spacing: 8) {
                Text("一键剪辑时长")
                    .font(.caption.weight(.black))
                    .foregroundStyle(Brand.text)
                Picker("一键剪辑时长", selection: $selectedHighlightDuration) {
                    Text("15 秒").tag(15)
                    Text("30 秒").tag(30)
                    Text("60 秒").tag(60)
                }
                .pickerStyle(.segmented)
                Text("源视频不足所选时长时，会导出完整片段，不补假内容。")
                    .font(.caption2)
                    .foregroundStyle(Brand.muted)
            }
            .padding(12)
            .background(Brand.elevated, in: RoundedRectangle(cornerRadius: 14))

            VStack(spacing: 10) {
                ForEach(FutureAIStage.allCases) { stage in
                    Button {
                        Task { await requestFutureStage(stage, recording: recording) }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: stage.icon)
                                .font(.title3)
                                .foregroundStyle(stage.tone)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(stage.title)
                                    .font(.subheadline.weight(.black))
                                    .foregroundStyle(Brand.text)
                                Text(stage.subtitle)
                                    .font(.caption)
                                    .foregroundStyle(Brand.muted)
                            }
                            Spacer()
                            if loadingFutureStage == stage {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Text(stage.phase)
                                    .font(.caption2.weight(.black))
                                    .foregroundStyle(stage.tone)
                            }
                        }
                        .padding(13)
                        .background(Brand.elevated, in: RoundedRectangle(cornerRadius: 15))
                    }
                    .buttonStyle(.plain)
                    .disabled(loadingFutureStage != nil)
                }
            }

            if let futureAIMessage {
                Label(futureAIMessage, systemImage: "info.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Brand.muted)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Brand.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
            }

            if let latestVideoAIResult {
                videoAIResultCard(latestVideoAIResult, job: latestAIJob, sourceRecording: recording)
            } else if let latestAIJob {
                AIJobTimelineView(job: latestAIJob, tone: Brand.orange)
            }

            if let lastAutoEditResult, lastAutoEditResult.clip?.id != nil {
                aiHighlightActions(result: lastAutoEditResult, sourceRecording: recording)
            }
        }
        .padding(16)
        .background(Brand.panel, in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).stroke(Brand.line) }
    }

    private func aiHighlightActions(result: VideoAIStageResponse, sourceRecording: Recording) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("AI 高光后续动作")
                .font(.caption.weight(.black))
                .foregroundStyle(Brand.text)
            HStack(spacing: 10) {
                Button {
                    Task { await saveAIHighlight(result, sourceRecording: sourceRecording) }
                } label: {
                    Label(isSavingAIHighlight ? "保存中…" : "保存到录像库", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Brand.primary)
                .disabled(isPreparingAIHighlightPreview || isSavingAIHighlight || isOpeningCreatorStudio)

                Button {
                    Task { await openAIHighlightInCreatorStudio(result, sourceRecording: sourceRecording) }
                } label: {
                    Label(isOpeningCreatorStudio ? "准备编辑中…" : "编辑并发布", systemImage: "slider.horizontal.3")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(Brand.cyan)
                .disabled(isPreparingAIHighlightPreview || isSavingAIHighlight || isOpeningCreatorStudio)
                .accessibilityIdentifier("kwils.replay.ai-highlight.creator")
            }
            if let autoEditPreviewClip, autoEditPreviewClip.id == result.clip?.id {
                autoEditPreviewCard(autoEditPreviewClip)
            } else {
                Button {
                    Task { await prepareAIHighlightPreview(result, sourceRecording: sourceRecording) }
                } label: {
                    Label(isPreparingAIHighlightPreview ? "正在下载预览…" : "先下载并预览 AI 高光", systemImage: "play.rectangle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(Brand.primary)
                .disabled(isPreparingAIHighlightPreview || isSavingAIHighlight || isOpeningCreatorStudio)
            }
            Text("发布前会先把 AI 高光保存为派生资产，再进入 Creator Studio 生成 communityPlayback。不会直接公开原始录像。")
                .font(.caption2)
                .foregroundStyle(Brand.muted)
        }
        .padding(12)
        .background(Brand.elevated, in: RoundedRectangle(cornerRadius: 14))
    }

    private func autoEditPreviewCard(_ preview: AutoEditPreviewClip) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let coverImage = previewCoverImage(for: preview) {
                Image(uiImage: coverImage)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 130)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .background(Brand.panel, in: RoundedRectangle(cornerRadius: 14))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(alignment: .topLeading) {
                        ProductStateBadge(text: "AI 自动封面", tone: Brand.cyan)
                            .padding(10)
                    }
            }
            VideoPlayer(player: autoEditPreviewPlayer)
                .frame(height: 180)
                .background(.black, in: RoundedRectangle(cornerRadius: 14))
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(alignment: .topLeading) {
                    ProductStateBadge(text: "AI 导出预览", tone: Brand.primary)
                        .padding(10)
                }
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(Brand.primary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(preview.title)
                        .font(.caption.weight(.black))
                        .foregroundStyle(Brand.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(secondsText(preview.duration)) · \(fileSizeText(for: preview.localURL)) · 来源：\(preview.sourceTitle)")
                        .font(.caption2)
                        .foregroundStyle(Brand.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(10)
        .background(Brand.panel.opacity(0.72), in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).stroke(Brand.line.opacity(0.7)) }
    }

    @MainActor
    private func requestFutureStage(_ stage: FutureAIStage, recording: Recording) async {
        loadingFutureStage = stage
        futureAIMessage = nil
        latestAIJob = nil
        defer { loadingFutureStage = nil }

        var current = recording
        if current.remoteID == nil {
            guard store.isAuthenticated else {
                store.requestAuthentication("登录后即可使用 AI（视频会先上传到云端处理）。")
                return
            }
            futureAIMessage = "正在上传录像到云端…"
            await store.syncPendingRecordings()
            if let refreshed = store.recording(id: recording.id) { current = refreshed }
        }
        guard current.remoteID != nil else {
            futureAIMessage = "无法上传到云端：请检查网络后重试（录像已保留在本机）。"
            return
        }

        let request = VideoAIStageRequest(
            videoId: current.remoteID,
            localRecordingId: current.id,
            targetDurationSeconds: stage == .autoEdit ? selectedHighlightDuration : nil,
            title: stage == .autoEdit ? "\(current.title) AI 高光" : nil,
            filterStyle: stage == .autoEdit ? "match" : nil
        )
        if stage == .autoEdit {
            resetAutoEditPreview(removeFile: savedAIHighlightID == nil)
        }
        do {
            let result = try await stage.call(service: aiService, request: request)
            futureAIMessage = stage.successMessage(from: result)
            latestVideoAIResult = FutureAIResult(stage: stage, response: result)
            latestAIJob = await fetchAIJob(id: result.jobId)
            if stage == .autoEdit {
                lastAutoEditResult = result
                savedAIHighlightID = nil
                await prepareAIHighlightPreview(result, sourceRecording: current)
            }
        } catch let error as APIError {
            latestVideoAIResult = nil
            if stage == .autoEdit {
                lastAutoEditResult = nil
                resetAutoEditPreview(removeFile: true)
            }
            if let job = error.aiJob {
                latestAIJob = job
                futureAIMessage = "\(stage.title) \(job.statusText)：\(error.errorDescription ?? "暂未接入")（Job \(job.shortID)）"
            } else {
                futureAIMessage = error.errorDescription ?? "\(stage.title) 暂未接入，请稍后再试。"
            }
        } catch {
            latestVideoAIResult = nil
            futureAIMessage = (error as? LocalizedError)?.errorDescription ?? "\(stage.title) 暂未接入，请稍后再试。"
        }
    }

    @MainActor
    private func fetchAIJob(id: UUID?) async -> RemoteAIJob? {
        guard let id else { return nil }
        return try? await aiService.fetchAIJob(id: id)
    }

    @MainActor
    private func prepareAIHighlightPreview(_ result: VideoAIStageResponse, sourceRecording: Recording) async {
        guard let clipID = result.clip?.id else {
            futureAIMessage = "一键剪辑已返回，但缺少可下载的 clipId，无法预览。"
            return
        }
        if
            let autoEditPreviewClip,
            autoEditPreviewClip.id == clipID,
            FileManager.default.fileExists(atPath: autoEditPreviewClip.localURL.path)
        {
            autoEditPreviewPlayer = AVPlayer(url: autoEditPreviewClip.localURL)
            return
        }

        isPreparingAIHighlightPreview = true
        defer { isPreparingAIHighlightPreview = false }

        do {
            let data = try await aiService.downloadHighlightClip(clipID: clipID)
            let destination = try LocalVideoFiles.makeURL(prefix: "ai-preview", fileExtension: "mp4")
            try data.write(to: destination, options: .atomic)
            let coverDestination = try? await downloadAIHighlightCover(clipID: clipID)
            guard let preview = AutoEditPreviewClip.make(
                result: result,
                sourceRecording: sourceRecording,
                localURL: destination,
                coverLocalURL: coverDestination
            ) else {
                try? FileManager.default.removeItem(at: destination)
                if let coverDestination {
                    try? FileManager.default.removeItem(at: coverDestination)
                }
                throw APIError.invalidResponse
            }

            resetAutoEditPreview(removeFile: savedAIHighlightID == nil)
            autoEditPreviewClip = preview
            autoEditPreviewPlayer = AVPlayer(url: destination)
            futureAIMessage = "AI 高光已下载到本机，可先预览，再保存或发布。"
        } catch {
            futureAIMessage = (error as? LocalizedError)?.errorDescription ?? "AI 高光预览下载失败，请稍后重试。"
        }
    }

    @ViewBuilder
    private func videoAIResultCard(_ result: FutureAIResult, job: RemoteAIJob?, sourceRecording: Recording) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: result.stage.icon)
                    .foregroundStyle(result.stage.tone)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 4) {
                    Text(result.stage.title)
                        .font(.subheadline.weight(.black))
                        .foregroundStyle(Brand.text)
                    Text(result.response.jobStatusText)
                        .font(.caption2.weight(.black))
                        .foregroundStyle(result.stage.tone)
                }
                Spacer()
                if let shortID = result.response.shortJobID {
                    Text("Job \(shortID)")
                        .font(.caption2.monospacedDigit().weight(.black))
                        .foregroundStyle(Brand.muted)
                }
            }

            if let job {
                AIJobTimelineView(job: job, tone: result.stage.tone)
            }

            switch result.stage {
            case .courtDetect:
                courtDetectionDetails(result.response)
            case .framingSuggestion:
                framingDetails(result.response)
            case .videoAnalyze:
                videoAnalysisDetails(result.response, sourceRecording: sourceRecording)
            case .autoEdit:
                autoEditDetails(result.response)
            }
        }
        .padding(12)
        .background(Brand.elevated, in: RoundedRectangle(cornerRadius: 14))
    }

    private func courtDetectionDetails(_ result: VideoAIStageResponse) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            if let projection = VideoAICourtProjection.make(metadata: result.metadata, bounds: result.courtBounds) {
                CourtFramingDiagram(
                    projection: projection,
                    metadata: result.metadata,
                    pan: result.pan,
                    tilt: result.tilt,
                    isCentered: result.isCentered,
                    suitableForHighlights: result.suitableForHighlights,
                    tone: Brand.primary
                )
            }
            resultMetricGrid([
                ("可见性", result.isCourtLikelyVisible == true ? "已识别" : "未稳定"),
                ("置信度", percentText(result.confidence)),
                ("完整入画", result.isCourtFullyInFrame == true ? "是" : "待判断")
            ])
            if let bounds = result.courtBounds {
                resultLine("球场范围", "\(bounds.x), \(bounds.y), \(bounds.width)x\(bounds.height)")
            }
            if let evidence = result.evidence {
                resultLine("证据", evidence)
            }
            limitationText(result.limitation)
        }
    }

    private func framingDetails(_ result: VideoAIStageResponse) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            if let projection = VideoAICourtProjection.make(metadata: result.metadata, bounds: result.courtBounds) {
                CourtFramingDiagram(
                    projection: projection,
                    metadata: result.metadata,
                    pan: result.pan,
                    tilt: result.tilt,
                    isCentered: result.isCentered,
                    suitableForHighlights: result.suitableForHighlights,
                    tone: Brand.cyan
                )
            }
            resultMetricGrid([
                ("居中", result.isCentered == true ? "是" : "需调整"),
                ("完整入画", result.isCourtFullyInFrame == true ? "是" : "否"),
                ("适合高光", result.suitableForHighlights == true ? "适合" : "谨慎")
            ])
            resultLine("Pan / Tilt", "\(directionText(result.pan)) / \(directionText(result.tilt))")
            resultLine("覆盖率", percentText(result.coverage))
            ForEach(Array((result.suggestions ?? []).enumerated()), id: \.offset) { index, suggestion in
                resultLine("建议 \(index + 1)", suggestion)
            }
            limitationText(result.limitation)
        }
    }

    private func videoAnalysisDetails(_ result: VideoAIStageResponse, sourceRecording: Recording) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let summary = result.videoSummary ?? result.summary {
                resultLine("摘要", summary)
            }
            resultMetricGrid([
                ("平均运动", decimalText(result.averageMotion)),
                ("峰值运动", decimalText(result.peakMotion)),
                ("标签", String((result.generatedTags ?? result.labels ?? []).count))
            ])
            if let tags = result.generatedTags, !tags.isEmpty {
                wrappedTags(tags)
            }
            if let events = result.eventCandidates, !events.isEmpty {
                resultSubheading("候选片段")
                ForEach(Array(events.prefix(4).enumerated()), id: \.offset) { _, event in
                    videoEventCandidateRow(event, sourceRecording: sourceRecording)
                }
            }
            if let peaks = result.motionPeaks, !peaks.isEmpty {
                resultSubheading("运动峰值")
                ForEach(Array(peaks.prefix(3).enumerated()), id: \.offset) { index, peak in
                    resultLine("峰值 \(index + 1)", "\(secondsText(peak.midpointSeconds)) · \(decimalText(peak.score))")
                }
            }
            if let recognitions = result.recognitions {
                resultSubheading("语义识别")
                recognitionLine("长回合", recognitions.longRally)
                recognitionLine("杀球", recognitions.smash)
                recognitionLine("防守反击", recognitions.defensiveCounter)
                recognitionLine("庆祝", recognitions.celebration)
            }
            limitationText(result.limitation)
        }
    }

    @ViewBuilder
    private func videoEventCandidateRow(_ event: VideoAIEventCandidate, sourceRecording: Recording) -> some View {
        if
            let moment = VideoAIHighlightCandidateMapper.makeMoment(from: event, sourceDuration: sourceRecording.duration),
            sourceRecording.localURL != nil
        {
            Button {
                sheetDestination = .highlight(sourceRecording, moment)
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "play.circle.fill")
                        .font(.title3)
                        .foregroundStyle(Brand.primary)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(moment.title)
                            .font(.caption.weight(.black))
                            .foregroundStyle(Brand.text)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("\(moment.timestampText) · \(Int(moment.duration.rounded()))s · \(percentText(event.confidence))")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(Brand.muted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.black))
                        .foregroundStyle(Brand.muted)
                }
                .padding(10)
                .background(Brand.panel.opacity(0.72), in: RoundedRectangle(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).stroke(Brand.line.opacity(0.7)) }
            }
            .buttonStyle(.plain)
        } else {
            resultLine(
                event.title ?? event.type ?? "候选",
                "\(secondsText(event.startSeconds)) · \(secondsText(event.durationSeconds)) · \(percentText(event.confidence))"
            )
        }
    }

    private func autoEditDetails(_ result: VideoAIStageResponse) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            resultMetricGrid([
                ("导出", result.exported?.exists == true ? "完成" : "待确认"),
                ("时长", secondsText(result.durationSeconds)),
                ("起点", secondsText(result.startSeconds))
            ])
            resultLine("标题", result.clip?.title ?? result.title ?? "Kwils AI 高光")
            if let requested = result.requestedDurationSeconds {
                resultLine("请求时长", secondsText(requested))
            }
            resultLine("标题烧录", result.render?.titleBurnedIn == true ? "已添加" : "仅保存元数据")
            resultLine("赛事滤镜", result.render?.matchFilterApplied == true ? "已应用" : "未应用")
            limitationText(result.limitation)
        }
    }

    private func resultMetricGrid(_ items: [(String, String)]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.0)
                        .font(.caption2.weight(.black))
                        .foregroundStyle(Brand.muted)
                    Text(item.1)
                        .font(.caption.weight(.black))
                        .foregroundStyle(Brand.text)
                        .lineLimit(2)
                        .minimumScaleFactor(0.82)
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Brand.panel.opacity(0.7), in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    private func resultSubheading(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.black))
            .foregroundStyle(Brand.primary)
            .padding(.top, 2)
    }

    private func resultLine(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption2.weight(.black))
                .foregroundStyle(Brand.muted)
            Text(value)
                .font(.caption)
                .foregroundStyle(Brand.text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func recognitionLine(_ label: String, _ recognition: VideoAIRecognitionState?) -> some View {
        resultLine(label, "\(recognitionStatusText(recognition?.status)) · \(percentText(recognition?.confidence))")
    }

    @ViewBuilder
    private func limitationText(_ text: String?) -> some View {
        if let text, !text.isEmpty {
            Label(text, systemImage: "exclamationmark.triangle.fill")
                .font(.caption2)
                .foregroundStyle(Brand.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func wrappedTags(_ tags: [String]) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                ForEach(tags.prefix(5), id: \.self) { tag in
                    ProductStateBadge(text: tag, tone: Brand.cyan)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(tags.prefix(5), id: \.self) { tag in
                    ProductStateBadge(text: tag, tone: Brand.cyan)
                }
            }
        }
    }

    @MainActor
    private func saveAIHighlight(_ result: VideoAIStageResponse, sourceRecording: Recording) async {
        isSavingAIHighlight = true
        defer { isSavingAIHighlight = false }
        do {
            let recordingID = try await ensureSavedAIHighlight(result, sourceRecording: sourceRecording)
            savedAIHighlightID = recordingID
            futureAIMessage = "AI 高光已保存到本地录像库。登录联网时会自动同步，离线也可本机回放。"
            await store.syncPendingRecordings()
        } catch {
            futureAIMessage = (error as? LocalizedError)?.errorDescription ?? "AI 高光保存失败，请稍后重试。"
        }
    }

    @MainActor
    private func openAIHighlightInCreatorStudio(_ result: VideoAIStageResponse, sourceRecording: Recording) async {
        isOpeningCreatorStudio = true
        defer { isOpeningCreatorStudio = false }
        do {
            let recordingID = try await ensureSavedAIHighlight(result, sourceRecording: sourceRecording)
            savedAIHighlightID = recordingID
            guard let savedRecording = store.recording(id: recordingID),
                  let clipID = result.clip?.id else { throw APIError.invalidResponse }
            let asset = media.ingest(recording: savedRecording)
            creatorEntry = .highlight(
                asset: asset,
                id: clipID,
                title: savedRecording.title,
                start: 0,
                end: savedRecording.duration
            )
            futureAIMessage = "AI 高光已保存为派生资产。请在 Creator Studio 确认画幅、封面、标题、标签和可见范围后再发布。"
        } catch {
            futureAIMessage = (error as? LocalizedError)?.errorDescription ?? "AI 高光无法进入 Creator Studio，请稍后重试。"
        }
    }

    @MainActor
    private func ensureSavedAIHighlight(
        _ result: VideoAIStageResponse,
        sourceRecording: Recording
    ) async throws -> Recording.ID {
        if
            let savedAIHighlightID,
            store.recording(id: savedAIHighlightID) != nil
        {
            return savedAIHighlightID
        }
        guard let clipID = result.clip?.id else {
            throw APIError.invalidResponse
        }
        let destination: URL
        let coverURL: URL?
        if
            let autoEditPreviewClip,
            autoEditPreviewClip.id == clipID,
            FileManager.default.fileExists(atPath: autoEditPreviewClip.localURL.path)
        {
            destination = autoEditPreviewClip.localURL
            coverURL = autoEditPreviewClip.coverLocalURL
        } else {
            let data = try await aiService.downloadHighlightClip(clipID: clipID)
            destination = try LocalVideoFiles.makeURL(prefix: "ai-highlight", fileExtension: "mp4")
            try data.write(to: destination, options: .atomic)
            coverURL = try? await downloadAIHighlightCover(clipID: clipID)
        }
        let title = result.clip?.title ?? result.title ?? "Kwils AI 高光"
        let duration = result.durationSeconds ?? result.clip?.durationSeconds ?? sourceRecording.duration
        return store.addRecording(
            url: destination,
            source: .importVideo,
            duration: duration,
            courtName: sourceRecording.courtName,
            title: title,
            tags: ["AI高光", "自动剪辑", "羽毛球"],
            isHighlight: true,
            coverURL: coverURL,
            sourceHighlightClipID: clipID,
            aiStatus: "AI 高光 · 已导出",
            reviewNotes: "由 \(sourceRecording.title) 自动剪辑生成。"
        )
    }

    private func resetAutoEditPreview(removeFile: Bool) {
        autoEditPreviewPlayer?.pause()
        autoEditPreviewPlayer = nil
        if removeFile, let autoEditPreviewClip {
            try? FileManager.default.removeItem(at: autoEditPreviewClip.localURL)
            if let coverLocalURL = autoEditPreviewClip.coverLocalURL {
                try? FileManager.default.removeItem(at: coverLocalURL)
            }
        }
        autoEditPreviewClip = nil
    }

    private func downloadAIHighlightCover(clipID: UUID) async throws -> URL {
        let data = try await aiService.downloadHighlightCover(clipID: clipID)
        let destination = try LocalVideoFiles.makeURL(
            prefix: "ai-preview-cover",
            fileExtension: imageFileExtension(for: data)
        )
        try data.write(to: destination, options: .atomic)
        return destination
    }

    private func previewCoverImage(for preview: AutoEditPreviewClip) -> UIImage? {
        guard
            let coverLocalURL = preview.coverLocalURL,
            let data = try? Data(contentsOf: coverLocalURL)
        else {
            return nil
        }
        return UIImage(data: data)
    }

    private func imageFileExtension(for data: Data) -> String {
        let pngSignature: [UInt8] = [0x89, 0x50, 0x4e, 0x47]
        if data.prefix(pngSignature.count).elementsEqual(pngSignature) {
            return "png"
        }
        return "jpg"
    }

    private func fileSizeText(for url: URL) -> String {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let bytes = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    private func notesEditor(_ recording: Recording) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                eyebrow: "Review Notes",
                title: "我的复盘笔记",
                subtitle: "笔记只保存在本机。"
            )
            TextEditor(text: $notes)
                .frame(minHeight: 116)
                .padding(8)
                .scrollContentBackground(.hidden)
                .background(Brand.elevated, in: RoundedRectangle(cornerRadius: 14))
            Button {
                store.updateReviewNotes(
                    recordingID: recording.id,
                    notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            } label: {
                Label("保存本机笔记", systemImage: "square.and.arrow.down")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .tint(Brand.primary)
        }
        .padding(16)
        .background(Brand.panel, in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).stroke(Brand.line) }
    }
}

private enum ReviewSheetDestination: Identifiable {
    case playback(Recording)
    case highlight(Recording, HighlightMoment)

    var id: String {
        switch self {
        case .playback(let recording): "playback-\(recording.id)"
        case .highlight(let recording, let moment): "highlight-\(recording.id)-\(moment.id)"
        }
    }
}

struct RecordingMarkerHighlightMapper {
    static func moments(for recording: Recording) -> [HighlightMoment] {
        guard recording.localURL != nil, recording.duration > 0 else { return [] }
        return (recording.liveMarkers ?? []).enumerated().map { index, marker in
            let duration = min(12, recording.duration)
            let eventTime = min(max(0, TimeInterval(marker.second)), recording.duration)
            let start = min(max(0, eventTime - 4), max(0, recording.duration - duration))
            return HighlightMoment(
                id: stableID(recordingID: recording.id, markerSecond: marker.second, index: index),
                timestamp: start,
                duration: duration,
                title: "\(marker.kind) · 录制标记",
                reason: "录制时由用户手动标记，发布前仍需在 Creator Studio 确认。"
            )
        }
    }

    private static func stableID(recordingID: UUID, markerSecond: Int, index: Int) -> UUID {
        let prefix = String(recordingID.uuidString.lowercased().prefix(24))
        let suffix = String(format: "%08x%04x", UInt32(clamping: markerSecond), index & 0xffff)
        return UUID(uuidString: prefix + suffix) ?? recordingID
    }
}

private struct FutureAIResult: Identifiable {
    let stage: FutureAIStage
    let response: VideoAIStageResponse

    var id: String {
        "\(stage.rawValue)-\(response.jobId?.uuidString ?? "local")"
    }
}

private extension VideoAIStageResponse {
    var jobStatusText: String {
        switch jobStatus {
        case "completed": "已完成"
        case "processing": "处理中"
        case "running": "处理中"
        case "queued": "排队中"
        case "failed": "失败"
        case nil: "已返回"
        default: jobStatus ?? "已返回"
        }
    }
}

private struct CourtFramingDiagram: View {
    let projection: VideoAICourtProjection
    let metadata: VideoAIMetadata?
    let pan: String?
    let tilt: String?
    let isCentered: Bool?
    let suitableForHighlights: Bool?
    let tone: Color

    private var aspectRatio: CGFloat {
        guard
            let metadata,
            metadata.width > 0,
            metadata.height > 0
        else {
            return 16 / 9
        }
        return CGFloat(metadata.width) / CGFloat(metadata.height)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { proxy in
                let videoRect = fittedVideoRect(in: proxy.size)
                let courtRect = CGRect(
                    x: videoRect.minX + projection.x * videoRect.width,
                    y: videoRect.minY + projection.y * videoRect.height,
                    width: projection.width * videoRect.width,
                    height: projection.height * videoRect.height
                )

                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Brand.panel.opacity(0.78))
                    Path { path in
                        path.addRoundedRect(in: videoRect, cornerSize: CGSize(width: 12, height: 12))
                    }
                    .fill(Brand.elevated)
                    Path { path in
                        path.move(to: CGPoint(x: videoRect.midX, y: videoRect.minY + 10))
                        path.addLine(to: CGPoint(x: videoRect.midX, y: videoRect.maxY - 10))
                        path.move(to: CGPoint(x: videoRect.minX + 10, y: videoRect.midY))
                        path.addLine(to: CGPoint(x: videoRect.maxX - 10, y: videoRect.midY))
                    }
                    .stroke(Brand.line.opacity(0.85), style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                    Path { path in
                        path.addRect(courtRect)
                    }
                    .stroke(tone, style: StrokeStyle(lineWidth: 3, lineJoin: .round))
                    Path { path in
                        path.move(to: CGPoint(x: courtRect.midX, y: courtRect.midY))
                        path.addLine(to: CGPoint(x: videoRect.midX, y: videoRect.midY))
                    }
                    .stroke(tone.opacity(0.75), style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
                    ProductStateBadge(text: "AI 球场范围", tone: tone)
                        .position(x: max(videoRect.minX + 60, courtRect.minX + 58), y: max(videoRect.minY + 18, courtRect.minY - 14))
                    Image(systemName: centerIcon)
                        .font(.title3.weight(.black))
                        .foregroundStyle(tone)
                        .position(x: courtRect.midX, y: courtRect.midY)
                }
            }
            .frame(height: 172)

            HStack(spacing: 8) {
                diagramPill("Pan", directionText(pan))
                diagramPill("Tilt", directionText(tilt))
                diagramPill("中心偏移", offsetText)
                diagramPill("高光", suitableForHighlights == true ? "适合" : "谨慎")
            }
        }
    }

    private var centerIcon: String {
        isCentered == true ? "scope" : "arrow.up.left.and.arrow.down.right"
    }

    private var offsetText: String {
        let x = Int((projection.centerOffsetX * 100).rounded())
        let y = Int((projection.centerOffsetY * 100).rounded())
        return "\(x)% / \(y)%"
    }

    private func diagramPill(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2.weight(.black))
                .foregroundStyle(Brand.muted)
            Text(value)
                .font(.caption2.weight(.black))
                .foregroundStyle(Brand.text)
                .lineLimit(1)
                .minimumScaleFactor(0.76)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.panel.opacity(0.7), in: RoundedRectangle(cornerRadius: 9))
    }

    private func fittedVideoRect(in size: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0 else { return .zero }
        let availableRatio = size.width / size.height
        if availableRatio > aspectRatio {
            let width = size.height * aspectRatio
            return CGRect(x: (size.width - width) / 2, y: 0, width: width, height: size.height)
        }
        let height = size.width / aspectRatio
        return CGRect(x: 0, y: (size.height - height) / 2, width: size.width, height: height)
    }
}

private func percentText(_ value: Double?) -> String {
    guard let value else { return "-" }
    return "\(Int((value * 100).rounded()))%"
}

private func decimalText(_ value: Double?) -> String {
    guard let value else { return "-" }
    return String(format: "%.4f", value)
}

private func secondsText(_ value: Double?) -> String {
    guard let value else { return "-" }
    return String(format: "%.1fs", value)
}

private func directionText(_ value: String?) -> String {
    switch value {
    case "left": "左"
    case "right": "右"
    case "up": "上"
    case "down": "下"
    case "hold": "保持"
    case .some(let value): value
    case nil: "-"
    }
}

private func recognitionStatusText(_ status: String?) -> String {
    switch status {
    case "candidate": "候选"
    case "not_detected": "未检测"
    case "requires_model": "需视觉模型"
    case .some(let status): status
    case nil: "-"
    }
}

private enum FutureAIStage: String, CaseIterable, Identifiable {
    case courtDetect
    case framingSuggestion
    case videoAnalyze
    case autoEdit

    var id: String { rawValue }

    var title: String {
        switch self {
        case .courtDetect: "球场识别"
        case .framingSuggestion: "构图建议"
        case .videoAnalyze: "视频理解"
        case .autoEdit: "一键剪辑"
        }
    }

    var subtitle: String {
        switch self {
        case .courtDetect: "识别羽毛球场地范围，判断球场是否完整入画。"
        case .framingSuggestion: "基于球场位置输出居中、pan / tilt 调整建议。"
        case .videoAnalyze: "抽帧识别长回合、杀球、防守反击和精彩片段。"
        case .autoEdit: "自动生成 15 / 30 / 60 秒高光、封面和短视频。"
        }
    }

    var phase: String {
        switch self {
        case .courtDetect, .framingSuggestion: "第 2 阶段"
        case .videoAnalyze: "第 3 阶段"
        case .autoEdit: "第 4 阶段"
        }
    }

    var icon: String {
        switch self {
        case .courtDetect: "sportscourt"
        case .framingSuggestion: "viewfinder"
        case .videoAnalyze: "film.stack"
        case .autoEdit: "wand.and.stars"
        }
    }

    var tone: Color {
        switch self {
        case .courtDetect: Brand.primary
        case .framingSuggestion: Brand.cyan
        case .videoAnalyze: Brand.orange
        case .autoEdit: Brand.primary
        }
    }

    func call(service: AIService, request: VideoAIStageRequest) async throws -> VideoAIStageResponse {
        switch self {
        case .courtDetect:
            try await service.requestCourtDetection(request)
        case .framingSuggestion:
            try await service.requestFramingSuggestion(request)
        case .videoAnalyze:
            try await service.requestVideoAnalysis(request)
        case .autoEdit:
            try await service.requestAutoEdit(request)
        }
    }

    func successMessage(from result: VideoAIStageResponse) -> String {
        let jobSuffix = result.shortJobID.map { "（Job \($0)）" } ?? ""
        switch self {
        case .courtDetect:
            let percent = Int(((result.confidence ?? 0) * 100).rounded())
            let visible = result.isCourtLikelyVisible == true ? "已检测到球场区域" : "未稳定检测到球场区域"
            return "\(visible)，置信度 \(percent)%\(jobSuffix)。\(result.evidence ?? result.limitation ?? "")"
        case .framingSuggestion:
            let first = result.suggestions?.first ?? "已生成构图建议。"
            let centered = result.isCentered == true ? "画面基本居中" : "画面还可调整"
            return "\(centered)：\(first)\(jobSuffix)"
        case .videoAnalyze:
            let labels = (result.generatedTags ?? result.labels)?.prefix(3).joined(separator: "、") ?? "高光候选"
            let best = result.eventCandidates?.first?.title.map { " 首个候选：\($0)。" } ?? ""
            return "\(result.videoSummary ?? result.summary ?? "已完成抽帧分析。")\(best) 标签：\(labels)\(jobSuffix)"
        case .autoEdit:
            let title = result.clip?.title ?? result.title ?? "本地高光"
            let exists = result.exported?.exists == true ? "已导出" : "导出结果待检查"
            let render = result.render?.titleBurnedIn == true ? "已自动添加标题和赛事滤镜。" : ""
            return "\(exists)：\(title)\(jobSuffix)。\(render)\(result.limitation ?? "")"
        }
    }
}

// MARK: - 剪映式剪辑器（本机 AVFoundation，打开视频→帧轴→裁剪→导出）

struct VideoEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @Environment(\.aiService) private var aiService
    let recording: Recording

    @State private var player: AVPlayer?
    @State private var duration: Double = 0
    @State private var thumbnails: [UIImage] = []
    @State private var startFrac: Double = 0
    @State private var endFrac: Double = 1
    @State private var isExporting = false
    @State private var aiBusy = false
    @State private var message: String?
    @State private var tool: EditorTool = .trim
    @State private var speed: Double = 1
    @State private var volume: Double = 1
    @State private var titleText = ""
    @State private var filter: VideoFilter = .none
    @State private var overlayImage: UIImage?
    @State private var overlayCorner: PiPCorner = .topRight
    @State private var pipPicker: PhotosPickerItem?

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 16) {
                    Group {
                        if let player {
                            VideoPlayer(player: player).background(.black)
                        } else {
                            RoundedRectangle(cornerRadius: 18).fill(.white.opacity(0.06))
                                .overlay { ProgressView().tint(.white) }
                        }
                    }
                    .frame(height: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(alignment: overlayCorner.alignment) {
                        if let overlayImage {
                            Image(uiImage: overlayImage).resizable().scaledToFit()
                                .frame(width: 88)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .padding(14)
                        }
                    }

                    Spacer(minLength: 0)

                    HStack {
                        Label("\(timeStr(startFrac * duration)) – \(timeStr(endFrac * duration))", systemImage: "scissors")
                            .font(.caption.monospacedDigit().weight(.bold)).foregroundStyle(.white)
                        Spacer()
                        Text("选段 \(timeStr((endFrac - startFrac) * duration / speed))" + (speed != 1 ? " · \(speedLabel)" : ""))
                            .font(.caption.monospacedDigit().weight(.bold)).foregroundStyle(Brand.teal)
                    }

                    filmstrip
                    toolPanel
                    Spacer(minLength: 0)
                    toolTabBar

                    Button { Task { await export() } } label: {
                        HStack(spacing: 8) {
                            if isExporting { ProgressView().tint(.white) }
                            Text(isExporting ? "导出中…" : "导出到资料库")
                        }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(KwilsPrimaryButtonStyle())
                    .disabled(isExporting || aiBusy || duration <= 0)

                    if let message {
                        Text(message).font(.caption).foregroundStyle(.white.opacity(0.85))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(16)
            }
            .navigationTitle("剪辑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
            .preferredColorScheme(.dark)
            .task { await load() }
            .onChange(of: filter) { _, _ in applyLivePreview() }
            .onChange(of: pipPicker) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                        overlayImage = img
                    }
                }
            }
            .onDisappear { player?.pause() }
        }
    }

    private var filmstrip: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .leading) {
                HStack(spacing: 0) {
                    if thumbnails.isEmpty {
                        Rectangle().fill(.white.opacity(0.08))
                    } else {
                        ForEach(Array(thumbnails.enumerated()), id: \.offset) { _, img in
                            Image(uiImage: img).resizable().scaledToFill()
                                .frame(width: w / CGFloat(thumbnails.count), height: 66).clipped()
                        }
                    }
                }
                .frame(width: w, height: 66)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                Rectangle().fill(.black.opacity(0.55)).frame(width: max(0, startFrac * w), height: 66)
                Rectangle().fill(.black.opacity(0.55)).frame(width: max(0, (1 - endFrac) * w), height: 66)
                    .offset(x: endFrac * w)

                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Brand.teal, lineWidth: 2)
                    .frame(width: max(0, (endFrac - startFrac) * w), height: 66)
                    .offset(x: startFrac * w)

                handle.offset(x: startFrac * w - 7)
                    .gesture(DragGesture().onChanged { v in
                        startFrac = min(max(v.location.x / w, 0), endFrac - 0.02)
                    })
                handle.offset(x: endFrac * w - 7)
                    .gesture(DragGesture().onChanged { v in
                        endFrac = max(min(v.location.x / w, 1), startFrac + 0.02)
                    })
            }
        }
        .frame(height: 66)
    }

    private var handle: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(Brand.teal).frame(width: 14, height: 66)
            .overlay { Image(systemName: "line.3.vertical").font(.caption2.weight(.bold)).foregroundStyle(.black) }
    }

    private func timeStr(_ s: Double) -> String {
        let t = Int(max(0, s).rounded()); return String(format: "%d:%02d", t / 60, t % 60)
    }

    private func previewSelection() {
        guard let player, duration > 0 else { return }
        player.seek(to: CMTime(seconds: startFrac * duration, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero)
        player.play()
    }

    private func applyLivePreview() {
        guard let item = player?.currentItem else { return }
        item.videoComposition = filter == .none ? nil : filterComposition(for: item.asset)
    }

    private func filterComposition(for asset: AVAsset) -> AVVideoComposition? {
        guard filter != .none else { return nil }
        let f = filter
        return AVVideoComposition(asset: asset, applyingCIFiltersWithHandler: { request in
            let src = request.sourceImage.clampedToExtent()
            let out = f.apply(src).cropped(to: request.sourceImage.extent)
            request.finish(with: out, context: nil)
        })
    }

    private func load() async {
        guard let url = recording.localURL else { message = "本地文件不可用，无法剪辑"; return }
        let asset = AVURLAsset(url: url)
        let dur = (try? await asset.load(.duration).seconds) ?? 0
        duration = dur.isFinite ? dur : 0
        player = AVPlayer(url: url)
        await loadThumbnails(asset: asset)
    }

    private func loadThumbnails(asset: AVURLAsset) async {
        guard duration > 0 else { return }
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 240, height: 240)
        var imgs: [UIImage] = []
        let count = 10
        for i in 0..<count {
            let t = CMTime(seconds: duration * Double(i) / Double(max(1, count - 1)), preferredTimescale: 600)
            if let cg = try? await gen.image(at: t).image { imgs.append(UIImage(cgImage: cg)) }
        }
        thumbnails = imgs
    }

    private var speedLabel: String { speed == 1 ? "原速" : (speed < 1 ? "慢动作 \(speed)x" : "\(Int(speed))x") }

    // MARK: Tools

    private var toolTabBar: some View {
        HStack(spacing: 6) {
            ForEach(EditorTool.allCases) { t in
                let active = tool == t
                Button { tool = t } label: {
                    VStack(spacing: 4) {
                        Image(systemName: t.icon).font(.system(size: 16, weight: .bold))
                        Text(t.label).font(.system(size: 10, weight: .bold))
                    }
                    .foregroundStyle(active ? Brand.teal : .white.opacity(0.6))
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .background { if active { RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.10)) } }
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private var toolPanel: some View {
        Group {
            switch tool {
            case .trim:
                HStack {
                    Text("拖动两端裁剪选段").font(.caption).foregroundStyle(.white.opacity(0.7))
                    Spacer()
                    Button { previewSelection() } label: { Label("预览", systemImage: "play.fill").font(.caption.weight(.bold)) }
                        .buttonStyle(.plain).foregroundStyle(Brand.teal)
                }
            case .filter:
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(VideoFilter.allCases) { f in
                            let active = filter == f
                            Button { filter = f } label: {
                                Text(f.label).font(.caption.weight(.bold))
                                    .foregroundStyle(active ? .black : .white)
                                    .padding(.horizontal, 14).padding(.vertical, 9)
                                    .background(active ? Brand.teal : Color.white.opacity(0.10), in: Capsule())
                            }.buttonStyle(.plain)
                        }
                    }
                }
            case .pip:
                HStack(spacing: 10) {
                    PhotosPicker(selection: $pipPicker, matching: .images) {
                        Label(overlayImage == nil ? "选择图片" : "更换", systemImage: "photo")
                            .font(.caption.weight(.bold)).foregroundStyle(.black)
                            .padding(.horizontal, 12).padding(.vertical, 8).background(Brand.teal, in: Capsule())
                    }.buttonStyle(.plain)
                    if overlayImage != nil {
                        ForEach(PiPCorner.allCases) { c in
                            Button { overlayCorner = c } label: {
                                Image(systemName: c.icon).font(.caption.weight(.bold))
                                    .foregroundStyle(overlayCorner == c ? .black : .white)
                                    .frame(width: 30, height: 30)
                                    .background(overlayCorner == c ? Brand.teal : Color.white.opacity(0.12), in: Circle())
                            }.buttonStyle(.plain)
                        }
                        Button { overlayImage = nil } label: {
                            Image(systemName: "trash").font(.caption.weight(.bold)).foregroundStyle(.white)
                        }.buttonStyle(.plain)
                    } else {
                        Text("叠加 logo / 对比图").font(.caption2).foregroundStyle(.white.opacity(0.6))
                    }
                    Spacer()
                }
            case .speed:
                HStack(spacing: 8) {
                    ForEach([0.25, 0.5, 1.0, 2.0], id: \.self) { s in
                        let active = speed == s
                        Button { speed = s } label: {
                            Text(s == 1.0 ? "原速" : (s < 1 ? "慢\(s)x" : "\(Int(s))x"))
                                .font(.caption.weight(.bold)).foregroundStyle(active ? .black : .white)
                                .frame(maxWidth: .infinity).padding(.vertical, 9)
                                .background(active ? Brand.teal : Color.white.opacity(0.10), in: Capsule())
                        }.buttonStyle(.plain)
                    }
                }
            case .text:
                HStack(spacing: 8) {
                    Image(systemName: "textformat").foregroundStyle(.white.opacity(0.6))
                    TextField("", text: $titleText, prompt: Text("输入标题/比分，如 21-18").foregroundStyle(.white.opacity(0.4)))
                        .foregroundStyle(.white).tint(Brand.teal)
                }
            case .audio:
                HStack(spacing: 10) {
                    Image(systemName: volume == 0 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .foregroundStyle(volume == 0 ? .white.opacity(0.6) : Brand.teal)
                    Slider(value: $volume, in: 0...1).tint(Brand.teal)
                    Text("\(Int(volume * 100))%")
                        .font(.caption.monospacedDigit().weight(.bold)).foregroundStyle(.white).frame(width: 42, alignment: .trailing)
                    Button { volume = volume == 0 ? 1 : 0 } label: {
                        Text(volume == 0 ? "原声" : "静音").font(.caption2.weight(.bold)).foregroundStyle(.black)
                            .padding(.horizontal, 10).padding(.vertical, 6).background(Brand.teal, in: Capsule())
                    }.buttonStyle(.plain)
                }
            case .ai:
                VStack(alignment: .leading, spacing: 8) {
                    Button { Task { await generateAIHighlight() } } label: {
                        HStack(spacing: 8) {
                            if aiBusy { ProgressView().tint(.white) } else { Image(systemName: "wand.and.stars") }
                            Text(aiBusy ? "生成中…" : "生成 AI 高光")
                        }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(KwilsPrimaryButtonStyle()).disabled(aiBusy)
                    Text("AI 在云端自动剪出精彩片段，存入资料库。").font(.caption2).foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func generateAIHighlight() async {
        guard var rec = store.recording(id: recording.id) else { return }
        aiBusy = true
        defer { aiBusy = false }
        guard store.isAuthenticated else {
            store.requestAuthentication("登录后即可生成 AI 高光（视频会先上传到云端）。"); return
        }
        if rec.remoteID == nil {
            message = "正在上传录像到云端…"
            await store.syncPendingRecordings()
            if let r = store.recording(id: recording.id) { rec = r }
        }
        guard let videoId = rec.remoteID else {
            message = store.notice ?? "录像未能上传到云端，请确认已登录并联网后重试。"; return
        }

        // First try with the known id.
        if await runAutoEdit(videoId: videoId, rec: rec) { return }

        // The id may be stale (e.g. synced to a previous server). Re-upload fresh and retry once.
        message = "云端找不到这条录像，正在重新上传…"
        if let newID = await store.forceReupload(recordingID: rec.id) {
            _ = await runAutoEdit(videoId: newID, rec: rec)
        } else {
            message = store.notice ?? "重新上传失败，请检查网络后重试。"
        }
    }

    /// Runs cloud auto-edit and saves the highlight locally. Returns true on success.
    private func runAutoEdit(videoId: UUID, rec: Recording) async -> Bool {
        do {
            let req = VideoAIStageRequest(videoId: videoId, localRecordingId: rec.id, targetDurationSeconds: 15,
                                          title: "\(rec.title) AI 高光", filterStyle: "match")
            let result = try await aiService.requestAutoEdit(req)
            guard let clipID = result.clip?.id else { message = "AI 已返回，但缺少可下载片段。"; return false }
            let data = try await aiService.downloadHighlightClip(clipID: clipID)
            let out = try LocalVideoFiles.makeURL(prefix: "ai-highlight", fileExtension: "mp4")
            try data.write(to: out, options: .atomic)
            let dur = result.durationSeconds ?? result.clip?.durationSeconds ?? rec.duration
            _ = store.addRecording(url: out, source: .importVideo, duration: dur, courtName: rec.courtName,
                                   title: result.clip?.title ?? "\(rec.title) AI 高光",
                                   tags: ["AI高光", "自动剪辑", "羽毛球"], isHighlight: true,
                                   sourceHighlightClipID: clipID, aiStatus: "AI 高光 · 已导出",
                                   reviewNotes: "由《\(rec.title)》自动剪辑生成。")
            await store.syncPendingRecordings()
            message = "AI 高光已生成并保存到资料库。"
            return true
        } catch {
            message = (error as? LocalizedError)?.errorDescription ?? "AI 高光生成失败，请稍后重试。"
            return false
        }
    }

    private func overlayVideoComposition(for asset: AVAsset, text: String, image: UIImage?, corner: PiPCorner) -> AVMutableVideoComposition? {
        let vc = AVMutableVideoComposition(propertiesOf: asset)
        let size = vc.renderSize
        guard size.width > 0, size.height > 0 else { return nil }
        let parent = CALayer(); parent.frame = CGRect(origin: .zero, size: size)
        let videoLayer = CALayer(); videoLayer.frame = parent.frame
        parent.addSublayer(videoLayer)

        if let cg = image?.cgImage {
            let w = size.width * 0.28
            let h = w * (CGFloat(cg.height) / CGFloat(max(cg.width, 1)))
            let margin = size.width * 0.04
            let x = corner.isLeft ? margin : size.width - w - margin
            let y = corner.isTop ? size.height - h - margin : margin   // Core Animation origin is bottom-left
            let layer = CALayer()
            layer.contents = cg
            layer.frame = CGRect(x: x, y: y, width: w, height: h)
            layer.contentsGravity = .resizeAspect
            layer.cornerRadius = 8
            layer.masksToBounds = true
            parent.addSublayer(layer)
        }

        if !text.isEmpty {
            let textLayer = CATextLayer()
            textLayer.string = text
            textLayer.alignmentMode = .center
            textLayer.foregroundColor = UIColor.white.cgColor
            textLayer.font = UIFont.systemFont(ofSize: 1, weight: .heavy)
            textLayer.fontSize = max(20, size.height * 0.06)
            textLayer.shadowColor = UIColor.black.cgColor
            textLayer.shadowOpacity = 0.7
            textLayer.shadowRadius = 6
            textLayer.contentsScale = 3
            textLayer.frame = CGRect(x: 0, y: size.height * 0.06, width: size.width, height: max(44, size.height * 0.12))
            parent.addSublayer(textLayer)
        }

        vc.animationTool = AVVideoCompositionCoreAnimationTool(postProcessingAsVideoLayer: videoLayer, in: parent)
        return vc
    }

    private func runExport(asset: AVAsset, videoComposition: AVVideoComposition?, audioMix: AVAudioMix? = nil) async -> URL? {
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality),
              let out = try? LocalVideoFiles.makeURL(prefix: "edit", fileExtension: "mp4") else { return nil }
        session.outputURL = out
        session.outputFileType = .mp4
        session.videoComposition = videoComposition
        session.audioMix = audioMix
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously { cont.resume() }
        }
        return session.status == .completed ? out : nil
    }

    private func export() async {
        guard let url = recording.localURL, duration > 0 else { return }
        isExporting = true
        defer { isExporting = false }
        let asset = AVURLAsset(url: url)
        do {
            guard let srcV = try await asset.loadTracks(withMediaType: .video).first else { message = "未找到视频轨"; return }
            let comp = AVMutableComposition()
            guard let compV = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
                message = "无法创建合成轨"; return
            }
            let range = CMTimeRange(
                start: CMTime(seconds: startFrac * duration, preferredTimescale: 600),
                end: CMTime(seconds: endFrac * duration, preferredTimescale: 600)
            )
            try compV.insertTimeRange(range, of: srcV, at: .zero)
            compV.preferredTransform = try await srcV.load(.preferredTransform)

            var audioMix: AVAudioMix?
            if let srcA = try await asset.loadTracks(withMediaType: .audio).first,
               let compA = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                try? compA.insertTimeRange(range, of: srcA, at: .zero)
                let params = AVMutableAudioMixInputParameters(track: compA)
                params.setVolume(Float(volume), at: .zero)
                let mix = AVMutableAudioMix()
                mix.inputParameters = [params]
                audioMix = mix
            }
            if speed != 1 {
                let d = comp.duration
                comp.scaleTimeRange(CMTimeRange(start: .zero, duration: d),
                                    toDuration: CMTime(seconds: d.seconds / speed, preferredTimescale: 600))
            }

            // Pass 1: trim / speed / volume (+ color filter when chosen)
            guard let passA = await runExport(asset: comp, videoComposition: filterComposition(for: comp), audioMix: audioMix) else {
                message = "导出失败，请重试。"; return
            }
            var finalURL = passA

            // Pass 2: burn-in title text when provided
            let title = titleText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty || overlayImage != nil {
                let assetA = AVURLAsset(url: passA)
                if let vc = overlayVideoComposition(for: assetA, text: title, image: overlayImage, corner: overlayCorner),
                   let passB = await runExport(asset: assetA, videoComposition: vc) {
                    finalURL = passB
                    try? FileManager.default.removeItem(at: passA)
                }
            }

            let sel = (endFrac - startFrac) * duration / speed
            _ = store.addRecording(
                url: finalURL, source: .importVideo, duration: sel, courtName: recording.courtName,
                title: "\(recording.title) · 剪辑", reviewNotes: "由《\(recording.title)》剪辑生成。"
            )
            await store.syncPendingRecordings()
            message = "已导出并保存到资料库（\(timeStr(sel))）。"
        } catch {
            message = (error as? LocalizedError)?.errorDescription ?? "导出失败，请重试。"
        }
    }
}

private enum EditorTool: String, CaseIterable, Identifiable {
    case trim, filter, pip, speed, text, audio, ai
    var id: String { rawValue }
    var label: String {
        switch self {
        case .trim: "裁剪"; case .filter: "滤镜"; case .pip: "画中画"; case .speed: "变速"
        case .text: "文字"; case .audio: "音频"; case .ai: "AI高光"
        }
    }
    var icon: String {
        switch self {
        case .trim: "scissors"; case .filter: "camera.filters"; case .pip: "photo.on.rectangle"; case .speed: "speedometer"
        case .text: "textformat"; case .audio: "speaker.wave.2"; case .ai: "wand.and.stars"
        }
    }
}

private enum PiPCorner: String, CaseIterable, Identifiable {
    case topLeft, topRight, bottomLeft, bottomRight
    var id: String { rawValue }
    var isLeft: Bool { self == .topLeft || self == .bottomLeft }
    var isTop: Bool { self == .topLeft || self == .topRight }
    var alignment: Alignment {
        switch self { case .topLeft: .topLeading; case .topRight: .topTrailing; case .bottomLeft: .bottomLeading; case .bottomRight: .bottomTrailing }
    }
    var icon: String {
        switch self { case .topLeft: "arrow.up.left"; case .topRight: "arrow.up.right"; case .bottomLeft: "arrow.down.left"; case .bottomRight: "arrow.down.right" }
    }
}

private enum VideoFilter: String, CaseIterable, Identifiable {
    case none, vivid, cool, warm, noir, dramatic
    var id: String { rawValue }
    var label: String {
        switch self { case .none: "原片"; case .vivid: "鲜明"; case .cool: "冷调"; case .warm: "暖调"; case .noir: "黑金"; case .dramatic: "高对比" }
    }
    func apply(_ image: CIImage) -> CIImage {
        switch self {
        case .none:
            return image
        case .vivid:
            return image.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.35, kCIInputContrastKey: 1.08])
        case .cool:
            return image.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 5500, y: 0), "inputTargetNeutral": CIVector(x: 7400, y: 0)])
        case .warm:
            return image.applyingFilter("CITemperatureAndTint", parameters: ["inputNeutral": CIVector(x: 6500, y: 0), "inputTargetNeutral": CIVector(x: 4700, y: 0)])
        case .noir:
            return image.applyingFilter("CIPhotoEffectNoir")
        case .dramatic:
            return image
                .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.25, kCIInputSaturationKey: 1.12])
                .applyingFilter("CIVignette", parameters: ["inputIntensity": 0.6, "inputRadius": 1.7])
        }
    }
}

// MARK: - Video detail tabs

enum VideoDetailTab: String, CaseIterable, Identifiable {
    case multicam, timeline, segments, data
    var id: String { rawValue }
    var label: String {
        switch self {
        case .multicam: "多机位"
        case .timeline: "时间轴"
        case .segments: "精彩片段"
        case .data: "数据"
        }
    }
}

/// Multi-camera angle selector (Cam 01 本机 + Auto; 02/03 为多机位产品结构).
private struct MultiCamBar: View {
    @State private var selected = 0
    private let cams = ["Cam 01", "Cam 02", "Cam 03", "Auto"]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("机位切换").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(cams.enumerated()), id: \.offset) { idx, name in
                        let active = selected == idx
                        Button { selected = idx } label: {
                            VStack(spacing: 6) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(active ? AnyShapeStyle(Brand.brandGradient) : AnyShapeStyle(Brand.surfaceAlt))
                                        .frame(width: 96, height: 60)
                                    Image(systemName: name == "Auto" ? "wand.and.stars" : "video.fill")
                                        .font(.headline).foregroundStyle(active ? .white : Brand.textSecondary)
                                }
                                Text(name).font(.caption2.weight(.bold)).foregroundStyle(active ? Brand.primary : Brand.textSecondary)
                            }
                        }.buttonStyle(BentoPress())
                    }
                }
            }
            Text(selected == 0 ? "当前为本机主机位 · 其他机位需连接设备" : "切换到 \(cams[selected]) 视角")
                .font(.caption2).foregroundStyle(Brand.textTertiary)
        }
        .padding(16)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).stroke(Brand.hairline) }
    }
}

/// Timeline with rally / highlight / AI / user-mark markers.
private struct ReplayTimeline: View {
    let recording: Recording

    private struct Mark: Identifiable { let id = UUID(); let pos: Double; let kind: Kind
        enum Kind { case rally, highlight, ai, user
            var color: Color { switch self { case .rally: Brand.textTertiary; case .highlight: Brand.sport; case .ai: Brand.primary; case .user: Brand.lime } }
            var label: String { switch self { case .rally: "回合"; case .highlight: "精彩"; case .ai: "AI 推荐"; case .user: "我的标记" } }
        }
    }

    private var marks: [Mark] {
        // Derived positions across the clip (demo distribution for the timeline structure).
        [.init(pos: 0.08, kind: .rally), .init(pos: 0.22, kind: .highlight), .init(pos: 0.35, kind: .rally),
         .init(pos: 0.48, kind: .ai), .init(pos: 0.6, kind: .highlight), .init(pos: 0.72, kind: .user),
         .init(pos: 0.85, kind: .rally), .init(pos: 0.93, kind: .ai)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("比赛时间轴").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Brand.surfaceAlt).frame(height: 8)
                    Capsule().fill(Brand.brandGradient).frame(width: w * 0.34, height: 8)
                    ForEach(marks) { m in
                        Circle().fill(m.kind.color).frame(width: 11, height: 11)
                            .overlay { Circle().stroke(.white, lineWidth: 2) }
                            .position(x: w * m.pos, y: 4)
                    }
                }
            }
            .frame(height: 14)
            HStack(spacing: 14) {
                legend(Brand.textTertiary, "回合")
                legend(Brand.sport, "精彩")
                legend(Brand.primary, "AI 推荐")
                legend(Brand.lime, "我的标记")
            }
        }
        .padding(16)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).stroke(Brand.hairline) }
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.caption2).foregroundStyle(Brand.textSecondary)
        }
    }
}
