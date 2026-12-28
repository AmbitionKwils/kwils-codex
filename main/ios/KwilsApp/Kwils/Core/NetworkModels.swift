import Foundation

struct CredentialsRequest: Codable, Sendable {
    let accountNumber: String
    let password: String
}

struct RegisterRequest: Codable, Sendable {
    let accountNumber: String
    let password: String
    let nickname: String
}

struct MessageResponse: Codable, Sendable {
    let message: String
}

struct AuthenticationResponse: Codable, Sendable {
    let token: String
    let profile: RemoteProfile
    let subscription: RemoteSubscription?
}

struct RemoteProfile: Codable, Sendable, Equatable {
    let id: UUID
    let accountNumber: String?
    let username: String
    let displayName: String
    let nickname: String
    let avatarPath: String?
    let bio: String
    let status: String
    let videoCount: Int
    let postCount: Int
    let likeCount: Int
    let createdAt: Date
    let updatedAt: Date
}

struct RemoteSubscription: Codable, Sendable, Equatable {
    let id: UUID?
    let status: String
    let planID: String
    let planName: String
    let provider: String
    let source: String
    let entitlements: [String]
    let cloudQuotaBytes: Int
    let startedAt: Date?
    let expiresAt: Date?
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case status
        case planID = "planId"
        case planName
        case provider
        case source
        case entitlements
        case cloudQuotaBytes
        case startedAt
        case expiresAt
        case updatedAt
    }
}

struct CloudVideo: Identifiable, Codable, Sendable {
    let id: UUID
    let title: String
    let courtName: String
    let duration: TimeInterval
    let status: String
    let sizeBytes: Int
    let createdAt: Date
}

/// 云空间用量(每用户免费配额,视频+图片共同计入)。
struct CloudUsage: Codable, Sendable {
    let videoBytes: Int
    let fileBytes: Int
    let totalBytes: Int
    let quotaBytes: Int
    let availableBytes: Int
    let videoCount: Int
    let fileCount: Int

    static let empty = CloudUsage(videoBytes: 0, fileBytes: 0, totalBytes: 0,
                                  quotaBytes: 2 * 1024 * 1024 * 1024, availableBytes: 2 * 1024 * 1024 * 1024,
                                  videoCount: 0, fileCount: 0)
}

/// 云空间统一文件(视频或图片)。
struct CloudFile: Identifiable, Codable, Sendable {
    let id: UUID
    let type: String          // "video" | "image"
    let title: String
    let sizeBytes: Int
    let mimeType: String
    let createdAt: Date
    let thumbUrl: String
    let fileUrl: String
    var isVideo: Bool { type == "video" }
}

struct CloudFilesResponse: Codable, Sendable { let files: [CloudFile] }
struct DeletedResponse: Codable, Sendable { let deleted: Bool }

// 直播中继(服务器转推 + 自动存档)
struct LiveIngest: Codable, Sendable {
    let server: String
    let streamKey: String
    let url: String
}
struct RestreamTarget: Codable, Sendable {
    let platform: String
    let server: String
    let streamKey: String
    let enabled: Bool
}
struct RestreamTargetsResponse: Codable, Sendable { let targets: [RestreamTarget] }
struct RestreamUpsertRequest: Codable, Sendable {
    let platform: String
    let server: String
    let streamKey: String
    let enabled: Bool
}

struct CreatePostRequest: Codable, Sendable {
    let title: String
    let content: String
    let category: String
    let videoId: UUID?
    let mediaVariant: MediaVariant?
    let sourceAssetId: UUID?
    let sourceSessionId: UUID?
    let sourceHighlightId: UUID?
    let media: [PostMedia]
    let visibility: PostVisibility
    let location: String?
    let topics: [String]
}

struct AddCommentRequest: Codable, Sendable {
    let content: String
}

struct BadmintonNewsItem: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let title: String
    let localizedTitle: String?
    let source: String
    let url: URL
    let publishedAt: Date
    let summary: String
    let localizedSummary: String?
    let articleBody: String?
    let imageURL: URL?
    let aiOrganized: Bool?
}

struct PostDetailResponse: Codable, Sendable {
    let post: CommunityPost
    let comments: [CommunityComment]
}

struct CommunityFeedPage: Codable, Sendable {
    let items: [CommunityPost]
    let nextCursor: String?
    let hasMore: Bool
}

struct RemoteCommunityUser: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let nickname: String
    let postCount: Int
    let isFollowing: Bool
    let createdAt: Date
}

struct AuthenticationPrompt: Identifiable {
    let id = UUID()
    let message: String
}

enum SessionState {
    case checking
    case signedOut
    case signedIn
}

enum RecordingSyncState: String, Codable, Hashable, Sendable {
    case pending
    case uploading
    case uploaded
    case failed

    var label: String {
        switch self {
        case .pending: "待同步"
        case .uploading: "正在上传"
        case .uploaded: "已同步"
        case .failed: "同步失败"
        }
    }
}

struct ReferenceExperienceBootstrap: Codable, Sendable {
    let source: String
    let home: Home
    let community: Community
    let arena: Arena
    let capture: Capture
    let profile: Profile

    struct Home: Codable, Sendable {
        let connectedDeviceCount: Int
        let recordingSecondsToday: Int
        let caloriesToday: Int
        let matchesToday: Int
    }

    struct Community: Codable, Sendable { let topics: [String] }

    struct Arena: Codable, Sendable {
        let city: String
        let temperatureCelsius: Int
        let availableVenueCount: Int
        let joinableGameCount: Int
    }

    struct Capture: Codable, Sendable {
        let expectedCameraCount: Int
        let quality: String
        let frameRate: Int
        let aiCapabilities: [String]
    }

    struct Profile: Codable, Sendable {
        let works: Int
        let followers: Int
        let following: Int
        let likes: Int
        let cloudUsedGB: Double
        let cloudQuotaGB: Double
    }
}

enum ProductionDefaults {
    static var snapshot: AppSnapshot {
        AppSnapshot(
            profile: AthleteProfile(
                nickname: "未登录球友",
                level: "登录后查看个人数据",
                badge: "LOCAL FIRST",
                cloudUsed: 0,
                cloudTotal: 0,
                formScore: 0,
                matches: 0,
                highlights: 0,
                weeklyHours: 0
            ),
            recordings: [],
            aiTasks: [],
            shareDrafts: [],
            clipExports: [],
            posts: [],
            comments: [],
            gear: [],
            venues: []
        )
    }
}
