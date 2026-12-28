import XCTest
@testable import Kwils

@MainActor
final class CommunityPhase5Tests: XCTestCase {
    func testFilteredCursorPaginationDeduplicatesPosts() async throws {
        let first = Self.post(id: UUID(uuidString: "50000000-0000-0000-0000-000000000001")!)
        let second = Self.post(id: UUID(uuidString: "50000000-0000-0000-0000-000000000002")!)
        let repository = CommunityPhase5RepositorySpy(first: first, second: second)
        let model = CommunityFeedViewModel(
            repository: repository,
            cacheStore: makeCacheStore(),
            realtimeClient: APIClient(baseURL: nil)
        )
        let filter = CommunityFeedFilter(category: "highlight")

        model.setFilter(filter)
        await model.reload(tab: .recommend)
        await model.loadNextPage(tab: .recommend)

        XCTAssertEqual(model.posts(for: .recommend).map(\.id), [first.id, second.id])
        let requests = await repository.requests()
        XCTAssertEqual(requests.map(\.cursor), [nil, "cursor-2"])
        XCTAssertEqual(requests.map(\.filter), [filter, filter])
    }

    func testDuplicateCommentSubmissionCallsRepositoryOnce() async {
        let post = Self.post(id: UUID(uuidString: "50000000-0000-0000-0000-000000000003")!)
        let repository = CommunityPhase5RepositorySpy(first: post, second: post)
        let model = CommunityFeedViewModel(
            repository: repository,
            cacheStore: makeCacheStore(),
            realtimeClient: APIClient(baseURL: nil)
        )
        await model.reload(tab: .recommend)

        async let first: Bool = model.addComment(postID: post.id, body: "同一条评论")
        async let second: Bool = model.addComment(postID: post.id, body: "同一条评论")
        _ = await (first, second)

        let callCount = await repository.commentCallCount()
        XCTAssertEqual(callCount, 1)
        XCTAssertEqual(model.comments(for: post.id).count, 1)
    }

    func testFeedCacheIsScopedByFilter() {
        let cache = makeCacheStore()
        let post = Self.post(id: UUID(uuidString: "50000000-0000-0000-0000-000000000004")!)
        let page = PagedResult(items: [post], nextCursor: nil, hasMore: false)
        let filter = CommunityFeedFilter(category: "training")

        cache.save(page, tab: .latest, filter: filter)

        XCTAssertNil(cache.load(tab: .latest, filter: .all))
        XCTAssertEqual(cache.load(tab: .latest, filter: filter)?.items.map(\.id), [post.id])
    }

    func testCommunityShareLinkUsesSupportedInternalRoute() {
        let postID = UUID(uuidString: "50000000-0000-0000-0000-000000000005")!
        let url = CommunityPostShareLink.url(postID: postID)

        XCTAssertEqual(url.absoluteString, "kwils://post/50000000-0000-0000-0000-000000000005")
        XCTAssertEqual(AppRoute(url: url), AppRoute.post(id: postID))
    }

    // MARK: - Moderation（C30/C32/C40）

    func testHideFailureKeepsPostAndReportsError() async {
        let post = Self.post(id: UUID(uuidString: "50000000-0000-0000-0000-000000000006")!)
        let repository = CommunityPhase5RepositorySpy(first: post, second: post)
        await repository.configure(hideError: APIError.serverUnavailable)
        let model = makeModel(repository)
        await model.reload(tab: .recommend)

        let succeeded = await model.hide(postID: post.id)

        XCTAssertFalse(succeeded)
        XCTAssertEqual(model.posts(for: .recommend).map(\.id), [post.id])
        XCTAssertEqual(model.ephemeralNotice, "服务暂时不可用，请稍后再试。")
    }

    func testBlockRemovesAuthorPostsFromEveryLoadedTab() async {
        let post = Self.post(id: UUID(uuidString: "50000000-0000-0000-0000-000000000007")!)
        let repository = CommunityPhase5RepositorySpy(first: post, second: post)
        let model = makeModel(repository)
        await model.reload(tab: .recommend)
        await model.reload(tab: .latest)

        let succeeded = await model.block(authorID: post.authorId)

        XCTAssertTrue(succeeded)
        XCTAssertTrue(model.posts(for: .recommend).isEmpty)
        XCTAssertTrue(model.posts(for: .latest).isEmpty)
    }

