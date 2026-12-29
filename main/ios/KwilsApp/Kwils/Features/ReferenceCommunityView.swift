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

private enum CommunityCategoryTab: String, CaseIterable, Hashable {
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

private struct ReferenceCommunityDetailSelection: Identifiable, Hashable {
    let postID: UUID
    var id: UUID { postID }
}

private struct CommunityFeedCardModel: Identifiable, Hashable {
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

private struct MasonryFeedItem: Identifiable {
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

final class CommunityFeedContext: @unchecked Sendable {
    var primaryCity: String?
}

struct LiveFeedRepository: FeedRepository {
    private let client: APIClient
    private let authRepository: AuthRepository
    private let profileRepository: ProfileRepository
    private let context: CommunityFeedContext

    init(
        client: APIClient = APIClient(),
        authRepository: AuthRepository = AuthRepository(backend: BackendClient()),
        profileRepository: ProfileRepository = ProfileRepository(backend: BackendClient()),
        context: CommunityFeedContext = CommunityFeedContext()
    ) {
        self.client = client
        self.authRepository = authRepository
        self.profileRepository = profileRepository
        self.context = context
    }

    func fetchRecommended(cursor: String?) async throws -> PagedResult<Post> {
        try await fetchRecommended(cursor: cursor, filter: .all)
    }

    func fetchRecommended(cursor: String?, filter: CommunityFeedFilter) async throws -> PagedResult<Post> {
        try await fetchFeed(path: "/community/feed", cursor: cursor, limit: 18, filter: filter)
    }

    func fetchFollowing(cursor: String?) async throws -> PagedResult<Post> {
        try await fetchFollowing(cursor: cursor, filter: .all)
    }

    func fetchFollowing(cursor: String?, filter: CommunityFeedFilter) async throws -> PagedResult<Post> {
        try await fetchFeed(path: "/community/following/feed", cursor: cursor, limit: 18, filter: filter)
    }

    func fetchNearby(cursor: String?) async throws -> PagedResult<Post> {
        try await fetchNearby(cursor: cursor, filter: .all)
    }

    func fetchNearby(cursor: String?, filter: CommunityFeedFilter) async throws -> PagedResult<Post> {
        let city = context.primaryCity?.trimmingCharacters(in: .whitespacesAndNewlines)
        let queryItems = city.map { [URLQueryItem(name: "city", value: $0)] } ?? []
        return try await fetchFeed(
            path: "/community/nearby/feed",
            cursor: cursor,
            limit: 18,
            filter: filter,
            additionalQueryItems: queryItems
        )
    }

    func fetchLatest(cursor: String?) async throws -> PagedResult<Post> {
        try await fetchLatest(cursor: cursor, filter: .all)
    }

    func fetchLatest(cursor: String?, filter: CommunityFeedFilter) async throws -> PagedResult<Post> {
        try await fetchFeed(path: "/community/latest/feed", cursor: cursor, limit: 18, filter: filter)
    }

    func fetchPostDetail(postID: UUID) async throws -> CommunityPostDetail {
        let response: PostDetailResponse = try await client.get("/posts/\(postID.uuidString.lowercased())")
        return CommunityPostDetail(post: response.post.asPost(), comments: response.comments.map { $0.asComment() })
    }

    func toggleLike(postID: UUID) async throws -> Post {
        try await requireAuthentication()
        let response: CommunityPost = try await client.post("/posts/\(postID.uuidString.lowercased())/like", body: EmptyRequest())
        return response.asPost()
    }

    func toggleCollect(postID: UUID) async throws -> Post {
        try await requireAuthentication()
        let response: CommunityPost = try await client.post("/posts/\(postID.uuidString.lowercased())/favorite", body: EmptyRequest())
        return response.asPost()
    }

    func toggleFollow(authorID: UUID) async throws -> CommunityFollowResult {
        try await requireAuthentication()
        let response: RemoteCommunityUser = try await client.post(
            "/community/users/\(authorID.uuidString.lowercased())/follow",
            body: EmptyRequest()
        )
        return CommunityFollowResult(authorID: response.id, isFollowing: response.isFollowing)
    }

    func addComment(postID: UUID, body: String) async throws -> CommunityPostDetail {
        try await requireAuthentication()
        let response: PostDetailResponse = try await client.post(
            "/posts/\(postID.uuidString.lowercased())/comment",
            body: AddCommentRequest(content: body)
        )
        return CommunityPostDetail(post: response.post.asPost(), comments: response.comments.map { $0.asComment() })
    }

    func createPost(_ payload: CommunityCreatePostPayload) async throws -> Post {
        try await requireAuthentication()
        let response: CommunityPost = try await client.post(
            "/posts",
            body: CreatePostRequest(
                title: payload.title,
                content: Self.composeBody(payload),
                category: payload.type.rawValue,
                videoId: payload.videoId,
                mediaVariant: payload.videoId == nil ? nil : .communityPlayback,
                sourceAssetId: payload.mediaReference?.sourceAssetID,
                sourceSessionId: payload.mediaReference?.sourceSessionID,
                sourceHighlightId: payload.mediaReference?.sourceHighlightID,
                media: payload.media,
                visibility: payload.visibility,
                location: payload.location,
                topics: payload.tags
            )
        )
        return response.asPost()
    }

    func fetchViewerProfile() async throws -> RemoteProfile {
        guard await authRepository.hasStoredSession() else {
            throw APIError.unauthorized
        }
        return try await profileRepository.fetch()
    }

    func report(postID: UUID, reason: ReportReason, detail: String) async throws {
        try await requireAuthentication()
        let _: CommunityActionResponse = try await client.post(
            "/posts/\(postID.uuidString.lowercased())/report",
            body: CommunityReportRequest(reason: reason, detail: detail)
        )
    }

    func hide(postID: UUID) async throws {
        try await requireAuthentication()
        let _: CommunityActionResponse = try await client.post(
            "/posts/\(postID.uuidString.lowercased())/hide",
            body: EmptyRequest()
        )
    }

    func block(authorID: UUID) async throws {
        try await requireAuthentication()
        let _: CommunityActionResponse = try await client.post(
            "/community/users/\(authorID.uuidString.lowercased())/block",
            body: EmptyRequest()
        )
    }

    func delete(postID: UUID) async throws -> CommunityDeleteResult {
        try await requireAuthentication()
        let response: CommunityActionResponse = try await client.delete("/posts/\(postID.uuidString.lowercased())")
        return CommunityDeleteResult(originalRecordingPreserved: response.originalRecordingPreserved == true)
    }

    private func requireAuthentication() async throws {
        guard await authRepository.hasStoredSession() else {
            throw APIError.unauthorized
        }
    }

    private func fetchFeed(
        path: String,
        cursor: String?,
        limit: Int,
        filter: CommunityFeedFilter,
        additionalQueryItems: [URLQueryItem] = []
    ) async throws -> PagedResult<Post> {
        var components = URLComponents()
        components.queryItems = [URLQueryItem(name: "limit", value: String(limit))] + additionalQueryItems
        if let category = filter.category {
            components.queryItems?.append(URLQueryItem(name: "category", value: category))
        }
        if let cursor, !cursor.isEmpty {
            components.queryItems?.append(URLQueryItem(name: "cursor", value: cursor))
        }
        let query = components.percentEncodedQuery.map { "?\($0)" } ?? ""
        let page: CommunityFeedPage = try await client.get("\(path)\(query)")
        return PagedResult(
            items: page.items.map { $0.asPost() },
            nextCursor: page.nextCursor,
            hasMore: page.hasMore
        )
    }

