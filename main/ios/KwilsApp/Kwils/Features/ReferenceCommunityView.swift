import AVFoundation
import AVKit
import CryptoKit
import ImageIO
import Observation
import PhotosUI
import SwiftUI
import UIKit

enum CommunityPrimaryTab: String, CaseIterable, Hashable {
    case following = "关注"
    case recommend = "推荐"
    case nearby = "附近"
    case latest = "最新"
}

enum CommunityCategoryTab: String, CaseIterable, Hashable {
    case all = "全部"
    case match = "比赛"
    case training = "训练"
    case highlight = "高光"
    case tutorial = "教学"
    case equipment = "装备"
    case lifestyle = "生活"

    var feedFilter: CommunityFeedFilter {
        switch self {
        case .all: .all
        case .match: CommunityFeedFilter(category: "match")
        case .training: CommunityFeedFilter(category: "training")
        case .highlight: CommunityFeedFilter(category: "highlight")
        case .tutorial: CommunityFeedFilter(category: "tutorial")
        case .equipment: CommunityFeedFilter(category: "equipment_review")
        case .lifestyle: CommunityFeedFilter(category: "lifestyle")
        }
    }
}

struct CommunityFeedFilter: Hashable, Sendable {
    let category: String?

    static let all = CommunityFeedFilter(category: nil)

    var cacheKey: String {
        category ?? "all"
    }
}

enum CommunityPostShareLink {
    static func url(postID: UUID) -> URL {
        URL(string: "kwils://post/\(postID.uuidString.lowercased())")!
    }
}

struct ReferenceCommunityDetailSelection: Identifiable, Hashable {
    let postID: UUID
    var id: UUID { postID }
}

struct CommunityFeedCardModel: Identifiable, Hashable {
    let post: Post

    var id: UUID { post.id }
    var title: String { post.title }
    var summary: String { post.summary ?? post.body }
    var author: String { post.authorName }
    var verified: Bool { post.authorVerified }
    var liked: Bool { post.viewerState.isLiked }
    var likeCount: Int { post.statistics.likeCount }
    var contentType: CommunityContentType { Self.resolveType(for: post.type) }
    var tags: [String] { post.tags }
    var locationName: String? { post.location }
    var media: PostMedia? { post.media.first }
    var mediaURL: URL? { media?.thumbnailURL }
    var playbackURL: URL? { media?.playbackURL }
    var aspectRatio: CGFloat {
        guard let ratio = media?.aspectRatio, ratio > 0.1 else {
            switch contentType {
            case .video, .highlight: return 9.0 / 16.0
            case .images: return 1
            default: return 0.86
            }
        }
        return CGFloat(ratio)
    }
    var duration: String? {
        guard let seconds = media?.durationSeconds else { return nil }
        let total = max(0, seconds)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
    var sourceBadge: String { post.sourceBadge ?? contentType.label }
    var shouldAutoplay: Bool {
        guard contentType == .video || contentType == .highlight, let media else { return false }
        return media.hlsPlaybackPath != nil || media.proxyPlaybackPath != nil || media.playbackPath != nil
    }

    func estimatedHeight(columnWidth: CGFloat) -> CGFloat {
        let mediaHeight = columnWidth / max(aspectRatio, 0.1)
        let titleHeight: CGFloat = title.count > 18 ? 36 : 18
        let summaryHeight: CGFloat = summary.isEmpty ? 0 : (summary.count > 24 ? 30 : 15)
        let tagHeight: CGFloat = tags.isEmpty ? 0 : 14
        let visibleSections = 2 + (summary.isEmpty ? 0 : 1) + (tags.isEmpty ? 0 : 1)
        return mediaHeight + 24 + 22 + titleHeight + summaryHeight + tagHeight + 24
            + CGFloat(max(0, visibleSections - 1)) * 10
    }

    static func resolveType(for type: PostType) -> CommunityContentType {
        switch type {
        case .video: return .video
        case .images: return .images
        case .highlight: return .highlight
        case .training: return .training
        case .equipmentReview: return .equipmentReview
        case .matchMoment: return .match
        }
    }
}

struct MasonryFeedItem: Identifiable {
    let index: Int
    let card: CommunityFeedCardModel

