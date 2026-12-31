import AVFoundation
import AVKit
import CryptoKit
import ImageIO
import Observation
import PhotosUI
import SwiftUI
import UIKit

struct ReferenceCommunityPublishFlow: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @Environment(MediaStore.self) private var media
    /// Creator Studio 由组合根（AppShell）弹出；社区只发请求、只消费 `CommunityMediaReference`。
    @Environment(\.openCommunityCreator) private var openCommunityCreator

    let onPublished: (Post) -> Void
    let initialDraft: CommunityComposerDraftForm?
    let initialPrefill: CommunityHighlightPrefill?
    private let analysisReader: any SessionAnalysisReading

    init(
        initialDraft: CommunityComposerDraftForm? = nil,
        initialPrefill: CommunityHighlightPrefill? = nil,
        analysisReader: any SessionAnalysisReading = LocalSessionAnalysisReader(),
        onPublished: @escaping (Post) -> Void
    ) {
        self.initialDraft = initialDraft
        self.initialPrefill = initialPrefill
        self.analysisReader = analysisReader
        self.onPublished = onPublished
    }

    private enum Step: Int, CaseIterable {
        case type
        case edit
        case title
        case tags
        case location
        case publish

        var label: String {
            switch self {
            case .type: "类型"
            case .edit: "编辑"
            case .title: "标题"
            case .tags: "标签"
            case .location: "地点"
            case .publish: "发布"
            }
        }
    }

    @State private var step: Step = .type
    @State private var selectedType: CommunityContentType = .video
    @State private var bodyText = ""
    @State private var title = ""
    @State private var tagsText = ""
    @State private var location = ""
    @State private var visibility: PostVisibility = .public
    @State private var mediaReference: CommunityMediaReference?
    @State private var pickedVideo: ImportedMovie?
    @State private var pickedImages: [UIImage] = []
    @State private var pickedImagePaths: [String] = []
    @State private var uploadedImageMedia: [PostMedia] = []
    @State private var videoItem: PhotosPickerItem?
    @State private var imageItems: [PhotosPickerItem] = []
    @State private var composer = CommunityPostComposerController()
    @State private var hasHydratedInitialDraft = false
    @State private var resolvedPrefill: CommunityHighlightPrefill?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                stepHeader
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        publishStateCard
                        prefillQuickConfirmBanner
                        currentStep
                    }
                    .padding(18)
                }
            }
            .accessibilityIdentifier("kwils.community.composer")
            .background(ReferenceDesign.canvas)
            .navigationTitle("发布内容")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        persistDraft()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if step == .publish {
                        Button(composer.isBusy ? "处理中" : "开始发布") { startPublish() }
                            .disabled(!canPublish || composer.isBusy)
                            .accessibilityIdentifier("kwils.community.composer.publish")
                    } else {
                        Button("下一步") { advance() }
                            .disabled(!canAdvance || composer.isBusy)
                            .accessibilityIdentifier("kwils.community.composer.next")
                    }
                }
            }
        }
        .task {
            guard !hasHydratedInitialDraft else { return }
            hasHydratedInitialDraft = true
            if let initialPrefill {
                resolvedPrefill = initialPrefill
            }
            if let draft = initialDraft ?? composer.restoreDraft() {
                applyFormState(draft)
                if resolvedPrefill == nil, let reference = draft.mediaReference {
                    await refreshPrefill(for: reference, applyToEmptyFields: true)
                }
            }
        }
        .onDisappear {
            if composer.state != .completed {
                persistDraft()
            }
        }
        .onChange(of: videoItem) { _, item in
            guard let item else { return }
            Task {
                pickedVideo = try? await item.loadTransferable(type: ImportedMovie.self)
            }
        }
        .onChange(of: imageItems) { _, items in
            guard !items.isEmpty else {
                pickedImages = []
                pickedImagePaths = []
                uploadedImageMedia = []
                return
            }
            Task {
                var images: [UIImage] = []
                var paths: [String] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let image = UIImage(data: data),
                       let jpeg = image.jpegData(compressionQuality: 0.9),
                       let url = try? LocalVideoFiles.makeURL(prefix: "community-image", fileExtension: "jpg"),
                       (try? jpeg.write(to: url, options: .atomic)) != nil {
                        images.append(image)
                        paths.append(url.path)
                    }
                }
                pickedImages = images
                pickedImagePaths = paths
                uploadedImageMedia = []
            }
        }
    }

    private var publishStateCard: some View {
        Group {
            switch composer.state {
            case .uploading, .queuedUpload, .processing, .publishing, .failed:
                VStack(alignment: .leading, spacing: 8) {
                    Text(statusTitle)
                        .font(.system(size: 15, weight: .bold))
                    Text(statusMessage)
                        .font(.system(size: 13))
                        .foregroundStyle(composer.state == .failed ? .red : ReferenceDesign.secondary)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(ReferenceDesign.line, lineWidth: 1)
                }
                .accessibilityIdentifier("kwils.community.composer.state")
            default:
                EmptyView()
            }
        }
    }

    private var statusTitle: String {
        switch composer.state {
        case .uploading: return "正在上传素材"
        case .queuedUpload: return "等待网络继续上传"
        case .processing: return "素材已就绪，正在准备发布"
        case .publishing: return "正在创建帖子"
        case .failed: return "发布失败"
        default: return ""
        }
    }

    private var statusMessage: String {
        if let error = composer.errorMessage, !error.isEmpty {
            return error
        }
        switch composer.state {
        case .uploading:
            return "上传和帖子创建在后台任务中进行，不会伪装为已发布。"
        case .queuedUpload:
            return "草稿与本地素材已保留，联网后再次开始发布即可续传。"
        case .processing:
            return "媒体上传已完成，正在等待帖子写入。"
        case .publishing:
            return "正在向真实 Community 写入内容。"
        case .failed:
            return "发布失败。"
        default:
            return ""
        }
    }

    private var stepHeader: some View {
        HStack(spacing: 8) {
            ForEach(Step.allCases, id: \.self) { item in
                HStack(spacing: 6) {
                    Text("\(item.rawValue + 1)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(step.rawValue >= item.rawValue ? .white : ReferenceDesign.secondary)
                        .frame(width: 22, height: 22)
                        .background(step.rawValue >= item.rawValue ? ReferenceDesign.ink : .white, in: Circle())
                    Text(item.label)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(step == item ? ReferenceDesign.ink : ReferenceDesign.tertiary)
                }
                if item != .publish {
                    Rectangle()
                        .fill(ReferenceDesign.line)
                        .frame(height: 1)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var currentStep: some View {
        switch step {
        case .type:
            typeStep
        case .edit:
            editStep
        case .title:
            titleStep
        case .tags:
            tagsStep
        case .location:
            locationStep
        case .publish:
            publishStep
        }
    }

    private var typeStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("选择内容类型")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(ReferenceDesign.ink)
            ForEach([
                CommunityContentType.video,
                .images,
                .training,
                .equipmentReview,
                .highlight
            ], id: \.self) { type in
                Button {
                    selectedType = type
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(type.label)
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(ReferenceDesign.ink)
                            Text(typeDescription(type))
                                .font(.system(size: 12))
                                .foregroundStyle(ReferenceDesign.secondary)
                        }
                        Spacer()
                        Image(systemName: selectedType == type ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(selectedType == type ? ReferenceDesign.limeDark : ReferenceDesign.tertiary)
                    }
                    .padding(16)
                    .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(selectedType == type ? ReferenceDesign.ink : ReferenceDesign.line, lineWidth: 1)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var editStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("编辑内容")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(ReferenceDesign.ink)
            TextEditor(text: $bodyText)
                .font(.system(size: 15))
                .frame(minHeight: 180)
                .padding(10)
                .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(ReferenceDesign.line, lineWidth: 1)
                }
                .accessibilityIdentifier("kwils.community.composer.body")

            if selectedType == .video || selectedType == .highlight {
                PhotosPicker(selection: $videoItem, matching: .videos) {
                    pickerRow(
                        title: pickedVideo == nil ? "选择视频" : "已选择视频",
                        subtitle: pickedVideo?.url.lastPathComponent ?? "发布前必须先完成共享媒体上传"
                    )
                }
                if pickedVideo != nil && mediaReference?.playbackAssetID == nil {
                    Button("进入 Creator Studio 编辑") {
                        Task { await openImportedVideoInCreatorStudio() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ReferenceDesign.ink)
                    Text("原始导入视频不会直接进入 Feed；Creator Studio 会先生成可播放派生版本。")
                        .font(.caption)
                        .foregroundStyle(ReferenceDesign.secondary)
                }
            }

            if selectedType == .images {
                PhotosPicker(selection: $imageItems, maxSelectionCount: 6, matching: .images) {
                    pickerRow(
                        title: pickedImages.isEmpty ? "选择图片" : "已选择 \(pickedImages.count) 张图片",
                        subtitle: "最多 6 张；后台上传全部完成后才会创建帖子"
                    )
                }
                if !pickedImages.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(Array(pickedImages.enumerated()), id: \.offset) { image in
                                Image(uiImage: image.element)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 110, height: 140)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                        }
                    }
                }
            }
        }
    }

    private var titleStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("写一个能被快速扫到的标题")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(ReferenceDesign.ink)
            TextField("例如：双打接杀终于稳住了", text: $title)
                .font(.system(size: 16, weight: .semibold))
                .padding(16)
                .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(ReferenceDesign.line, lineWidth: 1)
                }
                .accessibilityIdentifier("kwils.community.composer.title")
        }
    }

    private var tagsStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("标签")
                .font(.title3.weight(.bold))
                .foregroundStyle(ReferenceDesign.ink)
            TextField("用空格分隔，例如 接杀 双打 训练", text: $tagsText)
                .font(.body)
                .padding(16)
                .background(ReferenceDesign.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(ReferenceDesign.line, lineWidth: 1)
                }
                .accessibilityIdentifier("kwils.community.composer.tags")

            prefillTagSuggestionsSection
        }
    }

    private var locationStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("地点")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(ReferenceDesign.ink)
            TextField("例如：青岛羽羽中心 3号场", text: $location)
                .font(.system(size: 15))
                .padding(16)
                .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(ReferenceDesign.line, lineWidth: 1)
                }
                .accessibilityIdentifier("kwils.community.composer.location")
        }
    }

    private var publishStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("确认发布")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(ReferenceDesign.ink)
            summaryCard("类型", selectedType.label)
            summaryCard("标题", title)
            summaryCard("标签", parsedTags.isEmpty ? "未填写" : parsedTags.map { "#\($0)" }.joined(separator: " "))
            summaryCard("地点", location.isEmpty ? "未填写" : location)
            Picker("可见范围", selection: $visibility) {
                Text("公开").tag(PostVisibility.public)
                Text("仅链接可见").tag(PostVisibility.unlisted)
                Text("仅自己").tag(PostVisibility.private)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("kwils.community.composer.visibility")
            summaryCard("内容", bodyText.isEmpty ? "未填写" : bodyText)
            if selectedType == .images {
                Text("\(pickedImages.count) 张图片会在后台依次上传；任一张失败都会保留草稿，帖子不会提前公开。")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ReferenceDesign.secondary)
            }
        }
    }

    private func pickerRow(title: String, subtitle: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(ReferenceDesign.ink)
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(ReferenceDesign.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Image(systemName: "arrow.up.circle.fill")
                .font(.system(size: 22))
                .foregroundStyle(ReferenceDesign.limeDark)
        }
        .padding(16)
        .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(ReferenceDesign.line, lineWidth: 1)
        }
    }

    @MainActor
    private func openImportedVideoInCreatorStudio() async {
        guard let pickedVideo else { return }
        let asset = AVURLAsset(url: pickedVideo.url)
        let loadedDuration = (try? await asset.load(.duration).seconds) ?? 0
        let recording = Recording(
            id: UUID(),
            title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? pickedVideo.url.deletingPathExtension().lastPathComponent : title,
            courtName: location.isEmpty ? "本地导入" : location,
            duration: max(0.1, loadedDuration),
            createdAt: .now,
            tags: parsedTags,
            source: .importVideo,
            captureMode: selectedType == .highlight ? .highlight : .record,
            localURLString: pickedVideo.url.path,
            isHighlight: selectedType == .highlight,
            aiStatus: "待编辑",
            scoreline: "待补充",
            reviewNotes: "",
            syncState: .pending,
            syncOwner: .mediaPipeline
        )
        let ingestedAsset = media.ingest(recording: recording)
        let request = CommunityCreatorRequest(
            sourceAssetID: ingestedAsset.id,
            sourceSessionID: ingestedAsset.sessionID,
            sourceHighlightID: nil,
            requestedType: selectedType == .highlight ? .highlight : .video
        )
        openCommunityCreator(request) { result in
            // .cancelled：保留当前草稿与已选视频，不做任何改动。
            if case .rendered(let reference) = result {
                mediaReference = reference
                Task { await refreshPrefill(for: reference, applyToEmptyFields: true) }
            }
        }
    }

    @ViewBuilder
    private var prefillQuickConfirmBanner: some View {
        if step != .publish, isReadyForDirectPublish {
            VStack(alignment: .leading, spacing: 12) {
                Label(
                    resolvedPrefill?.matchStatus.hasScore == true
                        ? "已从本场记录预填比分与标签"
                        : "素材与内容已就绪",
                    systemImage: "sparkles"
                )
                .font(.subheadline.weight(.bold))
                .foregroundStyle(ReferenceDesign.ink)

                if let prefill = resolvedPrefill,
                   let summary = prefillSummaryPreview(prefill) {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(ReferenceDesign.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button {
                    step = .publish
                } label: {
                    HStack(spacing: 6) {
                        Text("直达确认发布")
                            .font(.subheadline.weight(.bold))
                        Image(systemName: "arrow.right.circle.fill")
                            .font(.subheadline.weight(.bold))
                    }
                    .foregroundStyle(ReferenceDesign.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(ReferenceDesign.lime, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("kwils.community.composer.quick-confirm")
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ReferenceDesign.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(ReferenceDesign.line, lineWidth: 1)
            }
            .accessibilityIdentifier("kwils.community.composer.prefill-banner")
        }
    }

    @ViewBuilder
    private var prefillTagSuggestionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let suggestions = resolvedPrefill?.tagSuggestions, !suggestions.isEmpty {
                Text("来自本场记录的标签建议")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(ReferenceDesign.secondary)

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 104), spacing: 8)],
                    alignment: .leading,
                    spacing: 8
                ) {
                    ForEach(suggestions) { suggestion in
                        let isSelected = parsedTags.contains(suggestion.tag)
                        Button {
                            toggleSuggestedTag(suggestion.tag)
                        } label: {
                            HStack(spacing: 4) {
                                Text("#\(suggestion.tag)")
                                    .font(.footnote.weight(.semibold))
                                    .lineLimit(1)
                                Image(systemName: isSelected ? "checkmark.circle.fill" : "plus.circle")
                                    .font(.caption.weight(.bold))
                            }
                            .foregroundStyle(isSelected ? ReferenceDesign.onMedia : ReferenceDesign.ink)
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(
                                isSelected ? ReferenceDesign.ink : ReferenceDesign.surface,
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                            .overlay {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(isSelected ? ReferenceDesign.ink : ReferenceDesign.line, lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("标签 \(suggestion.tag)")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                        .accessibilityIdentifier("kwils.community.composer.tag-chip.\(suggestion.tag)")
                    }
                }
            }

            if selectedType == .highlight || selectedType == .video || resolvedPrefill != nil {
                let strokeNotice = resolvedPrefill?.strokeTagAvailability.noticeText
                    ?? CommunityHighlightPrefillBuilder.defaultStrokePendingNotice
                Label(strokeNotice, systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(ReferenceDesign.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("kwils.community.composer.stroke-ai-notice")
            }
        }
    }

    private func prefillSummaryPreview(_ prefill: CommunityHighlightPrefill) -> String? {
        let parts = [
            prefill.scoreSummaryText,
            prefill.durationSummaryText
        ].compactMap { $0 }.filter { !$0.isEmpty }
        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: "\n")
    }

    private var isReadyForDirectPublish: Bool {
        guard canPublish, !composer.isBusy else { return false }
        switch selectedType {
        case .video, .highlight:
            return pickedVideo != nil && mediaReference?.playbackAssetID != nil
        case .images:
            return !pickedImages.isEmpty
        default:
            return true
        }
    }

    private func toggleSuggestedTag(_ tag: String) {
        var current = parsedTags
        if let index = current.firstIndex(of: tag) {
            current.remove(at: index)
        } else {
            current.append(tag)
        }
        tagsText = current.joined(separator: " ")
    }

    @MainActor
    private func applyFormState(_ draft: CommunityComposerDraftForm) {
        selectedType = draft.type
        title = draft.title
        bodyText = draft.body
        tagsText = draft.tags.joined(separator: " ")
        location = draft.location ?? ""
        visibility = draft.visibility
        mediaReference = draft.mediaReference
        if let videoPath = draft.videoPath {
            pickedVideo = ImportedMovie(url: URL(fileURLWithPath: videoPath))
        }
        pickedImagePaths = draft.imagePaths
        pickedImages = draft.imagePaths.compactMap { UIImage(contentsOfFile: $0) }
        uploadedImageMedia = draft.uploadedImageMedia
    }

    @MainActor
    private func refreshPrefill(
        for reference: CommunityMediaReference,
        applyToEmptyFields: Bool
    ) async {
        let loader = CommunityHighlightPrefillLoader(analysisReader: analysisReader)
        let sourceAsset = media.asset(reference.sourceAssetID)
        let loaded = await loader.loadPrefill(
            for: reference,
            sourceAsset: sourceAsset,
            requestedHighlight: selectedType == .highlight
        )
        resolvedPrefill = loaded
        guard applyToEmptyFields else { return }
        let currentForm = CommunityComposerDraftForm(
            type: selectedType,
            title: title,
            body: bodyText,
            tags: parsedTags,
            location: location.isEmpty ? nil : location,
            videoPath: pickedVideo?.url.path ?? reference.localPath,
            imagePaths: pickedImagePaths,
            uploadedImageMedia: uploadedImageMedia,
            visibility: visibility,
            mediaReference: reference
        )
        let merged = loaded.applyingIfEmpty(to: currentForm)
        title = merged.title
        bodyText = merged.body
        tagsText = merged.tags.joined(separator: " ")
        location = merged.location ?? ""
        if pickedVideo == nil, let videoPath = merged.videoPath {
            pickedVideo = ImportedMovie(url: URL(fileURLWithPath: videoPath))
        }
    }

    private func summaryCard(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(ReferenceDesign.tertiary)
            Text(value)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ReferenceDesign.ink)
        }
        .padding(16)
        .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var parsedTags: [String] {
        tagsText
            .split(whereSeparator: \.isWhitespace)
            .map { $0.replacingOccurrences(of: "#", with: "") }
            .filter { !$0.isEmpty }
    }

    private var canAdvance: Bool {
        switch step {
        case .type:
            return true
        case .edit:
            if selectedType == .video || selectedType == .highlight {
                return !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pickedVideo != nil
            }
            if selectedType == .images {
                return !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !pickedImages.isEmpty
            }
            return !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .title:
            return !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .tags, .location:
            return true
        case .publish:
            return canPublish
        }
    }

    private var canPublish: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func advance() {
        guard canAdvance else { return }
        if let next = Step(rawValue: min(step.rawValue + 1, Step.publish.rawValue)) {
            step = next
        }
    }

    private func startPublish() {
        guard store.isAuthenticated else {
            dismiss()
            store.requestAuthentication("登录后即可发布社区内容。")
            return
        }
        let form = CommunityComposerDraftForm(
            type: selectedType,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            body: bodyText.trimmingCharacters(in: .whitespacesAndNewlines),
            tags: parsedTags,
            location: location.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : location.trimmingCharacters(in: .whitespacesAndNewlines),
            videoPath: pickedVideo?.url.path,
            imagePaths: pickedImagePaths,
            uploadedImageMedia: uploadedImageMedia,
            visibility: visibility,
            mediaReference: mediaReference
        )
        Task {
            await composer.publish(form: form, mediaStore: media)
            if let post = composer.lastPublishedPost {
                onPublished(post)
                dismiss()
            }
        }
    }

    private func persistDraft() {
        composer.persistDraft(
            CommunityComposerDraftForm(
                type: selectedType,
                title: title,
                body: bodyText,
                tags: parsedTags,
                location: location.isEmpty ? nil : location,
                videoPath: pickedVideo?.url.path,
                imagePaths: pickedImagePaths,
                uploadedImageMedia: uploadedImageMedia,
                visibility: visibility,
                mediaReference: mediaReference
            )
        )
    }

    private func typeDescription(_ type: CommunityContentType) -> String {
        switch type {
        case .video:
            "适合比赛、高光和训练视频"
        case .images:
            "适合图文合集和动作拆解"
        case .training:
            "记录训练计划、结果和复盘"
        case .equipmentReview:
            "分享球拍、球鞋、球线体验"
        case .highlight:
            "强调精彩片段和短视频表达"
        case .article, .match:
            "本阶段未在发布器中直接提供"
        }
    }
}