    private static func composeBody(_ payload: CommunityCreatePostPayload) -> String {
        var lines: [String] = [payload.body.trimmingCharacters(in: .whitespacesAndNewlines)]
        if let location = payload.location?.trimmingCharacters(in: .whitespacesAndNewlines), !location.isEmpty {
            lines.append("地点：\(location)")
        }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

#if DEBUG
actor CommunityQAFeedRepository: FeedRepository {
    private var posts: [Post]
    private var comments: [UUID: [Comment]]
    private let pageSize: Int

    init(
        snapshot: AppSnapshot = Fixtures.snapshot,
        performanceMode: Bool? = nil,
        hlsPath: String? = nil,
        thumbnailPath: String? = nil
    ) {
        let environment = ProcessInfo.processInfo.environment
        if performanceMode ?? (environment["KWILS_COMMUNITY_PERF_QA"] == "1") {
            posts = Self.performancePosts(
                hlsPath: hlsPath ?? environment["KWILS_COMMUNITY_QA_HLS_URL"],
                thumbnailPath: thumbnailPath ?? environment["KWILS_COMMUNITY_QA_THUMBNAIL_URL"]
            )
            pageSize = 20
        } else {
            posts = snapshot.posts.map { post in
                var value = post.asPost()
                value.rankReason = "UI 自动化验收数据"
                return value
            }
            pageSize = max(posts.count, 1)
        }
        comments = Dictionary(grouping: snapshot.comments.map { $0.asComment() }, by: \.postId)
    }

    func fetchRecommended(cursor: String?) async throws -> PagedResult<Post> {
        page(posts, cursor: cursor)
    }

    func fetchRecommended(cursor: String?, filter: CommunityFeedFilter) async throws -> PagedResult<Post> {
        page(filtered(posts, by: filter), cursor: cursor)
    }

    func fetchFollowing(cursor: String?) async throws -> PagedResult<Post> {
        page(posts.filter(\.viewerState.isFollowingAuthor), cursor: cursor)
    }

    func fetchFollowing(cursor: String?, filter: CommunityFeedFilter) async throws -> PagedResult<Post> {
        page(filtered(posts.filter(\.viewerState.isFollowingAuthor), by: filter), cursor: cursor)
    }

    func fetchNearby(cursor: String?) async throws -> PagedResult<Post> {
        page(posts, cursor: cursor)
    }

    func fetchNearby(cursor: String?, filter: CommunityFeedFilter) async throws -> PagedResult<Post> {
        page(filtered(posts, by: filter), cursor: cursor)
    }

    func fetchLatest(cursor: String?) async throws -> PagedResult<Post> {
        page(posts.sorted { $0.createdAt > $1.createdAt }, cursor: cursor)
    }

    func fetchLatest(cursor: String?, filter: CommunityFeedFilter) async throws -> PagedResult<Post> {
        page(filtered(posts, by: filter).sorted { $0.createdAt > $1.createdAt }, cursor: cursor)
    }

    func fetchPostDetail(postID: UUID) async throws -> CommunityPostDetail {
        guard let post = posts.first(where: { $0.id == postID }) else {
            throw APIError.rejected("验收内容不存在。", job: nil)
        }
        return CommunityPostDetail(post: post, comments: comments[postID] ?? [])
    }

    func toggleLike(postID: UUID) async throws -> Post {
        try update(postID: postID) { post in
            post.viewerState.isLiked.toggle()
            post.statistics.likeCount += post.viewerState.isLiked ? 1 : -1
        }
    }

    func toggleCollect(postID: UUID) async throws -> Post {
        try update(postID: postID) { post in
            post.viewerState.isCollected.toggle()
            post.statistics.collectCount += post.viewerState.isCollected ? 1 : -1
        }
    }

    func toggleFollow(authorID: UUID) async throws -> CommunityFollowResult {
        let next = !(posts.first(where: { $0.authorId == authorID })?.viewerState.isFollowingAuthor ?? false)
        for index in posts.indices where posts[index].authorId == authorID {
            posts[index].viewerState.isFollowingAuthor = next
        }
        return CommunityFollowResult(authorID: authorID, isFollowing: next)
    }

    func addComment(postID: UUID, body: String) async throws -> CommunityPostDetail {
        let comment = Comment(
            id: UUID(), postId: postID, authorId: nil, parentId: nil, body: body,
            createdAt: .now, likeCount: 0, authorName: "Kwils Preview"
        )
        comments[postID, default: []].append(comment)
        let post = try update(postID: postID) { $0.statistics.commentCount += 1 }
        return CommunityPostDetail(post: post, comments: comments[postID] ?? [])
    }

    func createPost(_ payload: CommunityCreatePostPayload) async throws -> Post {
        let post = Post(
            id: UUID(), authorId: Self.viewerID, type: payload.type, title: payload.title,
            body: payload.body, location: payload.location, createdAt: .now, visibility: payload.visibility,
            media: [], statistics: PostStatistics(likeCount: 0, commentCount: 0, collectCount: 0, shareCount: 0),
            viewerState: PostViewerState(isLiked: false, isCollected: false, isFollowingAuthor: false),
            authorName: "Kwils Preview", tags: payload.tags, publicationStatus: .published,
            moderationState: .visible
        )
        posts.insert(post, at: 0)
        return post
    }

    func fetchViewerProfile() async throws -> RemoteProfile {
        RemoteProfile(
            id: Self.viewerID, accountNumber: "10000000", username: "preview_user",
            displayName: "Kwils Preview", nickname: "Kwils Preview", avatarPath: nil,
            bio: "UI 自动化验收账号", status: "active", videoCount: 0, postCount: 0,
            likeCount: 0, createdAt: .now, updatedAt: .now
        )
    }

    func report(postID: UUID, reason: ReportReason, detail: String) async throws {}

    func hide(postID: UUID) async throws { posts.removeAll { $0.id == postID } }

    func block(authorID: UUID) async throws { posts.removeAll { $0.authorId == authorID } }

    func delete(postID: UUID) async throws -> CommunityDeleteResult {
        posts.removeAll { $0.id == postID }
        return CommunityDeleteResult(originalRecordingPreserved: true)
    }

    private func page(_ values: [Post], cursor: String?) -> PagedResult<Post> {
        let start = cursor.flatMap(Int.init) ?? 0
        guard start < values.count else {
            return PagedResult(items: [], nextCursor: nil, hasMore: false)
        }
        let end = min(start + pageSize, values.count)
        return PagedResult(
            items: Array(values[start..<end]),
            nextCursor: end < values.count ? String(end) : nil,
            hasMore: end < values.count
        )
    }

    private func filtered(_ values: [Post], by filter: CommunityFeedFilter) -> [Post] {
        guard let category = filter.category else { return values }
        return values.filter { post in
            switch category {
            case "match":
                post.type == .matchMoment || post.tags.contains(where: { $0.contains("比赛") })
            case "training":
                post.type == .training || post.tags.contains(where: { $0.contains("训练") })
            case "highlight":
                post.type == .highlight || post.tags.contains(where: { $0.contains("高光") })
            case "tutorial":
                post.tags.contains(where: { $0.contains("教学") })
            case "equipment_review":
                post.type == .equipmentReview || post.tags.contains(where: { $0.contains("装备") })
            case "lifestyle":
                post.tags.contains(where: { $0.contains("生活") })
            default:
                false
            }
        }
    }

    private func update(postID: UUID, mutation: (inout Post) -> Void) throws -> Post {
        guard let index = posts.firstIndex(where: { $0.id == postID }) else {
            throw APIError.rejected("验收内容不存在。", job: nil)
        }
        mutation(&posts[index])
        return posts[index]
    }

    private static let viewerID = UUID(uuidString: "20000000-0000-0000-0000-000000000001")!

    private static func performancePosts(hlsPath: String?, thumbnailPath: String?) -> [Post] {
        let types: [PostType] = [.video, .images, .highlight, .training, .equipmentReview, .matchMoment]
        let ratios = [9.0 / 16.0, 4.0 / 5.0, 1.0, 16.0 / 9.0, 3.0 / 4.0]
        return (0..<120).map { index in
            let type = types[index % types.count]
            let supportsPlayback = type == .video || type == .highlight
            let postID = UUID(uuidString: String(format: "40000000-0000-0000-0000-%012d", index + 1))!
            let mediaID = UUID(uuidString: String(format: "41000000-0000-0000-0000-%012d", index + 1))!
            let authorID = UUID(uuidString: String(format: "42000000-0000-0000-0000-%012d", index % 9 + 1))!
            let detail = String(repeating: "稳定回位和连贯节奏。", count: index % 4 + 1)
            return Post(
                id: postID,
                authorId: authorID,
                type: type,
                title: "性能动态 \(String(format: "%03d", index + 1)) · \(type.label)",
                body: detail,
                location: index.isMultiple(of: 3) ? "青岛羽球中心" : nil,
                createdAt: Date(timeIntervalSince1970: 1_800_000_000 - Double(index * 60)),
                visibility: .public,
                media: [PostMedia(
                    mediaAssetId: mediaID,
                    sortOrder: 0,
                    aspectRatio: ratios[index % ratios.count],
                    thumbnailPath: thumbnailPath,
                    playbackPath: nil,
                    hlsPlaybackPath: supportsPlayback ? hlsPath : nil,
                    proxyPlaybackPath: nil,
                    durationSeconds: supportsPlayback ? 12 : nil,
                    variant: supportsPlayback ? .communityPlayback : .thumbnail
                )],
                statistics: PostStatistics(
                    likeCount: 20 + index,
                    commentCount: index % 17,
                    collectCount: index % 11,
                    shareCount: index % 7
                ),
                viewerState: PostViewerState(
                    isLiked: index.isMultiple(of: 13),
                    isCollected: index.isMultiple(of: 17),
                    isFollowingAuthor: index.isMultiple(of: 4)
                ),
                authorName: "性能球友 \(index % 9 + 1)",
                authorVerified: index.isMultiple(of: 8),
                tags: [type.label, index.isMultiple(of: 2) ? "训练" : "高光"],
                summary: detail,
                sourceBadge: "性能验收",
                publicationStatus: .published,
                moderationState: .visible,
                rankReason: "DEBUG 120 条长列表验收"
            )
        }
    }
}
#endif

final class CommunityFeedCacheStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let prefix: String

    init(defaults: UserDefaults = .standard, prefix: String = "kwils.community.feed.cache") {
        self.defaults = defaults
        self.prefix = prefix
    }

    func load(tab: CommunityPrimaryTab, filter: CommunityFeedFilter = .all) -> PagedResult<Post>? {
        guard let data = defaults.data(forKey: key(for: tab, filter: filter)) else { return nil }
        return try? JSONDecoder().decode(PagedResult<Post>.self, from: data)
    }

    func save(_ page: PagedResult<Post>, tab: CommunityPrimaryTab, filter: CommunityFeedFilter = .all) {
        guard let data = try? JSONEncoder().encode(page) else { return }
        defaults.set(data, forKey: key(for: tab, filter: filter))
    }

    private func key(for tab: CommunityPrimaryTab, filter: CommunityFeedFilter) -> String {
        "\(prefix).\(tab.rawValue).\(filter.cacheKey)"
    }
}

@MainActor
@Observable
final class CommunityFeedViewModel {
    struct FeedBucket {
        var items: [Post] = []
        var nextCursor: String?
        var hasMore = true
        var state: FeedLoadState = .loadingSkeleton
        var errorMessage: String?
        var isLoading = false
        var isLoadingMore = false
    }

    private(set) var ephemeralNotice: String?
    private(set) var viewerID: UUID?

    private var buckets: [CommunityPrimaryTab: FeedBucket] = Dictionary(
        uniqueKeysWithValues: CommunityPrimaryTab.allCases.map { ($0, FeedBucket()) }
    )
    private var details: [UUID: CommunityPostDetail] = [:]
    private var pendingLikeIDs = Set<UUID>()
    private var pendingCollectIDs = Set<UUID>()
    private var pendingFollowIDs = Set<UUID>()
    private var pendingCommentIDs = Set<UUID>()
    private var pendingDetailIDs = Set<UUID>()
    private var pendingModerationActions = Set<String>()
    private var requestVersions: [CommunityPrimaryTab: Int] = [:]
    private var activeFilter: CommunityFeedFilter = .all
    private let repository: FeedRepository
    private let cacheStore: CommunityFeedCacheStore
    private let context: CommunityFeedContext
    private let realtimeClient: APIClient
    private var hasConfigured = false
    @ObservationIgnored private var realtimeTask: Task<Void, Never>?

