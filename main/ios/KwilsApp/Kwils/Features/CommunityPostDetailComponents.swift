import AVKit
import SwiftUI

struct ReferenceCommunityDetailView: View {
    @Environment(\.dismiss) private var dismiss

    let postID: UUID
    let model: CommunityFeedViewModel

    @State private var comment = ""
    @State private var sendingComment = false
    @State private var showComments = false
    @FocusState private var isCommentFocused: Bool
    @State private var detailPlayer: AVPlayer?
    @State private var showReportReasons = false
    @State private var showDeleteConfirmation = false
    @State private var creatorAnalytics: CreatorAnalytics?
    @State private var detailLoadFailed = false

    private var post: Post? {
        model.post(id: postID)
    }

    private var comments: [Comment] {
        model.comments(for: postID)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let post {
                    VStack(spacing: 0) {
                        authorHeader(post)
                        ScrollView(showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 0) {
                                detailMedia(post)
                                content(post)
                                if model.viewerID == post.authorId {
                                    creatorAnalyticsPanel
                                }
                                Divider().padding(.horizontal, 16)
                                commentPreview(post)
                            }
                            .padding(.bottom, 24)
                        }
                    }
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        interactionBar(post)
                    }
                } else if detailLoadFailed {
                    ContentUnavailableView {
                        Label("内容加载失败", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text("请检查网络后重试，缓存 Feed 不会被清空。")
                    } actions: {
                        Button("重试") {
                            Task { await loadDetail() }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ReferenceDesign.ink)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ProgressView()
                        .tint(ReferenceDesign.limeDark)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.white)
                }
            }
            .background(.white)
            .toolbar(.hidden, for: .navigationBar)
        }
        .accessibilityIdentifier("kwils.community.detail")
        .sheet(isPresented: $showComments) {
            CommunityCommentSheet(postID: postID, model: model)
        }
        .confirmationDialog("举报原因", isPresented: $showReportReasons, titleVisibility: .visible) {
            ForEach(ReportReason.allCases, id: \.self) { reason in
                Button(reportLabel(reason)) {
                    Task { _ = await model.report(postID: postID, reason: reason) }
                }
            }
            Button("取消", role: .cancel) {}
        }
        .alert("删除这条帖子？", isPresented: $showDeleteConfirmation) {
            Button("取消", role: .cancel) {}
            Button("删除帖子", role: .destructive) {
                Task {
                    if await model.delete(postID: postID) { dismiss() }
                }
            }
        } message: {
            Text("只会删除 Community 关系，原始 Recording 和 Highlight 会继续保留。")
        }
        .task {
            await CommunityTelemetryClient.shared.record(
                .postOpen,
                postID: postID,
                context: ["surface": "community_detail"],
                deduplicationKey: "open:\(postID.uuidString)"
            )
            await loadDetail()
            if let post = model.post(id: postID), model.viewerID == post.authorId {
                creatorAnalytics = try? await CreatorAnalyticsRepository().fetch(postID: postID)
            }
        }
    }

    private func authorHeader(_ post: Post) -> some View {
        HStack(spacing: 10) {
            Button(action: { dismiss() }) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(ReferenceDesign.ink)
                    .frame(width: 34, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("kwils.community.detail.back")

            authorAvatar(post.authorName, size: 38)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(post.authorName)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(ReferenceDesign.ink)
                    if post.authorVerified {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(ReferenceDesign.limeDark)
                    }
                }
                Text(post.location ?? post.sourceBadge ?? "Kwils Community")
                    .font(.system(size: 11))
                    .foregroundStyle(ReferenceDesign.tertiary)
            }
            Spacer()
            if model.viewerID != post.authorId {
                Button(post.viewerState.isFollowingAuthor ? "已关注" : "关注") {
                    Task { await model.toggleFollow(authorID: post.authorId) }
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ReferenceDesign.ink)
                .padding(.horizontal, 20)
                .frame(height: 34)
                .overlay { Capsule().stroke(ReferenceDesign.limeDark, lineWidth: 1.2) }
            }

            ShareLink(item: deepLink(post)) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(ReferenceDesign.ink)
                    .frame(width: 36, height: 44)
            }
            .simultaneousGesture(TapGesture().onEnded {
                Task { await CommunityTelemetryClient.shared.record(.share, postID: postID) }
            })
            Menu {
                if model.viewerID == post.authorId {
                    Button("删除帖子", systemImage: "trash", role: .destructive) { showDeleteConfirmation = true }
                } else {
                    Button("隐藏帖子", systemImage: "eye.slash") {
                        Task { if await model.hide(postID: postID) { dismiss() } }
                    }
                    Button("举报", systemImage: "exclamationmark.bubble") { showReportReasons = true }
                    Button("屏蔽用户", systemImage: "person.crop.circle.badge.xmark", role: .destructive) {
                        Task { if await model.block(authorID: post.authorId) { dismiss() } }
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(ReferenceDesign.ink)
                    .frame(width: 32, height: 44)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 64)
    }

    @ViewBuilder
    private func detailMedia(_ post: Post) -> some View {
        let orderedMedia = post.media.sorted { $0.sortOrder < $1.sortOrder }
        let media = orderedMedia.first
        if let playbackURL = media?.playbackURL {
            ZStack {
                detailPlaceholder(post)
                if let detailPlayer {
                    VideoPlayer(player: detailPlayer)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 360)
            .clipped()
            .task(id: playbackURL) {
                detailPlayer?.pause()
                let player = AVPlayer(url: playbackURL)
                player.isMuted = false
                player.play()
                detailPlayer = player
                await CommunityTelemetryClient.shared.record(
                    .videoStart,
                    postID: postID,
                    deduplicationKey: "detail-video-start:\(postID.uuidString)"
                )
            }
            .onDisappear {
                detailPlayer?.pause()
                detailPlayer = nil
            }
        } else if !orderedMedia.isEmpty {
            TabView {
                ForEach(orderedMedia) { item in
                    ZStack {
                        Color(hex: 0xF2F3EE)
                        CommunityRemoteImage(url: item.thumbnailURL, variant: .detail, contentMode: .fit) {
                            detailPlaceholder(post)
                        } failure: {
                            detailPlaceholder(post)
                        }
                    }
                    .tag(item.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: orderedMedia.count > 1 ? .always : .never))
            .frame(maxWidth: .infinity)
            .aspectRatio(min(1.35, max(0.72, media?.aspectRatio ?? 1)), contentMode: .fit)
            .clipped()
        } else {
            detailPlaceholder(post)
                .frame(maxWidth: .infinity)
                .frame(height: 340)
        }
    }

    private func detailPlaceholder(_ post: Post) -> some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0xF7F9E9), Color(hex: 0xDCE7C5)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(alignment: .leading, spacing: 18) {
                Text(CommunityFeedCardModel.resolveType(for: post.type).label.uppercased())
                    .font(.system(size: 12, weight: .black))
                    .foregroundStyle(ReferenceDesign.limeDark)
                Text(post.summary ?? post.body)
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(ReferenceDesign.ink)
                    .lineSpacing(8)
                    .lineLimit(5)
                Spacer()
            }
            .padding(28)
        }
    }

    private func content(_ post: Post) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(post.title)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(ReferenceDesign.ink)

            Text(post.body)
                .font(.system(size: 15))
                .foregroundStyle(ReferenceDesign.ink)
                .lineSpacing(7)

            if !post.tags.isEmpty {
                Text(post.tags.prefix(6).map { "#\($0)" }.joined(separator: "  "))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ReferenceDesign.limeDark)
            }

            Text("\(post.createdAt.kwilsShortText) · \(post.location ?? "Kwils Community")")
                .font(.system(size: 12))
                .foregroundStyle(ReferenceDesign.tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 18)
    }

    private var creatorAnalyticsPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("创作者数据")
                .font(.system(size: 15, weight: .bold))
            if let creatorAnalytics {
                HStack {
                    analyticsValue("播放", creatorAnalytics.views)
                    analyticsValue("点赞", creatorAnalytics.likes)
                    analyticsValue("评论", creatorAnalytics.comments)
                    analyticsValue("收藏", creatorAnalytics.collections)
                }
                if creatorAnalytics.completionRateReliable, let rate = creatorAnalytics.completionRate {
                    Text("完播率 \(Int(rate * 100))% · \(creatorAnalytics.completionSampleSize) 次有效起播")
                        .font(.caption)
                        .foregroundStyle(ReferenceDesign.secondary)
                } else {
                    Text("有效播放样本不足，暂不显示完播率。")
                        .font(.caption)
                        .foregroundStyle(ReferenceDesign.secondary)
                }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
    }

    private func analyticsValue(_ label: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)").font(.system(size: 16, weight: .bold))
            Text(label).font(.caption).foregroundStyle(ReferenceDesign.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func commentPreview(_ post: Post) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("共 \(post.statistics.commentCount) 条评论")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(ReferenceDesign.ink)
                Spacer()
                Button("查看全部") { showComments = true }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ReferenceDesign.limeDark)
            }

            if comments.isEmpty {
                Text("还没有评论，来分享你的看法。")
                    .font(.system(size: 13))
                    .foregroundStyle(ReferenceDesign.tertiary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 34)
            } else {
                ForEach(Array(comments.prefix(3))) { item in
                    HStack(alignment: .top, spacing: 10) {
                        authorAvatar(item.authorName, size: 34)
                        VStack(alignment: .leading, spacing: 7) {
                            Text(item.authorName)
                                .font(.system(size: 12))
                                .foregroundStyle(ReferenceDesign.tertiary)
                            Text(item.body)
                                .font(.system(size: 15))
                                .foregroundStyle(ReferenceDesign.ink)
                                .lineSpacing(4)
                            Text(item.createdAt.kwilsShortText)
                                .font(.system(size: 11))
                                .foregroundStyle(ReferenceDesign.tertiary)
                        }
                        Spacer()
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 18)
    }

    private func interactionBar(_ post: Post) -> some View {
        HStack(spacing: 14) {
            Button { isCommentFocused = true; showComments = true } label: {
                HStack(spacing: 8) {
                    Image(systemName: "pencil.line")
                    Text(comment.isEmpty ? "说点什么…" : comment)
                        .lineLimit(1)
                }
                .font(.system(size: 13))
                .foregroundStyle(ReferenceDesign.secondary)
                .padding(.horizontal, 13)
                .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                .background(ReferenceDesign.canvas, in: Capsule())
            }
            .buttonStyle(.plain)

            bottomAction(
                post.viewerState.isLiked ? "heart.fill" : "heart",
                "\(post.statistics.likeCount)",
                identifier: "kwils.community.detail.like",
                value: post.viewerState.isLiked ? "liked" : "not liked"
            ) {
                Task { await model.toggleLike(postID: postID) }
            }
            bottomAction(
                post.viewerState.isCollected ? "star.fill" : "star",
                "\(post.statistics.collectCount)",
                identifier: "kwils.community.detail.collect",
                value: post.viewerState.isCollected ? "collected" : "not collected"
            ) {
                Task { await model.toggleCollect(postID: postID) }
            }
            bottomAction("bubble.right", "\(post.statistics.commentCount)", identifier: "kwils.community.detail.comment", value: "comments") {
                showComments = true
            }
            ShareLink(item: deepLink(post)) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(ReferenceDesign.ink)
                    .frame(width: 42, height: 42)
                    .background(ReferenceDesign.canvas, in: Capsule())
            }
            .simultaneousGesture(TapGesture().onEnded {
                Task { await CommunityTelemetryClient.shared.record(.share, postID: postID) }
            })
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Divider() }
    }

    private func bottomAction(
        _ icon: String,
        _ count: String,
        identifier: String,
        value: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 22, weight: .medium))
                Text(count).font(.system(size: 13))
            }
            .foregroundStyle(icon.contains("fill") ? ReferenceDesign.limeDark : ReferenceDesign.ink)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
        .accessibilityValue(value)
    }

    private func deepLink(_ post: Post) -> URL {
        CommunityPostShareLink.url(postID: post.id)
    }

    private func loadDetail() async {
        detailLoadFailed = false
        let loaded = await model.loadPostDetail(postID: postID)
        detailLoadFailed = !loaded && model.post(id: postID) == nil
    }

    private func reportLabel(_ reason: ReportReason) -> String {
        switch reason {
        case .spam: "垃圾广告"
        case .harassment: "骚扰或辱骂"
        case .unsafe: "危险内容"
        case .copyright: "版权问题"
        case .other: "其他"
        }
    }
}