    var id: UUID { card.id }
}

struct CommunityPostDetail: Hashable, Sendable {
    var post: Post
    var comments: [Comment]
}

struct CommunityCreatePostPayload: Hashable, Sendable {
    var type: PostType
    var title: String
    var body: String
    var tags: [String]
    var location: String?
    var videoId: UUID?
    var mediaReference: CommunityMediaReference?
    var media: [PostMedia]
    var visibility: PostVisibility
}

struct CommunityFollowResult: Hashable, Sendable {
    var authorID: UUID
    var isFollowing: Bool
}

protocol FeedRepository: Sendable {
    func fetchRecommended(cursor: String?) async throws -> PagedResult<Post>
    func fetchFollowing(cursor: String?) async throws -> PagedResult<Post>
    func fetchNearby(cursor: String?) async throws -> PagedResult<Post>
    func fetchLatest(cursor: String?) async throws -> PagedResult<Post>
    func fetchRecommended(cursor: String?, filter: CommunityFeedFilter) async throws -> PagedResult<Post>
    func fetchFollowing(cursor: String?, filter: CommunityFeedFilter) async throws -> PagedResult<Post>
    func fetchNearby(cursor: String?, filter: CommunityFeedFilter) async throws -> PagedResult<Post>
    func fetchLatest(cursor: String?, filter: CommunityFeedFilter) async throws -> PagedResult<Post>
    func fetchPostDetail(postID: UUID) async throws -> CommunityPostDetail
    func toggleLike(postID: UUID) async throws -> Post
    func toggleCollect(postID: UUID) async throws -> Post
    func toggleFollow(authorID: UUID) async throws -> CommunityFollowResult
    func addComment(postID: UUID, body: String) async throws -> CommunityPostDetail
    func createPost(_ payload: CommunityCreatePostPayload) async throws -> Post
    func fetchViewerProfile() async throws -> RemoteProfile
    func report(postID: UUID, reason: ReportReason, detail: String) async throws
    func hide(postID: UUID) async throws
    func block(authorID: UUID) async throws
    func delete(postID: UUID) async throws -> CommunityDeleteResult
}

extension FeedRepository {
    func fetchRecommended(cursor: String?, filter: CommunityFeedFilter) async throws -> PagedResult<Post> {
        try await fetchRecommended(cursor: cursor)
    }

    func fetchFollowing(cursor: String?, filter: CommunityFeedFilter) async throws -> PagedResult<Post> {
        try await fetchFollowing(cursor: cursor)
    }

    func fetchNearby(cursor: String?, filter: CommunityFeedFilter) async throws -> PagedResult<Post> {
        try await fetchNearby(cursor: cursor)
    }

    func fetchLatest(cursor: String?, filter: CommunityFeedFilter) async throws -> PagedResult<Post> {
        try await fetchLatest(cursor: cursor)
    }
}

private struct CommunityActionResponse: Codable, Sendable {
    var deleted: Bool? = nil
    var hidden: Bool? = nil
    var blocked: Bool? = nil
    var originalRecordingPreserved: Bool? = nil
}

/// `DELETE /posts/{id}` 的结果。只有服务端明确返回 `originalRecordingPreserved == true`
/// 时，客户端才向用户声明“原始录像已保留”。
struct CommunityDeleteResult: Hashable, Sendable {
    var originalRecordingPreserved: Bool
}

/// 社区搜索查询的规范化与编码。
///
/// 编码规则参考 Alamofire `CharacterSet.afURLQueryAllowed`（MIT，RFC 3986 §3.4）的思路：
/// 在 `urlQueryAllowed` 基础上额外转义 `:#[]@!$&'()*+,;=`，避免 `&`、`+`、`=` 破坏查询参数。
/// 按本项目命名重写，未复制源码。
enum CommunitySearchQuery {
    /// 与服务端 `communitySearchSchema`（`query.max(80)`）保持一致。
    static let maxLength = 80

    private static let allowed: CharacterSet = {
        CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: ":#[]@!$&'()*+,;="))
    }()

    static func normalized(_ raw: String) -> String {
        String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxLength))
    }

    static func path(for raw: String) -> String? {
        let clean = normalized(raw)
        guard !clean.isEmpty, let encoded = clean.addingPercentEncoding(withAllowedCharacters: allowed) else {
            return nil
        }
        return "/community/search?query=\(encoded)"
    }
}

private struct CommunityReportRequest: Codable, Sendable {
    let reason: ReportReason
    let detail: String
}

struct CommunitySearchUser: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let nickname: String
    let username: String?
    let displayName: String?
    let avatarPath: String?
    let postCount: Int
}