    init(
        cacheStore: CommunityFeedCacheStore = CommunityFeedCacheStore(),
        context: CommunityFeedContext = CommunityFeedContext()
    ) {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        if environment["KWILS_COMMUNITY_QA"] == "1" || environment["KWILS_COMMUNITY_PERF_QA"] == "1" {
            self.repository = CommunityQAFeedRepository()
        } else {
            self.repository = LiveFeedRepository(context: context)
        }
        #else
        self.repository = LiveFeedRepository(context: context)
        #endif
        self.cacheStore = cacheStore
        self.context = context
        self.realtimeClient = APIClient()
    }

    init(
        repository: FeedRepository,
        cacheStore: CommunityFeedCacheStore = CommunityFeedCacheStore(),
        context: CommunityFeedContext = CommunityFeedContext(),
        realtimeClient: APIClient = APIClient()
    ) {
        self.repository = repository
        self.cacheStore = cacheStore
        self.context = context
        self.realtimeClient = realtimeClient
    }

    func beginRealtimeUpdates() {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        guard environment["KWILS_COMMUNITY_QA"] != "1", environment["KWILS_COMMUNITY_PERF_QA"] != "1" else { return }
        #endif
        guard realtimeTask == nil else { return }
        realtimeTask = Task { @MainActor [weak self] in
            var retryDelaySeconds: UInt64 = 2
            while !Task.isCancelled {
                guard let self else { return }
                do {
                    for try await event in self.realtimeClient.eventStream("/community/realtime") {
                        if Task.isCancelled { return }
                        self.applyRealtimeEvent(event)
                        retryDelaySeconds = 2
                    }
                } catch {
                    if Task.isCancelled { return }
                }
                try? await Task.sleep(nanoseconds: retryDelaySeconds * 1_000_000_000)
                retryDelaySeconds = min(30, retryDelaySeconds * 2)
            }
        }
    }

    func endRealtimeUpdates() {
        realtimeTask?.cancel()
        realtimeTask = nil
    }

    func configureIfNeeded(primaryCity: String?) {
        context.primaryCity = primaryCity
        guard !hasConfigured else { return }
        hasConfigured = true
        for tab in CommunityPrimaryTab.allCases {
            if let cached = cacheStore.load(tab: tab, filter: activeFilter) {
                buckets[tab]?.items = cached.items
                buckets[tab]?.nextCursor = cached.nextCursor
                buckets[tab]?.hasMore = cached.hasMore
                buckets[tab]?.state = cached.items.isEmpty ? .loadingSkeleton : .loaded
            }
        }
    }

    func setFilter(_ filter: CommunityFeedFilter) {
        guard filter != activeFilter else { return }
        activeFilter = filter
        for tab in CommunityPrimaryTab.allCases {
            requestVersions[tab, default: 0] += 1
            if let cached = cacheStore.load(tab: tab, filter: filter) {
                buckets[tab] = FeedBucket(
                    items: cached.items,
                    nextCursor: cached.nextCursor,
                    hasMore: cached.hasMore,
                    state: cached.items.isEmpty ? .loadingSkeleton : .loaded
                )
            } else {
                buckets[tab] = FeedBucket()
            }
        }
    }

    func loadViewerIdentity() async {
        guard viewerID == nil else { return }
        if let profile = try? await repository.fetchViewerProfile() {
            viewerID = profile.id
        }
    }

    func posts(for tab: CommunityPrimaryTab) -> [Post] {
        buckets[tab]?.items ?? []
    }

    func state(for tab: CommunityPrimaryTab) -> FeedLoadState {
        buckets[tab]?.state ?? .loadingSkeleton
    }

    func errorMessage(for tab: CommunityPrimaryTab) -> String? {
        buckets[tab]?.errorMessage
    }

    func isLoading(tab: CommunityPrimaryTab) -> Bool {
        buckets[tab]?.isLoading == true
    }

    func isLoadingMore(tab: CommunityPrimaryTab) -> Bool {
        buckets[tab]?.isLoadingMore == true
    }

    func post(id: UUID) -> Post? {
        if let detail = details[id] {
            return detail.post
        }
        for tab in CommunityPrimaryTab.allCases {
            if let match = buckets[tab]?.items.first(where: { $0.id == id }) {
                return match
            }
        }
        return nil
    }

    func comments(for postID: UUID) -> [Comment] {
        details[postID]?.comments ?? []
    }

    func reload(tab: CommunityPrimaryTab) async {
        requestVersions[tab, default: 0] += 1
        let requestVersion = requestVersions[tab, default: 0]
        let requestFilter = activeFilter
        var bucket = buckets[tab] ?? FeedBucket()
        if bucket.items.isEmpty {
            bucket.state = .loadingSkeleton
        } else {
            bucket.state = .refreshing
        }
        bucket.isLoading = true
        bucket.errorMessage = nil
        buckets[tab] = bucket

        do {
            let page = try await fetchPage(tab: tab, cursor: nil, filter: requestFilter)
            guard requestVersion == requestVersions[tab], requestFilter == activeFilter else { return }
            apply(page: page, to: tab, filter: requestFilter, mode: .replace)
        } catch {
            guard requestVersion == requestVersions[tab], requestFilter == activeFilter else { return }
            handle(error: error, tab: tab, preservingCache: true)
        }
    }

    func loadNextPage(tab: CommunityPrimaryTab) async {
        guard var bucket = buckets[tab], !bucket.isLoadingMore, bucket.hasMore else { return }
        let requestVersion = requestVersions[tab, default: 0]
        let requestFilter = activeFilter
        bucket.isLoadingMore = true
        buckets[tab] = bucket
        do {
            let page = try await fetchPage(tab: tab, cursor: bucket.nextCursor, filter: requestFilter)
            guard requestVersion == requestVersions[tab], requestFilter == activeFilter else { return }
            apply(page: page, to: tab, filter: requestFilter, mode: .append)
        } catch {
            guard requestVersion == requestVersions[tab], requestFilter == activeFilter else { return }
            bucket = buckets[tab] ?? bucket
            bucket.isLoadingMore = false
            bucket.errorMessage = friendlyMessage(for: error)
            buckets[tab] = bucket
            showNotice(bucket.errorMessage)
        }
    }

    func loadPostDetail(postID: UUID) async -> Bool {
        guard pendingDetailIDs.insert(postID).inserted else { return false }
        defer { pendingDetailIDs.remove(postID) }
        do {
            let detail = try await repository.fetchPostDetail(postID: postID)
            details[postID] = detail
            replace(post: detail.post)
            return true
        } catch {
            showNotice(friendlyMessage(for: error))
            return false
        }
    }

    func toggleLike(postID: UUID) async {
        guard !pendingLikeIDs.contains(postID), let rollback = capture(postID: postID) else { return }
        pendingLikeIDs.insert(postID)
        mutate(postID: postID) { post in
            post.viewerState.isLiked.toggle()
            post.statistics.likeCount = max(0, post.statistics.likeCount + (post.viewerState.isLiked ? 1 : -1))
        }
        defer { pendingLikeIDs.remove(postID) }

        do {
            let post = try await repository.toggleLike(postID: postID)
            replace(post: post)
            await CommunityTelemetryClient.shared.record(.like, postID: postID)
        } catch {
            restore(rollback)
            showNotice(friendlyMessage(for: error))
        }
    }

    func toggleCollect(postID: UUID) async {
        guard !pendingCollectIDs.contains(postID), let rollback = capture(postID: postID) else { return }
        pendingCollectIDs.insert(postID)
        mutate(postID: postID) { post in
            post.viewerState.isCollected.toggle()
            post.statistics.collectCount = max(0, post.statistics.collectCount + (post.viewerState.isCollected ? 1 : -1))
        }
        defer { pendingCollectIDs.remove(postID) }

        do {
            let post = try await repository.toggleCollect(postID: postID)
            replace(post: post)
            await CommunityTelemetryClient.shared.record(.collect, postID: postID)
        } catch {
            restore(rollback)
            showNotice(friendlyMessage(for: error))
        }
    }

    func toggleFollow(authorID: UUID) async {
        guard !pendingFollowIDs.contains(authorID) else { return }
        let rollback = captureAuthorFollow(authorID: authorID)
        pendingFollowIDs.insert(authorID)
        let next = !(post(id: rollback.firstPostID ?? UUID())?.viewerState.isFollowingAuthor ?? false)
        updateFollowState(authorID: authorID, isFollowing: next)
        defer { pendingFollowIDs.remove(authorID) }

        do {
            let result = try await repository.toggleFollow(authorID: authorID)
            updateFollowState(authorID: result.authorID, isFollowing: result.isFollowing)
            await CommunityTelemetryClient.shared.record(.follow, postID: nil, context: ["authorId": authorID.uuidString])
        } catch {
            restoreAuthorFollow(rollback)
            showNotice(friendlyMessage(for: error))
        }
    }

    func addComment(postID: UUID, body: String) async -> Bool {
        let clean = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, pendingCommentIDs.insert(postID).inserted else { return false }
        defer { pendingCommentIDs.remove(postID) }
        do {
            let detail = try await repository.addComment(postID: postID, body: clean)
            details[postID] = detail
            replace(post: detail.post)
            return true
        } catch {
            showNotice(friendlyMessage(for: error))
            return false
        }
    }

