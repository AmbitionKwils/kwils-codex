import XCTest
import AVFoundation
import CoreLocation
import UIKit
import SwiftUI
@testable import Kwils

@MainActor
final class AppStoreTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "AppStoreTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        if let snapshot = try? JSONEncoder().encode(Fixtures.snapshot) {
            defaults.set(snapshot, forKey: "kwils.ios.snapshot.v4")
        }
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        suiteName = nil
        super.tearDown()
    }

    func testProfessionalCaptureSourcesUseProductionIntegrationPaths() {
        XCTAssertEqual(CaptureSourceIntegrationPolicy.preferredTransport(for: .mobileDevice), .avFoundation)
        XCTAssertEqual(CaptureSourceIntegrationPolicy.preferredTransport(for: .djiCamera), .vendorSDK)
        XCTAssertEqual(CaptureSourceIntegrationPolicy.preferredTransport(for: .industrialCamera), .edgeGateway)
        XCTAssertEqual(CaptureSourceIntegrationPolicy.preferredTransport(for: .venueCamera), .edgeGateway)
        XCTAssertEqual(CaptureSourceDiscovery.serviceType, "_kwils._tcp")
        XCTAssertEqual(RecordingSource.camera.label, "本机录像")
        XCTAssertEqual(RecordingSource.professionalCamera.rawValue, "professional_camera")
        XCTAssertTrue(RecordingSource.professionalCamera.isCapturedVideo)
    }

    func testAPIClientDefaultSessionIsTunedForMobileRecovery() {
        let configuration = APIClient.makeDefaultSessionConfiguration()

        XCTAssertTrue(configuration.waitsForConnectivity)
        XCTAssertEqual(configuration.timeoutIntervalForRequest, 15)
        XCTAssertEqual(configuration.timeoutIntervalForResource, 120)
        XCTAssertEqual(configuration.httpMaximumConnectionsPerHost, 6)
    }

    func testAPIClientRetriesSafeReadOnceAfterConnectionLoss() async throws {
        let lock = NSLock()
        var requestCount = 0
        URLProtocolStub.handler = { request in
            let current = lock.withLock { requestCount += 1; return requestCount }
            if current == 1 { throw URLError(.networkConnectionLost) }
            let response = HTTPURLResponse(
                url: try XCTUnwrap(request.url),
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )
            let data = #"{"success":true,"data":{"value":"ok"},"requestId":"req_retry"}"#.data(using: .utf8)!
            return (try XCTUnwrap(response), data)
        }
        defer { URLProtocolStub.handler = nil }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let client = APIClient(
            baseURL: try XCTUnwrap(URL(string: "https://api.kwils.test")),
            session: URLSession(configuration: configuration),
            tokenProvider: StaticTokenProvider(token: "test-token")
        )

        let response: APIClientTestPayload = try await client.get("/network-retry")

        XCTAssertEqual(response.value, "ok")
        XCTAssertEqual(lock.withLock { requestCount }, 2)
    }

    func testBackendClientPersistsAuthenticationTokenForProtectedRequests() async throws {
        struct AuthenticationCase {
            let endpoint: String
            let token: String
            let authenticate: (BackendClient) async throws -> AuthenticationResponse
        }

        let cases = [
            AuthenticationCase(endpoint: "/auth/login", token: "login-test-token") { backend in
                try await backend.signIn(accountNumber: "12345678", password: "test-password")
            },
            AuthenticationCase(endpoint: "/auth/register", token: "register-test-token") { backend in
                try await backend.register(
                    accountNumber: "12345678",
                    password: "test-password",
                    nickname: "Test User"
                )
            }
        ]

        for testCase in cases {
            let tokenStore = InMemoryTokenStore()
            let lock = NSLock()
            var sessionAuthorization: String?
            URLProtocolStub.handler = { request in
                let response = HTTPURLResponse(
                    url: try XCTUnwrap(request.url),
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: ["Content-Type": "application/json"]
                )
                let profile = """
                {
                  "id":"11111111-1111-1111-1111-111111111111",
                  "accountNumber":"12345678",
                  "username":"test_user",
                  "displayName":"Test User",
                  "nickname":"Test User",
                  "avatarPath":null,
                  "bio":"",
                  "status":"active",
                  "videoCount":0,
                  "postCount":0,
                  "likeCount":0,
                  "createdAt":"2026-08-25T00:00:00Z",
                  "updatedAt":"2026-08-25T00:00:00Z"
                }
                """

                switch request.url?.path {
                case testCase.endpoint:
                    let payload = """
                    {"success":true,"data":{"token":"\(testCase.token)","profile":\(profile),"subscription":null},"requestId":"req_auth"}
                    """.data(using: .utf8)!
                    return (try XCTUnwrap(response), payload)
                case "/auth/session":
                    lock.withLock {
                        sessionAuthorization = request.value(forHTTPHeaderField: "Authorization")
                    }
                    let payload = """
                    {"success":true,"data":{"profile":\(profile),"subscription":null},"requestId":"req_session"}
                    """.data(using: .utf8)!
                    return (try XCTUnwrap(response), payload)
                default:
                    throw APIError.invalidResponse
                }
            }

            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [URLProtocolStub.self]
            let apiClient = APIClient(
                baseURL: try XCTUnwrap(URL(string: "https://api.kwils.test")),
                session: URLSession(configuration: configuration),
                tokenProvider: tokenStore
            )
            let backend = BackendClient(apiClient: apiClient, tokenStore: tokenStore)

            _ = try await testCase.authenticate(backend)
            let storedToken = await tokenStore.userToken()
            XCTAssertEqual(storedToken, testCase.token, testCase.endpoint)
            _ = try await backend.restoreSession()
            XCTAssertEqual(
                lock.withLock { sessionAuthorization },
                "Bearer \(testCase.token)",
                testCase.endpoint
            )

            await tokenStore.clear()
            URLProtocolStub.handler = nil
        }
    }

    func testRecordingCoverLoaderDownsamplesLargeImages() async throws {
        let source = UIGraphicsImageRenderer(size: CGSize(width: 1600, height: 900)).image { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1600, height: 900))
        }
        let data = try XCTUnwrap(source.jpegData(compressionQuality: 0.9))
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("kwils-cover-\(UUID().uuidString).jpg")
        try data.write(to: url, options: .atomic)
        defer { try? FileManager.default.removeItem(at: url) }

        let loadedImage = await RecordingCoverImageLoader.downsample(url: url, maxPixel: 320)
        let image = try XCTUnwrap(loadedImage)

        XCTAssertLessThanOrEqual(max(image.width, image.height), 320)
        XCTAssertGreaterThan(image.width, image.height)
    }

    func testTogglingLikePersistsTheNewCount() {
        let store = AppStore(defaults: defaults)
        let post = store.posts[0]

        store.toggleLike(postID: post.id)

        XCTAssertTrue(store.posts[0].liked)
        XCTAssertEqual(store.posts[0].likes, post.likes + 1)

        let reloaded = AppStore(defaults: defaults)
        XCTAssertTrue(reloaded.posts[0].liked)
        XCTAssertEqual(reloaded.posts[0].likes, post.likes + 1)
    }

    func testCreatePostMarksContentAsLocalDemo() {
        let store = AppStore(defaults: defaults)

        store.createPost(title: "今晚练网前", content: "本机保存的复盘记录。", category: "技术交流")

        XCTAssertEqual(store.posts[0].author, store.profile.nickname)
        XCTAssertFalse(store.posts[0].isSeedData)
        XCTAssertEqual(store.posts[0].badge, "本地草稿发布")
    }

    func testCommunityPostExposesRemoteVideoCoverURLOnlyWhenAvailable() throws {
        let coverURL = try XCTUnwrap(URL(string: "https://api.kwils.cn/videos/video-1/cover"))
        let postWithCover = CommunityPost(
            id: UUID(),
            videoId: UUID(),
            title: "AI 高光",
            content: "三十秒高光片段。",
            category: "高光分享",
            author: "kwils",
            likes: 0,
            comments: 0,
            favorites: 0,
            liked: false,
            favorited: false,
            createdAt: Date(),
            badge: "联网动态",
            sportTag: "BADMINTON",
            hasVideoCover: true,
            videoCoverPath: coverURL.absoluteString,
            isSeedData: false
        )
        var postWithoutCover = postWithCover
        postWithoutCover.hasVideoCover = false

        XCTAssertEqual(postWithCover.videoCoverURL, coverURL)
        XCTAssertNil(postWithoutCover.videoCoverURL)
    }

    func testCreateGearListingDoesNotPretendToBeRemoteCommerce() {
        let store = AppStore(defaults: defaults)

        store.createGearListing(
            name: "训练拍",
            category: "球拍",
            price: 300,
            condition: "训练自用",
            description: ""
        )

        XCTAssertEqual(store.gear[0].seller, store.profile.nickname)
        XCTAssertFalse(store.gear[0].isSeedData)
        XCTAssertEqual(store.gear[0].description, "来自本地演示社区的羽毛球装备。")
    }

    func testFetchLiveIngestRequiresAuthenticationBeforeRequestingRelay() async {
        let store = AppStore(defaults: defaults)

        let result = await store.fetchLiveIngest()

        switch result {
        case .failure(.unauthorized):
            break
        default:
            XCTFail("Expected unauthenticated relay fetch to fail with unauthorized.")
        }
        XCTAssertEqual(store.authenticationPrompt?.message, "登录后即可使用 Kwils 云中继直播。")
    }

    func testFetchLiveIngestReturnsMappedOfflineFailureWithoutPretendingSuccess() async throws {
        URLProtocolStub.handler = { _ in
            throw URLError(.notConnectedToInternet)
        }
        defer { URLProtocolStub.handler = nil }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let store = AppStore(
            defaults: defaults,
            client: APIClient(
                baseURL: try XCTUnwrap(URL(string: "https://api.kwils.test")),
                session: URLSession(configuration: configuration),
                tokenProvider: StaticTokenProvider(token: "test-token")
            )
        )
        authenticate(store)

        let result = await store.fetchLiveIngest()

        switch result {
        case .failure(.offline):
            break
        default:
            XCTFail("Expected relay fetch to surface offline failure.")
        }
        XCTAssertEqual(store.notice, "网络不可用，请检查连接后重试。")
        XCTAssertNil(store.authenticationPrompt)
    }

    func testFetchLiveIngestReturnsServerRelayPayloadOnSuccess() async throws {
        URLProtocolStub.handler = { request in
            let response = HTTPURLResponse(
                url: try XCTUnwrap(request.url),
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )
            let payload = """
            {"success":true,"data":{"server":"rtmp://relay.kwils.test/live","streamKey":"player-001","url":"rtmp://relay.kwils.test/live/player-001"},"requestId":"req_live_ingest"}
            """.data(using: .utf8)!
            return (try XCTUnwrap(response), payload)
        }
        defer { URLProtocolStub.handler = nil }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let store = AppStore(
            defaults: defaults,
            client: APIClient(
                baseURL: try XCTUnwrap(URL(string: "https://api.kwils.test")),
                session: URLSession(configuration: configuration),
                tokenProvider: StaticTokenProvider(token: "test-token")
            )
        )
        authenticate(store)

        let result = await store.fetchLiveIngest()

        switch result {
        case .success(let ingest):
            XCTAssertEqual(ingest.server, "rtmp://relay.kwils.test/live")
            XCTAssertEqual(ingest.streamKey, "player-001")
            XCTAssertEqual(ingest.url, "rtmp://relay.kwils.test/live/player-001")
        default:
            XCTFail("Expected relay fetch to return a valid ingest payload.")
        }
        XCTAssertNil(store.notice)
    }

    func testProfileEntitlementsRequireLoginForVisitorState() {
        let snapshot = ProfileEntitlementSnapshot.resolve(
            authState: .guest,
            subscription: nil,
            cloudUsage: nil,
            grantedEntitlements: [],
            overrides: ProfileDebugOverrides()
        )

        XCTAssertEqual(snapshot.membership, .visitor)
        XCTAssertEqual(snapshot.cloud.state, .loginRequired)
        XCTAssertEqual(snapshot.features.first(where: { $0.id == "cloud" })?.isEnabled, false)
        XCTAssertEqual(snapshot.features.first(where: { $0.id == "highlight" })?.isEnabled, false)
    }

    func testProfileEntitlementsSupportExpiredMembershipAndFullCloudOverride() {
        let expiredAt = Date(timeIntervalSince1970: 1_726_000_000)
        let snapshot = ProfileEntitlementSnapshot.resolve(
            authState: .authenticated(
                AuthenticatedUser(
                    id: UUID(),
                    accountNumber: "10000010",
                    profile: RemoteProfile(
                        id: UUID(),
                        accountNumber: "10000010",
                        username: "expired_user",
                        displayName: "Expired User",
                        nickname: "Expired User",
                        avatarPath: nil,
                        bio: "",
                        status: "active",
                        videoCount: 1,
                        postCount: 0,
                        likeCount: 0,
                        createdAt: Date(timeIntervalSince1970: 1_700_000_000),
                        updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
                    )
                )
            ),
            subscription: makeSubscription(
                status: "expired",
                entitlements: [],
                cloudQuotaBytes: 2048,
                expiresAt: expiredAt
            ),
            cloudUsage: CloudUsage(
                videoBytes: 512,
                fileBytes: 256,
                totalBytes: 768,
                quotaBytes: 2048,
                availableBytes: 1280,
                videoCount: 1,
                fileCount: 1
            ),
            grantedEntitlements: [],
            overrides: ProfileDebugOverrides(
                membership: .expired(expiredAt: expiredAt),
                forceCloudFull: true
            )
        )

        XCTAssertEqual(snapshot.membership, .expired(expiredAt: expiredAt))
        XCTAssertEqual(snapshot.cloud.state, .full)
        XCTAssertEqual(snapshot.cloud.percentage, 100)
        XCTAssertFalse(snapshot.features.contains(where: { $0.id == "highlight" && $0.isEnabled }))
    }

    func testRemoteSubscriptionDecodesExistingBackendPlanIdPayload() throws {
        let payload = """
        {
          "id": "52B2F85D-0E7E-4B54-BCC4-4C9C4E87B2C5",
          "status": "active",
          "planId": "pro_monthly",
          "planName": "Kwils Pro",
          "provider": "app_store",
          "source": "storekit",
          "entitlements": ["aiHighlights", "highQualityExport"],
          "cloudQuotaBytes": 214748364800,
          "startedAt": "2026-08-01T00:00:00Z",
          "expiresAt": "2026-09-01T00:00:00Z",
          "updatedAt": "2026-08-13T00:00:00Z"
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let subscription = try decoder.decode(RemoteSubscription.self, from: payload)

        XCTAssertEqual(subscription.planID, "pro_monthly")
        XCTAssertEqual(subscription.planName, "Kwils Pro")
        XCTAssertEqual(subscription.entitlements, ["aiHighlights", "highQualityExport"])
    }

    func testProfileEntitlementsUseSubscriptionAndGrantedEntitlementsAsSourceOfTruth() {
        let expiresAt = Date(timeIntervalSinceNow: 86_400)
        let subscription = makeSubscription(
            status: "active",
            entitlements: ["aiHighlights", "highQualityExport", "priorityProcessing"],
            cloudQuotaBytes: 214_748_364_800,
            expiresAt: expiresAt
        )
        let snapshot = ProfileEntitlementSnapshot.resolve(
            authState: .authenticated(
                AuthenticatedUser(
                    id: UUID(),
                    accountNumber: "10000011",
                    profile: RemoteProfile(
                        id: UUID(),
                        accountNumber: "10000011",
                        username: "player_one",
                        displayName: "Player One",
                        nickname: "Player One",
                        avatarPath: nil,
                        bio: "",
                        status: "active",
                        videoCount: 4,
                        postCount: 2,
                        likeCount: 8,
                        createdAt: Date(timeIntervalSince1970: 1_700_000_000),
                        updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
                    )
                )
            ),
            subscription: subscription,
            cloudUsage: CloudUsage(
                videoBytes: 10,
                fileBytes: 20,
                totalBytes: 30,
                quotaBytes: 214_748_364_800,
                availableBytes: 214_748_364_770,
                videoCount: 1,
                fileCount: 1
            ),
            grantedEntitlements: [.aiHighlights, .highQualityExport, .priorityProcessing]
        )

        XCTAssertEqual(snapshot.membership, .pro(expiresAt: expiresAt))
        XCTAssertEqual(snapshot.features.first(where: { $0.id == "highlight" })?.isEnabled, true)
        XCTAssertEqual(snapshot.features.first(where: { $0.id == "export" })?.isEnabled, true)
        XCTAssertEqual(snapshot.features.first(where: { $0.id == "service" })?.isEnabled, true)
        XCTAssertEqual(snapshot.cloud.quotaBytes, 214_748_364_800)
    }

    func testProfileAssetSnapshotUsesRealLocalCountsInsteadOfInjectedPlaceholders() {
        let store = AppStore(defaults: defaults)
        let firstPostID = try! XCTUnwrap(store.posts.first?.id)
        let firstGearID = try! XCTUnwrap(store.gear.first?.id)
        store.toggleFavorite(postID: firstPostID)
        store.toggleFavorite(gearID: firstGearID)

        let snapshot = ProfileAssetSnapshot.resolve(store: store)

        XCTAssertEqual(snapshot.works, store.recordings.count)
        XCTAssertEqual(snapshot.favoritePosts, 1)
        XCTAssertEqual(snapshot.favoriteGear, 1)
        XCTAssertFalse(snapshot.gamesConnected)
        XCTAssertFalse(snapshot.ordersConnected)
        XCTAssertFalse(snapshot.hasDevices)
    }

    func testProfileAssetSnapshotCountsActiveDeviceBindingsOnlyWhenAuthenticated() {
        let store = AppStore(defaults: defaults)

        XCTAssertEqual(ProfileAssetSnapshot.resolve(store: store, activeDeviceCount: 2).devices, 0)

        authenticate(store)
        let snapshot = ProfileAssetSnapshot.resolve(store: store, activeDeviceCount: 2)
        XCTAssertEqual(snapshot.devices, 2)
        XCTAssertTrue(snapshot.hasDevices)
    }

    func testBackendAccountDeletionUsesConfirmedDeletionEndpoint() async throws {
        let lock = NSLock()
        var captured: (method: String?, path: String?, body: Data?)
        URLProtocolStub.handler = { request in
            var body = request.httpBody
            if body == nil, let stream = request.httpBodyStream {
                stream.open()
                defer { stream.close() }
                var data = Data()
                var buffer = [UInt8](repeating: 0, count: 1024)
                while stream.hasBytesAvailable {
                    let read = stream.read(&buffer, maxLength: buffer.count)
                    if read <= 0 { break }
                    data.append(buffer, count: read)
                }
                body = data
            }
            lock.withLock { captured = (request.httpMethod, request.url?.path, body) }
            let response = HTTPURLResponse(
                url: try XCTUnwrap(request.url),
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )
            let payload = """
            {"success":true,"data":{"id":"22222222-2222-2222-2222-222222222222","state":"completed"},"requestId":"req_delete"}
            """.data(using: .utf8)!
            return (try XCTUnwrap(response), payload)
        }
        defer { URLProtocolStub.handler = nil }

        let tokenStore = SecureTokenStore(
            service: "com.kwils.tests.delete.\(UUID().uuidString)",
            account: "user-token"
        )
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let apiClient = APIClient(
            baseURL: try XCTUnwrap(URL(string: "https://api.kwils.test")),
            session: URLSession(configuration: configuration),
            tokenProvider: tokenStore
        )
        let backend = BackendClient(apiClient: apiClient, tokenStore: tokenStore)

        let response = try await backend.deleteAccount()

        XCTAssertTrue(response.deleted)
        let request = lock.withLock { captured }
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.path, "/user/account/deletion")
        let body = try XCTUnwrap(request.body)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["confirm"] as? Bool, true)
    }

    func testLogoutClearsCloudStateAlongsideSession() async {
        let store = AppStore(defaults: defaults)
        authenticate(store)
        store.cloudUsage = CloudUsage(
            videoBytes: 100,
            fileBytes: 20,
            totalBytes: 120,
            quotaBytes: 2048,
            availableBytes: 1928,
            videoCount: 1,
            fileCount: 1
        )
        store.cloudFiles = [
            CloudFile(
                id: UUID(),
                type: "video",
                title: "test.mp4",
                sizeBytes: 120,
                mimeType: "video/mp4",
                createdAt: .now,
                thumbUrl: "",
                fileUrl: ""
            )
        ]
        store.cloudSpaceError = "error"
        store.profileError = "profile-error"

        await store.logout()

        XCTAssertFalse(store.isAuthenticated)
        XCTAssertNil(store.cloudUsage)
        XCTAssertTrue(store.cloudFiles.isEmpty)
        XCTAssertNil(store.cloudSpaceError)
        XCTAssertNil(store.profileError)
    }

    func testRemovingLocalRecordingDeletesItsFile() throws {
        let store = AppStore(defaults: defaults)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("video".utf8).write(to: url)

        store.addRecording(url: url, source: .importVideo, duration: 12, courtName: "测试球场")
        let recording = try XCTUnwrap(store.recordings.first)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))

        store.removeRecording(recording.id)

        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertFalse(store.recordings.contains(where: { $0.id == recording.id }))
    }

    func testAddingRecordingPersistsAndDeletesItsLocalCoverFile() throws {
        let store = AppStore(defaults: defaults)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let coverURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).jpg")
        try Data("video".utf8).write(to: url)
        try Data([0xff, 0xd8, 0xff, 0xd9]).write(to: coverURL)

        let recordingID = store.addRecording(
            url: url,
            source: .importVideo,
            duration: 12,
            courtName: "测试球场",
            coverURL: coverURL
        )

        let reloaded = AppStore(defaults: defaults)
        XCTAssertEqual(reloaded.recording(id: recordingID)?.coverURL, coverURL)

        reloaded.removeRecording(recordingID)

        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: coverURL.path))
    }

    func testRecordingCaptureModePersistsAndFeedsReleasePipeline() throws {
        let store = AppStore(defaults: defaults)
        let media = MediaStore(seedIfEmpty: false, monitorConnectivity: false)
        media.isOnline = false
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("training-video".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let recordingID = store.addRecording(
            url: url,
            source: .camera,
            duration: 42,
            courtName: "青岛羽羽中心 · 3号场",
            captureMode: .training
        )

        let recording = try XCTUnwrap(store.recording(id: recordingID))
        XCTAssertEqual(recording.captureMode, .training)
        XCTAssertEqual(media.startReleasePipeline(for: recording).captureMode, .training)

        let reloaded = AppStore(defaults: defaults)
        XCTAssertEqual(reloaded.recording(id: recordingID)?.captureMode, .training)
    }

    func testMediaPipelineOwnedRecordingSkipsLegacyUploader() async throws {
        let lock = NSLock()
        var requestCount = 0
        URLProtocolStub.handler = { _ in
            lock.withLock { requestCount += 1 }
            throw APIError.invalidResponse
        }
        defer { URLProtocolStub.handler = nil }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let store = AppStore(
            defaults: defaults,
            client: APIClient(
                baseURL: try XCTUnwrap(URL(string: "https://api.kwils.test")),
                session: URLSession(configuration: configuration),
                tokenProvider: StaticTokenProvider(token: "test-token")
            )
        )
        authenticate(store)
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        try Data("single-owner".utf8).write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        let recordingID = store.addRecording(
            url: fileURL,
            source: .camera,
            duration: 30,
            courtName: "1号场",
            syncOwner: .mediaPipeline
        )

        await store.syncPendingRecordings()

        XCTAssertEqual(requestCount, 0)
        XCTAssertEqual(store.recording(id: recordingID)?.syncState, .pending)
    }

    func testMediaPipelineStateUpdatesReplayAndPersists() throws {
        let store = AppStore(defaults: defaults)
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        try Data("pipeline-state".utf8).write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }
        let recordingID = store.addRecording(
            url: fileURL,
            source: .camera,
            duration: 30,
            courtName: "1号场",
            syncOwner: .mediaPipeline
        )
        let remoteID = UUID()

        store.applyMediaPipelineStates([
            RecordingPipelineState(
                recordingID: recordingID,
                remoteID: remoteID,
                syncState: .uploaded,
                phase: .aiProcessing,
                progress: 0.42
            )
        ])

        let reloaded = AppStore(defaults: defaults)
        XCTAssertEqual(reloaded.recording(id: recordingID)?.remoteID, remoteID)
        XCTAssertEqual(reloaded.recording(id: recordingID)?.syncState, .uploaded)
        XCTAssertEqual(reloaded.recording(id: recordingID)?.pipelinePhase, .aiProcessing)
        XCTAssertEqual(reloaded.recording(id: recordingID)?.pipelineProgress, 0.42)
    }

    func testSyncPendingAIHighlightUploadsSelectedHighlightClipID() async throws {
        let clipID = UUID()
        let lock = NSLock()
        var uploadedHighlightHeader: String?
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
        try Data("ai-highlight-video".utf8).write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        URLProtocolStub.handler = { request in
            switch request.url?.path {
            case "/videos/upload":
                lock.withLock {
                    uploadedHighlightHeader = request.value(forHTTPHeaderField: "x-highlight-clip-id")
                }
                let payload = """
                {
                  "success": true,
                  "data": {
                    "id": "\(UUID().uuidString)",
                    "title": "AI 高光",
                    "courtName": "测试球场",
                    "duration": 15,
                    "status": "uploaded",
                    "sizeBytes": 18,
                    "createdAt": "2026-06-06T03:00:00Z"
                  },
                  "requestId": "req_upload"
                }
                """.data(using: .utf8)!
                let response = HTTPURLResponse(
                    url: try XCTUnwrap(request.url),
                    statusCode: 201,
                    httpVersion: nil,
                    headerFields: ["Content-Type": "application/json"]
                )
                return (try XCTUnwrap(response), payload)
            case "/user/profile":
                let payload = """
                {
                  "success": true,
                  "data": {
                    "id": "\(UUID().uuidString)",
                    "accountNumber": "10000012",
                    "nickname": "Kwils Player",
                    "videoCount": 1,
                    "postCount": 0,
                    "likeCount": 0,
                    "createdAt": "2026-06-06T03:00:00Z"
                  },
                  "requestId": "req_profile"
                }
                """.data(using: .utf8)!
                let response = HTTPURLResponse(
                    url: try XCTUnwrap(request.url),
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: ["Content-Type": "application/json"]
                )
                return (try XCTUnwrap(response), payload)
            case "/videos":
                let payload = #"{"success":true,"data":[],"requestId":"req_videos"}"#.data(using: .utf8)!
                let response = HTTPURLResponse(
                    url: try XCTUnwrap(request.url),
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: ["Content-Type": "application/json"]
                )
                return (try XCTUnwrap(response), payload)
            default:
                throw APIError.invalidResponse
            }
        }
        defer { URLProtocolStub.handler = nil }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let store = AppStore(
            defaults: defaults,
            client: APIClient(
                baseURL: try XCTUnwrap(URL(string: "https://api.kwils.test")),
                session: URLSession(configuration: configuration),
                tokenProvider: StaticTokenProvider(token: "test-token")
            )
        )
        authenticate(store)
        store.addRecording(
            url: fileURL,
            source: .importVideo,
            duration: 15,
            courtName: "测试球场",
            title: "AI 高光",
            isHighlight: true,
            sourceHighlightClipID: clipID
        )

        await store.syncPendingRecordings()

        XCTAssertEqual(uploadedHighlightHeader, clipID.uuidString)
        XCTAssertEqual(store.recordings.first?.syncState, .uploaded)
    }

    func testAddingCommentCreatesLocalThreadEntryAndUpdatesCount() {
        let store = AppStore(defaults: defaults)
        let post = store.posts[0]

        store.addComment(postID: post.id, content: "  下一场继续观察接发球。  ")

        XCTAssertEqual(store.post(id: post.id)?.comments, post.comments + 1)
        XCTAssertEqual(store.comments(for: post.id).last?.content, "下一场继续观察接发球。")
        XCTAssertFalse(store.comments(for: post.id).last?.isSeedData ?? true)
    }

    func testReviewNotesPersist() {
        let store = AppStore(defaults: defaults)
        let recording = store.recordings[0]

        store.updateReviewNotes(recordingID: recording.id, notes: "重点看第三拍。")

        let reloaded = AppStore(defaults: defaults)
        XCTAssertEqual(reloaded.recording(id: recording.id)?.reviewNotes, "重点看第三拍。")
    }

    func testDemoAnalysisProgressesToReviewReady() async throws {
        let store = AppStore(defaults: defaults)
        let recording = store.recordings[1]

        await store.startDemoAnalysis(recordingID: recording.id)

        let task = try XCTUnwrap(store.aiTask(for: recording.id))
        XCTAssertEqual(task.stage, .reviewReady)
        XCTAssertEqual(task.progress, 1)
        XCTAssertEqual(task.moments.count, 3)
        XCTAssertTrue(store.recording(id: recording.id)?.isHighlight ?? false)
    }

    func testCreateShareDraftPersistsItsHighlightSource() throws {
        let store = AppStore(defaults: defaults)
        let recording = store.recordings[0]
        let moment = try XCTUnwrap(store.aiTask(for: recording.id)?.moments[0])

        let draftID = try XCTUnwrap(
            store.createShareDraft(
                recordingID: recording.id,
                momentID: moment.id,
                title: "  连续防守后的反击  ",
                caption: "  这一拍值得再看。  "
            )
        )

        let reloaded = AppStore(defaults: defaults)
        let draft = try XCTUnwrap(reloaded.shareDraft(id: draftID))
        XCTAssertEqual(draft.recordingID, recording.id)
        XCTAssertEqual(draft.momentID, moment.id)
        XCTAssertEqual(draft.title, "连续防守后的反击")
        XCTAssertEqual(draft.caption, "这一拍值得再看。")
        XCTAssertEqual(draft.stage, .localDraft)
    }

    func testPublishShareDraftLocallyCreatesClearlyMarkedLocalPost() throws {
        let store = AppStore(defaults: defaults)
        let recording = store.recordings[0]
        let moment = try XCTUnwrap(store.aiTask(for: recording.id)?.moments[0])
        let draftID = try XCTUnwrap(
            store.createShareDraft(
                recordingID: recording.id,
                momentID: moment.id,
                title: "连续防守后的反击",
                caption: "这一拍值得再看。"
            )
        )

        store.publishShareDraftLocally(draftID)

        XCTAssertEqual(store.shareDraft(id: draftID)?.stage, .postedLocally)
        XCTAssertEqual(store.posts[0].badge, "本机高光草稿")
        XCTAssertEqual(store.posts[0].sportTag, "LOCAL HIGHLIGHT DRAFT")
        XCTAssertTrue(store.posts[0].content.contains("本机演示分享草稿"))
    }

    func testRemovingRecordingAlsoRemovesItsShareDrafts() throws {
        let store = AppStore(defaults: defaults)
        let recording = store.recordings[0]
        let moment = try XCTUnwrap(store.aiTask(for: recording.id)?.moments[0])
        let draftID = try XCTUnwrap(
            store.createShareDraft(
                recordingID: recording.id,
                momentID: moment.id,
                title: "待删除草稿",
                caption: "来源录像即将删除。"
            )
        )

        store.removeRecording(recording.id)

        XCTAssertNil(store.shareDraft(id: draftID))
        XCTAssertNil(store.aiTask(for: recording.id))
    }

    func testDemoAnalysisMomentsStayInsideShortRecordingDuration() async throws {
        let store = AppStore(defaults: defaults)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("video".utf8).write(to: url)
        store.addRecording(url: url, source: .importVideo, duration: 45, courtName: "短视频测试")
        let recording = try XCTUnwrap(store.recordings.first)

        await store.startDemoAnalysis(recordingID: recording.id)

        let moments = try XCTUnwrap(store.aiTask(for: recording.id)?.moments)
        XCTAssertEqual(moments.count, 3)
        XCTAssertTrue(moments.allSatisfy { $0.timestamp >= 0 })
        XCTAssertTrue(moments.allSatisfy { $0.duration > 0 })
        XCTAssertTrue(moments.allSatisfy { $0.timestamp + $0.duration <= recording.duration })
        try? FileManager.default.removeItem(at: url)
    }

    func testRegisterClipExportPersistsExistingLocalFile() throws {
        let store = AppStore(defaults: defaults)
        let recording = store.recordings[0]
        let moment = try XCTUnwrap(store.aiTask(for: recording.id)?.moments[0])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("clip".utf8).write(to: url)

        let clipExport = try XCTUnwrap(
            store.registerClipExport(
                recordingID: recording.id,
                momentID: moment.id,
                localURL: url,
                duration: moment.duration
            )
        )

        let reloaded = AppStore(defaults: defaults)
        XCTAssertEqual(reloaded.clipExport(recordingID: recording.id, momentID: moment.id)?.id, clipExport.id)
        try? FileManager.default.removeItem(at: url)
    }

    func testReplacingClipExportDeletesPreviousFile() throws {
        let store = AppStore(defaults: defaults)
        let recording = store.recordings[0]
        let moment = try XCTUnwrap(store.aiTask(for: recording.id)?.moments[0])
        let firstURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let secondURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("first".utf8).write(to: firstURL)
        try Data("second".utf8).write(to: secondURL)

        XCTAssertNotNil(store.registerClipExport(recordingID: recording.id, momentID: moment.id, localURL: firstURL, duration: 4))
        XCTAssertNotNil(store.registerClipExport(recordingID: recording.id, momentID: moment.id, localURL: secondURL, duration: 4))

        XCTAssertFalse(FileManager.default.fileExists(atPath: firstURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: secondURL.path))
        XCTAssertEqual(store.clipExports.count, 1)
        try? FileManager.default.removeItem(at: secondURL)
    }

    func testRemovingRecordingDeletesRegisteredClipExportFile() throws {
        let store = AppStore(defaults: defaults)
        let recording = store.recordings[0]
        let moment = try XCTUnwrap(store.aiTask(for: recording.id)?.moments[0])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("clip".utf8).write(to: url)
        XCTAssertNotNil(store.registerClipExport(recordingID: recording.id, momentID: moment.id, localURL: url, duration: 4))

        store.removeRecording(recording.id)

        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertTrue(store.clipExports.isEmpty)
    }

    func testLocalHighlightExporterRejectsOutOfBoundsAndOversizedRanges() {
        XCTAssertThrowsError(
            try LocalHighlightExporter.validate(sourceDuration: 20, start: 18, duration: 4)
        ) { error in
            XCTAssertEqual(error as? LocalHighlightExporter.ExportError, .clipRangeOutsideSource)
        }
        XCTAssertThrowsError(
            try LocalHighlightExporter.validate(sourceDuration: 120, start: 0, duration: 61)
        ) { error in
            XCTAssertEqual(error as? LocalHighlightExporter.ExportError, .clipTooLong)
        }
    }

    func testVideoAIEventCandidateCreatesPreviewMomentInsideSourceDuration() throws {
        let event = VideoAIEventCandidate(
            type: "long_rally",
            title: "连续多拍反击",
            startSeconds: 118.4,
            durationSeconds: 18.2,
            confidence: 0.82,
            evidence: "运动峰值集中在这一段",
            requiresVisionModel: true
        )

        let moment = try XCTUnwrap(
            VideoAIHighlightCandidateMapper.makeMoment(from: event, sourceDuration: 130)
        )

        XCTAssertEqual(moment.timestamp, 118.4, accuracy: 0.001)
        XCTAssertEqual(moment.duration, 11.6, accuracy: 0.001)
        XCTAssertEqual(moment.title, "连续多拍反击")
        XCTAssertTrue(moment.reason.contains("运动峰值集中在这一段"))
        XCTAssertTrue(moment.reason.contains("82%"))
        XCTAssertTrue(moment.reason.contains("待接入视觉模型"))
    }

    func testVideoAIEventCandidateWithoutTimingDoesNotCreatePreviewMoment() {
        let event = VideoAIEventCandidate(
            type: "smash",
            title: "杀球候选",
            startSeconds: nil,
            durationSeconds: 8,
            confidence: 0.6,
            evidence: nil,
            requiresVisionModel: nil
        )

        XCTAssertNil(VideoAIHighlightCandidateMapper.makeMoment(from: event, sourceDuration: 90))
    }

    func testCourtBoundsProjectionNormalizesPixelBoundsIntoVideoFrame() throws {
        let metadata = VideoAIMetadata(width: 1920, height: 1080, durationSeconds: 43, frameCount: 12)
        let bounds = VideoAIBounds(x: 480, y: 180, width: 960, height: 720)

        let projection = try XCTUnwrap(VideoAICourtProjection.make(metadata: metadata, bounds: bounds))

        XCTAssertEqual(projection.x, 0.25, accuracy: 0.001)
        XCTAssertEqual(projection.y, 0.166, accuracy: 0.001)
        XCTAssertEqual(projection.width, 0.5, accuracy: 0.001)
        XCTAssertEqual(projection.height, 0.666, accuracy: 0.001)
        XCTAssertEqual(projection.centerOffsetX, 0, accuracy: 0.001)
        XCTAssertEqual(projection.centerOffsetY, 0, accuracy: 0.001)
    }

    func testCourtBoundsProjectionRejectsInvalidFrameDimensions() {
        let metadata = VideoAIMetadata(width: 0, height: 1080, durationSeconds: 43, frameCount: nil)
        let bounds = VideoAIBounds(x: 20, y: 20, width: 120, height: 80)

        XCTAssertNil(VideoAICourtProjection.make(metadata: metadata, bounds: bounds))
    }

    func testAutoEditPreviewClipUsesGeneratedClipMetadata() throws {
        let clipID = UUID()
        let result = makeAutoEditResponse(
            clipID: clipID,
            clipTitle: "AI 连续得分高光",
            durationSeconds: 15
        )
        let recording = Recording(
            id: UUID(),
            title: "队内赛第二局",
            courtName: "青岛羽羽中心",
            duration: 612,
            createdAt: .now,
            tags: ["比赛"],
            source: .importVideo,
            localURLString: "/tmp/source.mp4",
            isHighlight: false,
            aiStatus: "已同步",
            scoreline: "21-18",
            reviewNotes: ""
        )
        let url = URL(fileURLWithPath: "/tmp/ai-preview.mp4")
        let coverURL = URL(fileURLWithPath: "/tmp/ai-preview-cover.jpg")

        let preview = try XCTUnwrap(
            AutoEditPreviewClip.make(
                result: result,
                sourceRecording: recording,
                localURL: url,
                coverLocalURL: coverURL
            )
        )

        XCTAssertEqual(preview.id, clipID)
        XCTAssertEqual(preview.title, "AI 连续得分高光")
        XCTAssertEqual(preview.duration, 15, accuracy: 0.001)
        XCTAssertEqual(preview.localURL, url)
        XCTAssertEqual(preview.coverLocalURL, coverURL)
        XCTAssertEqual(preview.sourceTitle, "队内赛第二局")
    }

    func testAIServiceDownloadsHighlightCoverFromAuthenticatedEndpoint() async throws {
        let clipID = UUID()
        let expectedData = Data([0xff, 0xd8, 0xff, 0xd9])
        URLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/ai/highlight-clips/\(clipID)/cover")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
            let response = HTTPURLResponse(
                url: try XCTUnwrap(request.url),
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "image/jpeg"]
            )
            return (try XCTUnwrap(response), expectedData)
        }
        defer { URLProtocolStub.handler = nil }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let service = AIService(
            client: APIClient(
                baseURL: try XCTUnwrap(URL(string: "https://api.kwils.test")),
                session: URLSession(configuration: configuration),
                tokenProvider: StaticTokenProvider(token: "test-token")
            )
        )

        let data = try await service.downloadHighlightCover(clipID: clipID)

        XCTAssertEqual(data, expectedData)
    }

    func testAPIClientUploadsHighlightClipWithSelectedAIClipHeader() async throws {
        let clipID = UUID()
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
        try Data("highlight-video".utf8).write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        URLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/videos/upload")
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-highlight-clip-id"), clipID.uuidString)
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
            let payload = """
            {
              "success": true,
              "data": {
                "id": "\(UUID().uuidString)",
                "title": "AI 高光",
                "courtName": "1号场",
                "duration": 15,
                "status": "uploaded",
                "sizeBytes": 15,
                "createdAt": "2026-06-06T03:00:00Z"
              },
              "requestId": "req_upload"
            }
            """.data(using: .utf8)!
            let response = HTTPURLResponse(
                url: try XCTUnwrap(request.url),
                statusCode: 201,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )
            return (try XCTUnwrap(response), payload)
        }
        defer { URLProtocolStub.handler = nil }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let client = APIClient(
            baseURL: try XCTUnwrap(URL(string: "https://api.kwils.test")),
            session: URLSession(configuration: configuration),
            tokenProvider: StaticTokenProvider(token: "test-token")
        )

        let uploaded = try await client.uploadVideo(
            at: fileURL,
            title: "AI 高光",
            courtName: "1号场",
            duration: 15,
            highlightClipID: clipID
        )

        XCTAssertEqual(uploaded.title, "AI 高光")
    }

    func testAIServiceFetchesAIJobStatusHistoryFromAuthenticatedEndpoint() async throws {
        let jobID = UUID()
        let createdAt = "2026-06-06T02:30:00Z"
        let updatedAt = "2026-06-06T02:30:03Z"
        let payload = """
        {
          "success": true,
          "data": {
            "id": "\(jobID.uuidString)",
            "kind": "video_analyze",
            "status": "completed",
            "errorMessage": null,
            "statusHistory": [
              { "status": "queued", "message": "Job queued", "createdAt": "\(createdAt)" },
              { "status": "processing", "message": "Processing video", "createdAt": "2026-06-06T02:30:01Z" },
              { "status": "completed", "message": "Video analysis complete", "createdAt": "\(updatedAt)" }
            ],
            "createdAt": "\(createdAt)",
            "updatedAt": "\(updatedAt)"
          },
          "requestId": "req_test"
        }
        """.data(using: .utf8)!
        URLProtocolStub.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/ai/jobs/\(jobID)")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-token")
            let response = HTTPURLResponse(
                url: try XCTUnwrap(request.url),
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )
            return (try XCTUnwrap(response), payload)
        }
        defer { URLProtocolStub.handler = nil }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let service = AIService(
            client: APIClient(
                baseURL: try XCTUnwrap(URL(string: "https://api.kwils.test")),
                session: URLSession(configuration: configuration),
                tokenProvider: StaticTokenProvider(token: "test-token")
            )
        )

        let job = try await service.fetchAIJob(id: jobID)

        XCTAssertEqual(job.id, jobID)
        XCTAssertEqual(job.statusText, "已完成")
        XCTAssertEqual(job.statusHistory?.map(\.statusText), ["排队中", "处理中", "已完成"])
        XCTAssertEqual(job.statusHistory?.last?.message, "Video analysis complete")
    }

    func testRemoteAIJobStatusHistoryEventsUseReadableStatusText() {
        let events = [
            RemoteAIJobStatusEvent(status: "queued", message: nil, createdAt: nil),
            RemoteAIJobStatusEvent(status: "processing", message: nil, createdAt: nil),
            RemoteAIJobStatusEvent(status: "running", message: nil, createdAt: nil),
            RemoteAIJobStatusEvent(status: "completed", message: nil, createdAt: nil),
            RemoteAIJobStatusEvent(status: "failed", message: nil, createdAt: nil),
            RemoteAIJobStatusEvent(status: "custom", message: nil, createdAt: nil)
        ]

        XCTAssertEqual(events.map(\.statusText), ["排队中", "处理中", "处理中", "已完成", "失败", "custom"])
    }

    func testAutoEditPreviewClipRequiresGeneratedClipID() {
        let result = makeAutoEditResponse(
            clipID: nil,
            clipTitle: "缺少 ID 的响应",
            durationSeconds: 15
        )
        let recording = Recording(
            id: UUID(),
            title: "队内赛第二局",
            courtName: "青岛羽羽中心",
            duration: 612,
            createdAt: .now,
            tags: ["比赛"],
            source: .importVideo,
            localURLString: "/tmp/source.mp4",
            isHighlight: false,
            aiStatus: "已同步",
            scoreline: "21-18",
            reviewNotes: ""
        )

        XCTAssertNil(
            AutoEditPreviewClip.make(
                result: result,
                sourceRecording: recording,
                localURL: URL(fileURLWithPath: "/tmp/ai-preview.mp4")
            )
        )
    }

    func testAIHighlightPublishDraftUsesGeneratedTitleCaptionAndHashtags() {
        let draft = AIHighlightPublishDraft.generated(
            title: VideoTitleResponse(title: "双打连续防守后的 15 秒反击"),
            caption: CommunityCaptionResponse(
                caption: "这一段先顶住接杀，再等到反击机会。",
                hashtags: ["双打", "防守反击"]
            ),
            sourceTitle: "队内赛第二局",
            fallbackTitle: "Kwils AI 高光",
            fallbackTags: ["AI高光", "自动剪辑", "羽毛球"]
        )

        XCTAssertEqual(draft.title, "双打连续防守后的 15 秒反击")
        XCTAssertTrue(draft.content.contains("这一段先顶住接杀"))
        XCTAssertTrue(draft.content.contains("#双打 #防守反击"))
        XCTAssertTrue(draft.content.contains("来源：队内赛第二局"))
        XCTAssertTrue(draft.usedGeneratedAIText)
    }

    func testAIHighlightPublishDraftGeneratesCopyThroughProvidedAIRequests() async {
        var receivedTitleRequest: VideoTitleRequest?
        var receivedCaptionRequest: CommunityCaptionRequest?

        let draft = await AIHighlightPublishDraft.make(
            fallbackTitle: "15 秒反击高光",
            sourceTitle: "队内赛第二局",
            labels: ["防守反击", "双打"],
            note: "来源：队内赛第二局\n标签：防守反击、双打",
            generateTitle: { request in
                receivedTitleRequest = request
                return VideoTitleResponse(title: "双打防守反击 15 秒高光")
            },
            generateCaption: { request in
                receivedCaptionRequest = request
                return CommunityCaptionResponse(
                    caption: "这一段先守住连续进攻，再用反拍抢回节奏。",
                    hashtags: ["双打", "防守反击", "KwilsAI"]
                )
            }
        )

        XCTAssertEqual(receivedTitleRequest?.type, "AI高光")
        XCTAssertEqual(receivedTitleRequest?.tags, ["防守反击", "双打"])
        XCTAssertTrue(receivedTitleRequest?.note.contains("队内赛第二局") == true)
        XCTAssertTrue(receivedTitleRequest?.note.contains("防守反击、双打") == true)
        XCTAssertEqual(receivedCaptionRequest?.title, "双打防守反击 15 秒高光")
        XCTAssertEqual(receivedCaptionRequest?.tags, ["防守反击", "双打"])
        XCTAssertEqual(receivedCaptionRequest?.style, "真实球场高光")
        XCTAssertEqual(draft.title, "双打防守反击 15 秒高光")
        XCTAssertTrue(draft.content.contains("这一段先守住连续进攻"))
        XCTAssertTrue(draft.content.contains("#双打 #防守反击 #KwilsAI"))
        XCTAssertTrue(draft.usedGeneratedAIText)
    }

    func testAIHighlightPublishDraftFallsBackWhenGeneratedCopyThrows() async {
        let draft = await AIHighlightPublishDraft.make(
            fallbackTitle: "15 秒反击高光",
            sourceTitle: "队内赛第二局",
            labels: ["防守反击", "双打"],
            note: "来源：队内赛第二局",
            generateTitle: { _ in
                throw APIError.serverUnavailable
            },
            generateCaption: { _ in
                XCTFail("Caption generation should not run after title generation fails")
                return CommunityCaptionResponse(caption: "", hashtags: [])
            }
        )

        XCTAssertEqual(draft.title, "15 秒反击高光")
        XCTAssertTrue(draft.content.contains("标签：防守反击、双打"))
        XCTAssertFalse(draft.usedGeneratedAIText)
    }

    func testAIHighlightPublishDraftFallbackDoesNotClaimGeneratedCopy() {
        let draft = AIHighlightPublishDraft.fallback(
            title: "Kwils AI 高光",
            sourceTitle: "队内赛第二局",
            labels: ["杀球候选", "防守反击候选"]
        )

        XCTAssertEqual(draft.title, "Kwils AI 高光")
        XCTAssertTrue(draft.content.contains("这条短视频由 Kwils AI 一键剪辑生成。"))
        XCTAssertTrue(draft.content.contains("标签：杀球候选、防守反击候选"))
        XCTAssertFalse(draft.usedGeneratedAIText)
    }

    func testAIHighlightPublishDraftBuildsRequestsThroughProvidedAIGenerators() async {
        var titleRequests: [VideoTitleRequest] = []
        var captionRequests: [CommunityCaptionRequest] = []

        let draft = await AIHighlightPublishDraft.make(
            fallbackTitle: "Kwils AI 高光",
            sourceTitle: "队内赛第二局",
            labels: ["#杀球候选", " 防守反击候选 "],
            note: "来源：队内赛第二局\n片段：AI 高光",
            generateTitle: { request in
                titleRequests.append(request)
                return VideoTitleResponse(title: "AI 生成的 15 秒反击高光")
            },
            generateCaption: { request in
                captionRequests.append(request)
                return CommunityCaptionResponse(
                    caption: "这一段先顶住接杀，再完成连续反击。",
                    hashtags: ["双打", "#反击"]
                )
            }
        )

        XCTAssertEqual(titleRequests.count, 1)
        XCTAssertEqual(titleRequests[0].type, "AI高光")
        XCTAssertEqual(titleRequests[0].tags, ["杀球候选", "防守反击候选"])
        XCTAssertTrue(titleRequests[0].note.contains("队内赛第二局"))
        XCTAssertEqual(captionRequests.count, 1)
        XCTAssertEqual(captionRequests[0].title, "AI 生成的 15 秒反击高光")
        XCTAssertEqual(captionRequests[0].tags, ["杀球候选", "防守反击候选"])
        XCTAssertEqual(captionRequests[0].style, "真实球场高光")
        XCTAssertEqual(draft.title, "AI 生成的 15 秒反击高光")
        XCTAssertTrue(draft.content.contains("这一段先顶住接杀"))
        XCTAssertTrue(draft.content.contains("#双打 #反击"))
        XCTAssertTrue(draft.usedGeneratedAIText)
    }

    func testAIHighlightPublishDraftFallsBackWhenAIGeneratorFails() async {
        enum DraftError: Error {
            case unavailable
        }

        let draft = await AIHighlightPublishDraft.make(
            fallbackTitle: "Kwils AI 高光",
            sourceTitle: "队内赛第二局",
            labels: ["杀球候选", "防守反击候选"],
            note: "来源：队内赛第二局",
            generateTitle: { _ in
                VideoTitleResponse(title: "AI 生成标题")
            },
            generateCaption: { _ in
                throw DraftError.unavailable
            }
        )

        XCTAssertEqual(draft.title, "Kwils AI 高光")
        XCTAssertTrue(draft.content.contains("这条短视频由 Kwils AI 一键剪辑生成。"))
        XCTAssertTrue(draft.content.contains("标签：杀球候选、防守反击候选"))
        XCTAssertFalse(draft.usedGeneratedAIText)
    }

    func testLocationServiceMapsCoreLocationAuthorizationStates() {
        XCTAssertEqual(LocationService.authorizationState(from: .notDetermined), .notDetermined)
        XCTAssertEqual(LocationService.authorizationState(from: .authorizedWhenInUse), .authorized)
        XCTAssertEqual(LocationService.authorizationState(from: .authorizedAlways), .authorized)
        XCTAssertEqual(LocationService.authorizationState(from: .denied), .denied)
        XCTAssertEqual(LocationService.authorizationState(from: .restricted), .restricted)
    }

    func testArenaViewModelKeepsManualCityWhenLocationDenied() async throws {
        let locationService = ArenaDeniedLocationService()
        let model = ArenaViewModel(locationService: locationService)

        let message = await model.useCurrentLocation()

        XCTAssertEqual(model.locationMode, .manual)
        XCTAssertNil(model.userCoordinate)
        XCTAssertTrue(message?.contains("手动选择城市") == true)
        XCTAssertTrue(model.locationHeadline.contains("定位被拒绝"))
    }

    func testArenaVenueRepositoryQueriesNearbyWithFilters() async throws {
        let venueID = UUID(uuidString: "31000000-0000-0000-0000-000000000001")!
        let otherVenueID = UUID(uuidString: "31000000-0000-0000-0000-000000000002")!
        let matchingVenue = makeArenaVenue(
            id: venueID,
            name: "测试 Kwils 场馆",
            coordinate: ArenaCoordinate(latitude: 31.2300, longitude: 121.4700),
            facilities: [.airConditioning, .shower],
            kwilsSupported: true
        )
        let filteredVenue = makeArenaVenue(
            id: otherVenueID,
            name: "测试普通场馆",
            coordinate: ArenaCoordinate(latitude: 31.2450, longitude: 121.4900),
            pricePerHour: 180,
            rating: 4.2,
            isOpenNow: false,
            facilities: [.parking],
            kwilsSupported: false
        )
        let repository = ArenaPreviewRepository(
            storage: [
                "test-city": ArenaCityContent(
                    sourceLabel: "测试服务",
                    venues: [matchingVenue, filteredVenue],
                    matches: [],
                    events: []
                )
            ]
        )

        let venues = await repository.nearbyVenues(ArenaVenueQuery(
            latitude: 31.2300,
            longitude: 121.4700,
            radiusMeters: 5_000,
            filters: VenueFilter(
                distanceKilometers: 5,
                maxPriceFrom: 120,
                minimumRating: 4.5,
                openNow: true,
                kwilsSupported: true,
                facilities: [.shower]
            ),
            text: "Kwils",
            city: "测试城市"
        ))

        XCTAssertEqual(venues.map(\.id), [venueID])
    }

    func testArenaMatchRepositoryPushesFiltersIntoQuery() async throws {
        let venue = makeArenaVenue(
            id: UUID(uuidString: "31000000-0000-0000-0000-000000000003")!,
            coordinate: ArenaCoordinate(latitude: 31.2300, longitude: 121.4700)
        )
        let availableMatch = makeArenaMatch(
            id: UUID(uuidString: "32000000-0000-0000-0000-000000000003")!,
            venue: venue,
            name: "高级双打",
            status: .open,
            price: 60,
            skillMin: 4.0,
            skillMax: 5.0
        )
        let cancelledMatch = makeArenaMatch(
            id: UUID(uuidString: "32000000-0000-0000-0000-000000000004")!,
            venue: venue,
            name: "取消球局",
            status: .cancelled,
            price: 40,
            skillMin: 4.0,
            skillMax: 5.0
        )
        let repository = ArenaPreviewRepository(
            storage: [
                "test-city": ArenaCityContent(
                    sourceLabel: "测试服务",
                    venues: [venue],
                    matches: [cancelledMatch, availableMatch],
                    events: []
                )
            ]
        )

        func query(level: Int? = nil) -> ArenaMatchQuery {
            ArenaMatchQuery(
                latitude: 31.2300,
                longitude: 121.4700,
                radiusMeters: 5_000,
                filters: MatchFilter(
                    distanceKilometers: 5,
                    skillBand: .advanced,
                    availableOnly: true,
                    maxPrice: 80,
                    level: level
                ),
                text: "高级",
                city: "测试城市"
            )
        }

        let matches = await repository.matches(query())
        let matchesAtLowerBound = await repository.matches(query(level: 4))
        let matchesAtUpperBound = await repository.matches(query(level: 5))
        let matchesOutsideRange = await repository.matches(query(level: 6))
        XCTAssertEqual(matches.map(\.id), [availableMatch.id])
        XCTAssertEqual(matchesAtLowerBound.map(\.id), [availableMatch.id])
        XCTAssertEqual(matchesAtUpperBound.map(\.id), [availableMatch.id])
        XCTAssertTrue(matchesOutsideRange.isEmpty)
    }

    func testArenaPreviewRepositoryConfirmsOnlyOneWinnerForTheLastSpot() async throws {
        let venueID = UUID(uuidString: "31000000-0000-0000-0000-000000000004")!
        let matchID = UUID(uuidString: "32000000-0000-0000-0000-000000000001")!
        let venue = makeArenaVenue(id: venueID)
        let almostFullMatch = makeArenaMatch(
            id: matchID,
            venue: venue,
            name: "最后一个位置",
            status: .almostFull,
            capacity: 4,
            joinedCount: 3,
            memberNames: ["Host", "A", "B"]
        )
        let repository = ArenaPreviewRepository(
            storage: [
                "test-city": ArenaCityContent(
                    sourceLabel: "测试服务",
                    venues: [venue],
                    matches: [almostFullMatch],
                    events: []
                )
            ]
        )

        async let first = joinArenaMatch(repository: repository, matchID: matchID, user: ArenaUser(id: UUID(), displayName: "用户甲"))
        async let second = joinArenaMatch(repository: repository, matchID: matchID, user: ArenaUser(id: UUID(), displayName: "用户乙"))

        let results = await [first, second]
        let successes = results.compactMap { try? $0.get() }
        let failures = results.compactMap { result -> ArenaJoinError? in
            guard case .failure(let error) = result else { return nil }
            return error as? ArenaJoinError
        }

        XCTAssertEqual(successes.count, 1)
        XCTAssertEqual(failures, [.matchFull])

        let snapshot = await repository.content(for: "test-city")
        let match = try XCTUnwrap(snapshot.matches.first)
        XCTAssertEqual(match.joinedCount, 4)
        XCTAssertEqual(match.status, .full)
        XCTAssertEqual(match.memberNames.count, 4)
    }

    func testArenaJoinMatchRejectsDuplicateParticipant() async throws {
        let venue = makeArenaVenue()
        let match = makeArenaMatch(id: UUID(uuidString: "32000000-0000-0000-0000-000000000005")!, venue: venue)
        let repository = makeArenaRepository(venue: venue, matches: [match])
        let user = ArenaUser(id: UUID(uuidString: "33000000-0000-0000-0000-000000000001")!, displayName: "重复用户")

        _ = try await repository.joinMatch(matchID: match.id, user: user)

        do {
            _ = try await repository.joinMatch(matchID: match.id, user: user)
            XCTFail("Expected duplicate join to fail.")
        } catch let error as ArenaJoinError {
            XCTAssertEqual(error, .alreadyJoined)
        }
    }

    func testArenaJoinMatchRejectsFullCancelledAndUnauthenticatedStates() async throws {
        let venue = makeArenaVenue()
        let fullMatch = makeArenaMatch(
            id: UUID(uuidString: "32000000-0000-0000-0000-000000000006")!,
            venue: venue,
            status: .full,
            capacity: 4,
            joinedCount: 4,
            memberNames: ["Host", "A", "B", "C"]
        )
        let cancelledMatch = makeArenaMatch(
            id: UUID(uuidString: "32000000-0000-0000-0000-000000000007")!,
            venue: venue,
            status: .cancelled
        )
        let repository = makeArenaRepository(venue: venue, matches: [fullMatch, cancelledMatch])
        let user = ArenaUser(id: UUID(), displayName: "用户")

        await assertArenaJoin(repository, matchID: fullMatch.id, user: user, expecting: .matchFull)
        await assertArenaJoin(repository, matchID: cancelledMatch.id, user: user, expecting: .matchClosed)
        await assertArenaJoin(repository, matchID: cancelledMatch.id, user: nil, expecting: .authenticationRequired)
    }

    func testArenaLeaveMatchUsesServerTransactionAndHostRules() async throws {
        let venue = makeArenaVenue()
        let player = ArenaUser(id: UUID(uuidString: "33000000-0000-0000-0000-000000000002")!, displayName: "普通成员")
        let joinableMatch = makeArenaMatch(
            id: UUID(uuidString: "32000000-0000-0000-0000-000000000008")!,
            venue: venue,
            status: .open,
            capacity: 4,
            joinedCount: 1,
            memberNames: ["Host"]
        )
        let repository = makeArenaRepository(venue: venue, matches: [joinableMatch])

        let joined = try await repository.joinMatch(matchID: joinableMatch.id, user: player)
        XCTAssertEqual(joined.joinedCount, 2)

        let left = try await repository.leaveMatch(matchID: joinableMatch.id, user: player)
        XCTAssertEqual(left.joinedCount, 1)
        XCTAssertFalse(left.userJoined)

        let hostID = UUID(uuidString: "27000000-0000-0000-0000-000000000001")!
        let transferMatch = makeArenaMatch(
            id: UUID(uuidString: "32000000-0000-0000-0000-000000000009")!,
            venue: venue,
            status: .open,
            capacity: 4,
            joinedCount: 2,
            memberNames: ["Host", "A"],
            participants: [
                ArenaMatchParticipant(matchID: UUID(uuidString: "32000000-0000-0000-0000-000000000009")!, userID: hostID, displayName: "Host", role: .host, status: .joined, joinedAt: Date()),
                ArenaMatchParticipant(matchID: UUID(uuidString: "32000000-0000-0000-0000-000000000009")!, userID: UUID(), displayName: "A", role: .player, status: .joined, joinedAt: Date())
            ]
        )
        let hostRepository = makeArenaRepository(venue: venue, matches: [transferMatch])
        await assertArenaLeave(hostRepository, matchID: transferMatch.id, user: ArenaUser(id: hostID, displayName: "Host"), expecting: .hostExitRequiresTransfer)

        let cancelMatch = makeArenaMatch(
            id: UUID(uuidString: "32000000-0000-0000-0000-000000000010")!,
            venue: venue,
            status: .open,
            capacity: 4,
            joinedCount: 1,
            memberNames: ["Host"],
            participants: [
                ArenaMatchParticipant(matchID: UUID(uuidString: "32000000-0000-0000-0000-000000000010")!, userID: hostID, displayName: "Host", role: .host, status: .joined, joinedAt: Date())
            ]
        )
        let cancelRepository = makeArenaRepository(venue: venue, matches: [cancelMatch])
        let cancelled = try await cancelRepository.leaveMatch(matchID: cancelMatch.id, user: ArenaUser(id: hostID, displayName: "Host"))
        XCTAssertEqual(cancelled.status, .cancelled)
    }

    private func joinArenaMatch(
        repository: ArenaPreviewRepository,
        matchID: UUID,
        user: ArenaUser?
    ) async -> Result<ArenaMatch, Error> {
        do {
            return .success(try await repository.joinMatch(matchID: matchID, user: user))
        } catch {
            return .failure(error)
        }
    }

    func testArenaUserMapsOnlyAuthenticatedState() {
        XCTAssertNil(ArenaUser(authState: .unknown))
        XCTAssertNil(ArenaUser(authState: .loading))
        XCTAssertNil(ArenaUser(authState: .guest))
        XCTAssertNil(ArenaUser(authState: .error("expired")))

        let userID = UUID()
        let profile = RemoteProfile(
            id: UUID(),
            accountNumber: "10000001",
            username: "arena_user",
            displayName: "Arena User",
            nickname: "球友A",
            avatarPath: nil,
            bio: "",
            status: "active",
            videoCount: 0,
            postCount: 0,
            likeCount: 0,
            createdAt: .now,
            updatedAt: .now
        )
        let mapped = ArenaUser(authState: .authenticated(
            AuthenticatedUser(id: userID, accountNumber: "10000001", profile: profile)
        ))
        XCTAssertEqual(mapped, ArenaUser(id: userID, displayName: "球友A"))
    }

    func testArenaViewModelGuestCannotJoinAndSignedInUserIsMarkedJoined() async throws {
        let model = ArenaViewModel(
            repository: ArenaPreviewRepository(joinDelayNanoseconds: 0),
            locationService: ArenaDeniedLocationService(),
            currentUser: nil
        )
        await model.loadIfNeeded()
        let match = try XCTUnwrap(model.filteredMatches.first(where: { model.canJoin($0) }))
        let joinedBefore = match.joinedCount

        let guestMessage = await model.join(matchID: match.id)
        XCTAssertTrue(guestMessage?.contains("登录") == true)
        let unchanged = try XCTUnwrap(model.matches.first(where: { $0.id == match.id }))
        XCTAssertFalse(unchanged.userJoined)
        XCTAssertEqual(unchanged.joinedCount, joinedBefore)

        // 真实账号的 ID 与预览账号不同，加入后仍必须显示为已加入。
        await model.updateCurrentUser(ArenaUser(id: UUID(), displayName: "真实用户"))
        let signedInMessage = await model.join(matchID: match.id)
        XCTAssertTrue(signedInMessage?.contains("已确认加入") == true)
        let joined = try XCTUnwrap(model.matches.first(where: { $0.id == match.id }))
        XCTAssertTrue(joined.userJoined)
        XCTAssertEqual(joined.joinedCount, joinedBefore + 1)
    }

    private func assertArenaJoin(
        _ repository: ArenaPreviewRepository,
        matchID: UUID,
        user: ArenaUser?,
        expecting expectedError: ArenaJoinError
    ) async {
        do {
            _ = try await repository.joinMatch(matchID: matchID, user: user)
            XCTFail("Expected join to fail with \(expectedError).")
        } catch let error as ArenaJoinError {
            XCTAssertEqual(error, expectedError)
        } catch {
            XCTFail("Unexpected error: \(error).")
        }
    }

    private func assertArenaLeave(
        _ repository: ArenaPreviewRepository,
        matchID: UUID,
        user: ArenaUser?,
        expecting expectedError: ArenaJoinError
    ) async {
        do {
            _ = try await repository.leaveMatch(matchID: matchID, user: user)
            XCTFail("Expected leave to fail with \(expectedError).")
        } catch let error as ArenaJoinError {
            XCTAssertEqual(error, expectedError)
        } catch {
            XCTFail("Unexpected error: \(error).")
        }
    }

    private func makeArenaRepository(venue: ArenaVenue, matches: [ArenaMatch]) -> ArenaPreviewRepository {
        ArenaPreviewRepository(
            storage: [
                "test-city": ArenaCityContent(
                    sourceLabel: "测试服务",
                    venues: [venue],
                    matches: matches,
                    events: []
                )
            ],
            joinDelayNanoseconds: 0
        )
    }

    private func makeArenaVenue(
        id: UUID = UUID(uuidString: "31000000-0000-0000-0000-000000000099")!,
        name: String = "测试场馆",
        coordinate: ArenaCoordinate = ArenaCoordinate(latitude: 31.2300, longitude: 121.4700),
        pricePerHour: Int = 80,
        rating: Double = 4.8,
        isOpenNow: Bool = true,
        facilities: [ArenaVenueFacility] = [.airConditioning],
        kwilsSupported: Bool = true
    ) -> ArenaVenue {
        ArenaVenue(
            id: id,
            cityID: "test-city",
            imageName: "arena_venue_01",
            name: name,
            addressLine: "测试路 1 号",
            coordinate: coordinate,
            distanceMeters: 500,
            rating: rating,
            pricePerHour: pricePerHour,
            hoursText: "08:00-22:00",
            isOpenNow: isOpenNow,
            facilities: facilities,
            skillBands: [.intermediate],
            bookingState: .connected,
            captureCapability: kwilsSupported
                ? ArenaFixtures.previewCaptureCapability(venueID: id)
                : nil
        )
    }

    private func makeArenaMatch(
        id: UUID,
        venue: ArenaVenue,
        name: String = "测试球局",
        status: ArenaMatchStatus = .open,
        capacity: Int = 4,
        joinedCount: Int = 1,
        memberNames: [String] = ["Host"],
        price: Int = 40,
        skillMin: Double = 2.5,
        skillMax: Double = 4.5,
        participants: [ArenaMatchParticipant] = []
    ) -> ArenaMatch {
        ArenaMatch(
            id: id,
            venueID: venue.id,
            startAt: Date(),
            name: name,
            venueName: venue.name,
            courtName: "1 号场",
            level: "Lv.3.5",
            skillMin: skillMin,
            skillMax: skillMax,
            capacity: capacity,
            joinedCount: joinedCount,
            hostName: "Host",
            memberNames: memberNames,
            feeText: "AA",
            price: price,
            status: status,
            participants: participants
        )
    }

    private final class ArenaDeniedLocationService: LocationServicing {
        var authorizationState: LocationAuthorizationState { .denied }

        func requestCurrentLocation() async -> Result<ArenaCoordinate, LocationAuthorizationState> {
            .failure(.denied)
        }
    }

    private func makeAutoEditResponse(
        clipID: UUID?,
        clipTitle: String,
        durationSeconds: Double?
    ) -> VideoAIStageResponse {
        VideoAIStageResponse(
            videoId: UUID(),
            jobId: UUID(),
            jobStatus: "completed",
            metadata: nil,
            courtBounds: nil,
            confidence: nil,
            isCourtLikelyVisible: nil,
            isCentered: nil,
            isCourtFullyInFrame: nil,
            coverage: nil,
            pan: nil,
            tilt: nil,
            suitableForHighlights: nil,
            suggestions: nil,
            summary: nil,
            videoSummary: nil,
            averageMotion: nil,
            peakMotion: nil,
            motionPeaks: nil,
            eventCandidates: nil,
            generatedTags: nil,
            segments: nil,
            labels: ["AI高光"],
            recognitions: nil,
            title: nil,
            durationSeconds: durationSeconds,
            startSeconds: 4,
            requestedDurationSeconds: 15,
            clip: VideoAIClip(
                id: clipID,
                videoId: UUID(),
                jobId: UUID(),
                title: clipTitle,
                durationSeconds: durationSeconds,
                storageFilename: "clip.mp4",
                coverFilename: "cover.jpg",
                status: "ready"
            ),
            render: nil,
            exported: VideoAIExport(storageFilename: "clip.mp4", coverFilename: "cover.jpg", exists: true),
            evidence: nil,
            limitation: nil
        )
    }

    private func authenticate(
        _ store: AppStore,
        accountNumber: String = "10000013",
        nickname: String = "Player One"
    ) {
        store.authState = .authenticated(
            AuthenticatedUser(
                id: UUID(),
                accountNumber: accountNumber,
                profile: RemoteProfile(
                    id: UUID(),
                    accountNumber: accountNumber,
                    username: "player_one",
                    displayName: nickname,
                    nickname: nickname,
                    avatarPath: nil,
                    bio: "",
                    status: "active",
                    videoCount: 0,
                    postCount: 0,
                    likeCount: 0,
                    createdAt: Date(timeIntervalSince1970: 1_700_000_000),
                    updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
                )
            )
        )
        store.sessionState = .signedIn
    }

    private func makeSubscription(
        status: String,
        entitlements: [String],
        cloudQuotaBytes: Int,
        expiresAt: Date?
    ) -> RemoteSubscription {
        RemoteSubscription(
            id: UUID(),
            status: status,
            planID: status == "active" ? "pro_monthly" : "free",
            planName: status == "active" ? "Kwils Pro" : "Free",
            provider: "backend",
            source: "local",
            entitlements: entitlements,
            cloudQuotaBytes: cloudQuotaBytes,
            startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            expiresAt: expiresAt,
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
    }
}

final class TodayReadinessTests: XCTestCase {
    func testInitialProbeProducesCheckingState() {
        let snapshot = makeSnapshot(isInitialProbeComplete: false, assets: [makeAsset()])

        XCTAssertEqual(snapshot.readiness.status, .checking)
        XCTAssertEqual(snapshot.deepState, .initialLoading)
    }

    func testAllReadyProducesReadySnapshot() {
        let asset = makeAsset()
        let snapshot = makeSnapshot(assets: [asset])

        XCTAssertEqual(snapshot.readiness.status, .ready)
        XCTAssertEqual(snapshot.deepState, .ready)
        XCTAssertEqual(snapshot.readiness.readyCameraCount, 1)
        XCTAssertEqual(snapshot.lastSession?.id, asset.id)
    }

    func testAuxiliaryCameraOfflineProducesDegradedReadiness() {
        let snapshot = makeSnapshot(
            cameraSources: [
                TodayReadinessTests.makeCamera(id: "cam-1", role: .primary, state: .ready),
                TodayReadinessTests.makeCamera(id: "cam-2", role: .overview, state: .disconnected),
            ],
            assets: [makeAsset()]
        )

        XCTAssertEqual(snapshot.readiness.status, .degraded)
        XCTAssertEqual(snapshot.deepState, .degraded)
        XCTAssertTrue(snapshot.readiness.warnings.contains(.auxiliaryCameraOffline))
    }

    func testPrimaryCameraOfflineBlocksRecording() {
        let snapshot = makeSnapshot(
            cameraSources: [TodayReadinessTests.makeCamera(id: "cam-1", role: .primary, state: .disconnected)],
            assets: [makeAsset()]
        )

        XCTAssertEqual(snapshot.readiness.status, .notReady)
        XCTAssertTrue(snapshot.readiness.issues.contains(.cameraUnavailable))
    }

    func testMissingCameraPermissionProducesNoPermissionState() {
        let snapshot = makeSnapshot(
            videoAuthorizationStatus: .denied,
            assets: [makeAsset()]
        )

        XCTAssertEqual(snapshot.readiness.status, .notReady)
        XCTAssertEqual(snapshot.deepState, .noPermission)
        XCTAssertTrue(snapshot.readiness.issues.contains(.cameraPermissionDenied))
    }

    func testStorageLowBlocksRecording() {
        let snapshot = makeSnapshot(
            availableStorageBytes: CapturePreflightService.minimumFreeSpaceBytes - 1,
            assets: [makeAsset()]
        )

        XCTAssertEqual(snapshot.readiness.status, .notReady)
        XCTAssertEqual(snapshot.deepState, .error)
        XCTAssertTrue(snapshot.readiness.issues.contains(.storageLow))
    }

    func testNoRecordingKeepsReadinessReadyAndShowsNoSessionState() {
        let snapshot = makeSnapshot()

        XCTAssertEqual(snapshot.readiness.status, .ready)
        XCTAssertEqual(snapshot.deepState, .noSession)
        XCTAssertNil(snapshot.lastSession)
        XCTAssertEqual(snapshot.todayStats.recordingCount, 0)
    }

    func testRecordingAssetFeedsLatestSessionAndTodayStats() {
        let asset = makeAsset(duration: 125, highlightCount: 3)
        let snapshot = makeSnapshot(assets: [asset])

        XCTAssertEqual(snapshot.lastSession?.id, asset.id)
        XCTAssertEqual(snapshot.lastSession?.highlightCount, 3)
        XCTAssertEqual(snapshot.todayStats.recordingCount, 1)
        XCTAssertEqual(snapshot.todayStats.highlightCount, 3)
        XCTAssertEqual(snapshot.todayStats.activeMinutes, 2)
    }

    func testAIProcessingProducesProcessingState() {
        let asset = makeAsset(aiState: .processing, createdAt: Date().addingTimeInterval(-3_600))
        var job = AIJob.new(type: .highlightCloud, assetID: asset.id)
        job.state = .processing
        job.progress = 0.68
        let snapshot = makeSnapshot(assets: [asset], aiJobs: [job])

        XCTAssertEqual(snapshot.readiness.status, .ready)
        XCTAssertEqual(snapshot.primaryAction.kind, .startRecording)
        XCTAssertEqual(snapshot.processingJobs.first?.type, .aiAnalysis)
    }

    func testActiveRecordingProducesActiveRecordingState() {
        let snapshot = makeSnapshot(captureState: .recording, assets: [makeAsset()])

        XCTAssertEqual(snapshot.readiness.status, .notReady)
        XCTAssertEqual(snapshot.deepState, .activeRecording)
        XCTAssertTrue(snapshot.readiness.issues.contains(.activeRecording))
    }

    private func makeSnapshot(
        cameraSources: [CameraSourceState] = [TodayReadinessTests.makeCamera(id: "cam-1", role: .primary, state: .ready)],
        videoAuthorizationStatus: AVAuthorizationStatus = .authorized,
        audioAuthorizationStatus: AVAuthorizationStatus = .authorized,
        networkConnection: NetworkConnectionKind = .wifi,
        availableStorageBytes: Int64 = CapturePreflightService.minimumFreeSpaceBytes + 1,
        isInitialProbeComplete: Bool = true,
        captureState: CaptureState = .idle,
        sessions: [RecordingSession] = [],
        assets: [RecordingAsset] = [],
        aiJobs: [AIJob] = [],
        uploadTasks: [UploadTask] = [],
        exportTasks: [ExportTask] = [],
        analyses: [SessionAnalysis] = [],
        upcomingBooking: TodayUpcomingBooking? = nil,
        legacyRecordings: [Recording] = [],
        now: Date = Date()
    ) -> TodaySnapshot {
        TodayService().snapshot(
            deviceStateStore: DeviceStateStore(
                cameraSources: cameraSources,
                scanState: .idle,
                videoAuthorizationStatus: videoAuthorizationStatus,
                audioAuthorizationStatus: audioAuthorizationStatus,
                networkConnection: networkConnection,
                availableStorageBytes: availableStorageBytes,
                isInitialProbeComplete: isInitialProbeComplete
            ),
            captureRepository: CaptureRepository(captureState: captureState),
            recordingSessionRepository: RecordingSessionRepository(
                sessions: sessions,
                assets: assets,
                aiJobs: aiJobs,
                uploadTasks: uploadTasks,
                exportTasks: exportTasks,
                analyses: analyses,
                legacyRecordings: legacyRecordings,
                pipelinePresentation: { _ in nil },
                legacyHighlightCount: { _ in 0 }
            ),
            upcomingBooking: upcomingBooking,
            now: now
        )
    }

    private static func makeCamera(
        id: String,
        role: CameraRole,
        state: CameraConnectionState
    ) -> CameraSourceState {
        CameraSourceState(
            source: CameraSource(
                id: id,
                name: id,
                type: role == .primary ? .localBackCamera : .remoteKwilsCamera,
                role: role,
                connectionState: state
            ),
            resolution: "1080P60",
            framesPerSecond: 60,
            batteryLevel: 85,
            storageAvailableBytes: nil
        )
    }

    private func makeAsset(
        id: UUID = UUID(),
        duration: TimeInterval = 188,
        highlightCount: Int = 0,
        uploadState: UploadState = .completed,
        aiState: AIJobState? = .completed,
        createdAt: Date = Date()
    ) -> RecordingAsset {
        RecordingAsset(
            id: id,
            sessionID: nil,
            title: "测试双打训练",
            courtName: "自动化测试球场",
            kind: .video,
            duration: duration,
            resolution: .p1080,
            frameRate: 60,
            sessionState: .localSaved,
            cameraSlotIDs: ["cam-1"],
            activeSlotID: "cam-1",
            captureMode: .training,
            failureReason: nil,
            localPath: nil,
            remoteID: UUID(),
            checksum: nil,
            byteSize: 160 * 1024 * 1024,
            coverFrame: nil,
            derived: [],
            markers: [],
            segments: [],
            highlights: (0..<highlightCount).map { index in
                HighlightSuggestion(
                    id: UUID(),
                    assetID: id,
                    start: TimeInterval(index * 10),
                    duration: 4,
                    title: "测试高光",
                    reason: "测试高光",
                    score: 0.8,
                    source: "local",
                    accepted: false,
                    createdAt: createdAt
                )
            },
            motionReportJSON: nil,
            uploadState: uploadState,
            aiState: aiState,
            createdAt: createdAt,
            updatedAt: createdAt
        )
    }
}

final class NextBestActionEngineTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testNoDeviceResolvesDeviceIssue() {
        let action = resolve(readiness: .init(status: .notReady, issues: [.cameraUnavailable], warnings: [], readyCameraCount: 0), health: [unavailableHealth])
        XCTAssertEqual(action.kind, .resolveDeviceIssue)
    }

    func testReadyResolvesStartRecording() {
        let action = resolve(readiness: readyReadiness)
        XCTAssertEqual(action.kind, .startRecording)
        XCTAssertEqual(action.heroState, .ready)
    }

    func testActiveRecordingAlwaysWins() {
        let action = resolve(
            readiness: .init(status: .notReady, issues: [.cameraUnavailable, .activeRecording], warnings: [], readyCameraCount: 0),
            activeCapture: TodayActiveCapture(sessionId: UUID(), startedAt: now.addingTimeInterval(-60)),
            health: [unavailableHealth]
        )
        XCTAssertEqual(action.kind, .continueRecording)
    }

    func testBookingSoonWinsBeforeReadyCapture() {
        let booking = TodayUpcomingBooking(id: UUID(), startsAt: now.addingTimeInterval(25 * 60), venueName: "一号羽毛球馆", context: CaptureContext(sessionIntent: .match, sportType: .badminton, venueId: UUID(), courtId: nil, matchId: UUID(), bookingId: UUID(), requestedCameraMode: nil, source: .arena))
        let action = resolve(readiness: readyReadiness, booking: booking)
        XCTAssertEqual(action.kind, .upcomingMatch)
        XCTAssertEqual(action.heroState, .upcoming)
    }

    func testProcessingProducesUnifiedActivityActionWhenCaptureIsChecking() {
        let job = makeJob(type: .aiAnalysis, status: .running, progress: 0.68)
        let action = resolve(readiness: checkingReadiness, jobs: [job])
        XCTAssertEqual(action.kind, .viewActivity)
        XCTAssertEqual(action.heroState, .processing)
    }

    func testHighlightReadyUsesCompletedSessionAnalysis() {
        let action = resolve(readiness: checkingReadiness, session: makeSession(analysisStatus: .completed, highlightCount: 12, createdAt: now.addingTimeInterval(-3_600)))
        XCTAssertEqual(action.kind, .reviewHighlights)
        XCTAssertEqual(action.heroState, .highlightReady)
    }

    func testUploadFailureOffersRetryWithoutClaimingRecordingFailed() {
        let upload = makeJob(type: .upload, status: .failed, progress: 0.42)
        let action = resolve(readiness: checkingReadiness, jobs: [upload], pendingUpload: upload)
        XCTAssertEqual(action.kind, .resumeUpload)
    }

    func testFrozenPriorityOrderAcrossCompetingStates() {
        let booking = TodayUpcomingBooking(id: UUID(), startsAt: now.addingTimeInterval(15 * 60), venueName: "一号场", context: CaptureContext(sessionIntent: .match, sportType: .badminton, venueId: UUID(), courtId: UUID(), matchId: UUID(), bookingId: UUID(), requestedCameraMode: .match, source: .arena))
        let recent = makeSession(analysisStatus: .completed, highlightCount: 8, createdAt: now.addingTimeInterval(-60))
        let older = makeSession(analysisStatus: .completed, highlightCount: 8, createdAt: now.addingTimeInterval(-3_600))
        let processing = makeJob(type: .aiAnalysis, status: .running, progress: 0.68)

        XCTAssertEqual(resolve(readiness: .init(status: .notReady, issues: [.cameraUnavailable], warnings: [], readyCameraCount: 0), health: [unavailableHealth], booking: booking).kind, .resolveDeviceIssue)
        XCTAssertEqual(resolve(readiness: readyReadiness, session: recent, booking: booking).kind, .upcomingMatch)
        XCTAssertEqual(resolve(readiness: readyReadiness, session: recent).kind, .reviewLatestSession)
        XCTAssertEqual(resolve(readiness: readyReadiness, session: older).kind, .startRecording)
        XCTAssertEqual(resolve(readiness: checkingReadiness, session: recent, jobs: [processing]).kind, .reviewLatestSession)
        XCTAssertEqual(resolve(readiness: checkingReadiness, session: older, jobs: [processing]).kind, .reviewHighlights)
        XCTAssertEqual(resolve(readiness: checkingReadiness, jobs: [processing]).kind, .viewActivity)
    }

    func testRecentSessionWindowBoundaries() {
        let atExactStart = makeSession(analysisStatus: .completed, highlightCount: 2, createdAt: now)
        let at14m59s = makeSession(analysisStatus: .completed, highlightCount: 2, createdAt: now.addingTimeInterval(-(14 * 60 + 59)))
        let at15m00s = makeSession(analysisStatus: .completed, highlightCount: 2, createdAt: now.addingTimeInterval(-(15 * 60)))
        let at15m01s = makeSession(analysisStatus: .completed, highlightCount: 2, createdAt: now.addingTimeInterval(-(15 * 60 + 1)))
        let futureOneSecond = makeSession(analysisStatus: .completed, highlightCount: 2, createdAt: now.addingTimeInterval(1))
        let futureOneHour = makeSession(analysisStatus: .completed, highlightCount: 2, createdAt: now.addingTimeInterval(3_600))

        XCTAssertTrue(NextBestActionEngine.isRecentSessionPrioritized(session: atExactStart, now: now))
        XCTAssertTrue(NextBestActionEngine.isRecentSessionPrioritized(session: at14m59s, now: now))
        XCTAssertTrue(NextBestActionEngine.isRecentSessionPrioritized(session: at15m00s, now: now))
        XCTAssertFalse(NextBestActionEngine.isRecentSessionPrioritized(session: at15m01s, now: now))
        XCTAssertFalse(NextBestActionEngine.isRecentSessionPrioritized(session: nil, now: now))
        XCTAssertFalse(NextBestActionEngine.isRecentSessionPrioritized(session: futureOneSecond, now: now))
        XCTAssertFalse(NextBestActionEngine.isRecentSessionPrioritized(session: futureOneHour, now: now))

        let prioritized14m59s = resolve(readiness: readyReadiness, session: at14m59s)
        XCTAssertEqual(prioritized14m59s.kind, .reviewLatestSession)
        XCTAssertEqual(prioritized14m59s.heroState, .recentSession)

        let prioritized15m00s = resolve(readiness: readyReadiness, session: at15m00s)
        XCTAssertEqual(prioritized15m00s.kind, .reviewLatestSession)
        XCTAssertEqual(prioritized15m00s.heroState, .recentSession)

        XCTAssertEqual(resolve(readiness: readyReadiness, session: at15m01s).kind, .startRecording)
        XCTAssertEqual(resolve(readiness: readyReadiness, session: nil).kind, .startRecording)
        XCTAssertEqual(resolve(readiness: readyReadiness, session: futureOneSecond).kind, .startRecording)
        XCTAssertEqual(resolve(readiness: readyReadiness, session: futureOneHour).kind, .startRecording)
    }

    func testRecentSessionHeroIncludesRealScorelineAndOmitsPlaceholder() {
        let withAnalysisScore = makeSession(
            analysisStatus: .completed,
            highlightCount: 3,
            createdAt: now.addingTimeInterval(-120),
            scoreline: "21-17, 19-21, 21-18"
        )
        XCTAssertEqual(withAnalysisScore.displayScoreline, "21-17, 19-21, 21-18")
        let analysisAction = resolve(readiness: readyReadiness, session: withAnalysisScore)
        XCTAssertTrue(analysisAction.detail.contains("比分 21-17, 19-21, 21-18"))
        XCTAssertTrue(analysisAction.detail.contains("时长 02:00"))
        XCTAssertEqual(analysisAction.buttonTitle, "查看回放")

        let legacyPlaceholder = makeSession(
            analysisStatus: .notRequested,
            highlightCount: 0,
            createdAt: now.addingTimeInterval(-120),
            scoreline: nil,
            legacyScoreline: "待复盘"
        )
        XCTAssertNil(legacyPlaceholder.displayScoreline)
        let placeholderAction = resolve(readiness: readyReadiness, session: legacyPlaceholder)
        XCTAssertFalse(placeholderAction.detail.contains("待复盘"))
        XCTAssertTrue(placeholderAction.detail.contains("时长 02:00"))

        let legacyScore = makeSession(
            analysisStatus: .notRequested,
            highlightCount: 0,
            createdAt: now.addingTimeInterval(-120),
            scoreline: nil,
            legacyScoreline: "21-18"
        )
        XCTAssertEqual(legacyScore.displayScoreline, "21-18")
        XCTAssertTrue(resolve(readiness: readyReadiness, session: legacyScore).detail.contains("比分 21-18"))
    }

    func testTodayHeroCopyContainsNoEnglishResidue() {
        let forbidden = [
            "ACTIVE", "READY", "DEGRADED", "UPCOMING", "SESSION COMPLETE",
            "HIGHLIGHT READY", "UPLOAD PAUSED", "PROCESSING", "CHECKING",
            "Record", "Preflight", "SessionAnalysis", "Arena", "Kwils Capture"
        ]
        for state in TodayHeroState.allCases {
            for word in forbidden {
                XCTAssertFalse(state.eyebrow.contains(word), "\(state).eyebrow leaked \(word)")
                XCTAssertFalse(state.supportingBadge.contains(word), "\(state).supportingBadge leaked \(word)")
            }
        }
        let booking = TodayUpcomingBooking(
            id: UUID(),
            startsAt: now.addingTimeInterval(15 * 60),
            venueName: "一号场",
            context: CaptureContext(sessionIntent: .match, sportType: .badminton, venueId: UUID(), courtId: UUID(), matchId: UUID(), bookingId: UUID(), requestedCameraMode: .match, source: .arena)
        )
        let recent = makeSession(analysisStatus: .completed, highlightCount: 4, createdAt: now.addingTimeInterval(-60), scoreline: "21-15")
        let older = makeSession(analysisStatus: .completed, highlightCount: 4, createdAt: now.addingTimeInterval(-3_600))
        let processing = makeJob(type: .aiAnalysis, status: .running, progress: 0.5)
        let uploadFailed = makeJob(type: .upload, status: .failed, progress: 0.2)
        let actions = [
            resolve(readiness: .init(status: .notReady, issues: [.activeRecording], warnings: [], readyCameraCount: 0), activeCapture: TodayActiveCapture(sessionId: UUID(), startedAt: now)),
            resolve(readiness: .init(status: .notReady, issues: [.cameraUnavailable], warnings: [], readyCameraCount: 0), health: [unavailableHealth]),
            resolve(readiness: readyReadiness, booking: booking),
            resolve(readiness: readyReadiness, session: recent),
            resolve(readiness: readyReadiness, session: older),
            resolve(readiness: checkingReadiness, session: older),
            resolve(readiness: checkingReadiness, jobs: [uploadFailed], pendingUpload: uploadFailed),
            resolve(readiness: checkingReadiness, jobs: [processing]),
            resolve(readiness: checkingReadiness),
        ]
        for action in actions {
            for word in forbidden {
                XCTAssertFalse(action.badge.contains(word), "\(action.kind).badge leaked \(word)")
                XCTAssertFalse(action.detail.contains(word), "\(action.kind).detail leaked \(word)")
                XCTAssertFalse(action.buttonTitle.contains(word), "\(action.kind).buttonTitle leaked \(word)")
            }
        }
    }

    func testAutoHighlightFeatureFlagCanDisableHighlightHero() {
        let session = makeSession(analysisStatus: .completed, highlightCount: 8, createdAt: now.addingTimeInterval(-3_600))
        let action = resolve(readiness: checkingReadiness, session: session, featureFlags: .releaseDefault)
        XCTAssertNotEqual(action.kind, .reviewHighlights)
    }

    func testOfflineCacheLoadsImmediatelyAndIsMarkedStale() throws {
        let suiteName = "NextBestActionEngineTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let cache = TodaySnapshotCache(defaults: defaults, key: "snapshot")
        let ready = try XCTUnwrap(TodaySnapshot.fixture(named: "ready"))

        cache.save(ready)
        let initial = try XCTUnwrap(cache.load()).forInitialCachedDisplay()
        let offline = try XCTUnwrap(TodaySnapshot.fixture(named: "offline-cache"))

        XCTAssertTrue(initial.isFromCache)
        XCTAssertEqual(initial.deepState, .initialLoading)
        XCTAssertNotNil(offline.cacheTimestamp)
        XCTAssertTrue(offline.isOffline)
    }

    func testRequiredPhase3PreviewFixturesExist() {
        let expectedActions: [String: PrimaryActionKind] = [
            "no-device": .resolveDeviceIssue,
            "ready": .startRecording,
            "recent-session": .reviewLatestSession,
            "active-recording": .continueRecording,
            "booking-soon": .upcomingMatch,
            "processing": .viewActivity,
            "highlight-ready": .reviewHighlights,
            "upload-failed": .resumeUpload,
            "offline-cache": .startRecording,
        ]
        for (name, expectedAction) in expectedActions {
            let fixture = TodaySnapshot.fixture(named: name)
            XCTAssertNotNil(fixture, "Missing Today preview fixture: \(name)")
            XCTAssertEqual(fixture?.primaryAction.kind, expectedAction, "Incorrect primary action for Today fixture: \(name)")
        }
    }

    private func resolve(
        readiness: RecordingReadiness,
        activeCapture: TodayActiveCapture? = nil,
        session: TodayLastSession? = nil,
        jobs: [ProcessingJob] = [],
        health: [DeviceHealth] = [],
        booking: TodayUpcomingBooking? = nil,
        pendingUpload: ProcessingJob? = nil,
        featureFlags: FeatureFlagConfiguration = FeatureFlagConfiguration(enabled: [.autoHighlight])
    ) -> PrimaryAction {
        NextBestActionEngine().resolve(NextBestActionInput(readiness: readiness, activeCapture: activeCapture, recentSession: session, processingJobs: jobs, deviceHealth: health, upcomingBooking: booking, pendingUpload: pendingUpload, featureFlags: featureFlags, now: now))
    }

    private var readyReadiness: RecordingReadiness {
        .init(status: .ready, issues: [], warnings: [], readyCameraCount: 1)
    }

    private var checkingReadiness: RecordingReadiness {
        .init(status: .checking, issues: [], warnings: [.permissionPending], readyCameraCount: 1)
    }

    private var unavailableHealth: DeviceHealth {
        DeviceHealth(deviceId: "cam-1", connectionState: .disconnected, batteryLevel: nil, storageAvailableBytes: nil, temperatureCelsius: nil, signalStrength: nil, clockOffsetMilliseconds: nil, lastSeenAt: nil, issues: [.unavailable])
    }

    private func makeJob(type: ProcessingJobType, status: ProcessingJobStatus, progress: Double) -> ProcessingJob {
        ProcessingJob(type: type, resourceId: UUID().uuidString, status: status, progress: progress, createdAt: now.addingTimeInterval(-300), startedAt: now.addingTimeInterval(-280), completedAt: status == .failed || status == .completed ? now : nil, errorCode: status == .failed ? "TEST_FAILURE" : nil)
    }

    private func makeSession(
        analysisStatus: AnalysisStatus,
        highlightCount: Int,
        createdAt: Date,
        scoreline: String? = nil,
        legacyScoreline: String? = nil
    ) -> TodayLastSession {
        let id = UUID()
        let analysis = SessionAnalysis(sessionId: id, analysisVersion: "test", modelVersions: [:], status: analysisStatus, startedAt: createdAt, completedAt: now, summary: SessionAnalysisSummary(rallyCount: nil, highlightCount: highlightCount, scoreline: scoreline, notes: []), events: [], highlights: [], playerMetrics: [], quality: AnalysisQuality(analyzedDuration: .zero, coverage: nil, calibrationConfidence: nil, warnings: []))
        let legacy = legacyScoreline.map {
            Recording(
                id: id,
                title: "测试比赛",
                courtName: "测试场地",
                duration: 120,
                createdAt: createdAt,
                tags: [],
                source: .camera,
                localURLString: nil,
                isHighlight: false,
                aiStatus: "已完成",
                scoreline: $0,
                reviewNotes: ""
            )
        }
        return TodayLastSession(id: id, title: "Test Session", venue: nil, createdAt: createdAt, duration: 120, highlightCount: highlightCount, uploadState: .completed, aiState: .completed, analysis: analysis, processingState: .ready, processingProgress: nil, legacyRecording: legacy)
    }
}

@MainActor
final class FeedRepositoryTests: XCTestCase {
    func testCommunityPostMapsIntoUnifiedPostSchema() {
        let postID = UUID()
        let authorID = UUID()
        let videoID = UUID()
        let source = CommunityPost(
            id: postID,
            videoId: videoID,
            title: "这次防守反击终于打出来了",
            content: "第二个回合的回位特别明显。\n地点：青岛羽羽中心 3号场\n#高光 #双打",
            category: "比赛高光",
            authorId: authorID,
            author: "Kwils 球友",
            likes: 28,
            comments: 6,
            favorites: 4,
            liked: true,
            favorited: false,
            createdAt: Date(timeIntervalSince1970: 1_786_000_000),
            badge: "联网动态",
            sportTag: "BADMINTON",
            followingAuthor: true,
            hasVideoCover: true,
            videoCoverPath: "/videos/\(videoID.uuidString.lowercased())/cover",
            authorAvatarPath: "/avatars/\(authorID.uuidString.lowercased()).jpg",
            authorVerified: true,
            contentTypeRaw: "highlight",
            mediaAspectRatio: 9.0 / 16.0,
            mediaDurationSeconds: 18,
            locationName: "青岛羽羽中心 3号场",
            aiSummary: "第二个回合回位明显更稳。",
            aiTags: ["高光", "双打"],
            status: .published,
            mediaVariant: .communityPlayback,
            mediaStatus: "ready",
            isSeedData: false
        )

        let mapped = source.asPost()

        XCTAssertEqual(mapped.id, postID)
        XCTAssertEqual(mapped.authorId, authorID)
        XCTAssertEqual(mapped.type, .highlight)
        XCTAssertEqual(mapped.statistics.likeCount, 28)
        XCTAssertEqual(mapped.statistics.commentCount, 6)
        XCTAssertTrue(mapped.viewerState.isLiked)
        XCTAssertFalse(mapped.viewerState.isCollected)
        XCTAssertTrue(mapped.viewerState.isFollowingAuthor)
        XCTAssertEqual(mapped.location, "青岛羽羽中心 3号场")
        XCTAssertEqual(mapped.tags, ["高光", "双打"])
        XCTAssertEqual(mapped.media.first?.mediaAssetId, videoID)
        XCTAssertEqual(mapped.media.first?.durationSeconds, 18)
    }

    func testLiveRepositoryUsesServerCursorFeedsForNearbyAndLatest() async throws {
        let lock = NSLock()
        var requests: [URL] = []
        URLProtocolStub.handler = { request in
            lock.withLock {
                if let url = request.url { requests.append(url) }
            }
            let response = HTTPURLResponse(
                url: try XCTUnwrap(request.url),
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )
            let data = #"{"success":true,"data":{"items":[],"nextCursor":null,"hasMore":false},"requestId":"feed_test"}"#
                .data(using: .utf8)!
            return (try XCTUnwrap(response), data)
        }
        defer { URLProtocolStub.handler = nil }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [URLProtocolStub.self]
        let client = APIClient(
            baseURL: try XCTUnwrap(URL(string: "https://api.kwils.test")),
            session: URLSession(configuration: configuration),
            tokenProvider: StaticTokenProvider(token: "test-token")
        )
        let context = CommunityFeedContext()
        context.primaryCity = "青岛 市"
        let repository = LiveFeedRepository(client: client, context: context)

        _ = try await repository.fetchNearby(cursor: "nearby/cursor")
        _ = try await repository.fetchLatest(cursor: "latest/cursor")

        let captured = lock.withLock { requests }
        XCTAssertEqual(captured.count, 2)
        let nearby = try XCTUnwrap(captured.first.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
        XCTAssertEqual(nearby.path, "/community/nearby/feed")
        XCTAssertEqual(nearby.queryItems?.first(where: { $0.name == "city" })?.value, "青岛 市")
        XCTAssertEqual(nearby.queryItems?.first(where: { $0.name == "cursor" })?.value, "nearby/cursor")
        XCTAssertEqual(nearby.queryItems?.first(where: { $0.name == "limit" })?.value, "18")

        let latest = try XCTUnwrap(captured.last.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
        XCTAssertEqual(latest.path, "/community/latest/feed")
        XCTAssertEqual(latest.queryItems?.first(where: { $0.name == "cursor" })?.value, "latest/cursor")
        XCTAssertEqual(latest.queryItems?.first(where: { $0.name == "limit" })?.value, "18")
    }
}

@MainActor
final class FeedPaginationTests: XCTestCase {
    func testReloadAndNextPageDeduplicatePostIDs() async {
        let sharedID = UUID()
        let repository = FeedRepositoryStub()
        repository.recommendedPages = [
            .init(items: [makePost(id: sharedID), makePost()], nextCursor: "cursor-2", hasMore: true),
            .init(items: [makePost(id: sharedID), makePost()], nextCursor: nil, hasMore: false)
        ]
        let suite = UserDefaults(suiteName: "FeedPaginationTests.\(UUID().uuidString)")!
        let model = CommunityFeedViewModel(
            repository: repository,
            cacheStore: CommunityFeedCacheStore(defaults: suite, prefix: "feed.pagination.tests"),
            context: CommunityFeedContext()
        )

        await model.reload(tab: .recommend)
        await model.loadNextPage(tab: .recommend)

        let posts = model.posts(for: .recommend)
        XCTAssertEqual(posts.count, 3)
        XCTAssertEqual(Set(posts.map(\.id)).count, 3)
        XCTAssertEqual(model.state(for: .recommend), .loaded)
    }

    func testCursorPaginationLoads120UniquePostsWithoutDuplication() async {
        let repository = FeedRepositoryStub()
        let posts = (0..<120).map { _ in makePost() }
        repository.recommendedPages = stride(from: 0, to: posts.count, by: 20).map { start in
            let end = min(start + 20, posts.count)
            return PagedResult(
                items: Array(posts[start..<end]),
                nextCursor: end < posts.count ? "cursor-\(start / 20 + 2)" : nil,
                hasMore: end < posts.count
            )
        }
        let suite = UserDefaults(suiteName: "FeedPaginationTests.stress.\(UUID().uuidString)")!
        let model = CommunityFeedViewModel(
            repository: repository,
            cacheStore: CommunityFeedCacheStore(defaults: suite, prefix: "feed.pagination.stress.tests"),
            context: CommunityFeedContext()
        )

        await model.reload(tab: .recommend)
        for _ in 1..<repository.recommendedPages.count {
            await model.loadNextPage(tab: .recommend)
        }

        let loaded = model.posts(for: .recommend)
        XCTAssertEqual(loaded.count, 120)
        XCTAssertEqual(Set(loaded.map(\.id)).count, 120)
        XCTAssertEqual(model.state(for: .recommend), .loaded)
    }
}

#if DEBUG
final class CommunityPerformanceFixtureTests: XCTestCase {
    func testPerformanceFeedPaginates120VariedPostsWithoutDuplicates() async throws {
        let repository = CommunityQAFeedRepository(
            performanceMode: true,
            hlsPath: "https://media.example.test/community/master.m3u8",
            thumbnailPath: "https://media.example.test/community/poster.jpg"
        )
        var cursor: String?
        var posts: [Post] = []

        repeat {
            let page = try await repository.fetchRecommended(cursor: cursor)
            XCTAssertLessThanOrEqual(page.items.count, 20)
            posts.append(contentsOf: page.items)
            cursor = page.nextCursor
        } while cursor != nil

        XCTAssertEqual(posts.count, 120)
        XCTAssertEqual(Set(posts.map(\.id)).count, 120)
        XCTAssertGreaterThan(Set(posts.compactMap { $0.media.first?.aspectRatio }).count, 3)
        XCTAssertTrue(posts.contains { $0.media.first?.hlsPlaybackPath != nil })
    }

    func testMasonryAllocatorAlwaysAppendsToCurrentShorterColumn() {
        let columns = MasonryColumnAllocator.allocate(
            [100.0, 40.0, 40.0, 25.0],
            columns: 2,
            spacing: 0,
            estimatedHeight: { CGFloat($0) }
        )

        XCTAssertEqual(columns[0], [100.0])
        XCTAssertEqual(columns[1], [40.0, 40.0, 25.0])
    }
}
#endif

final class ImagePipelineTests: XCTestCase {
    override func tearDown() {
        CommunityImageURLProtocol.reset()
        super.tearDown()
    }

    func testMemoryAndDiskCachesAvoidRepeatedDownloadAndKeepVariantsSeparate() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ImagePipelineTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        CommunityImageURLProtocol.configure(payload: Self.jpegData(), statusCode: 200, delay: 0)
        let session = Self.makeSession()
        let url = URL(string: "https://images.example.test/cover.jpg")!

        let pipeline = ImagePipeline(session: session, directory: directory)
        _ = try await pipeline.image(for: url, variant: .thumbnail)
        _ = try await pipeline.image(for: url, variant: .thumbnail)
        XCTAssertEqual(CommunityImageURLProtocol.requestCount, 1)

        let restoredPipeline = ImagePipeline(session: session, directory: directory)
        _ = try await restoredPipeline.image(for: url, variant: .thumbnail)
        XCTAssertEqual(CommunityImageURLProtocol.requestCount, 1)

        _ = try await restoredPipeline.image(for: url, variant: .detail)
        XCTAssertEqual(CommunityImageURLProtocol.requestCount, 2)
    }

    func testHTTPFailureIsReported() async {
        CommunityImageURLProtocol.configure(payload: Data(), statusCode: 503, delay: 0)
        let pipeline = ImagePipeline(session: Self.makeSession())

        do {
            _ = try await pipeline.image(
                for: URL(string: "https://images.example.test/unavailable.jpg")!,
                variant: .thumbnail
            )
            XCTFail("Expected the failed HTTP response to throw")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .badServerResponse)
        }
    }

    func testConcurrentLoadsForSameVariantShareOneRequest() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ImagePipelineConcurrentTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        CommunityImageURLProtocol.configure(payload: Self.jpegData(), statusCode: 200, delay: 0.15)
        let pipeline = ImagePipeline(session: Self.makeSession(), directory: directory)
        let url = URL(string: "https://images.example.test/shared.jpg")!

        async let first = pipeline.image(for: url, variant: .thumbnail)
        async let second = pipeline.image(for: url, variant: .thumbnail)
        _ = try await (first, second)

        XCTAssertEqual(CommunityImageURLProtocol.requestCount, 1)
    }

    func testCancellingImageLoadCancelsNetworkRequest() async {
        CommunityImageURLProtocol.configure(payload: Self.jpegData(), statusCode: 200, delay: 2)
        let pipeline = ImagePipeline(session: Self.makeSession())
        let task = Task {
            try await pipeline.image(
                for: URL(string: "https://images.example.test/slow.jpg")!,
                variant: .thumbnail
            )
        }

        try? await Task.sleep(nanoseconds: 60_000_000)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch {}

        for _ in 0..<20 where CommunityImageURLProtocol.stopCount == 0 {
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertGreaterThan(CommunityImageURLProtocol.stopCount, 0)
    }

    private static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CommunityImageURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    private static func jpegData() -> Data {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 32, height: 24))
        let image = renderer.image { context in
            UIColor.systemGreen.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 32, height: 24))
        }
        return image.jpegData(compressionQuality: 0.9)!
    }
}

@MainActor
final class FeedVideoCoordinatorTests: XCTestCase {
    func testActivatingAnotherPostReleasesPreviousPlayer() {
        let coordinator = FeedVideoCoordinator()
        let firstID = UUID()
        let secondID = UUID()
        let mediaURL = URL(fileURLWithPath: "/tmp/kwils-community-player-pool.mp4")

        coordinator.activate(postID: firstID, url: mediaURL)
        XCTAssertNotNil(coordinator.player(for: firstID))
        XCTAssertEqual(coordinator.activePlayerCount, 1)

        coordinator.activate(postID: secondID, url: mediaURL)
        XCTAssertNil(coordinator.player(for: firstID))
        XCTAssertNotNil(coordinator.player(for: secondID))
        XCTAssertEqual(coordinator.activePlayerCount, 1)

        coordinator.pauseAll()
        XCTAssertNil(coordinator.player(for: secondID))
        XCTAssertEqual(coordinator.activePlayerCount, 0)
    }

    func testPlaybackPerformancePersistsBoundedSamplesAndPercentiles() async {
        let fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("json")
        defer { try? FileManager.default.removeItem(at: fileURL) }
        let store = PlaybackPerformanceStore(fileURL: fileURL, maximumSampleCount: 3)
        for (index, milliseconds) in [100, 300, 200, 400].enumerated() {
            await store.record(
                PlaybackPerformanceSample(
                    postId: UUID(),
                    timeToFirstFrameMilliseconds: milliseconds,
                    bufferingEventCount: index,
                    bufferingDurationMilliseconds: index * 10,
                    measuredAt: Date(timeIntervalSince1970: Double(index))
                ),
                concurrentPlayerCount: index == 2 ? 1 : 0
            )
        }

        let report = await PlaybackPerformanceStore(fileURL: fileURL, maximumSampleCount: 3).report()
        XCTAssertEqual(report.sampleCount, 3)
        XCTAssertEqual(report.timeToFirstFrameSampleCount, 3)
        XCTAssertEqual(report.p50TimeToFirstFrameMilliseconds, 300)
        XCTAssertEqual(report.p95TimeToFirstFrameMilliseconds, 400)
        XCTAssertEqual(report.totalBufferingEventCount, 6)
        XCTAssertEqual(report.totalBufferingDurationMilliseconds, 60)
        XCTAssertEqual(report.maxConcurrentPlayers, 1)
    }

    func testScheduledActivationStartsOnlyTheSettledCandidate() async {
        let coordinator = FeedVideoCoordinator()
        let firstID = UUID()
        let secondID = UUID()
        let mediaURL = URL(fileURLWithPath: "/tmp/kwils-community-player-pool.mp4")

        coordinator.scheduleActivation(postID: firstID, url: mediaURL, delayNanoseconds: 30_000_000)
        coordinator.scheduleActivation(postID: secondID, url: mediaURL, delayNanoseconds: 30_000_000)
        try? await Task.sleep(nanoseconds: 80_000_000)

        XCTAssertNil(coordinator.player(for: firstID))
        XCTAssertNotNil(coordinator.player(for: secondID))
        XCTAssertEqual(coordinator.activePlayerCount, 1)
        coordinator.pauseAll()
    }
}

final class RecordingMarkerHighlightMapperTests: XCTestCase {
    func testRealRecordingMarkersProduceStableBoundedHighlights() {
        let recording = Recording(
            id: UUID(uuidString: "50000000-0000-0000-0000-000000000001")!,
            title: "真实录像",
            courtName: "测试场地",
            duration: 30,
            createdAt: .now,
            tags: ["本机录像"],
            source: .camera,
            localURLString: "/tmp/recording.mp4",
            isHighlight: false,
            aiStatus: "待处理",
            scoreline: "待复盘",
            reviewNotes: "",
            liveMarkers: [
                RecordingMarker(second: 1, kind: "高光"),
                RecordingMarker(second: 15, kind: "杀球"),
                RecordingMarker(second: 29, kind: "多拍")
            ]
        )

        let first = RecordingMarkerHighlightMapper.moments(for: recording)
        let second = RecordingMarkerHighlightMapper.moments(for: recording)

        XCTAssertEqual(first.map(\.id), second.map(\.id))
        XCTAssertEqual(Set(first.map(\.id)).count, 3)
        XCTAssertEqual(first.map(\.timestamp), [0, 11, 18])
        XCTAssertTrue(first.allSatisfy { $0.duration == 12 && $0.timestamp + $0.duration <= recording.duration })
    }
}

@MainActor
final class LikeOptimisticTests: XCTestCase {
    func testLikeRollbackRestoresStateOnFailure() async {
        let post = makePost(liked: false, likeCount: 9)
        let repository = FeedRepositoryStub()
        repository.recommendedPages = [.init(items: [post], nextCursor: nil, hasMore: false)]
        repository.toggleLikeError = APIError.offline

        let model = CommunityFeedViewModel(
            repository: repository,
            cacheStore: CommunityFeedCacheStore(defaults: UserDefaults(suiteName: "LikeOptimisticTests.\(UUID().uuidString)")!, prefix: "like.rollback.tests"),
            context: CommunityFeedContext()
        )

        await model.reload(tab: .recommend)
        await model.toggleLike(postID: post.id)

        let reverted = try! XCTUnwrap(model.posts(for: .recommend).first)
        XCTAssertFalse(reverted.viewerState.isLiked)
        XCTAssertEqual(reverted.statistics.likeCount, 9)
        XCTAssertEqual(model.ephemeralNotice, "网络不可用，请检查连接后重试。")
    }

    func testLikeSuccessKeepsOptimisticStateAndAppliesServerPayload() async {
        let post = makePost(liked: false, likeCount: 9)
        let serverPost = makePost(id: post.id, liked: true, likeCount: 10)
        let repository = FeedRepositoryStub()
        repository.recommendedPages = [.init(items: [post], nextCursor: nil, hasMore: false)]
        repository.toggleLikeResult = serverPost

        let model = CommunityFeedViewModel(
            repository: repository,
            cacheStore: CommunityFeedCacheStore(defaults: UserDefaults(suiteName: "LikeOptimisticTests.success.\(UUID().uuidString)")!, prefix: "like.success.tests"),
            context: CommunityFeedContext()
        )

        await model.reload(tab: .recommend)
        await model.toggleLike(postID: post.id)

        let updated = try! XCTUnwrap(model.posts(for: .recommend).first)
        XCTAssertTrue(updated.viewerState.isLiked)
        XCTAssertEqual(updated.statistics.likeCount, 10)
    }
}

@MainActor
final class PostComposerTests: XCTestCase {
    func testPostDraftSurvivesStoreRecreationWithMediaReference() throws {
        let suiteName = "PostComposerDraftTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let key = "composer.restart"
        let sourceID = UUID()
        let draft = PostDraft(
            type: .highlight,
            title: "决胜分高光",
            caption: "等待网络后继续发布",
            topicNames: ["高光", "双打"],
            visibility: .unlisted,
            media: CommunityMediaReference(
                sourceAssetID: sourceID,
                playbackAssetID: UUID(),
                sourceSessionID: UUID(),
                sourceHighlightID: UUID(),
                variant: .communityPlayback,
                localPath: "/tmp/community.mp4",
                remoteVideoID: nil,
                duration: 12,
                thumbnailPath: nil,
                sport: "badminton"
            ),
            imagePaths: ["/tmp/community-cover.jpg"],
            imageMedia: [PostMedia(
                mediaAssetId: UUID(),
                sortOrder: 0,
                aspectRatio: 4.0 / 3.0,
                thumbnailPath: "/storage/images/example/public",
                variant: .original
            )],
            status: .mediaUploading
        )

        CommunityComposerDraftStore(defaults: defaults, key: key).save(draft)
        let restored = CommunityComposerDraftStore(defaults: defaults, key: key).load()

        XCTAssertEqual(restored, draft)
        XCTAssertEqual(restored?.media?.sourceAssetID, sourceID)
        XCTAssertEqual(restored?.imagePaths, ["/tmp/community-cover.jpg"])
        XCTAssertEqual(restored?.imageMedia?.count, 1)
    }

    func testTextOnlyTrainingPostTransitionsToCompleted() async {
        let repository = FeedRepositoryStub()
        repository.createdPost = makePost(type: .training, title: "今天的多球训练")
        let controller = CommunityPostComposerController(
            repository: repository,
            authRepository: AuthRepository(backend: BackendStub()),
            profileRepository: ProfileRepository(backend: BackendStub()),
            draftStore: CommunityComposerDraftStore(
                defaults: UserDefaults(suiteName: "PostComposerTests.\(UUID().uuidString)")!,
                key: "composer.success"
            )
        )
        let form = CommunityComposerDraftForm(
            type: .training,
            title: "今天的多球训练",
            body: "反手多球 30 分钟，命中率稳定在 72%。",
            tags: ["训练", "反手"],
            location: "青岛羽羽中心",
            videoPath: nil,
            imagePaths: []
        )
        let mediaStore = MediaStore(seedIfEmpty: false, monitorConnectivity: false, persistence: MediaPersistenceRepository(url: nil))

        await controller.publish(form: form, mediaStore: mediaStore)

        XCTAssertEqual(controller.state, .completed)
        XCTAssertEqual(controller.lastPublishedPost?.title, "今天的多球训练")
        XCTAssertNil(controller.errorMessage)
    }

    func testImagePostUploadsThroughSharedManagerBeforeRepositoryPublish() async throws {
        let repository = FeedRepositoryStub()
        repository.createdPost = makePost(type: .images, title: "动作拆解")
        let uploadManager = MediaUploadManagerStub()
        let controller = CommunityPostComposerController(
            repository: repository,
            authRepository: AuthRepository(backend: BackendStub()),
            profileRepository: ProfileRepository(backend: BackendStub()),
            uploadManager: uploadManager,
            draftStore: CommunityComposerDraftStore(
                defaults: UserDefaults(suiteName: "PostComposerTests.\(UUID().uuidString)")!,
                key: "composer.images"
            )
        )
        let imageURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("community-composer-\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: imageURL) }
        let image = UIGraphicsImageRenderer(size: CGSize(width: 120, height: 80)).image { context in
            UIColor.systemBlue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 120, height: 80))
        }
        try XCTUnwrap(image.jpegData(compressionQuality: 0.9)).write(to: imageURL, options: .atomic)
        let form = CommunityComposerDraftForm(
            type: .images,
            title: "动作拆解",
            body: "连续动作的两帧拆解。",
            tags: ["教学"],
            location: nil,
            videoPath: nil,
            imagePaths: [imageURL.path]
        )
        let mediaStore = MediaStore(seedIfEmpty: false, monitorConnectivity: false, persistence: MediaPersistenceRepository(url: nil))

        await controller.publish(form: form, mediaStore: mediaStore)

        XCTAssertEqual(controller.state, .completed)
        XCTAssertEqual(controller.lastPublishedPost?.type, .images)
        XCTAssertEqual(repository.createdPayload?.media.count, 1)
        XCTAssertEqual(try XCTUnwrap(repository.createdPayload?.media.first?.aspectRatio), 1.5, accuracy: 0.01)
        let uploadCount = await uploadManager.uploadCount()
        XCTAssertEqual(uploadCount, 1)
        XCTAssertEqual(mediaStore.assets.first(where: { $0.kind == .image })?.uploadState, .completed)
    }
}

@MainActor
private final class FeedRepositoryStub: FeedRepository {
    var recommendedPages: [PagedResult<Post>] = []
    var followingPages: [PagedResult<Post>] = []
    var nearbyPages: [PagedResult<Post>] = []
    var latestPages: [PagedResult<Post>] = []
    var toggleLikeResult: Post?
    var toggleLikeError: Error?
    var createdPost: Post = makePost()
    var createdPayload: CommunityCreatePostPayload?

    func fetchRecommended(cursor: String?) async throws -> PagedResult<Post> {
        page(from: recommendedPages, cursor: cursor)
    }

    func fetchFollowing(cursor: String?) async throws -> PagedResult<Post> {
        page(from: followingPages.isEmpty ? recommendedPages : followingPages, cursor: cursor)
    }

    func fetchNearby(cursor: String?) async throws -> PagedResult<Post> {
        page(from: nearbyPages.isEmpty ? recommendedPages : nearbyPages, cursor: cursor)
    }

    func fetchLatest(cursor: String?) async throws -> PagedResult<Post> {
        page(from: latestPages.isEmpty ? recommendedPages : latestPages, cursor: cursor)
    }

    func fetchPostDetail(postID: UUID) async throws -> CommunityPostDetail {
        CommunityPostDetail(post: createdPost, comments: [])
    }

    func toggleLike(postID: UUID) async throws -> Post {
        if let toggleLikeError { throw toggleLikeError }
        return toggleLikeResult ?? makePost(id: postID, liked: true, likeCount: 1)
    }

    func toggleCollect(postID: UUID) async throws -> Post {
        makePost(id: postID, collected: true, collectCount: 1)
    }

    func toggleFollow(authorID: UUID) async throws -> CommunityFollowResult {
        CommunityFollowResult(authorID: authorID, isFollowing: true)
    }

    func addComment(postID: UUID, body: String) async throws -> CommunityPostDetail {
        CommunityPostDetail(post: createdPost, comments: [])
    }

    func createPost(_ payload: CommunityCreatePostPayload) async throws -> Post {
        createdPayload = payload
        return createdPost
    }

    func fetchViewerProfile() async throws -> RemoteProfile {
        .init(
            id: UUID(),
            accountNumber: "10000014",
            username: "player",
            displayName: "Player",
            nickname: "Player",
            avatarPath: nil,
            bio: "",
            status: "active",
            videoCount: 0,
            postCount: 0,
            likeCount: 0,
            createdAt: Date(),
            updatedAt: Date()
        )
    }

    func report(postID: UUID, reason: ReportReason, detail: String) async throws {}
    func hide(postID: UUID) async throws {}
    func block(authorID: UUID) async throws {}
    func delete(postID: UUID) async throws -> CommunityDeleteResult { CommunityDeleteResult(originalRecordingPreserved: true) }

    private func page(from pages: [PagedResult<Post>], cursor: String?) -> PagedResult<Post> {
        if let cursor, let index = Int(cursor.replacingOccurrences(of: "cursor-", with: "")), pages.indices.contains(index - 1) {
            return pages[index - 1]
        }
        return pages.first ?? .init(items: [], nextCursor: nil, hasMore: false)
    }
}

private actor MediaUploadManagerStub: MediaUploadManaging {
    private var count = 0

    func uploadImageAsset(
        _ asset: MediaAsset,
        sortOrder: Int,
        aspectRatio: Double
    ) async throws -> PostMedia {
        XCTAssertEqual(asset.kind, .image)
        count += 1
        return PostMedia(
            mediaAssetId: UUID(),
            sortOrder: sortOrder,
            aspectRatio: aspectRatio,
            thumbnailPath: "/storage/images/test/public",
            variant: .original
        )
    }

    func uploadCount() -> Int { count }
}

private actor BackendStub: BackendServing {
    func storedToken() async -> String? { "token" }
    func clearStoredToken() async {}
    func signIn(accountNumber: String, password: String) async throws -> AuthenticationResponse { throw APIError.serverUnavailable }
    func register(accountNumber: String, password: String, nickname: String) async throws -> AuthenticationResponse { throw APIError.serverUnavailable }
    func restoreSession() async throws -> SessionBootstrapResponse { .init(profile: try await currentProfile(), subscription: nil) }
    func currentProfile() async throws -> RemoteProfile {
        RemoteProfile(
            id: UUID(),
            accountNumber: "10000015",
            username: "player",
            displayName: "Player",
            nickname: "Player",
            avatarPath: nil,
            bio: "",
            status: "active",
            videoCount: 0,
            postCount: 0,
            likeCount: 0,
            createdAt: Date(),
            updatedAt: Date()
        )
    }
    func updateProfile(_ request: UpdateProfileRequest) async throws -> RemoteProfile { try await currentProfile() }
    func deleteAccount() async throws -> DeleteAccountResponse { .init(deleted: true) }
    func currentSubscription() async throws -> RemoteSubscription { throw APIError.serverUnavailable }
    func cloudUsage() async throws -> CloudUsage { .empty }
    func cloudFiles() async throws -> [CloudFile] { [] }
    func cloudVideos() async throws -> [CloudVideo] { [] }
    func uploadImage(data: Data, mimeType: String, title: String) async throws -> CloudFile { throw APIError.serverUnavailable }
    func deleteCloudFile(id: UUID) async throws -> DeletedResponse { .init(deleted: true) }
    func deleteCloudVideo(id: UUID) async throws -> DeletedResponse { .init(deleted: true) }
    func cloudImageData(path: String) async throws -> Data { Data() }
}

private func makePost(
    id: UUID = UUID(),
    type: PostType = .video,
    title: String = "测试帖子",
    liked: Bool = false,
    collected: Bool = false,
    likeCount: Int = 0,
    collectCount: Int = 0,
    publicationStatus: PostPublicationStatus? = .published
) -> Post {
    Post(
        id: id,
        authorId: UUID(),
        type: type,
        title: title,
        body: "测试内容",
        location: "青岛羽羽中心",
        createdAt: Date(),
        visibility: .public,
        media: [],
        statistics: PostStatistics(
            likeCount: likeCount,
            commentCount: 0,
            collectCount: collectCount,
            shareCount: 0
        ),
        viewerState: PostViewerState(
            isLiked: liked,
            isCollected: collected,
            isFollowingAuthor: false
        ),
        authorName: "测试球友",
        authorAvatarPath: nil,
        authorVerified: false,
        tags: ["训练"],
        publicationStatus: publicationStatus
    )
}

private actor InMemoryTokenStore: UserTokenStoring {
    private var token: String?

    func userToken() -> String? {
        token
    }

    func save(_ token: String) {
        self.token = token
    }

    func clear() {
        token = nil
    }
}

private actor StaticTokenProvider: UserTokenProviding {
    let token: String

    init(token: String) {
        self.token = token
    }

    func userToken() -> String? {
        token
    }
}

private final class CommunityImageURLProtocol: URLProtocol {
    private static let stateLock = NSLock()
    private static var payload = Data()
    private static var statusCode = 200
    private static var delay: TimeInterval = 0
    private static var requests = 0
    private static var stops = 0

    private let requestLock = NSLock()
    private var stopped = false

    static var requestCount: Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        return requests
    }

    static var stopCount: Int {
        stateLock.lock()
        defer { stateLock.unlock() }
        return stops
    }

    static func configure(payload: Data, statusCode: Int, delay: TimeInterval) {
        stateLock.lock()
        self.payload = payload
        self.statusCode = statusCode
        self.delay = delay
        requests = 0
        stops = 0
        stateLock.unlock()
    }

    static func reset() {
        configure(payload: Data(), statusCode: 200, delay: 0)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.stateLock.lock()
        Self.requests += 1
        let payload = Self.payload
        let statusCode = Self.statusCode
        let delay = Self.delay
        Self.stateLock.unlock()

        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.isStopped, let url = self.request.url else { return }
            let response = HTTPURLResponse(
                url: url,
                statusCode: statusCode,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "image/jpeg"]
            )!
            self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            self.client?.urlProtocol(self, didLoad: payload)
            self.client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {
        requestLock.lock()
        stopped = true
        requestLock.unlock()
        Self.stateLock.lock()
        Self.stops += 1
        Self.stateLock.unlock()
    }

    private var isStopped: Bool {
        requestLock.lock()
        defer { requestLock.unlock() }
        return stopped
    }
}

private struct APIClientTestPayload: Decodable, Sendable {
    let value: String
}

private final class URLProtocolStub: URLProtocol {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: APIError.invalidResponse)
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

// MARK: - Activity Center（今日）：幂等重试与排序

@MainActor
private final class FakeActivityRetryPerformer: ActivityRetryPerforming {
    var uploadTasks: [UploadTask] = []
    var aiJobs: [AIJob] = []
    var exportTasks: [ExportTask] = []
    private(set) var uploadRetryCalls: [UUID] = []
    private(set) var aiRetryCalls: [UUID] = []
    private(set) var exportCalls: [UUID] = []
    var exportProducesTask = true

    // 模拟 MediaStore 的状态守卫：只有 failed 才会被重新排队。
    func retryUpload(_ id: UUID) {
        uploadRetryCalls.append(id)
        guard let index = uploadTasks.firstIndex(where: { $0.id == id }), uploadTasks[index].state == .failed else { return }
        uploadTasks[index].state = .pending
    }

    func retryJob(_ id: UUID) {
        aiRetryCalls.append(id)
        guard let index = aiJobs.firstIndex(where: { $0.id == id }),
              aiJobs[index].state == .failed || aiJobs[index].state == .waitingRetry else { return }
        aiJobs[index].state = .queued
    }

    func export(timelineID: UUID) -> ExportTask? {
        exportCalls.append(timelineID)
        guard exportProducesTask else { return nil }
        let createdAt = exportTasks
            .filter { $0.timelineID == timelineID }
            .map(\.createdAt)
            .max()
            .map { $0.addingTimeInterval(1) } ?? Date()
        let task = ActivityRetryServiceTests.makeExport(timelineID: timelineID, state: .queued, createdAt: createdAt)
        exportTasks.append(task)
        return task
    }
}

@MainActor
final class ActivityRetryServiceTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    func testFailedUploadRetriesOnceAndSecondTapIsIdempotent() {
        let fake = FakeActivityRetryPerformer()
        let upload = makeUpload(state: .failed)
        fake.uploadTasks = [upload]
        let service = ActivityRetryService(performer: fake)
        let job = makeJob(id: upload.id, type: .upload, status: .failed)

        XCTAssertEqual(service.retry(job), .restarted(upload.id))
        XCTAssertEqual(service.retry(job), .alreadyRunning(upload.id))
        XCTAssertEqual(fake.uploadRetryCalls, [upload.id], "第二次点击不能再次触发上传重试")
    }

    func testAIJobRetryCoversFailedAndWaitingRetry() {
        let fake = FakeActivityRetryPerformer()
        var failed = AIJob.new(type: .qualityScore, assetID: UUID())
        failed.state = .failed
        var waiting = AIJob.new(type: .courtDetect, assetID: UUID())
        waiting.state = .waitingRetry
        fake.aiJobs = [failed, waiting]
        let service = ActivityRetryService(performer: fake)

        XCTAssertEqual(service.retry(makeJob(id: failed.id, type: .aiAnalysis, status: .failed)), .restarted(failed.id))
        XCTAssertEqual(service.retry(makeJob(id: waiting.id, type: .aiAnalysis, status: .running)), .restarted(waiting.id))
        XCTAssertEqual(service.retry(makeJob(id: failed.id, type: .aiAnalysis, status: .failed)), .alreadyRunning(failed.id))
        XCTAssertEqual(fake.aiRetryCalls, [failed.id, waiting.id])
    }

    func testFailedExportCreatesOneReplacementAndRepeatTapReturnsIt() throws {
        let fake = FakeActivityRetryPerformer()
        let timeline = UUID()
        let failed = Self.makeExport(timelineID: timeline, state: .failed, createdAt: base)
        fake.exportTasks = [failed]
        let service = ActivityRetryService(performer: fake)
        let job = makeJob(id: failed.id, type: .videoExport, status: .failed)

        let first = service.retry(job)
        guard case .restarted(let replacementID) = first else {
            return XCTFail("失败的导出应当新建一次导出，实际得到 \(first)")
        }
        XCTAssertNotEqual(replacementID, failed.id)
        XCTAssertEqual(service.retry(job), .alreadyRunning(replacementID))
        XCTAssertEqual(fake.exportCalls, [timeline], "重复点击不能生成第二个导出任务")

        let index = try XCTUnwrap(fake.exportTasks.firstIndex { $0.id == replacementID })
        fake.exportTasks[index].state = .completed
        XCTAssertEqual(service.retry(job), .alreadyCompleted(replacementID))
        XCTAssertEqual(fake.exportCalls.count, 1)
    }

    func testCompletedAndCancelledTasksAreNotRetried() {
        let fake = FakeActivityRetryPerformer()
        let completed = makeUpload(state: .completed)
        let cancelled = makeUpload(state: .cancelled)
        fake.uploadTasks = [completed, cancelled]
        let service = ActivityRetryService(performer: fake)

        XCTAssertEqual(service.retry(makeJob(id: completed.id, type: .upload, status: .completed)), .alreadyCompleted(completed.id))
        XCTAssertEqual(service.retry(makeJob(id: cancelled.id, type: .upload, status: .cancelled)), .notRetryable)
        XCTAssertEqual(service.retry(makeJob(id: UUID(), type: .upload, status: .failed)), .notFound)
        XCTAssertEqual(service.retry(makeJob(id: UUID(), type: .thumbnail, status: .failed)), .notRetryable)
        XCTAssertTrue(fake.uploadRetryCalls.isEmpty)
    }

    func testOrderingPutsOldCompletedJobsLast() {
        let oldCompleted = makeJob(type: .upload, status: .completed, createdAt: base.addingTimeInterval(-7_200), completedAt: base.addingTimeInterval(-7_000))
        let newCompleted = makeJob(type: .aiAnalysis, status: .completed, createdAt: base.addingTimeInterval(-600), completedAt: base.addingTimeInterval(-60))
        let running = makeJob(type: .videoExport, status: .running, createdAt: base.addingTimeInterval(-9_000))
        let failed = makeJob(type: .upload, status: .failed, createdAt: base.addingTimeInterval(-10_000))

        let ordered = ActivityCenterOrdering.sorted([oldCompleted, running, newCompleted, failed]).map(\.id)
        XCTAssertEqual(ordered, [failed.id, running.id, newCompleted.id, oldCompleted.id])
    }

    // MARK: Helpers

    private func makeJob(
        id: UUID = UUID(),
        type: ProcessingJobType,
        status: ProcessingJobStatus,
        createdAt: Date? = nil,
        completedAt: Date? = nil
    ) -> ProcessingJob {
        ProcessingJob(id: id, type: type, resourceId: UUID().uuidString, status: status, progress: 0.5, createdAt: createdAt ?? base, completedAt: completedAt)
    }

    private func makeUpload(state: UploadState) -> UploadTask {
        UploadTask(
            id: UUID(), assetID: UUID(), remoteUploadID: nil, fileName: "clip.mov",
            totalBytes: 100, uploadedBytes: 40, partSize: 10, completedParts: [], checksum: nil,
            state: state, priority: 0, networkPolicy: .wifiAndCellular, retryCount: 0,
            error: nil, createdAt: base, updatedAt: base
        )
    }

    static func makeExport(timelineID: UUID, state: ExportState, createdAt: Date) -> ExportTask {
        ExportTask(
            id: UUID(), timelineID: timelineID, preset: .hd1080p30, aspectRatio: .landscape16x9,
            state: state, progress: 0, outputAssetID: nil, outputPath: nil, error: nil,
            createdAt: createdAt, updatedAt: createdAt
        )
    }
}

// MARK: - Dark Mode 第一步：中性色 token

final class AdaptiveDesignTokenTests: XCTestCase {
    private func hex(_ color: Color, style: UIUserInterfaceStyle) -> UInt {
        let resolved = UIColor(color).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        resolved.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return (UInt((red * 255).rounded()) << 16) | (UInt((green * 255).rounded()) << 8) | UInt((blue * 255).rounded())
    }

    /// 浅色值必须与改造前的固定值完全一致，保证强制浅色下界面零变化。
    func testLightValuesMatchOriginalFixedTokens() {
        let expected: [(String, Color, UInt)] = [
            ("Brand.background", Brand.background, 0xF5F5F5),
            ("Brand.surfaceAlt", Brand.surfaceAlt, 0xF5F5F5),
            ("Brand.surface", Brand.surface, 0xFFFFFF),
            ("Brand.hairline", Brand.hairline, 0xECECEC),
            ("Brand.textPrimary", Brand.textPrimary, 0x0A0A0A),
            ("Brand.textSecondary", Brand.textSecondary, 0x666666),
            ("Brand.textTertiary", Brand.textTertiary, 0x999999),
            ("ReferenceDesign.ink", ReferenceDesign.ink, 0x0A0A0A),
            ("ReferenceDesign.secondary", ReferenceDesign.secondary, 0x666666),
            ("ReferenceDesign.tertiary", ReferenceDesign.tertiary, 0x999999),
            ("ReferenceDesign.canvas", ReferenceDesign.canvas, 0xF5F5F5),
            ("ReferenceDesign.line", ReferenceDesign.line, 0xECECEC),
        ]
        for (name, color, value) in expected {
            XCTAssertEqual(hex(color, style: .light), value, name)
        }
    }

    func testDarkValuesKeepTextReadableOnSurfaces() {
        XCTAssertEqual(hex(Brand.background, style: .dark), Palette.canvasDark)
        XCTAssertEqual(hex(Brand.surface, style: .dark), Palette.surfaceDark)
        XCTAssertEqual(hex(Brand.textPrimary, style: .dark), Palette.textPrimaryDark)
        XCTAssertEqual(hex(ReferenceDesign.ink, style: .dark), Palette.textPrimaryDark)
        XCTAssertNotEqual(hex(Brand.surface, style: .dark), hex(Brand.textPrimary, style: .dark))
    }

    /// 品牌色在强制深色的录像页面里也在用，必须保持固定。
    func testBrandAccentsStayFixedAcrossStyles() {
        for color in [Brand.primary, Brand.lime, Brand.teal, Brand.danger, ReferenceDesign.lime, ReferenceDesign.limeDark] {
            XCTAssertEqual(hex(color, style: .light), hex(color, style: .dark))
        }
    }
}