struct CommunitySearchResult: Codable, Hashable, Sendable {
    let posts: [CommunityPost]
    let topics: [Topic]
    let users: [CommunitySearchUser]

    var isEmpty: Bool { posts.isEmpty && topics.isEmpty && users.isEmpty }
}

protocol SearchRepository: Sendable {
    func search(query: String) async throws -> CommunitySearchResult
}

struct CreatorAnalytics: Codable, Hashable, Sendable {
    let postId: UUID
    let views: Int
    let likes: Int
    let comments: Int
    let collections: Int
    let completionRate: Double?
    let completionSampleSize: Int
    let completionRateReliable: Bool
}

struct CreatorAnalyticsRepository: Sendable {
    private let client: APIClient

    init(client: APIClient = APIClient()) { self.client = client }

    func fetch(postID: UUID) async throws -> CreatorAnalytics {
        try await client.get("/posts/\(postID.uuidString.lowercased())/creator-analytics")
    }
}

struct LiveSearchRepository: SearchRepository {
    private let client: APIClient

    init(client: APIClient = APIClient()) {
        self.client = client
    }

    func search(query: String) async throws -> CommunitySearchResult {
        guard let path = CommunitySearchQuery.path(for: query) else {
            throw APIError.rejected("搜索词无效。", job: nil)
        }
        return try await client.get(path)
    }
}

@MainActor
@Observable
final class CommunitySearchViewModel {
    enum State {
        case queryEmpty
        case searching
        case results(CommunitySearchResult)
        case noResults
        case error(String)
    }

    private let repository: SearchRepository
    private let debounce: Duration
    private var task: Task<Void, Never>?
    private var lastQuery = ""
    private(set) var state: State = .queryEmpty

    init(repository: SearchRepository = LiveSearchRepository(), debounce: Duration = .milliseconds(300)) {
        self.repository = repository
        self.debounce = debounce
    }

    /// 出错后用最后一次有效查询重新搜索，不需要用户改动输入。
    func retry() {
        guard !lastQuery.isEmpty else { return }
        submit(lastQuery)
    }

    func submit(_ query: String) {
        task?.cancel()
        let clean = CommunitySearchQuery.normalized(query)
        lastQuery = clean
        guard !clean.isEmpty else {
            state = .queryEmpty
            return
        }
        state = .searching
        task = Task {
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled else { return }
            do {
                let result = try await repository.search(query: clean)
                guard !Task.isCancelled else { return }
                state = result.isEmpty ? .noResults : .results(result)
            } catch {
                guard !Task.isCancelled else { return }
                state = .error(friendlyMessage(for: error))
            }
        }
    }
}

struct ReferenceCommunityView: View {
    @Environment(AppStore.self) private var store
    @Environment(MediaStore.self) var media

    let openNotifications: () -> Void
    @Binding private var requestedPostID: UUID?

    @State var selectedPrimaryTab: CommunityPrimaryTab = .recommend
    @State var selectedCategory: CommunityCategoryTab = .all
    @State var showComposer = false
    @State var showSearch = false
    @State private var showLocalGear = false
    @State var selectedDetail: ReferenceCommunityDetailSelection?
    @State var feedModel = CommunityFeedViewModel()
    @State var videoCoordinator = FeedVideoCoordinator()
    @State var viewportFrame: CGRect = .zero
    @State var cardFrames: [UUID: CGRect] = [:]

    init(
        openNotifications: @escaping () -> Void,
        requestedPostID: Binding<UUID?> = .constant(nil)
    ) {
        self.openNotifications = openNotifications
        _requestedPostID = requestedPostID
    }