    func report(postID: UUID, reason: ReportReason, detail: String = "") async -> Bool {
        let actionKey = "report:\(postID.uuidString)"
        guard pendingModerationActions.insert(actionKey).inserted else { return false }
        defer { pendingModerationActions.remove(actionKey) }
        do {
            try await repository.report(postID: postID, reason: reason, detail: detail)
            showNotice("举报已提交审核。")
            return true
        } catch {
            showNotice(friendlyMessage(for: error))
            return false
        }
    }

    func hide(postID: UUID) async -> Bool {
        let actionKey = "hide:\(postID.uuidString)"
        guard pendingModerationActions.insert(actionKey).inserted else { return false }
        defer { pendingModerationActions.remove(actionKey) }
        do {
            try await repository.hide(postID: postID)
            remove(postID: postID)
            showNotice("已隐藏这条内容。")
            return true
        } catch {
            showNotice(friendlyMessage(for: error))
            return false
        }
    }

    func block(authorID: UUID) async -> Bool {
        let actionKey = "block:\(authorID.uuidString)"
        guard pendingModerationActions.insert(actionKey).inserted else { return false }
        defer { pendingModerationActions.remove(actionKey) }
        do {
            try await repository.block(authorID: authorID)
            for post in CommunityPrimaryTab.allCases.flatMap({ buckets[$0]?.items ?? [] }) where post.authorId == authorID {
                remove(postID: post.id)
            }
            showNotice("已屏蔽该用户。")
            return true
        } catch {
            showNotice(friendlyMessage(for: error))
            return false
        }
    }

    func delete(postID: UUID) async -> Bool {
        let actionKey = "delete:\(postID.uuidString)"
        guard pendingModerationActions.insert(actionKey).inserted else { return false }
        defer { pendingModerationActions.remove(actionKey) }
        do {
            let result = try await repository.delete(postID: postID)
            remove(postID: postID)
            showNotice(result.originalRecordingPreserved
                ? "帖子已删除，原始录像仍保留在你的资产中。"
                : "帖子已删除。服务端未确认原始录像的保留状态，请在我的资产中核对。")
            return true
        } catch {
            showNotice(friendlyMessage(for: error))
            return false
        }
    }

    func prepend(_ post: Post) {
        for tab in [CommunityPrimaryTab.recommend, .latest] {
            var bucket = buckets[tab] ?? FeedBucket()
            bucket.items.removeAll { $0.id == post.id }
            bucket.items.insert(post, at: 0)
            bucket.state = .loaded
            buckets[tab] = bucket
            cacheStore.save(
                PagedResult(items: bucket.items, nextCursor: bucket.nextCursor, hasMore: bucket.hasMore),
                tab: tab,
                filter: activeFilter
            )
        }
    }

    func clearNotice() {
        ephemeralNotice = nil
    }

    private func applyRealtimeEvent(_ event: APIEventStreamMessage) {
        guard event.type == "community.post_stats.updated",
              let postIDText = event.data?.postId,
              let postID = UUID(uuidString: postIDText),
              let commentCount = event.data?.commentCount else { return }
        mutate(postID: postID) { post in
            post.statistics.commentCount = max(0, commentCount)
        }
    }

    private enum ApplyMode {
        case replace
        case append
    }

    private func fetchPage(
        tab: CommunityPrimaryTab,
        cursor: String?,
        filter: CommunityFeedFilter
    ) async throws -> PagedResult<Post> {
        switch tab {
        case .recommend:
            try await repository.fetchRecommended(cursor: cursor, filter: filter)
        case .following:
            try await repository.fetchFollowing(cursor: cursor, filter: filter)
        case .nearby:
            try await repository.fetchNearby(cursor: cursor, filter: filter)
        case .latest:
            try await repository.fetchLatest(cursor: cursor, filter: filter)
        }
    }

    private func apply(
        page: PagedResult<Post>,
        to tab: CommunityPrimaryTab,
        filter: CommunityFeedFilter,
        mode: ApplyMode
    ) {
        var bucket = buckets[tab] ?? FeedBucket()
        let merged: [Post]
        switch mode {
        case .replace:
            merged = page.items
        case .append:
            merged = dedupe(bucket.items + page.items)
        }
        bucket.items = merged
        bucket.nextCursor = page.nextCursor
        bucket.hasMore = page.hasMore
        bucket.errorMessage = nil
        bucket.isLoading = false
        bucket.isLoadingMore = false
        bucket.state = merged.isEmpty ? .empty : .loaded
        buckets[tab] = bucket
        cacheStore.save(
            PagedResult(items: merged, nextCursor: page.nextCursor, hasMore: page.hasMore),
            tab: tab,
            filter: filter
        )
    }

    private func handle(error: Error, tab: CommunityPrimaryTab, preservingCache: Bool) {
        var bucket = buckets[tab] ?? FeedBucket()
        bucket.isLoading = false
        bucket.isLoadingMore = false
        bucket.errorMessage = friendlyMessage(for: error)
        if preservingCache, !bucket.items.isEmpty {
            bucket.state = .offlineWithCache
        } else if let cached = cacheStore.load(tab: tab, filter: activeFilter), !cached.items.isEmpty {
            bucket.items = cached.items
            bucket.nextCursor = cached.nextCursor
            bucket.hasMore = cached.hasMore
            bucket.state = .offlineWithCache
        } else {
            bucket.state = .error
        }
        buckets[tab] = bucket
        showNotice(bucket.errorMessage)
    }

    private func replace(post: Post) {
        for tab in CommunityPrimaryTab.allCases {
            guard var bucket = buckets[tab] else { continue }
            if let index = bucket.items.firstIndex(where: { $0.id == post.id }) {
                bucket.items[index] = post
                buckets[tab] = bucket
                cacheStore.save(
                    PagedResult(items: bucket.items, nextCursor: bucket.nextCursor, hasMore: bucket.hasMore),
                    tab: tab,
                    filter: activeFilter
                )
            }
        }
        if var detail = details[post.id] {
            detail.post = post
            details[post.id] = detail
        }
    }

    private func remove(postID: UUID) {
        details[postID] = nil
        for tab in CommunityPrimaryTab.allCases {
            guard var bucket = buckets[tab] else { continue }
            bucket.items.removeAll { $0.id == postID }
            buckets[tab] = bucket
            cacheStore.save(
                PagedResult(items: bucket.items, nextCursor: bucket.nextCursor, hasMore: bucket.hasMore),
                tab: tab,
                filter: activeFilter
            )
        }
    }

    private func updateFollowState(authorID: UUID, isFollowing: Bool) {
        for tab in CommunityPrimaryTab.allCases {
            guard var bucket = buckets[tab] else { continue }
            var changed = false
            for index in bucket.items.indices where bucket.items[index].authorId == authorID {
                bucket.items[index].viewerState.isFollowingAuthor = isFollowing
                changed = true
            }
            if changed {
                buckets[tab] = bucket
                cacheStore.save(
                    PagedResult(items: bucket.items, nextCursor: bucket.nextCursor, hasMore: bucket.hasMore),
                    tab: tab,
                    filter: activeFilter
                )
            }
        }
        for key in details.keys where details[key]?.post.authorId == authorID {
            details[key]?.post.viewerState.isFollowingAuthor = isFollowing
        }
    }

    private func mutate(postID: UUID, _ mutation: (inout Post) -> Void) {
        for tab in CommunityPrimaryTab.allCases {
            guard var bucket = buckets[tab], let index = bucket.items.firstIndex(where: { $0.id == postID }) else { continue }
            mutation(&bucket.items[index])
            buckets[tab] = bucket
        }
        if var detail = details[postID] {
            mutation(&detail.post)
            details[postID] = detail
        }
    }

    private struct PostRollback {
        var perTab: [CommunityPrimaryTab: Post] = [:]
        var detail: CommunityPostDetail?
    }

    private struct FollowRollback {
        var firstPostID: UUID?
        var states: [UUID: Bool]
    }

    private func capture(postID: UUID) -> PostRollback? {
        var rollback = PostRollback()
        for tab in CommunityPrimaryTab.allCases {
            if let post = buckets[tab]?.items.first(where: { $0.id == postID }) {
                rollback.perTab[tab] = post
            }
        }
        rollback.detail = details[postID]
        return rollback.perTab.isEmpty && rollback.detail == nil ? nil : rollback
    }

    private func restore(_ rollback: PostRollback) {
        for (tab, post) in rollback.perTab {
            guard var bucket = buckets[tab], let index = bucket.items.firstIndex(where: { $0.id == post.id }) else { continue }
            bucket.items[index] = post
            buckets[tab] = bucket
        }
        if let detail = rollback.detail {
            details[detail.post.id] = detail
        }
    }

    private func captureAuthorFollow(authorID: UUID) -> FollowRollback {
        var states: [UUID: Bool] = [:]
        var firstPostID: UUID?
        for tab in CommunityPrimaryTab.allCases {
            guard let bucket = buckets[tab] else { continue }
            for post in bucket.items where post.authorId == authorID {
                states[post.id] = post.viewerState.isFollowingAuthor
                firstPostID = firstPostID ?? post.id
            }
        }
        return FollowRollback(firstPostID: firstPostID, states: states)
    }

    private func restoreAuthorFollow(_ rollback: FollowRollback) {
        for (postID, state) in rollback.states {
            mutate(postID: postID) { post in
                post.viewerState.isFollowingAuthor = state
            }
        }
    }

    private func dedupe(_ posts: [Post]) -> [Post] {
        var seen = Set<UUID>()
        return posts.filter { seen.insert($0.id).inserted }
    }

