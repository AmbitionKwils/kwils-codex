import Foundation
import Observation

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