    var body: some View {
        VStack(spacing: 0) {
            if !store.isAuthenticated {
                VStack {
                    networkState(
                        icon: "person.crop.circle.badge.exclamationmark",
                        title: "登录后查看真实社区",
                        message: "Community 只显示联网内容，不会用离线种子伪装实时动态。",
                        button: "去登录",
                        action: { store.requestAuthentication("登录后即可浏览 Kwils 社区。") }
                    )
                    Button("我的装备") { showLocalGear = true }
                        .buttonStyle(.bordered)
                        .tint(Brand.textPrimary)
                }
            } else {
                content
            }
        }
        .background(ReferenceDesign.canvas)
        .navigationBarHidden(true)
        .sheet(isPresented: $showComposer) {
            ReferenceCommunityPublishFlow { post in
                feedModel.prepend(post)
                Task { await feedModel.reload(tab: .recommend) }
            }
        }
        .sheet(isPresented: $showLocalGear) {
            NavigationStack {
                ScrollView {
                    GearView()
                        .padding(16)
                }
                .background(Brand.background)
                .navigationTitle("装备")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { showLocalGear = false }
                    }
                }
            }
        }
        .sheet(isPresented: $showSearch) {
            ReferenceCommunitySearch { post in
                selectedDetail = .init(postID: post.id)
            }
        }
        .fullScreenCover(item: $selectedDetail) { selection in
            ReferenceCommunityDetailView(postID: selection.postID, model: feedModel)
        }
        .task {
            if store.referenceExperience == nil {
                await store.refreshReferenceExperience()
            }
            feedModel.configureIfNeeded(primaryCity: store.referenceExperience?.arena.city)
            media.updateUploadAuthorization(store.isAuthenticated)
            await feedModel.loadViewerIdentity()
            feedModel.beginRealtimeUpdates()
            await feedModel.reload(tab: selectedPrimaryTab)
            openRequestedPostIfNeeded()
        }
        .onChange(of: requestedPostID) { _, _ in openRequestedPostIfNeeded() }
        .refreshable { await feedModel.reload(tab: selectedPrimaryTab) }
        .onChange(of: selectedPrimaryTab) { _, _ in
            videoCoordinator.pauseAll()
            Task { await feedModel.reload(tab: selectedPrimaryTab) }
        }
        .onChange(of: selectedCategory) { _, _ in
            feedModel.setFilter(selectedCategory.feedFilter)
            refreshAutoplay()
            Task { await feedModel.reload(tab: selectedPrimaryTab) }
        }
        .onDisappear {
            feedModel.endRealtimeUpdates()
            videoCoordinator.pauseAll()
        }
    }

    private func openRequestedPostIfNeeded() {
        guard let requestedPostID else { return }
        selectedDetail = .init(postID: requestedPostID)
        self.requestedPostID = nil
    }

    private var content: some View {
        GeometryReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    categoryTabs
                    if selectedCategory == .equipment { GearView() }
                    if !trendingTopics.isEmpty { trendingSection }
                    stateBanner
                    feedSection
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 110)
                .background(
                    GeometryReader { innerProxy in
                        Color.clear.preference(
                            key: CommunityViewportFramePreferenceKey.self,
                            value: proxy.frame(in: .global).intersection(innerProxy.frame(in: .global))
                        )
                    }
                )
            }
            .coordinateSpace(name: "community-feed-scroll")
            .overlay(alignment: .bottomTrailing) {
                publishButton
                    .padding(.bottom, proxy.safeAreaInsets.bottom + 8)
            }
        }
        .overlay(alignment: .top) {
            if let notice = feedModel.ephemeralNotice {
                Text(notice)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(height: 42)
                    .background(Color.black.opacity(0.86), in: Capsule())
                    .padding(.top, 10)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onAppear {
                        Task {
                            try? await Task.sleep(nanoseconds: 2_200_000_000)
                            feedModel.clearNotice()
                        }
                    }
            }
        }
        .onPreferenceChange(CommunityViewportFramePreferenceKey.self) { frame in
            viewportFrame = frame
            refreshAutoplay()
        }
        .onPreferenceChange(CommunityCardFramePreferenceKey.self) { frames in
            cardFrames = frames
            refreshAutoplay()
        }
    }

    private var publishButton: some View {
        Button(action: { showComposer = true }) {
            Label("发布", systemImage: "plus")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 18)
                .frame(height: 54)
                .background(
                    LinearGradient(
                        colors: [ReferenceDesign.ink, ReferenceDesign.limeDark],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    in: Capsule()
                )
                .shadow(color: ReferenceDesign.ink.opacity(0.18), radius: 18, y: 10)
        }
        .buttonStyle(.plain)
        .padding(.trailing, 18)
        .padding(.bottom, 18)
        .accessibilityIdentifier("kwils.community.publish")
    }

    internal func networkState(
        icon: String,
        title: String,
        message: String,
        button: String,
        action: @escaping () -> Void
    ) -> some View {
        ContentUnavailableView {
            Label(title, systemImage: icon)
        } description: {
            Text(message)
        } actions: {
            Button(button, action: action)
                .buttonStyle(.borderedProminent)
                .tint(ReferenceDesign.ink)
        }
        .frame(maxWidth: .infinity, minHeight: 320)
    }
}
