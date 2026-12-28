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

    init(first: Post, second: Post) {
        self.first = first
        self.second = second
    }

    func requests() -> [Request] { receivedRequests }
    func commentCallCount() -> Int { commentCalls }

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
    func hide(postID: UUID) async throws {}
    func block(authorID: UUID) async throws {}
    func delete(postID: UUID) async throws {}
}