    func testDeleteNoticeClaimsRetentionOnlyWhenServerConfirms() async {
        let post = Self.post(id: UUID(uuidString: "50000000-0000-0000-0000-000000000008")!)
        let repository = CommunityPhase5RepositorySpy(first: post, second: post)
        await repository.configure(deletePreservesOriginal: false)
        let model = makeModel(repository)
        await model.reload(tab: .recommend)

        let succeeded = await model.delete(postID: post.id)

        XCTAssertTrue(succeeded)
        XCTAssertTrue(model.posts(for: .recommend).isEmpty)
        XCTAssertEqual(model.ephemeralNotice?.contains("原始录像仍保留"), false)

        let confirmedRepository = CommunityPhase5RepositorySpy(first: post, second: post)
        let confirmedModel = makeModel(confirmedRepository)
        await confirmedModel.reload(tab: .recommend)
        _ = await confirmedModel.delete(postID: post.id)
        XCTAssertEqual(confirmedModel.ephemeralNotice?.contains("原始录像仍保留"), true)
    }

    // MARK: - Search（C70）

    func testSearchQueryEscapesReservedCharactersAndClampsLength() throws {
        let path = try XCTUnwrap(CommunitySearchQuery.path(for: "  拍+线 & 价格=? #高光  "))
        let components = try XCTUnwrap(URLComponents(string: "https://example.invalid\(path)"))

        XCTAssertEqual(components.path, "/community/search")
        XCTAssertEqual(components.queryItems?.count, 1)
        XCTAssertEqual(components.queryItems?.first?.value, "拍+线 & 价格=? #高光")
        XCTAssertFalse(path.contains("&"))
        XCTAssertFalse(path.contains("+"))
        XCTAssertFalse(path.contains("#"))

        XCTAssertNil(CommunitySearchQuery.path(for: "   "))
        let long = String(repeating: "羽", count: 120)
        XCTAssertEqual(CommunitySearchQuery.normalized(long).count, CommunitySearchQuery.maxLength)
    }

    func testSearchRetryResubmitsLastQueryAfterFailure() async throws {
        let repository = CommunitySearchRepositorySpy()
        let model = CommunitySearchViewModel(repository: repository, debounce: .zero)

        model.submit("杀球")
        try await waitUntil { if case .error = model.state { true } else { false } }

        model.retry()
        try await waitUntil { if case .results = model.state { true } else { false } }

        let queries = await repository.receivedQueries()
        XCTAssertEqual(queries, ["杀球", "杀球"])
    }

    private func makeModel(_ repository: FeedRepository) -> CommunityFeedViewModel {
        CommunityFeedViewModel(
            repository: repository,
            cacheStore: makeCacheStore(),
            realtimeClient: APIClient(baseURL: nil)
        )
    }