    private func showNotice(_ message: String?) {
        guard let message, !message.isEmpty else { return }
        ephemeralNotice = message
    }
}

actor ImagePipeline {
    enum Variant: String, Sendable {
        case thumbnail
        case detail
    }

    static let shared = ImagePipeline()

    private struct LoadedImage: @unchecked Sendable {
        let image: UIImage
        let data: Data
    }

    private struct InFlightRequest {
        let task: Task<LoadedImage, Error>
        var waiters: Set<UUID>
    }

    private let cache = NSCache<NSString, UIImage>()
    private let session: URLSession
    private let tokenProvider: any UserTokenProviding
    private let directory: URL
    private var inFlight: [String: InFlightRequest] = [:]

    init(
        session: URLSession = URLSession(configuration: APIClient.makeDefaultSessionConfiguration()),
        tokenProvider: any UserTokenProviding = SecureTokenStore.shared,
        directory: URL? = nil
    ) {
        self.session = session
        self.tokenProvider = tokenProvider
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.directory = directory ?? base.appendingPathComponent("KwilsCommunityImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
        cache.countLimit = 180
        cache.totalCostLimit = 96 * 1024 * 1024
    }

    func image(for url: URL, variant: Variant) async throws -> UIImage {
        let key = cacheKey(url: url, variant: variant)
        if let cached = cache.object(forKey: key as NSString) {
            return cached
        }
        let fileURL = diskURL(url: url, variant: variant)
        if let data = try? Data(contentsOf: fileURL), let image = UIImage(data: data) {
            cache.setObject(image, forKey: key as NSString, cost: data.count)
            return image
        }

        let waiterID = UUID()
        let task: Task<LoadedImage, Error>
        if var existing = inFlight[key] {
            existing.waiters.insert(waiterID)
            inFlight[key] = existing
            task = existing.task
        } else {
            var request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 20)
            if Self.isBackendURL(url), let token = await tokenProvider.userToken() {
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }
            let session = self.session
            let maxPixel: CGFloat = variant == .thumbnail ? 720 : 1600
            task = Task {
                let (data, response) = try await session.data(for: request)
                try Task.checkCancellation()
                if let response = response as? HTTPURLResponse,
                   !(200...299).contains(response.statusCode) {
                    throw URLError(.badServerResponse)
                }
                guard let image = Self.downsample(data: data, maxPixel: maxPixel) else {
                    throw URLError(.cannotDecodeContentData)
                }
                let storedData = image.jpegData(compressionQuality: 0.86) ?? data
                try? storedData.write(to: fileURL, options: .atomic)
                return LoadedImage(image: image, data: storedData)
            }
            inFlight[key] = InFlightRequest(task: task, waiters: [waiterID])
        }

        do {
            let loaded = try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                Task { await self.cancelWaiter(waiterID, key: key) }
            }
            cache.setObject(loaded.image, forKey: key as NSString, cost: loaded.data.count)
            inFlight.removeValue(forKey: key)
            try Task.checkCancellation()
            return loaded.image
        } catch {
            if !Task.isCancelled {
                inFlight.removeValue(forKey: key)
            }
            throw error
        }
    }

    func prefetch(urls: [URL], variant: Variant) async {
        for url in urls {
            guard !Task.isCancelled else { return }
            _ = try? await image(for: url, variant: variant)
        }
    }

    private func cacheKey(url: URL, variant: Variant) -> String {
        "\(variant.rawValue):\(url.absoluteString)"
    }

    private static func isBackendURL(_ url: URL) -> Bool {
        guard let backend = APIClient.absoluteURL(for: "/") else { return false }
        return url.scheme == backend.scheme && url.host == backend.host && url.port == backend.port
    }

    private func diskURL(url: URL, variant: Variant) -> URL {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8)).compactMap { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent("\(variant.rawValue)-\(digest).jpg")
    }

    private func cancelWaiter(_ waiterID: UUID, key: String) {
        guard var request = inFlight[key] else { return }
        request.waiters.remove(waiterID)
        if request.waiters.isEmpty {
            request.task.cancel()
            inFlight.removeValue(forKey: key)
        } else {
            inFlight[key] = request
        }
    }

    private static func downsample(data: Data, maxPixel: CGFloat) -> UIImage? {
        let options: CFDictionary = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options) else { return nil }
        let downsampleOptions: CFDictionary = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, downsampleOptions) else { return nil }
        return UIImage(cgImage: image)
    }
}

@MainActor
@Observable
final class FeedVideoCoordinator {
    private(set) var activePostID: UUID?
    private(set) var isMuted = true
    var activePlayerCount: Int { players.count }

    private let performanceStore: PlaybackPerformanceStore
    private var players: [UUID: AVPlayer] = [:]
    private var peakConcurrentPlayerCount = 0
    private var activationDates: [UUID: Date] = [:]
    private var firstFrameMilliseconds: [UUID: Int] = [:]
    private var bufferingCounts: [UUID: Int] = [:]
    private var bufferingStartedAt: [UUID: Date] = [:]
    private var bufferingDurationMilliseconds: [UUID: Int] = [:]
    private var firstFrameSignposts: [UUID: PerformanceSignpostToken] = [:]
    private var bufferingSignposts: [UUID: PerformanceSignpostToken] = [:]
    private var playbackObservers: [UUID: NSKeyValueObservation] = [:]
    private(set) var recentPerformanceSamples: [PlaybackPerformanceSample] = []
    @ObservationIgnored
    private var pendingActivationTask: Task<Void, Never>?
    @ObservationIgnored
    private var pendingActivationPostID: UUID?
    @ObservationIgnored
    nonisolated(unsafe) private var endObservers: [UUID: NSObjectProtocol] = [:]
    @ObservationIgnored
    nonisolated(unsafe) private var backgroundObserver: NSObjectProtocol?