private struct CommunityCommentSheet: View {
    @Environment(\.dismiss) private var dismiss

    let postID: UUID
    let model: CommunityFeedViewModel

    @State private var comment = ""
    @State private var sendingComment = false

    private var comments: [Comment] {
        model.comments(for: postID)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if comments.isEmpty {
                    ContentUnavailableView("还没有评论", systemImage: "bubble.right", description: Text("做第一个留言的人。"))
                } else {
                    List {
                        ForEach(comments) { item in
                            HStack(alignment: .top, spacing: 10) {
                                authorAvatar(item.authorName, size: 32)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(item.authorName)
                                        .font(.system(size: 13, weight: .semibold))
                                    Text(item.body)
                                        .font(.system(size: 14))
                                    Text(item.createdAt.kwilsShortText)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .listRowSeparator(.hidden)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                HStack(spacing: 10) {
                    TextField("写评论", text: $comment)
                        .textFieldStyle(.roundedBorder)
                    Button(sendingComment ? "发送中" : "发送") {
                        submit()
                    }
                    .disabled(sendingComment || comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(12)
                .background(.ultraThinMaterial)
            }
            .navigationTitle("评论")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func submit() {
        let clean = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !sendingComment else { return }
        sendingComment = true
        comment = ""
        Task {
            let succeeded = await model.addComment(postID: postID, body: clean)
            if !succeeded {
                comment = clean
            }
            sendingComment = false
        }
    }
}

