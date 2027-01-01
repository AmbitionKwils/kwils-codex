import SwiftUI

extension ReferenceCommunityView {
    internal var feedSection: some View {
        Group {
            if feedModel.isLoading(tab: selectedPrimaryTab) && currentPosts.isEmpty {
                skeletonState
            } else if feedModel.state(for: selectedPrimaryTab) == .error && currentPosts.isEmpty {
                networkState(
                    icon: "wifi.exclamationmark",
                    title: "社区连接失败",
                    message: feedModel.errorMessage(for: selectedPrimaryTab) ?? "加载失败",
                    button: "重试",
                    action: { Task { await feedModel.reload(tab: selectedPrimaryTab) } }
                )
            } else if feedCards.isEmpty {
                networkState(
                    icon: "sportscourt",
                    title: selectedPrimaryTab == .nearby ? "附近还没有公开地点内容" : "还没有内容",
                    message: selectedPrimaryTab == .nearby
                        ? "附近流只显示真实带地点内容；没有位置数据时不会伪装成本地动态。"
                        : "发布第一条训练、高光或装备内容，Community 不会用离线种子填满列表。",
                    button: "发布第一条",
                    action: { showComposer = true }
                )
            } else {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(Array(masonryColumns.enumerated()), id: \.offset) { column in
                        LazyVStack(spacing: 12) {
                            ForEach(column.element) { item in
                                CommunityFeedCardView(
                                    card: item.card,
                                    videoCoordinator: videoCoordinator,
                                    autoplay: videoCoordinator.activePostID == item.card.id
                                ) {
                                    selectedDetail = .init(postID: item.card.id)
                                }
                                .background(
                                    GeometryReader { proxy in
                                        Color.clear.preference(
                                            key: CommunityCardFramePreferenceKey.self,
                                            value: [item.card.id: proxy.frame(in: .global)]
                                        )
                                    }
                                )
                                .onAppear {
                                    if item.index >= max(0, feedCards.count - 4) {
                                        Task { await feedModel.loadNextPage(tab: selectedPrimaryTab) }
                                    }
                                    Task {
                                        await ImagePipeline.shared.prefetch(
                                            urls: feedCards.dropFirst(item.index + 1).prefix(4).compactMap(\.mediaURL),
                                            variant: .thumbnail
                                        )
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .top)
                    }
                }
                .overlay(alignment: .bottom) {
                    if feedModel.isLoadingMore(tab: selectedPrimaryTab) {
                        ProgressView()
                            .tint(ReferenceDesign.limeDark)
                            .padding(.vertical, 20)
                    }
                }
            }
        }
    }

    internal var skeletonState: some View {
        MasonryLayout(columns: 2, spacing: 12) {
            ForEach(0..<8, id: \.self) { index in
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(.white)
                    .frame(height: index.isMultiple(of: 2) ? 244 : 320)
                    .overlay(alignment: .center) {
                        ProgressView().tint(ReferenceDesign.limeDark)
                    }
            }
        }
    }

    internal var currentPosts: [Post] {
        feedModel.posts(for: selectedPrimaryTab)
    }

    internal var feedCards: [CommunityFeedCardModel] {
        currentPosts.map(CommunityFeedCardModel.init).filter(matchesCategory)
    }

    internal var masonryColumns: [[MasonryFeedItem]] {
        MasonryColumnAllocator.allocate(
            Array(feedCards.enumerated()).map { MasonryFeedItem(index: $0.offset, card: $0.element) },
            columns: 2,
            spacing: 12,
            estimatedHeight: { $0.card.estimatedHeight(columnWidth: 170) }
        )
    }

    internal var autoplayPostID: UUID? {
        guard !Self.isStandardCommunityQA || Self.isPerformanceCommunityQA else {
            return nil
        }
        guard media.isOnline else { return nil }
        switch media.networkConnection {
        case .cellular, .offline:
            return nil
        default:
            break
        }
        let visible = feedCards.filter { card in
            guard card.shouldAutoplay, let frame = cardFrames[card.id] else { return false }
            return frame.maxY > viewportFrame.minY && frame.minY < viewportFrame.maxY
        }
        let centerY = viewportFrame.midY
        if let candidate = visible.min(by: {
            abs((cardFrames[$0.id]?.midY ?? .greatestFiniteMagnitude) - centerY)
                < abs((cardFrames[$1.id]?.midY ?? .greatestFiniteMagnitude) - centerY)
        }) {
            return candidate.id
        }
        #if DEBUG
        if Self.isPerformanceCommunityQA {
            return feedCards.first(where: { $0.shouldAutoplay && cardFrames[$0.id] != nil })?.id
        }
        #endif
        return nil
    }

    internal func refreshAutoplay() {
        guard let postID = autoplayPostID, let url = feedCards.first(where: { $0.id == postID })?.playbackURL else {
            videoCoordinator.pauseAll()
            return
        }
        guard videoCoordinator.activePostID != postID else { return }
        videoCoordinator.scheduleActivation(postID: postID, url: url)
    }

    private static let isStandardCommunityQA = ProcessInfo.processInfo.environment["KWILS_COMMUNITY_QA"] == "1"
    private static let isPerformanceCommunityQA = ProcessInfo.processInfo.environment["KWILS_COMMUNITY_PERF_QA"] == "1"

    private func matchesCategory(_ card: CommunityFeedCardModel) -> Bool {
        switch selectedCategory {
        case .all:
            return true
        case .match:
            return card.contentType == .match || card.tags.contains(where: { $0.contains("比赛") })
        case .training:
            return card.contentType == .training || card.tags.contains(where: { $0.contains("训练") })
        case .highlight:
            return card.contentType == .highlight || card.tags.contains(where: { $0.contains("高光") })
        case .tutorial:
            return card.tags.contains(where: { $0.contains("教学") })
        case .equipment:
            return card.contentType == .equipmentReview || card.tags.contains(where: { $0.contains("装备") })
        case .lifestyle:
            return card.tags.contains(where: { $0.contains("生活") })
        }
    }
}