    init(performanceStore: PlaybackPerformanceStore = .shared) {
        self.performanceStore = performanceStore
        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.pauseAll()
            }
        }
    }

    deinit {
        pendingActivationTask?.cancel()
        if let backgroundObserver {
            NotificationCenter.default.removeObserver(backgroundObserver)
        }
        for observer in endObservers.values {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func player(for postID: UUID) -> AVPlayer? {
        players[postID]
    }

    func activate(postID: UUID, url: URL) {
        pendingActivationTask?.cancel()
        pendingActivationTask = nil
        pendingActivationPostID = nil
        if activePostID == postID, players[postID] != nil {
            return
        }
        if activePostID != postID {
            pauseAndRelease(except: postID)
            activePostID = postID
        }

        let player: AVPlayer
        if let existing = players[postID] {
            player = existing
        } else {
            let created = AVPlayer(url: url)
            created.isMuted = isMuted
            created.actionAtItemEnd = .none
            players[postID] = created
            activationDates[postID] = Date()
            bufferingCounts[postID] = 0
            bufferingDurationMilliseconds[postID] = 0
            firstFrameSignposts[postID] = PerformanceSignposter.shared.begin(.communityFirstFrame)
            peakConcurrentPlayerCount = max(peakConcurrentPlayerCount, players.count)
            playbackObservers[postID] = created.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
                Task { @MainActor in
                    guard let self else { return }
                    if player.timeControlStatus == .playing,
                       self.firstFrameMilliseconds[postID] == nil,
                       let startedAt = self.activationDates[postID] {
                        self.firstFrameMilliseconds[postID] = max(0, Int(Date().timeIntervalSince(startedAt) * 1_000))
                        if let signpost = self.firstFrameSignposts.removeValue(forKey: postID) {
                            PerformanceSignposter.shared.end(signpost)
                        }
                    }
                    if player.timeControlStatus == .waitingToPlayAtSpecifiedRate {
                        self.beginBuffering(postID: postID)
                    } else {
                        self.finishBuffering(postID: postID)
                    }
                }
            }
            player = created
            endObservers[postID] = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: created.currentItem,
                queue: .main
            ) { [weak created] _ in
                created?.seek(to: .zero)
                created?.play()
                Task { await CommunityTelemetryClient.shared.record(.videoComplete, postID: postID) }
            }
        }

        player.isMuted = isMuted
        player.play()
    }

    func scheduleActivation(postID: UUID, url: URL, delayNanoseconds: UInt64 = 220_000_000) {
        if activePostID == postID, players[postID] != nil {
            return
        }
        guard pendingActivationPostID != postID else { return }
        pendingActivationTask?.cancel()
        pendingActivationPostID = postID
        pendingActivationTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delayNanoseconds)
            guard !Task.isCancelled,
                  let self,
                  self.pendingActivationPostID == postID else { return }
            self.pendingActivationTask = nil
            self.pendingActivationPostID = nil
            self.activate(postID: postID, url: url)
        }
    }

    func deactivate(postID: UUID) {
        guard activePostID == postID else { return }
        activePostID = nil
        release(postID: postID)
    }

    func pauseAll() {
        pendingActivationTask?.cancel()
        pendingActivationTask = nil
        pendingActivationPostID = nil
        for postID in Array(players.keys) {
            release(postID: postID)
        }
        activePostID = nil
    }

    private func pauseAndRelease(except current: UUID) {
        for postID in Array(players.keys) where postID != current {
            release(postID: postID)
        }
    }

    private func release(postID: UUID) {
        finishBuffering(postID: postID)
        players[postID]?.pause()
        players[postID] = nil
        playbackObservers.removeValue(forKey: postID)?.invalidate()
        if activationDates.removeValue(forKey: postID) != nil {
            if let signpost = firstFrameSignposts.removeValue(forKey: postID) {
                PerformanceSignposter.shared.end(signpost)
            }
            let sample = PlaybackPerformanceSample(
                postId: postID,
                timeToFirstFrameMilliseconds: firstFrameMilliseconds.removeValue(forKey: postID),
                bufferingEventCount: bufferingCounts.removeValue(forKey: postID) ?? 0,
                bufferingDurationMilliseconds: bufferingDurationMilliseconds.removeValue(forKey: postID) ?? 0,
                measuredAt: Date()
            )
            recentPerformanceSamples.append(sample)
            if recentPerformanceSamples.count > 100 {
                recentPerformanceSamples.removeFirst(recentPerformanceSamples.count - 100)
            }
            let peak = peakConcurrentPlayerCount
            Task { await performanceStore.record(sample, concurrentPlayerCount: peak) }
        }
        if let observer = endObservers.removeValue(forKey: postID) {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func beginBuffering(postID: UUID) {
        guard bufferingStartedAt[postID] == nil else { return }
        bufferingStartedAt[postID] = Date()
        bufferingCounts[postID, default: 0] += 1
        bufferingSignposts[postID] = PerformanceSignposter.shared.begin(.communityBuffering)
    }

    private func finishBuffering(postID: UUID) {
        if let startedAt = bufferingStartedAt.removeValue(forKey: postID) {
            bufferingDurationMilliseconds[postID, default: 0] += max(
                0,
                Int(Date().timeIntervalSince(startedAt) * 1_000)
            )
        }
        if let signpost = bufferingSignposts.removeValue(forKey: postID) {
            PerformanceSignposter.shared.end(signpost)
        }
    }
}

@MainActor
@Observable
final class CommunityPostComposerController {
    private let repository: FeedRepository
    private let authRepository: AuthRepository
    private let profileRepository: ProfileRepository
    private let uploadManager: any MediaUploadManaging
    private let draftStore: CommunityComposerDraftStore

    private(set) var state: PostComposerState = .selectingMedia
    private(set) var errorMessage: String?
    private(set) var lastPublishedPost: Post?

    init(
        repository: FeedRepository = LiveFeedRepository(),
        authRepository: AuthRepository = AuthRepository(backend: BackendClient()),
        profileRepository: ProfileRepository = ProfileRepository(backend: BackendClient()),
        uploadManager: any MediaUploadManaging = UploadManager(),
        draftStore: CommunityComposerDraftStore = CommunityComposerDraftStore()
    ) {
        self.repository = repository
        self.authRepository = authRepository
        self.profileRepository = profileRepository
        self.uploadManager = uploadManager
        self.draftStore = draftStore
    }

    var isBusy: Bool {
        switch state {
        case .uploading, .processing, .publishing:
            true
        default:
            false
        }
    }

    func restoreDraft() -> CommunityComposerDraftForm? {
        draftStore.load().map(CommunityComposerDraftForm.init)
    }

    func persistDraft(_ form: CommunityComposerDraftForm) {
        var durableForm = form
        if durableForm.uploadedImageMedia.isEmpty,
           let existing = draftStore.load().map(CommunityComposerDraftForm.init),
           existing.imagePaths == durableForm.imagePaths {
            durableForm.uploadedImageMedia = existing.uploadedImageMedia
        }
        guard durableForm.hasContent else {
            draftStore.clear()
            return
        }
        draftStore.save(durableForm.asPostDraft(status: publicationStatus(for: state), error: errorMessage))
    }

    func clearDraft() {
        draftStore.clear()
    }

    func publish(form: CommunityComposerDraftForm, mediaStore: MediaStore) async {
        guard !isBusy else { return }
        errorMessage = nil
        lastPublishedPost = nil
        var workingForm = form
        if workingForm.uploadedImageMedia.isEmpty,
           let existing = restoreDraft(),
           existing.imagePaths == workingForm.imagePaths {
            workingForm.uploadedImageMedia = existing.uploadedImageMedia
        }

        do {
            guard await authRepository.hasStoredSession() else {
                throw APIError.unauthorized
            }
            _ = try await profileRepository.fetch()

            var remoteVideoID: UUID?
            if let videoURL = form.videoURL {
                if !mediaStore.isOnline {
                    state = .queuedUpload
                    errorMessage = "网络不可用，发布草稿和本地素材已保留。联网后可继续上传。"
                    persistDraft(workingForm)
                    return
                }
                let result = try await prepareAndUploadVideo(url: videoURL, form: workingForm, mediaStore: mediaStore)
                remoteVideoID = result.remoteVideoID
                workingForm.mediaReference = result.reference
            }
            if form.type == .images {
                if !mediaStore.isOnline {
                    state = .queuedUpload
                    errorMessage = "网络不可用，发布草稿和本地素材已保留。联网后可继续上传。"
                    persistDraft(workingForm)
                    return
                }
                workingForm = try await prepareAndUploadImages(form: workingForm, mediaStore: mediaStore)
            }

            state = .ready
            persistDraft(workingForm)
            let payload = CommunityCreatePostPayload(
                type: mapToPostType(workingForm.type),
                title: workingForm.title.trimmingCharacters(in: .whitespacesAndNewlines),
                body: workingForm.body.trimmingCharacters(in: .whitespacesAndNewlines),
                tags: workingForm.tags,
                location: workingForm.location,
                videoId: remoteVideoID,
                mediaReference: workingForm.mediaReference,
                media: workingForm.type == .images ? workingForm.uploadedImageMedia : [],
                visibility: workingForm.visibility
            )
            state = .publishing
            persistDraft(workingForm)
            let post = try await repository.createPost(payload)
            guard post.publicationStatus == .published else {
                throw APIError.rejected("服务端尚未确认帖子发布完成，草稿已保留。", job: nil)
            }
            lastPublishedPost = post
            draftStore.clear()
            state = .completed
        } catch {
            state = .failed
            errorMessage = friendlyMessage(for: error)
            persistDraft(workingForm)
        }
    }

    private func prepareAndUploadImages(
        form: CommunityComposerDraftForm,
        mediaStore: MediaStore
    ) async throws -> CommunityComposerDraftForm {
        guard !form.imagePaths.isEmpty else {
            throw APIError.rejected("请至少选择一张图片。", job: nil)
        }

        var workingForm = form
        workingForm.uploadedImageMedia.removeAll { $0.sortOrder >= form.imagePaths.count }
        state = .uploading
        persistDraft(workingForm)

        for (index, path) in form.imagePaths.enumerated() {
            if workingForm.uploadedImageMedia.contains(where: { $0.sortOrder == index }) {
                continue
            }
            let url = URL(fileURLWithPath: path)
            guard FileManager.default.fileExists(atPath: url.path),
                  let image = UIImage(contentsOfFile: url.path),
                  image.size.width > 0,
                  image.size.height > 0 else {
                throw APIError.rejected("第 \(index + 1) 张图片文件不可用，草稿已保留。", job: nil)
            }
            let asset = mediaStore.ingestImage(
                localURL: url,
                title: "\(form.title) · \(index + 1)"
            )
            let postMedia = try await uploadManager.uploadImageAsset(
                asset,
                sortOrder: index,
                aspectRatio: image.size.width / image.size.height
            )
            mediaStore.markImageUploadCompleted(assetID: asset.id, remoteID: postMedia.mediaAssetId)
            workingForm.uploadedImageMedia.removeAll { $0.sortOrder == index }
            workingForm.uploadedImageMedia.append(postMedia)
            workingForm.uploadedImageMedia.sort { $0.sortOrder < $1.sortOrder }
            persistDraft(workingForm)
        }

        guard workingForm.uploadedImageMedia.count == form.imagePaths.count else {
            throw APIError.rejected("仍有图片未上传完成，帖子未公开。", job: nil)
        }
        return workingForm
    }

    private func prepareAndUploadVideo(
        url: URL,
        form: CommunityComposerDraftForm,
        mediaStore: MediaStore
    ) async throws -> (remoteVideoID: UUID, reference: CommunityMediaReference) {
        guard FileManager.default.fileExists(atPath: url.path),
              let preparedReference = form.mediaReference,
              preparedReference.variant == .communityPlayback,
              let playbackAssetID = preparedReference.playbackAssetID,
              let playbackAsset = mediaStore.asset(playbackAssetID),
              playbackAsset.localURL != nil,
              let sourceAsset = mediaStore.asset(preparedReference.sourceAssetID) else {
            throw APIError.rejected("视频需要先在 Creator Studio 渲染为社区播放版本，原始录像不会直接发布。", job: nil)
        }
        let duration = preparedReference.duration > 0 ? preparedReference.duration : playbackAsset.duration

        state = .uploading
        persistDraft(form)
        mediaStore.updateUploadAuthorization(true)
        _ = mediaStore.startUpload(assetID: playbackAsset.id)
        let remoteVideoID = try await waitForRemoteVideoID(assetID: playbackAsset.id, mediaStore: mediaStore)
        let reference = CommunityMediaReference(
            sourceAssetID: sourceAsset.id,
            playbackAssetID: playbackAsset.id,
            sourceSessionID: preparedReference.sourceSessionID ?? sourceAsset.sessionID,
            sourceHighlightID: preparedReference.sourceHighlightID,
            variant: .communityPlayback,
            localPath: playbackAsset.localPath,
            remoteVideoID: remoteVideoID,
            duration: duration,
            thumbnailPath: preparedReference.thumbnailPath,
            sport: preparedReference.sport
        )
        return (remoteVideoID, reference)
    }

    private func waitForRemoteVideoID(assetID: UUID, mediaStore: MediaStore) async throws -> UUID {
        for _ in 0..<180 {
            if let asset = mediaStore.asset(assetID), let remoteID = asset.remoteID {
                return remoteID
            }
            if let task = mediaStore.uploadTasks.last(where: { $0.assetID == assetID && $0.state == .failed }) {
                throw task.error ?? APIError.rejected("视频上传失败，请稍后重试。", job: nil)
            }
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        throw APIError.rejected("视频上传超时，帖子未公开。", job: nil)
    }

    private func mapToPostType(_ type: CommunityContentType) -> PostType {
        switch type {
        case .video: return .video
        case .images: return .images
        case .training: return .training
        case .highlight: return .highlight
        case .equipmentReview: return .equipmentReview
        case .match: return .matchMoment
        case .article: return .training
        }
    }

    private func publicationStatus(for state: PostComposerState) -> PostPublicationStatus {
        switch state {
        case .uploading, .queuedUpload: .mediaUploading
        case .processing: .processing
        case .ready: .readyToPublish
        case .publishing: .publishing
        case .completed: .published
        case .failed: .failed
        case .selectingMedia, .editing: .draft
        }
    }
}

struct CommunityComposerDraftForm: Codable, Hashable, Sendable {
    var type: CommunityContentType = .video
    var title = ""
    var body = ""
    var tags: [String] = []
    var location: String? = nil
    var videoPath: String? = nil
    var imagePaths: [String] = []
    var uploadedImageMedia: [PostMedia] = []
    var visibility: PostVisibility = .public
    var mediaReference: CommunityMediaReference? = nil

    init(
        type: CommunityContentType = .video,
        title: String = "",
        body: String = "",
        tags: [String] = [],
        location: String? = nil,
        videoPath: String? = nil,
        imagePaths: [String] = [],
        uploadedImageMedia: [PostMedia] = [],
        visibility: PostVisibility = .public,
        mediaReference: CommunityMediaReference? = nil
    ) {
        self.type = type
        self.title = title
        self.body = body
        self.tags = tags
        self.location = location
        self.videoPath = videoPath
        self.imagePaths = imagePaths
        self.uploadedImageMedia = uploadedImageMedia
        self.visibility = visibility
        self.mediaReference = mediaReference
    }

    var videoURL: URL? {
        guard let videoPath else { return nil }
        return URL(fileURLWithPath: videoPath)
    }

    var hasContent: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
        videoPath != nil ||
        !imagePaths.isEmpty
    }

    init(draft: PostDraft) {
        type = Self.communityType(draft.type)
        title = draft.title
        body = draft.caption
        tags = draft.topicNames
        location = draft.location
        videoPath = draft.media?.localPath
        imagePaths = draft.imagePaths ?? []
        uploadedImageMedia = draft.imageMedia ?? []
        visibility = draft.visibility
        mediaReference = draft.media
    }

    func asPostDraft(status: PostPublicationStatus, error: String?) -> PostDraft {
        PostDraft(
            type: Self.postType(type),
            title: title,
            caption: body,
            topicNames: tags,
            location: location,
            visibility: visibility,
            media: mediaReference,
            imagePaths: imagePaths.isEmpty ? nil : imagePaths,
            imageMedia: uploadedImageMedia.isEmpty ? nil : uploadedImageMedia,
            status: status,
            lastError: error
        )
    }

    private static func communityType(_ type: PostType) -> CommunityContentType {
        switch type {
        case .video: .video
        case .images: .images
        case .highlight: .highlight
        case .training: .training
        case .equipmentReview: .equipmentReview
        case .matchMoment: .match
        }
    }

    private static func postType(_ type: CommunityContentType) -> PostType {
        switch type {
        case .video: .video
        case .images: .images
        case .highlight: .highlight
        case .training, .article: .training
        case .equipmentReview: .equipmentReview
        case .match: .matchMoment
        }
    }
}

final class CommunityComposerDraftStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = "kwils.community.composer.draft") {
        self.defaults = defaults
        self.key = key
    }

    func load() -> PostDraft? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(PostDraft.self, from: data)
    }

    func save(_ draft: PostDraft) {
        guard let data = try? JSONEncoder().encode(draft) else { return }
        defaults.set(data, forKey: key)
    }

    func clear() {
        defaults.removeObject(forKey: key)
    }
}