    private func waitUntil(
        timeout: Duration = .seconds(2),
        _ condition: @MainActor () -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !condition() {
            guard clock.now < deadline else {
                XCTFail("等待条件超时")
                return
            }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func makeCacheStore() -> CommunityFeedCacheStore {
        let suite = "CommunityPhase5Tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return CommunityFeedCacheStore(defaults: defaults, prefix: "feed")
    }

    private static func post(id: UUID) -> Post {
        Post(
            id: id,
            authorId: UUID(uuidString: "51000000-0000-0000-0000-000000000001")!,
            type: .highlight,
            title: "真实高光",
            body: "测试正文",
            createdAt: Date(timeIntervalSince1970: 1_800_000_000),
            visibility: .public,
            media: [],
            statistics: PostStatistics(likeCount: 0, commentCount: 0, collectCount: 0, shareCount: 0),
            viewerState: PostViewerState(isLiked: false, isCollected: false, isFollowingAuthor: false),
            authorName: "测试球友",
            tags: ["高光"],
            publicationStatus: .published,
            moderationState: .visible
        )
    }
}

private actor CommunityPhase5RepositorySpy: FeedRepository {
    struct Request: Sendable {
        let cursor: String?
        let filter: CommunityFeedFilter
    }

    private let first: Post
    private let second: Post
    private var receivedRequests: [Request] = []
    private var commentCalls = 0
    private var hideError: Error?
    private var deletePreservesOriginal = true

    init(first: Post, second: Post) {
        self.first = first
        self.second = second
    }

    func requests() -> [Request] { receivedRequests }
    func commentCallCount() -> Int { commentCalls }

    func configure(hideError: Error? = nil, deletePreservesOriginal: Bool = true) {
        self.hideError = hideError
        self.deletePreservesOriginal = deletePreservesOriginal
    }

    func fetchRecommended(cursor: String?) async throws -> PagedResult<Post> {
        try await fetchRecommended(cursor: cursor, filter: .all)
    }

    func fetchFollowing(cursor: String?) async throws -> PagedResult<Post> {
        try await fetchFollowing(cursor: cursor, filter: .all)
    }

    func fetchNearby(cursor: String?) async throws -> PagedResult<Post> {
        try await fetchNearby(cursor: cursor, filter: .all)
    }

    func fetchLatest(cursor: String?) async throws -> PagedResult<Post> {
        try await fetchLatest(cursor: cursor, filter: .all)
    }

    func fetchRecommended(cursor: String?, filter: CommunityFeedFilter) async throws -> PagedResult<Post> {
        receivedRequests.append(Request(cursor: cursor, filter: filter))
        if cursor == nil {
            return PagedResult(items: [first], nextCursor: "cursor-2", hasMore: true)
        }
        return PagedResult(items: [first, second], nextCursor: nil, hasMore: false)
    }

    func fetchFollowing(cursor: String?, filter: CommunityFeedFilter) async throws -> PagedResult<Post> {
        try await fetchRecommended(cursor: cursor, filter: filter)
    }

    func fetchNearby(cursor: String?, filter: CommunityFeedFilter) async throws -> PagedResult<Post> {
        try await fetchRecommended(cursor: cursor, filter: filter)
    }

    func fetchLatest(cursor: String?, filter: CommunityFeedFilter) async throws -> PagedResult<Post> {
        try await fetchRecommended(cursor: cursor, filter: filter)
    }

    func fetchPostDetail(postID: UUID) async throws -> CommunityPostDetail {
        CommunityPostDetail(post: first, comments: [])
    }

    func toggleLike(postID: UUID) async throws -> Post { first }
    func toggleCollect(postID: UUID) async throws -> Post { first }
    func toggleFollow(authorID: UUID) async throws -> CommunityFollowResult {
        CommunityFollowResult(authorID: authorID, isFollowing: true)
    }

    func addComment(postID: UUID, body: String) async throws -> CommunityPostDetail {
        commentCalls += 1
        try await Task.sleep(for: .milliseconds(80))
        var post = first
        post.statistics.commentCount = 1
        let comment = Comment(
            id: UUID(), postId: postID, authorId: nil, parentId: nil, body: body,
            createdAt: Date(timeIntervalSince1970: 1_800_000_010), likeCount: 0, authorName: "测试球友"
        )
        return CommunityPostDetail(post: post, comments: [comment])
    }

    func createPost(_ payload: CommunityCreatePostPayload) async throws -> Post { first }
    func fetchViewerProfile() async throws -> RemoteProfile { throw APIError.unauthorized }
    func report(postID: UUID, reason: ReportReason, detail: String) async throws {}
    func hide(postID: UUID) async throws {
        if let hideError { throw hideError }
    }
    func block(authorID: UUID) async throws {}
    func delete(postID: UUID) async throws -> CommunityDeleteResult {
        CommunityDeleteResult(originalRecordingPreserved: deletePreservesOriginal)
    }
}

private actor CommunitySearchRepositorySpy: SearchRepository {
    private var queries: [String] = []

    func receivedQueries() -> [String] { queries }

    func search(query: String) async throws -> CommunitySearchResult {
        queries.append(query)
        if queries.count == 1 { throw APIError.offline }
        return CommunitySearchResult(posts: [], topics: [], users: [
            CommunitySearchUser(
                id: UUID(uuidString: "52000000-0000-0000-0000-000000000001")!,
                nickname: "测试球友", username: nil, displayName: nil, avatarPath: nil, postCount: 1
            )
        ])
    }
}
