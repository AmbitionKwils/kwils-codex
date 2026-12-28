import AVFoundation
import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class AppStore {
    private static let storageKey = "kwils.ios.snapshot.v4"

    private let defaults: UserDefaults
    private let client: APIClient
    private let authRepository: AuthRepository
    private let profileRepository: ProfileRepository
    private let mediaRepository: MediaRepository
    private let subscriptionRepository: SubscriptionRepository
    private let cloudUsageRepository: CloudUsageRepository
    private let authService: AuthService
    private let entitlementCenter: EntitlementService
    var snapshot: AppSnapshot {
        didSet { persist() }
    }
    var notice: String?
    var authState: AuthState = .unknown
    var sessionState: SessionState = .checking
    var authenticationPrompt: AuthenticationPrompt?
    var remoteProfile: RemoteProfile?
    var currentSubscription: RemoteSubscription?
    var cloudVideos: [CloudVideo] = []
    var cloudUsage: CloudUsage?
    var cloudFiles: [CloudFile] = []
    var cloudSpaceError: String?
    var isCloudSpaceLoading = false
    var remoteComments: [CommunityPost.ID: [CommunityComment]] = [:]
    var badmintonNews: [BadmintonNewsItem] = []
    var followingPosts: [CommunityPost] = []
    var communityUsers: [RemoteCommunityUser] = []
    var isFeedLoading = false
    var isFeedLoadingMore = false
    var feedError: String?
    var communityFeedHasMore = true
    var isFollowingFeedLoading = false
    var isFollowingFeedLoadingMore = false
    var followingFeedError: String?
    var followingFeedHasMore = true
    var isCommunityUsersLoading = false
    var communityUsersError: String?
    var isNewsLoading = false
    var newsError: String?
    var isProfileLoading = false
    var profileError: String?
    var referenceExperience: ReferenceExperienceBootstrap?
    var referenceExperienceError: String?
    var isSyncing = false
    private var communityFeedCursor: String? = ""
    private var followingFeedCursor: String? = ""

    init(defaults: UserDefaults = .standard, client: APIClient = APIClient()) {
        let backend = BackendClient(apiClient: client, tokenStore: .shared)
        let authRepository = AuthRepository(backend: backend)
        let profileRepository = ProfileRepository(backend: backend)
        let mediaRepository = MediaRepository(backend: backend)
        let subscriptionRepository = SubscriptionRepository(backend: backend)
        let cloudUsageRepository = CloudUsageRepository(backend: backend)

        self.defaults = defaults
        self.client = client
        self.authRepository = authRepository
        self.profileRepository = profileRepository
        self.mediaRepository = mediaRepository
        self.subscriptionRepository = subscriptionRepository
        self.cloudUsageRepository = cloudUsageRepository
        self.authService = AuthService(repository: authRepository)
        self.entitlementCenter = EntitlementService(repository: subscriptionRepository)
        if
            let data = defaults.data(forKey: Self.storageKey),
            let decoded = try? JSONDecoder().decode(AppSnapshot.self, from: data)
        {
            snapshot = decoded
        } else {
            snapshot = ProductionDefaults.snapshot
        }
        MetricKitDiagnostics.shared.start()
    }

    var recordings: [Recording] { snapshot.recordings }
    var aiTasks: [AIAnalysisTask] { snapshot.aiTasks }
    var shareDrafts: [HighlightShareDraft] { snapshot.shareDrafts }
    var clipExports: [LocalHighlightExport] { snapshot.clipExports }
    var posts: [CommunityPost] { snapshot.posts }
    var comments: [CommunityComment] { snapshot.comments }
    var gear: [GearListing] { snapshot.gear }
    var venues: [Venue] { snapshot.venues }
    var profile: AthleteProfile {
        guard let remoteProfile else { return snapshot.profile }
        let quotaBytes = cloudUsage?.quotaBytes ?? currentSubscription?.cloudQuotaBytes ?? 2_147_483_648
        return AthleteProfile(
            nickname: remoteProfile.nickname,
            level: "Kwils 联网球友",
            badge: "ONLINE",
            cloudUsed: (cloudUsage?.totalBytes ?? cloudVideos.reduce(0) { $0 + $1.sizeBytes }) / 1_000_000,
            cloudTotal: quotaBytes / 1_000_000,
            formScore: 0,
            matches: remoteProfile.videoCount,
            highlights: 0,
            weeklyHours: 0
        )
    }

    var isAuthenticated: Bool {
        if case .authenticated = authState { return true }
        return false
    }

    var grantedEntitlements: Set<AppEntitlement> {
        entitlementCenter.granted
    }

    var pendingUploadCount: Int {
        recordings.filter {
            guard $0.localURL != nil else { return false }
            return $0.effectiveSyncState == .pending || $0.effectiveSyncState == .failed
        }.count
    }

    var highlightCount: Int {
        recordings.filter(\.isHighlight).count
    }

    var activeAITaskCount: Int {
        aiTasks.filter(\.isRunning).count
    }

    func recording(id: Recording.ID) -> Recording? {
        recordings.first { $0.id == id }
    }

    func post(id: CommunityPost.ID) -> CommunityPost? {
        posts.first { $0.id == id }
    }

    func aiTask(for recordingID: Recording.ID) -> AIAnalysisTask? {
        aiTasks.first { $0.recordingID == recordingID }
    }

    func highlightMoment(recordingID: Recording.ID, momentID: HighlightMoment.ID) -> HighlightMoment? {
        aiTask(for: recordingID)?.moments.first { $0.id == momentID }
    }

    func shareDraft(id: HighlightShareDraft.ID) -> HighlightShareDraft? {
        shareDrafts.first { $0.id == id }
    }

    func clipExport(recordingID: Recording.ID, momentID: HighlightMoment.ID) -> LocalHighlightExport? {
        clipExports.first {
            $0.recordingID == recordingID &&
            $0.momentID == momentID &&
            FileManager.default.fileExists(atPath: $0.localURL.path)
        }
    }

    func comments(for postID: CommunityPost.ID) -> [CommunityComment] {
        if let comments = remoteComments[postID] {
            return comments
        }
        return snapshot.comments
            .filter { $0.postID == postID }
            .sorted { $0.createdAt < $1.createdAt }
    }

    @discardableResult
    func addRecording(
        url: URL,
        source: RecordingSource,
        duration: TimeInterval,
        courtName: String,
        title: String? = nil,
        tags: [String]? = nil,
        isHighlight: Bool = false,
        coverURL: URL? = nil,
        sourceHighlightClipID: UUID? = nil,
        aiStatus: String? = nil,
        reviewNotes: String = "",
        captureMode: RecordingCaptureMode? = nil,
        motionReport: MotionReport? = nil,
        liveMarkers: [RecordingMarker]? = nil,
        syncOwner: RecordingSyncOwner? = nil
    ) -> Recording.ID {
        let number = recordings.filter { $0.source != .demo }.count + 1
        let record = Recording(
            id: UUID(),
            title: title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
                ? title!.trimmingCharacters(in: .whitespacesAndNewlines)
                : "Kwils 本地录像 \(number)",
            courtName: courtName.isEmpty ? "未命名球场" : courtName,
            duration: duration,
            createdAt: .now,
            tags: tags ?? ["本地", source.isCapturedVideo ? source.label : "视频导入"],
            source: source,
            captureMode: captureMode,
            localURLString: url.path,
            coverURLString: coverURL?.path,
            isHighlight: isHighlight,
            aiStatus: aiStatus ?? "视频 AI · 同步后可分析",
            scoreline: "待复盘",
            reviewNotes: reviewNotes,
            syncState: .pending,
            syncOwner: syncOwner,
            sourceHighlightClipID: sourceHighlightClipID,
            motionReport: motionReport,
            liveMarkers: liveMarkers
        )
        snapshot.recordings.insert(record, at: 0)
        notice = isHighlight ? "AI 高光已保存到本地录像库" : (source.isCapturedVideo ? "录像已保存" : "视频已导入本地录像库")
        return record.id
    }

    /// Generate a real cover (a frame from the actual video) for one recording.
    func generateCover(for id: Recording.ID) async {
        guard let rec = snapshot.recordings.first(where: { $0.id == id }),
              rec.coverURLString == nil,
              let url = rec.localURL,
              FileManager.default.fileExists(atPath: url.path) else { return }
        guard let path = await Self.makeThumbnail(from: url) else { return }
        if let idx = snapshot.recordings.firstIndex(where: { $0.id == id }) {
            snapshot.recordings[idx].coverURLString = path
        }
    }

    /// Backfill real video-frame covers for any local recordings still missing one.
    func ensureRealCovers() async {
        let targets = snapshot.recordings.filter {
            $0.coverURLString == nil && $0.localURL != nil
        }
        for rec in targets {
            await generateCover(for: rec.id)
        }
    }

    /// Extract a representative frame from a video and save it as a JPEG cover. Returns its path.
    nonisolated static func makeThumbnail(from videoURL: URL) async -> String? {
        let asset = AVURLAsset(url: videoURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 800, height: 800)
        let seconds = (try? await asset.load(.duration).seconds) ?? 0
        let t = CMTime(seconds: max(0.1, (seconds.isFinite ? seconds : 1) * 0.25), preferredTimescale: 600)
        guard let cg = try? await generator.image(at: t).image else { return nil }
        let image = UIImage(cgImage: cg)
        guard let data = image.jpegData(compressionQuality: 0.82) else { return nil }
        do {
            let coverURL = try LocalVideoFiles.makeURL(prefix: "cover", fileExtension: "jpg")
            try data.write(to: coverURL)
            return coverURL.path
        } catch {
            return nil
        }
    }

    func removeRecording(_ id: Recording.ID) {
        guard let index = snapshot.recordings.firstIndex(where: { $0.id == id }) else { return }
        let target = snapshot.recordings[index]
        if let localURL = target.localURL {
            try? FileManager.default.removeItem(at: localURL)
        }
        if let coverURL = target.coverURL {
            try? FileManager.default.removeItem(at: coverURL)
        }
        snapshot.recordings.remove(at: index)
        snapshot.aiTasks.removeAll { $0.recordingID == id }
        snapshot.shareDrafts.removeAll { $0.recordingID == id }
        removeClipExports { $0.recordingID == id }
        notice = "录像记录已从本机移除"
    }

    func updateReviewNotes(recordingID: Recording.ID, notes: String) {
        guard let index = snapshot.recordings.firstIndex(where: { $0.id == recordingID }) else { return }
        snapshot.recordings[index].reviewNotes = notes
        notice = "复盘笔记已保存在本机"
    }

    func startDemoAnalysis(recordingID: Recording.ID) async {
        guard let recordingIndex = snapshot.recordings.firstIndex(where: { $0.id == recordingID }) else { return }
        let recording = snapshot.recordings[recordingIndex]
        let now = Date()
        let task = AIAnalysisTask(
            id: UUID(),
            recordingID: recordingID,
            stage: .reviewReady,
            progress: 1,
            createdAt: now,
            updatedAt: now,
            moments: Self.demoHighlightMoments(for: recording)
        )
        snapshot.aiTasks.removeAll { $0.recordingID == recordingID }
        snapshot.aiTasks.insert(task, at: 0)
        snapshot.recordings[recordingIndex].isHighlight = true
        snapshot.recordings[recordingIndex].aiStatus = "AI 高光 · 已整理 3 个片段"
        notice = "本机演示复盘已生成"
    }

    func createPost(title: String, content: String, category: String) {
        snapshot.posts.insert(
            CommunityPost(
                id: UUID(),
                title: title,
                content: content,
                category: category,
                author: profile.nickname,
                likes: 0,
                comments: 0,
                favorites: 0,
                liked: false,
                favorited: false,
                createdAt: .now,
                badge: "本地草稿发布",
                sportTag: "LOCAL COMMUNITY",
                isSeedData: false
            ),
            at: 0
        )
        notice = "帖子已保存在本机演示社区"
    }

    @discardableResult
    func createShareDraft(
        recordingID: Recording.ID,
        momentID: HighlightMoment.ID,
        title: String,
        caption: String
    ) -> HighlightShareDraft.ID? {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanCaption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            recording(id: recordingID) != nil,
            highlightMoment(recordingID: recordingID, momentID: momentID) != nil,
            !cleanTitle.isEmpty,
            !cleanCaption.isEmpty
        else {
            return nil
        }

        let draft = HighlightShareDraft(
            id: UUID(),
            recordingID: recordingID,
            momentID: momentID,
            title: cleanTitle,
            caption: cleanCaption,
            createdAt: .now,
            stage: .localDraft
        )
        snapshot.shareDrafts.insert(draft, at: 0)
        notice = "高光分享草稿已保存在本机"
        return draft.id
    }

    func publishShareDraftLocally(_ id: HighlightShareDraft.ID) {
        guard
            let draftIndex = snapshot.shareDrafts.firstIndex(where: { $0.id == id }),
            snapshot.shareDrafts[draftIndex].stage == .localDraft,
            let moment = highlightMoment(
                recordingID: snapshot.shareDrafts[draftIndex].recordingID,
                momentID: snapshot.shareDrafts[draftIndex].momentID
            )
        else {
            return
        }

        let draft = snapshot.shareDrafts[draftIndex]
        snapshot.posts.insert(
            CommunityPost(
                id: UUID(),
                title: draft.title,
                content: "\(draft.caption)\n高光时间点 \(moment.timestampText) · 本机演示分享草稿。",
                category: "高光分享",
                author: profile.nickname,
                likes: 0,
                comments: 0,
                favorites: 0,
                liked: false,
                favorited: false,
                createdAt: .now,
                badge: "本机高光草稿",
                sportTag: "LOCAL HIGHLIGHT DRAFT",
                isSeedData: false
            ),
            at: 0
        )
        snapshot.shareDrafts[draftIndex].stage = .postedLocally
        notice = "草稿已加入本机演示社区"
    }

    @discardableResult
    func registerClipExport(
        recordingID: Recording.ID,
        momentID: HighlightMoment.ID,
        localURL: URL,
        duration: TimeInterval
    ) -> LocalHighlightExport? {
        guard
            recording(id: recordingID) != nil,
            highlightMoment(recordingID: recordingID, momentID: momentID) != nil,
            FileManager.default.fileExists(atPath: localURL.path)
        else {
            return nil
        }

        removeClipExports {
            $0.recordingID == recordingID && $0.momentID == momentID
        }
        let clipExport = LocalHighlightExport(
            id: UUID(),
            recordingID: recordingID,
            momentID: momentID,
            localURLString: localURL.path,
            duration: duration,
            createdAt: .now
        )
        snapshot.clipExports.insert(clipExport, at: 0)
        notice = "本机高光片段已导出"
        return clipExport
    }

    func toggleLike(postID: CommunityPost.ID) {
        guard let index = snapshot.posts.firstIndex(where: { $0.id == postID }) else { return }
        snapshot.posts[index].liked.toggle()
        snapshot.posts[index].likes += snapshot.posts[index].liked ? 1 : -1
    }

    func toggleFavorite(postID: CommunityPost.ID) {
        guard let index = snapshot.posts.firstIndex(where: { $0.id == postID }) else { return }
        snapshot.posts[index].favorited.toggle()
        snapshot.posts[index].favorites += snapshot.posts[index].favorited ? 1 : -1
    }

    func addComment(postID: CommunityPost.ID, content: String) {
        let cleanContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            !cleanContent.isEmpty,
            let postIndex = snapshot.posts.firstIndex(where: { $0.id == postID })
        else {
            return
        }
        snapshot.comments.append(
            CommunityComment(
                id: UUID(),
                postID: postID,
                author: profile.nickname,
                content: cleanContent,
                createdAt: .now,
                isSeedData: false
            )
        )
        snapshot.posts[postIndex].comments += 1
        notice = "评论已保存在本机讨论线程"
    }

    func createGearListing(name: String, category: String, price: Int, condition: String, description: String) {
        snapshot.gear.insert(
            GearListing(
                id: UUID(),
                name: name,
                category: category,
                price: price,
                condition: condition,
                seller: profile.nickname,
                description: description.isEmpty ? "来自本地演示社区的羽毛球装备。" : description,
                likes: 0,
                favorited: false,
                createdAt: .now,
                isSeedData: false
            ),
            at: 0
        )
        notice = "装备信息已保存在本机演示社区"
    }

    func toggleFavorite(gearID: GearListing.ID) {
        guard let index = snapshot.gear.firstIndex(where: { $0.id == gearID }) else { return }
        snapshot.gear[index].favorited.toggle()
        snapshot.gear[index].likes += snapshot.gear[index].favorited ? 1 : -1
    }

    func resetDemoData() {
        snapshot = Fixtures.snapshot
        notice = "已恢复本地演示数据"
    }

    func requestAuthentication(_ message: String) {
        #if DEBUG
        // Deterministic UI previews represent an authenticated session. Ignore
        // transient pre-bootstrap auth requests so automation never opens a
        // credential sheet while the signed-in preview is still mounting.
        if ProcessInfo.processInfo.environment["KWILS_PREVIEW"] == "1" { return }
        #endif
        authenticationPrompt = AuthenticationPrompt(message: message)
    }

    func bootstrap() async {
        #if DEBUG
        // Local UI preview only: inject a demo signed-in session so gated tabs
        // (Arena/Replay/Profile) render without entering any credentials.
        if ProcessInfo.processInfo.environment["KWILS_PREVIEW"] == "1" {
            if ProcessInfo.processInfo.environment["KWILS_COMMUNITY_QA"] == "1" {
                let qaSnapshot = Fixtures.snapshot
                snapshot.posts = qaSnapshot.posts.map { source in
                    var post = source
                    post.isSeedData = false
                    post.aiOrganized = true
                    post.aiSummary = post.content
                    post.aiTags = [post.category, "羽毛球"]
                    post.feedReason = "视觉验收数据"
                    return post
                }
                snapshot.comments = qaSnapshot.comments.map { source in
                    var comment = source
                    comment.isSeedData = false
                    return comment
                }
                remoteComments = Dictionary(grouping: snapshot.comments, by: \.postID)
            }
            communityFeedCursor = nil
            communityFeedHasMore = false
            followingFeedCursor = nil
            followingFeedHasMore = false
            authState = .authenticated(
                AuthenticatedUser(
                    id: UUID(),
                    accountNumber: "10000000",
                    profile: RemoteProfile(
                        id: UUID(),
                        accountNumber: "10000000",
                        username: "preview_user",
                        displayName: "Kwils Preview",
                        nickname: "Kwils Preview",
                        avatarPath: nil,
                        bio: "本地预览账号",
                        status: "active",
                        videoCount: 0,
                        postCount: 0,
                        likeCount: 0,
                        createdAt: .now,
                        updatedAt: .now
                    )
                )
            )
            sessionState = .signedIn
            return
        }
        #endif

        await authService.restoreSession()
        syncAuthContext(from: authService.session)
        if !isAuthenticated {
            if case .error(let message) = authState {
                profileError = message
            }
            return
        }
    }

    func refreshReferenceExperience() async {
        do {
            referenceExperience = try await client.get("/experience/bootstrap")
            referenceExperienceError = nil
        } catch {
            referenceExperienceError = friendlyMessage(for: error)
        }
    }

    func login(accountNumber: String, password: String) async throws {
        let session = try await authService.signIn(accountNumber: accountNumber, password: password)
        await completeAuthentication(session, notice: "登录成功")
    }

    func register(accountNumber: String, password: String, nickname: String) async throws {
        let session = try await authService.register(accountNumber: accountNumber, password: password, nickname: nickname)
        await completeAuthentication(session, notice: "注册成功")
    }

    func signInWithApple() async throws {
        let session = try await authService.signInWithApple()
        await completeAuthentication(session, notice: "Apple 登录成功")
    }

    func refreshSession() async {
        await authService.refreshSession()
        syncAuthContext(from: authService.session)
    }

    func updateProfile(
        username: String? = nil,
        displayName: String? = nil,
        avatarPath: String? = nil,
        bio: String? = nil
    ) async throws {
        let updated = try await profileRepository.update(
            UpdateProfileRequest(
                username: username,
                displayName: displayName,
                avatarPath: avatarPath,
                bio: bio
            )
        )
        remoteProfile = updated
        syncAuthContext(
            from: AuthenticatedSession(
                user: AuthenticatedUser(
                    id: updated.id,
                    accountNumber: updated.accountNumber,
                    profile: updated
                ),
                subscription: currentSubscription
            )
        )
    }

    func deleteAccount() async throws {
        guard try await authService.deleteAccount() else {
            notice = "账号删除尚未完成，请稍后重试"
            return
        }
        authState = .guest
        sessionState = .signedOut
        remoteProfile = nil
        currentSubscription = nil
        entitlementCenter.sync(nil)
        cloudVideos = []
        cloudUsage = nil
        cloudFiles = []
        notice = "账号已删除，本地录像仍保留在设备中"
    }

    func logout() async {
        await authService.signOut()
        authState = .guest
        sessionState = .signedOut
        remoteProfile = nil
        currentSubscription = nil
        entitlementCenter.sync(nil)
        cloudVideos = []
        cloudUsage = nil
        cloudFiles = []
        cloudSpaceError = nil
        profileError = nil
        snapshot.posts = []
        remoteComments = [:]
        badmintonNews = []
        followingPosts = []
        communityUsers = []
        communityFeedCursor = ""
        communityFeedHasMore = true
        followingFeedCursor = ""
        followingFeedHasMore = true
        newsError = nil
        followingFeedError = nil
        communityUsersError = nil
        notice = "已退出登录，本地录像仍保存在设备中"
    }

    func refreshProfileAndVideos() async {
        guard isAuthenticated else { return }
        isProfileLoading = true
        defer { isProfileLoading = false }
        do {
            async let profile = profileRepository.fetch()
            async let videos = mediaRepository.fetchCloudVideos()
            async let usage = cloudUsageRepository.fetchUsage()
            async let subscription = subscriptionRepository.fetchCurrent()
            let restoredProfile = try await profile
            let restoredSubscription = try await subscription
            remoteProfile = restoredProfile
            cloudVideos = try await videos
            cloudUsage = try? await usage
            currentSubscription = restoredSubscription
            syncAuthContext(
                from: AuthenticatedSession(
                    user: AuthenticatedUser(
                        id: restoredProfile.id,
                        accountNumber: restoredProfile.accountNumber,
                        profile: restoredProfile
                    ),
                    subscription: restoredSubscription
                )
            )
            profileError = nil
        } catch {
            profileError = friendlyMessage(for: error)
            await handleAuthenticationFailure(error)
        }
    }

    // MARK: - 云空间(每用户 2GB:视频 + 图片统一管理)

    func refreshCloudSpace() async {
        guard isAuthenticated else { return }
        #if DEBUG
        // 本地 UI 预览:KWILS_CLOUD_DEMO=1 注入演示数据(发布版无此分支)
        if ProcessInfo.processInfo.environment["KWILS_CLOUD_DEMO"] == "1" {
            let gb2 = 2 * 1024 * 1024 * 1024
            cloudUsage = CloudUsage(videoBytes: 734_003_200, fileBytes: 18_874_368, totalBytes: 752_877_568,
                                    quotaBytes: gb2, availableBytes: gb2 - 752_877_568, videoCount: 3, fileCount: 2)
            cloudFiles = [
                CloudFile(id: UUID(), type: "video", title: "周末双打 · 3号场", sizeBytes: 412_000_000, mimeType: "video/mp4", createdAt: .now, thumbUrl: "", fileUrl: ""),
                CloudFile(id: UUID(), type: "video", title: "AI 高光 · 连续防守", sizeBytes: 201_003_200, mimeType: "video/mp4", createdAt: .now.addingTimeInterval(-86_400), thumbUrl: "", fileUrl: ""),
                CloudFile(id: UUID(), type: "image", title: "球场合影", sizeBytes: 12_582_912, mimeType: "image/jpeg", createdAt: .now.addingTimeInterval(-172_800), thumbUrl: "", fileUrl: ""),
                CloudFile(id: UUID(), type: "video", title: "训练 · 反手多球", sizeBytes: 121_000_000, mimeType: "video/mp4", createdAt: .now.addingTimeInterval(-259_200), thumbUrl: "", fileUrl: ""),
                CloudFile(id: UUID(), type: "image", title: "战术板截图", sizeBytes: 6_291_456, mimeType: "image/png", createdAt: .now.addingTimeInterval(-345_600), thumbUrl: "", fileUrl: ""),
            ]
            cloudSpaceError = nil
            return
        }
        #endif
        isCloudSpaceLoading = true
        defer { isCloudSpaceLoading = false }
        do {
            async let usage = cloudUsageRepository.fetchUsage()
            async let files = cloudUsageRepository.fetchFiles()
            cloudUsage = try await usage
            cloudFiles = try await files
            cloudSpaceError = nil
        } catch {
            cloudSpaceError = friendlyMessage(for: error)
            await handleAuthenticationFailure(error)
        }
    }

    /// 上传图片到云空间;超出 2GB 服务端拒绝并给出明确提示。
    func uploadImageToCloud(data: Data, mimeType: String, title: String) async {
        guard isAuthenticated else {
            requestAuthentication("登录后即可使用云空间。"); return
        }
        do {
            _ = try await mediaRepository.uploadImage(data: data, mimeType: mimeType, title: title)
            notice = "图片已存入云空间"
            await refreshCloudSpace()
        } catch {
            cloudSpaceError = friendlyMessage(for: error)
            notice = cloudSpaceError
        }
    }

    // MARK: - 直播中继(服务器转推 + 自动存档)

    /// 取本人专属中继推流地址(rtmp://host/live/<key>)。
    /// 返回 Result,把后端 APIError 透出给调用方,用于区分 未登录/后端不可用/请求失败 等明确状态。
    func fetchLiveIngest() async -> Result<LiveIngest, APIError> {
        guard isAuthenticated else {
            requestAuthentication("登录后即可使用 Kwils 云中继直播。")
            return .failure(.unauthorized)
        }
        do {
            let ingest: LiveIngest = try await client.get("/live/ingest")
            return .success(ingest)
        } catch {
            notice = friendlyMessage(for: error)
            await handleAuthenticationFailure(error)
            return .failure((error as? APIError) ?? .serverUnavailable)
        }
    }

    /// 把某平台的推流码同步到服务器,由中继代为转推。返回错误文案(nil = 成功)。
    func syncRestreamTarget(platform: String, server: String, streamKey: String) async -> String? {
        guard isAuthenticated else {
            requestAuthentication("登录后即可配置云端转推。"); return "未登录"
        }
        do {
            let _: RestreamTargetsResponse = try await client.put(
                "/live/restream",
                body: RestreamUpsertRequest(platform: platform, server: server, streamKey: streamKey, enabled: true)
            )
            return nil
        } catch {
            return friendlyMessage(for: error)
        }
    }

    /// 取云端图片内容(带鉴权;视频行用公开封面接口,不走这里)。
    func cloudImageData(_ file: CloudFile) async -> Data? {
        guard isAuthenticated, !file.isVideo else { return nil }
        return try? await mediaRepository.downloadImageData(path: file.fileUrl)
    }

    /// 统一删除云空间文件(视频或图片)。
    func deleteCloudFile(_ file: CloudFile) async {
        guard isAuthenticated else { return }
        do {
            try await cloudUsageRepository.deleteFile(id: file.id)
            notice = file.isVideo ? "云端视频已删除" : "云端图片已删除"
            await refreshCloudSpace()
            if file.isVideo { await refreshProfileAndVideos() }
        } catch {
            cloudSpaceError = friendlyMessage(for: error)
            notice = cloudSpaceError
        }
    }

    func refreshCommunityFeed() async {
        await loadCommunityFeedPage(reset: true)
    }

    func loadNextCommunityFeedPage() async {
        await loadCommunityFeedPage(reset: false)
    }

    func refreshFollowingFeed() async {
        await loadFollowingFeedPage(reset: true)
    }

    func loadNextFollowingFeedPage() async {
        await loadFollowingFeedPage(reset: false)
    }

    func refreshCommunityUsers() async {
        guard isAuthenticated else { return }
        isCommunityUsersLoading = true
        defer { isCommunityUsersLoading = false }
        do {
            communityUsers = try await client.get("/community/users")
            communityUsersError = nil
        } catch {
            communityUsersError = friendlyMessage(for: error)
            await handleAuthenticationFailure(error)
        }
    }

    func refreshBadmintonNews() async {
        guard isAuthenticated else { return }
        isNewsLoading = true
        defer { isNewsLoading = false }
        do {
            badmintonNews = try await client.get("/community/news")
            newsError = nil
        } catch {
            newsError = friendlyMessage(for: error)
            await handleAuthenticationFailure(error)
        }
    }

    func toggleRemoteLike(postID: CommunityPost.ID) async {
        let rollback = capturePostRollback(postID: postID)
        applyOptimisticLike(postID: postID)
        do {
            let post: CommunityPost = try await client.post("/posts/\(postID)/like", body: EmptyRequest())
            replaceRemotePost(post)
        } catch {
            restorePostRollback(rollback)
            notice = friendlyMessage(for: error)
            await handleAuthenticationFailure(error)
        }
    }

    func toggleRemoteFavorite(postID: CommunityPost.ID) async {
        let rollback = capturePostRollback(postID: postID)
        applyOptimisticFavorite(postID: postID)
        do {
            let post: CommunityPost = try await client.post("/posts/\(postID)/favorite", body: EmptyRequest())
            replaceRemotePost(post)
        } catch {
            restorePostRollback(rollback)
            notice = friendlyMessage(for: error)
            await handleAuthenticationFailure(error)
        }
    }

    func toggleFollow(userID: RemoteCommunityUser.ID) async {
        guard let existingUser = communityUsers.first(where: { $0.id == userID }) else { return }
        let previousUsers = communityUsers
        let previousFollowingPosts = followingPosts
        let previousPosts = snapshot.posts
        let nextFollowing = !existingUser.isFollowing
        var optimisticUser = existingUser
        optimisticUser = RemoteCommunityUser(
            id: optimisticUser.id,
            nickname: optimisticUser.nickname,
            postCount: optimisticUser.postCount,
            isFollowing: nextFollowing,
            createdAt: optimisticUser.createdAt
        )
        replaceCommunityUser(optimisticUser)
        updateFollowState(authorID: optimisticUser.id, isFollowing: nextFollowing)
        if !nextFollowing {
            followingPosts.removeAll { $0.authorId == optimisticUser.id }
        }
        do {
            let user: RemoteCommunityUser = try await client.post(
                "/community/users/\(userID)/follow",
                body: EmptyRequest()
            )
            replaceCommunityUser(user)
            updateFollowState(authorID: user.id, isFollowing: user.isFollowing)
            await refreshFollowingFeed()
            notice = user.isFollowing ? "已关注 \(user.nickname)" : "已取消关注 \(user.nickname)"
        } catch {
            communityUsers = previousUsers
            followingPosts = previousFollowingPosts
            snapshot.posts = previousPosts
            notice = friendlyMessage(for: error)
            await handleAuthenticationFailure(error)
        }
    }

    func loadPostDetail(postID: CommunityPost.ID) async {
        do {
            let detail: PostDetailResponse = try await client.get("/posts/\(postID)")
            replaceRemotePost(detail.post)
            remoteComments[postID] = detail.comments
        } catch {
            notice = friendlyMessage(for: error)
            await handleAuthenticationFailure(error)
        }
    }

    func addRemoteComment(postID: CommunityPost.ID, content: String) async {
        do {
            let detail: PostDetailResponse = try await client.post(
                "/posts/\(postID)/comment",
                body: AddCommentRequest(content: content)
            )
            replaceRemotePost(detail.post)
            remoteComments[postID] = detail.comments
        } catch {
            notice = friendlyMessage(for: error)
            await handleAuthenticationFailure(error)
        }
    }

    func syncPendingRecordings() async {
        guard isAuthenticated, !isSyncing else {
            if !isAuthenticated, pendingUploadCount > 0 {
                notice = "录像已保存在本机，登录后可同步"
            }
            return
        }
        isSyncing = true
        defer { isSyncing = false }

        let pendingIDs = recordings.compactMap { recording -> Recording.ID? in
            guard recording.localURL != nil, recording.syncOwner != .mediaPipeline else { return nil }
            return recording.effectiveSyncState == .uploaded ? nil : recording.id
        }
        guard !pendingIDs.isEmpty else { return }
        for id in pendingIDs {
            guard
                let index = snapshot.recordings.firstIndex(where: { $0.id == id }),
                let localURL = snapshot.recordings[index].localURL
            else {
                continue
            }
            snapshot.recordings[index].syncState = .uploading
            do {
                let uploaded = try await client.uploadVideo(
                    at: localURL,
                    title: snapshot.recordings[index].title,
                    courtName: snapshot.recordings[index].courtName,
                    duration: snapshot.recordings[index].duration,
                    highlightClipID: snapshot.recordings[index].sourceHighlightClipID
                )
                snapshot.recordings[index].remoteID = uploaded.id
                snapshot.recordings[index].syncState = .uploaded
            } catch {
                snapshot.recordings[index].syncState = .failed
                let reason = (error as? LocalizedError)?.errorDescription ?? "网络连接失败"
                notice = "同步失败：\(reason)"
                await handleAuthenticationFailure(error)
                break
            }
        }
        await refreshProfileAndVideos()
        if pendingUploadCount == 0 {
            notice = "录像已同步到 Kwils 本地服务"
        }
    }

    func applyMediaPipelineStates(_ states: [RecordingPipelineState]) {
        guard !states.isEmpty else { return }
        let statesByID = Dictionary(uniqueKeysWithValues: states.map { ($0.recordingID, $0) })
        var updated = snapshot.recordings
        var changed = false

        for index in updated.indices {
            guard
                updated[index].syncOwner == .mediaPipeline,
                let state = statesByID[updated[index].id]
            else { continue }

            if updated[index].remoteID != state.remoteID {
                updated[index].remoteID = state.remoteID
                changed = true
            }
            if updated[index].effectiveSyncState != state.syncState {
                updated[index].syncState = state.syncState
                changed = true
            }
            let previousPhase = updated[index].pipelinePhase
            if previousPhase != state.phase {
                updated[index].pipelinePhase = state.phase
                changed = true
            }
            if updated[index].pipelineProgress != state.progress {
                updated[index].pipelineProgress = state.progress
                changed = true
            }
            if previousPhase != state.phase {
                if state.phase.isFailure {
                    notice = "录像处理遇到问题，可在回放中查看原因并重试"
                } else if state.phase == .ready, previousPhase != nil {
                    notice = "视频 AI 已完成，可查看回放结果"
                }
            }
        }

        if changed { snapshot.recordings = updated }
    }

    /// Force a fresh upload of one recording to the CURRENT server (ignores cached
    /// remoteID/sync state). Fixes stale ids left over from a previous server.
    func forceReupload(recordingID: Recording.ID) async -> UUID? {
        guard isAuthenticated,
              let index = snapshot.recordings.firstIndex(where: { $0.id == recordingID }),
              let localURL = snapshot.recordings[index].localURL else { return nil }
        do {
            let uploaded = try await client.uploadVideo(
                at: localURL,
                title: snapshot.recordings[index].title,
                courtName: snapshot.recordings[index].courtName,
                duration: snapshot.recordings[index].duration,
                highlightClipID: snapshot.recordings[index].sourceHighlightClipID
            )
            snapshot.recordings[index].remoteID = uploaded.id
            snapshot.recordings[index].syncState = .uploaded
            persist()
            return uploaded.id
        } catch {
            await handleAuthenticationFailure(error)
            return nil
        }
    }

    /// Repair: force a fresh upload of every local recording to the CURRENT server.
    /// Fixes stale remoteIDs left over from a previous server (e.g. old LAN host).
    func resyncAllToCloud() async {
        guard isAuthenticated else {
            requestAuthentication("登录后可重新同步到云端。"); return
        }
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        var fixed = 0
        for rec in recordings where rec.localURL != nil {
            if await forceReupload(recordingID: rec.id) != nil { fixed += 1 }
        }
        await refreshProfileAndVideos()
        notice = fixed > 0 ? "已重新同步 \(fixed) 段录像到云端。" : "没有可同步的本地录像。"
    }

    /// Delete one cloud video (owner-only) and refresh the cloud list.
    func deleteCloudVideo(id: UUID) async {
        guard isAuthenticated else {
            requestAuthentication("登录后可管理云端视频。"); return
        }
        do {
            try await mediaRepository.deleteVideo(id: id)
            await refreshProfileAndVideos()
            notice = "已删除云端视频。"
        } catch {
            notice = (error as? LocalizedError)?.errorDescription ?? "删除失败，请稍后重试。"
        }
    }

    /// Kwils' signature move: after a recording is saved, automatically upload it,
    /// generate the AI highlight on the server, and drop the finished reel into the
    /// library — no manual step. Silent best-effort (manual generation still available).
    func autoGenerateHighlight(recordingID: Recording.ID) async {
        guard isAuthenticated, let rec0 = recording(id: recordingID), rec0.localURL != nil else { return }
        var rec = rec0
        if rec.remoteID == nil {
            await syncPendingRecordings()
            if let r = recording(id: recordingID) { rec = r }
        }
        var videoId = rec.remoteID
        if videoId == nil { videoId = await forceReupload(recordingID: recordingID) }
        guard let vid = videoId else { return }

        notice = "正在自动生成 AI 高光…"
        do {
            let request = VideoAIStageRequest(
                videoId: vid, localRecordingId: rec.id, targetDurationSeconds: 30,
                title: "\(rec.title) AI 高光", filterStyle: "match"
            )
            let result: VideoAIStageResponse = try await client.post("/api/ai/auto-edit", body: request)
            guard let clipID = result.clip?.id else { return }
            let data = try await client.downloadData("/api/ai/highlight-clips/\(clipID)/file")
            let out = try LocalVideoFiles.makeURL(prefix: "ai-highlight", fileExtension: "mp4")
            try data.write(to: out, options: .atomic)
            var coverURL: URL?
            if let coverData = try? await client.downloadData("/api/ai/highlight-clips/\(clipID)/cover"),
               let dest = try? LocalVideoFiles.makeURL(prefix: "ai-cover", fileExtension: "jpg") {
                try? coverData.write(to: dest, options: .atomic)
                coverURL = dest
            }
            let dur = result.durationSeconds ?? result.clip?.durationSeconds ?? rec.duration
            _ = addRecording(
                url: out, source: .importVideo, duration: dur, courtName: rec.courtName,
                title: result.clip?.title ?? "\(rec.title) AI 高光",
                tags: ["AI高光", "自动剪辑"], isHighlight: true, coverURL: coverURL,
                sourceHighlightClipID: clipID, aiStatus: "AI 高光 · 已导出",
                reviewNotes: "录完自动生成。"
            )
            await syncPendingRecordings()
            notice = "✨ AI 高光已自动生成，去资料库查看"
        } catch {
            // Silent: the original recording is safe; user can still generate manually in 复盘.
        }
    }

    /// Batch delete cloud videos. Refreshes once at the end.
    func deleteCloudVideos(ids: [UUID]) async {
        guard isAuthenticated, !ids.isEmpty else { return }
        var deleted = 0
        for id in ids {
            do {
                try await mediaRepository.deleteVideo(id: id)
                deleted += 1
            } catch {
                continue
            }
        }
        await refreshProfileAndVideos()
        notice = "已删除 \(deleted) 个云端视频。"
    }

    private func persist() {
        guard let encoded = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(encoded, forKey: Self.storageKey)
    }

    private static func demoHighlightMoments(for recording: Recording) -> [HighlightMoment] {
        let sourceDuration = max(1, recording.duration)
        let clipDuration = min(14, max(4, sourceDuration / 5))
        let maxStart = max(0, sourceDuration - clipDuration)
        let starts = [0.18, 0.48, 0.76].map { min(maxStart, sourceDuration * $0) }
        let titles = ["连续防守后的反击", "网前抢点", "局末连续得分"]
        let reasons = [
            "演示标签 · 多拍回合转入主动进攻",
            "演示标签 · 前场衔接节奏清晰",
            "演示标签 · 回合强度较高"
        ]

        return zip(starts, zip(titles, reasons)).map { start, metadata in
            HighlightMoment(
                id: UUID(),
                timestamp: start,
                duration: min(clipDuration, sourceDuration - start),
                title: metadata.0,
                reason: metadata.1
            )
        }
    }

    private func completeAuthentication(_ session: AuthenticatedSession, notice: String) async {
        syncAuthContext(from: session)
        authenticationPrompt = nil
        self.notice = notice
        await refreshProfileAndVideos()
        await refreshCommunityFeed()
        await syncPendingRecordings()
    }

    private func syncAuthContext(from session: AuthenticatedSession?) {
        authState = authService.state
        switch authState {
        case .unknown, .loading:
            sessionState = .checking
        case .guest, .error:
            sessionState = .signedOut
        case .authenticated:
            sessionState = .signedIn
        }

        remoteProfile = session?.user.profile
        currentSubscription = session?.subscription
        entitlementCenter.sync(session?.subscription)
    }

    private func loadCommunityFeedPage(reset: Bool) async {
        guard isAuthenticated else { return }
        if reset {
            communityFeedCursor = ""
            communityFeedHasMore = true
            feedError = nil
        }
        guard communityFeedHasMore, let cursor = communityFeedCursor, !(reset ? isFeedLoading : isFeedLoadingMore) else { return }
        if reset {
            isFeedLoading = true
        } else {
            isFeedLoadingMore = true
        }
        defer {
            if reset {
                isFeedLoading = false
            } else {
                isFeedLoadingMore = false
            }
        }
        do {
            let encoded = cursor.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            let page: CommunityFeedPage = try await client.get("/community/feed?cursor=\(encoded)&limit=14")
            if reset {
                snapshot.posts = page.items
            } else {
                mergeCommunityPosts(page.items, into: &snapshot.posts)
            }
            communityFeedCursor = page.nextCursor
            communityFeedHasMore = page.hasMore
            feedError = nil
            if reset {
                await refreshCommunityUsers()
            }
        } catch {
            feedError = friendlyMessage(for: error)
            await handleAuthenticationFailure(error)
        }
    }

    private func loadFollowingFeedPage(reset: Bool) async {
        guard isAuthenticated else { return }
        if reset {
            followingFeedCursor = ""
            followingFeedHasMore = true
            followingFeedError = nil
        }
        guard followingFeedHasMore, let cursor = followingFeedCursor, !(reset ? isFollowingFeedLoading : isFollowingFeedLoadingMore) else { return }
        if reset {
            isFollowingFeedLoading = true
        } else {
            isFollowingFeedLoadingMore = true
        }
        defer {
            if reset {
                isFollowingFeedLoading = false
            } else {
                isFollowingFeedLoadingMore = false
            }
        }
        do {
            let encoded = cursor.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            async let page: CommunityFeedPage = client.get("/community/following/feed?cursor=\(encoded)&limit=14")
            async let users: [RemoteCommunityUser] = client.get("/community/users")
            let feedPage = try await page
            if reset {
                followingPosts = feedPage.items
            } else {
                mergeCommunityPosts(feedPage.items, into: &followingPosts)
            }
            followingFeedCursor = feedPage.nextCursor
            followingFeedHasMore = feedPage.hasMore
            communityUsers = try await users
            followingFeedError = nil
            communityUsersError = nil
        } catch {
            let message = friendlyMessage(for: error)
            followingFeedError = message
            communityUsersError = message
            await handleAuthenticationFailure(error)
        }
    }

    private func replaceRemotePost(_ post: CommunityPost) {
        if let index = snapshot.posts.firstIndex(where: { $0.id == post.id }) {
            snapshot.posts[index] = post
        } else {
            snapshot.posts.insert(post, at: 0)
        }
        if let index = followingPosts.firstIndex(where: { $0.id == post.id }) {
            followingPosts[index] = post
        }
    }

    private func replaceCommunityUser(_ user: RemoteCommunityUser) {
        if let index = communityUsers.firstIndex(where: { $0.id == user.id }) {
            communityUsers[index] = user
        } else {
            communityUsers.insert(user, at: 0)
        }
    }

    private func updateFollowState(authorID: UUID, isFollowing: Bool) {
        for index in snapshot.posts.indices where snapshot.posts[index].authorId == authorID {
            snapshot.posts[index].followingAuthor = isFollowing
        }
        for index in followingPosts.indices where followingPosts[index].authorId == authorID {
            followingPosts[index].followingAuthor = isFollowing
        }
    }

    private func mergeCommunityPosts(_ page: [CommunityPost], into target: inout [CommunityPost]) {
        let existingIDs = Set(target.map(\.id))
        target.append(contentsOf: page.filter { !existingIDs.contains($0.id) })
    }

    private struct PostRollback {
        var snapshotPost: CommunityPost?
        var followingPost: CommunityPost?
    }

    private func capturePostRollback(postID: CommunityPost.ID) -> PostRollback {
        PostRollback(
            snapshotPost: snapshot.posts.first(where: { $0.id == postID }),
            followingPost: followingPosts.first(where: { $0.id == postID })
        )
    }

    private func restorePostRollback(_ rollback: PostRollback) {
        if let post = rollback.snapshotPost, let index = snapshot.posts.firstIndex(where: { $0.id == post.id }) {
            snapshot.posts[index] = post
        }
        if let post = rollback.followingPost, let index = followingPosts.firstIndex(where: { $0.id == post.id }) {
            followingPosts[index] = post
        }
    }

    private func applyOptimisticLike(postID: CommunityPost.ID) {
        mutatePost(postID: postID) { post in
            post.liked.toggle()
            post.likes = max(0, post.likes + (post.liked ? 1 : -1))
        }
    }

    private func applyOptimisticFavorite(postID: CommunityPost.ID) {
        mutatePost(postID: postID) { post in
            post.favorited.toggle()
            post.favorites = max(0, post.favorites + (post.favorited ? 1 : -1))
        }
    }

    private func mutatePost(postID: CommunityPost.ID, _ mutation: (inout CommunityPost) -> Void) {
        if let index = snapshot.posts.firstIndex(where: { $0.id == postID }) {
            mutation(&snapshot.posts[index])
        }
        if let index = followingPosts.firstIndex(where: { $0.id == postID }) {
            mutation(&followingPosts[index])
        }
    }

    private func friendlyMessage(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "请求失败，请稍后重试。"
    }

    private func handleAuthenticationFailure(_ error: Error) async {
        guard case APIError.unauthorized = error else { return }
        await logout()
        requestAuthentication("登录状态已失效，请重新登录。")
    }

    private func removeClipExports(where shouldRemove: (LocalHighlightExport) -> Bool) {
        let removed = snapshot.clipExports.filter(shouldRemove)
        for clipExport in removed {
            try? FileManager.default.removeItem(at: clipExport.localURL)
        }
        snapshot.clipExports.removeAll(where: shouldRemove)
    }

}