struct ReferenceCommunityView: View {
    @Environment(AppStore.self) private var store
    @Environment(MediaStore.self) private var media

    let openNotifications: () -> Void
    @Binding private var requestedPostID: UUID?

    @State private var selectedPrimaryTab: CommunityPrimaryTab = .recommend
    @State private var selectedCategory: CommunityCategoryTab = .all
    @State private var showComposer = false
    @State private var showSearch = false
    @State private var selectedDetail: ReferenceCommunityDetailSelection?
    @State private var feedModel = CommunityFeedViewModel()
    @State private var videoCoordinator = FeedVideoCoordinator()
    @State private var viewportFrame: CGRect = .zero
    @State private var cardFrames: [UUID: CGRect] = [:]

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
                networkState(
                    icon: "person.crop.circle.badge.exclamationmark",
                    title: "登录后查看真实社区",
                    message: "Community 只显示联网内容，不会用离线种子伪装实时动态。",
                    button: "去登录",
                    action: { store.requestAuthentication("登录后即可浏览 Kwils 社区。") }
                )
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

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        ForEach(CommunityPrimaryTab.allCases, id: \.self) { tab in
                            Button {
                                selectedPrimaryTab = tab
                            } label: {
                                VStack(spacing: 6) {
                                    Text(tab.rawValue)
                                        .font(.system(size: 18, weight: selectedPrimaryTab == tab ? .bold : .semibold))
                                        .foregroundStyle(selectedPrimaryTab == tab ? ReferenceDesign.ink : ReferenceDesign.tertiary)
                                    Capsule()
                                        .fill(selectedPrimaryTab == tab ? ReferenceDesign.limeDark : .clear)
                                        .frame(height: 3)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Text("真正联网的羽球内容社区")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ReferenceDesign.secondary)
                }
                Spacer()
                HStack(spacing: 8) {
                    headerIcon("magnifyingglass", action: { showSearch = true })
                    headerIcon("bell", action: openNotifications)
                }
            }

            Button(action: { showSearch = true }) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                    Text("搜索球友、训练、高光、装备评测")
                    Spacer()
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(ReferenceDesign.secondary)
                .padding(.horizontal, 16)
                .frame(height: 46)
                .background(.white, in: Capsule())
                .overlay { Capsule().stroke(ReferenceDesign.line, lineWidth: 1) }
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 4)
    }

    private func headerIcon(_ systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(ReferenceDesign.ink)
                .frame(width: 42, height: 42)
                .background(.white, in: Circle())
                .overlay { Circle().stroke(ReferenceDesign.line, lineWidth: 1) }
        }
        .buttonStyle(.plain)
    }

    private var categoryTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(CommunityCategoryTab.allCases, id: \.self) { category in
                    Button {
                        selectedCategory = category
                    } label: {
                        Text(category.rawValue)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(selectedCategory == category ? .white : ReferenceDesign.ink)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(selectedCategory == category ? ReferenceDesign.ink : .white, in: Capsule())
                            .overlay {
                                Capsule()
                                    .stroke(selectedCategory == category ? ReferenceDesign.ink : ReferenceDesign.line, lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var trendingTopics: [String] {
        var ordered: [String] = []
        for item in currentPosts.flatMap(\.topics).sorted(by: { $0.postCount > $1.postCount }).map(\.displayName)
        where !item.isEmpty && !ordered.contains(item) {
            ordered.append(item)
        }
        return Array(ordered.prefix(8))
    }

    private var trendingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Trending Topics")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(ReferenceDesign.ink)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(trendingTopics, id: \.self) { topic in
                        Text("#\(topic)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(ReferenceDesign.ink)
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(ReferenceDesign.lime.opacity(0.85), in: Capsule())
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var stateBanner: some View {
        switch feedModel.state(for: selectedPrimaryTab) {
        case .offlineWithCache:
            Label("网络不可用，当前显示缓存内容。", systemImage: "wifi.slash")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.orange)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(.white, in: Capsule())
        default:
            EmptyView()
        }
    }

    private var feedSection: some View {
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

    private var skeletonState: some View {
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

    private var currentPosts: [Post] {
        feedModel.posts(for: selectedPrimaryTab)
    }

    private var feedCards: [CommunityFeedCardModel] {
        currentPosts.map(CommunityFeedCardModel.init).filter(matchesCategory)
    }

    private var masonryColumns: [[MasonryFeedItem]] {
        MasonryColumnAllocator.allocate(
            Array(feedCards.enumerated()).map { MasonryFeedItem(index: $0.offset, card: $0.element) },
            columns: 2,
            spacing: 12,
            estimatedHeight: { $0.card.estimatedHeight(columnWidth: 170) }
        )
    }

    private var autoplayPostID: UUID? {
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

    private func refreshAutoplay() {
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

    private func networkState(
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

private struct CommunityFeedCardView: View {
    let card: CommunityFeedCardModel
    let videoCoordinator: FeedVideoCoordinator
    let autoplay: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                media
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Text(card.contentType.label)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background(ReferenceDesign.ink, in: Capsule())
                        if let duration = card.duration {
                            Text(duration)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(ReferenceDesign.secondary)
                        }
                        Spacer()
                    }

                    Text(card.title)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(ReferenceDesign.ink)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)

                    if !card.summary.isEmpty {
                        Text(card.summary)
                            .font(.system(size: 12))
                            .foregroundStyle(ReferenceDesign.secondary)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                    }

                    if !card.tags.isEmpty {
                        Text(card.tags.prefix(3).map { "#\($0)" }.joined(separator: "  "))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ReferenceDesign.limeDark)
                            .lineLimit(2)
                    }

                    HStack(spacing: 8) {
                        authorAvatar(card.author, size: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(card.author)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(ReferenceDesign.ink)
                                    .lineLimit(1)
                                if card.verified {
                                    Image(systemName: "checkmark.seal.fill")
                                        .font(.system(size: 10))
                                        .foregroundStyle(ReferenceDesign.limeDark)
                                }
                            }
                            Text(card.locationName ?? card.sourceBadge)
                                .font(.system(size: 10))
                                .foregroundStyle(ReferenceDesign.tertiary)
                                .lineLimit(1)
                        }
                        Spacer()
                        HStack(spacing: 4) {
                            Image(systemName: card.liked ? "heart.fill" : "heart")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(card.liked ? .red : ReferenceDesign.tertiary)
                            Text("\(card.likeCount)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(ReferenceDesign.secondary)
                        }
                    }
                }
                .padding(12)
            }
            .background(.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(ReferenceDesign.line, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("kwils.community.card.\(card.id.uuidString.lowercased())")
        .accessibilityLabel("\(card.title)，\(card.author)，\(card.likeCount) 次点赞")
        .onAppear {
            Task {
                await CommunityTelemetryClient.shared.record(
                    .postImpression,
                    postID: card.id,
                    context: ["surface": "community_feed"],
                    deduplicationKey: "impression:\(card.id.uuidString)"
                )
            }
        }
    }

    @ViewBuilder
    private var media: some View {
        ZStack(alignment: .topLeading) {
            Group {
                if autoplay, let url = card.playbackURL {
                    FeedCardVideoView(
                        postID: card.id,
                        thumbnailURL: card.mediaURL,
                        playbackURL: url,
                        coordinator: videoCoordinator,
                        aspectRatio: card.aspectRatio
                    )
                } else if let url = card.mediaURL {
                    CommunityRemoteImage(url: url, variant: .thumbnail) {
                        mediaPlaceholder
                    } failure: {
                        mediaPlaceholder
                    }
                } else {
                    mediaPlaceholder
                }
            }
            .aspectRatio(card.aspectRatio, contentMode: .fit)
            .clipped()

            Text(card.sourceBadge)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(ReferenceDesign.ink)
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(ReferenceDesign.lime, in: Capsule())
                .padding(10)
        }
    }

    private var mediaPlaceholder: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0xEEF4E2), Color(hex: 0xD7E4BF)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: iconName(for: card.contentType))
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(ReferenceDesign.limeDark)
                Spacer()
                Text(card.summary)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(ReferenceDesign.ink)
                    .multilineTextAlignment(.leading)
                    .lineLimit(4)
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private func iconName(for type: CommunityContentType) -> String {
        switch type {
        case .video, .highlight:
            return "play.rectangle.fill"
        case .images:
            return "photo.on.rectangle"
        case .training:
            return "figure.badminton"
        case .equipmentReview:
            return "bag.fill"
        case .match:
            return "trophy.fill"
        case .article:
            return "doc.text.image.fill"
        }
    }
}

private struct FeedCardVideoView: View {
    let postID: UUID
    let thumbnailURL: URL?
    let playbackURL: URL
    let coordinator: FeedVideoCoordinator
    let aspectRatio: CGFloat

    var body: some View {
        ZStack {
            if let thumbnailURL {
                CommunityRemoteImage(url: thumbnailURL, variant: .thumbnail) {
                    videoFallback
                } failure: {
                    videoFallback
                }
            } else {
                videoFallback
            }

            if let player = coordinator.player(for: postID) {
                CommunityPlayerLayerView(player: player)
                    .disabled(true)
                    .onAppear {
                        coordinator.activate(postID: postID, url: playbackURL)
                    }
                    .onDisappear {
                        coordinator.deactivate(postID: postID)
                    }
            }
        }
        .aspectRatio(aspectRatio, contentMode: .fit)
    }

    private var videoFallback: some View {
        ZStack {
            ReferenceDesign.line
            Image(systemName: "play.circle.fill")
                .font(.system(size: 34))
                .foregroundStyle(.white.opacity(0.92))
                .shadow(radius: 16)
        }
    }
}

private struct CommunityPlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> CommunityPlayerView {
        let view = CommunityPlayerView()
        view.playerLayer.videoGravity = .resizeAspectFill
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ view: CommunityPlayerView, context: Context) {
        if view.playerLayer.player !== player {
            view.playerLayer.player = player
        }
    }

    static func dismantleUIView(_ view: CommunityPlayerView, coordinator: Void) {
        view.playerLayer.player = nil
    }
}

private final class CommunityPlayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }
}

private struct ReferenceCommunityDetailView: View {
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

private struct ReferenceCommunitySearch: View {
    @Environment(\.dismiss) private var dismiss

    let openPost: (Post) -> Void

    @State private var query = ""
    @State private var model = CommunitySearchViewModel()

    var body: some View {
        NavigationStack {
            List {
                switch model.state {
                case .queryEmpty:
                    ContentUnavailableView("搜索 Community", systemImage: "magnifyingglass", description: Text("从服务器搜索帖子、话题和用户"))
                case .searching:
                    HStack { Spacer(); ProgressView("搜索中"); Spacer() }
                case .noResults:
                    ContentUnavailableView.search(text: query)
                case .error(let message):
                    ContentUnavailableView {
                        Label("搜索失败", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("重试") { model.retry() }
                            .buttonStyle(.borderedProminent)
                            .tint(ReferenceDesign.ink)
                    }
                case .results(let result):
                    if !result.topics.isEmpty {
                        Section("话题") {
                            ForEach(result.topics) { topic in
                                LabeledContent("#\(topic.displayName)", value: "\(topic.postCount) 篇")
                            }
                        }
                    }
                    if !result.users.isEmpty {
                        Section("用户") {
                            ForEach(result.users) { user in
                                LabeledContent(user.displayName ?? user.nickname, value: "\(user.postCount) 篇")
                            }
                        }
                    }
                    if !result.posts.isEmpty {
                        Section("帖子") {
                        ForEach(result.posts.map { $0.asPost() }) { post in
                        Button {
                            dismiss()
                            openPost(post)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(post.title)
                                    .font(.headline)
                                    .foregroundStyle(ReferenceDesign.ink)
                                Text(post.summary ?? post.body)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "搜索球友、训练、高光、装备")
            .navigationTitle("搜索")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .onChange(of: query) { _, value in model.submit(value) }
        }
    }
}

private struct CommunityRemoteImage<Placeholder: View, Failure: View>: View {
    let url: URL?
    let variant: ImagePipeline.Variant
    let contentMode: ContentMode
    @ViewBuilder let placeholder: () -> Placeholder
    @ViewBuilder let failure: () -> Failure

    @State private var image: UIImage?
    @State private var didFail = false
    @State private var task: Task<Void, Never>?

    init(
        url: URL?,
        variant: ImagePipeline.Variant,
        contentMode: ContentMode = .fill,
        @ViewBuilder placeholder: @escaping () -> Placeholder,
        @ViewBuilder failure: @escaping () -> Failure
    ) {
        self.url = url
        self.variant = variant
        self.contentMode = contentMode
        self.placeholder = placeholder
        self.failure = failure
    }

    var body: some View {
        Group {
            if let image {
                if contentMode == .fit {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                } else {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                }
            } else if didFail {
                failure()
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            load()
        }
        .onDisappear {
            task?.cancel()
            task = nil
        }
    }

    private func load() {
        guard let url else { return }
        task?.cancel()
        didFail = false
        task = Task {
            do {
                let loaded = try await ImagePipeline.shared.image(for: url, variant: variant)
                guard !Task.isCancelled else { return }
                image = loaded
            } catch {
                guard !Task.isCancelled else { return }
                didFail = true
            }
        }
    }
}

struct MasonryColumnAllocator {
    static func allocate<Item>(
        _ items: [Item],
        columns: Int,
        spacing: CGFloat,
        estimatedHeight: (Item) -> CGFloat
    ) -> [[Item]] {
        let columnCount = max(1, columns)
        var result = Array(repeating: [Item](), count: columnCount)
        var heights = Array(repeating: CGFloat.zero, count: columnCount)

        for item in items {
            let target = heights.indices.min(by: { heights[$0] < heights[$1] }) ?? 0
            result[target].append(item)
            heights[target] += max(0, estimatedHeight(item)) + spacing
        }
        return result
    }
}

struct MasonryLayout: Layout {
    let columns: Int
    let spacing: CGFloat

    struct Cache {
        var frames: [CGRect] = []
        var size: CGSize = .zero
    }

    func makeCache(subviews: Subviews) -> Cache {
        Cache()
    }

    func updateCache(_ cache: inout Cache, subviews: Subviews, proposal: ProposedViewSize) {
        let width = proposal.width ?? 0
        let safeColumns = max(1, columns)
        let columnWidth = max(0, (width - CGFloat(safeColumns - 1) * spacing) / CGFloat(safeColumns))
        var columnHeights = Array(repeating: CGFloat.zero, count: safeColumns)
        var frames: [CGRect] = Array(repeating: .zero, count: subviews.count)

        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.init(width: columnWidth, height: nil))
            let targetColumn = columnHeights.enumerated().min(by: { $0.element < $1.element })?.offset ?? 0
            let x = CGFloat(targetColumn) * (columnWidth + spacing)
            let y = columnHeights[targetColumn]
            frames[index] = CGRect(x: x, y: y, width: columnWidth, height: size.height)
            columnHeights[targetColumn] = y + size.height + spacing
        }

        cache.frames = frames
        cache.size = CGSize(width: width, height: max(0, (columnHeights.max() ?? 0) - spacing))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        updateCache(&cache, subviews: subviews, proposal: proposal)
        return cache.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        updateCache(&cache, subviews: subviews, proposal: .init(width: bounds.width, height: proposal.height))
        for index in subviews.indices {
            let frame = cache.frames[index]
            subviews[index].place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: .init(width: frame.width, height: frame.height)
            )
        }
    }
}

private struct CommunityViewportFramePreferenceKey: PreferenceKey {
    static var defaultValue: CGRect = .zero

    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        value = nextValue()
    }
}

private struct CommunityCardFramePreferenceKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]

    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private func authorAvatar(_ name: String, size: CGFloat) -> some View {
    Circle()
        .fill(ReferenceDesign.ink)
        .frame(width: size, height: size)
        .overlay {
            Text(String(name.prefix(1)))
                .font(.system(size: max(9, size * 0.34), weight: .bold))
                .foregroundStyle(.white)
        }
}

private func friendlyMessage(for error: Error) -> String {
    if let apiError = error as? APIError {
        switch apiError {
        case .offline:
            return "网络不可用，请检查连接后重试。"
        case .unauthorized:
            return "登录状态已失效，请重新登录。"
        case .serverUnavailable:
            return "服务暂时不可用，请稍后再试。"
        default:
            return apiError.errorDescription ?? "操作失败，请稍后重试。"
        }
    }
    return (error as? LocalizedError)?.errorDescription ?? "操作失败，请稍后重试。"
}
