import Foundation

protocol MediaUploadManaging: Sendable {
    func uploadImageAsset(
        _ asset: MediaAsset,
        sortOrder: Int,
        aspectRatio: Double
    ) async throws -> PostMedia
}

actor UploadManager: MediaUploadManaging {
    private let client: APIClient

    init(client: APIClient = APIClient()) {
        self.client = client
    }

    func uploadImageAsset(
        _ asset: MediaAsset,
        sortOrder: Int,
        aspectRatio: Double
    ) async throws -> PostMedia {
        guard asset.kind == .image,
              let localURL = asset.localURL,
              FileManager.default.fileExists(atPath: localURL.path) else {
            throw APIError.rejected("本地图片文件不存在，草稿已保留。", job: nil)
        }

        let mimeType = try Self.imageMIMEType(for: localURL)
        let data = try Data(contentsOf: localURL, options: .mappedIfSafe)
        guard !data.isEmpty else {
            throw APIError.rejected("图片文件为空，草稿已保留。", job: nil)
        }
        let uploaded = try await client.uploadImage(data: data, mimeType: mimeType, title: asset.title)
        let publicPath = "/storage/images/\(uploaded.id.uuidString.lowercased())/public"
        return PostMedia(
            mediaAssetId: uploaded.id,
            sortOrder: sortOrder,
            aspectRatio: min(3, max(0.35, aspectRatio)),
            thumbnailPath: publicPath,
            playbackPath: nil,
            variant: .original
        )
    }

    private static func imageMIMEType(for url: URL) throws -> String {
        switch url.pathExtension.lowercased() {
        case "jpg", "jpeg": "image/jpeg"
        case "png": "image/png"
        case "heic", "heif": "image/heic"
        case "webp": "image/webp"
        case "gif": "image/gif"
        default:
            throw APIError.rejected("仅支持 JPG、PNG、HEIC、WEBP 或 GIF 图片。", job: nil)
        }
    }
}

enum MediaVariant: String, Codable, CaseIterable, Hashable, Sendable {
    case original
    case proxy
    case thumbnail
    case poster
    case highlight
    case communityPlayback = "community_playback"
    case export
}

enum PostPublicationStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case draft
    case mediaUploading = "media_uploading"
    case processing
    case readyToPublish = "ready_to_publish"
    case publishing
    case published
    case failed
}

struct CommunityMediaReference: Codable, Hashable, Sendable {
    var sourceAssetID: UUID
    var playbackAssetID: UUID?
    var sourceSessionID: UUID?
    var sourceHighlightID: UUID?
    var variant: MediaVariant
    var localPath: String?
    var remoteVideoID: UUID?
    var duration: TimeInterval
    var thumbnailPath: String?
    var sport: String
}

struct PostDraft: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var type: PostType
    var title: String
    var caption: String
    var topicNames: [String]
    var location: String?
    var visibility: PostVisibility
    var media: CommunityMediaReference?
    var imagePaths: [String]?
    var imageMedia: [PostMedia]?
    var status: PostPublicationStatus
    var lastError: String?
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        type: PostType,
        title: String = "",
        caption: String = "",
        topicNames: [String] = [],
        location: String? = nil,
        visibility: PostVisibility = .public,
        media: CommunityMediaReference? = nil,
        imagePaths: [String]? = nil,
        imageMedia: [PostMedia]? = nil,
        status: PostPublicationStatus = .draft,
        lastError: String? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.type = type
        self.title = title
        self.caption = caption
        self.topicNames = topicNames
        self.location = location
        self.visibility = visibility
        self.media = media
        self.imagePaths = imagePaths
        self.imageMedia = imageMedia
        self.status = status
        self.lastError = lastError
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

struct Topic: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let slug: String
    let displayName: String
    let coverPath: String?
    let postCount: Int
}

enum CommunityEventType: String, Codable, CaseIterable, Hashable, Sendable {
    case postImpression
    case postOpen
    case videoStart
    case videoComplete
    case like
    case collect
    case follow
    case share
}

struct CommunityTelemetryEvent: Identifiable, Codable, Hashable, Sendable {
    let eventId: UUID
    let postId: UUID?
    let type: CommunityEventType
    let timestamp: Date
    let context: [String: String]

    var id: UUID { eventId }
}

private struct CommunityTelemetryBatch: Codable, Sendable {
    let events: [CommunityTelemetryEvent]
}

actor CommunityTelemetryClient {
    static let shared = CommunityTelemetryClient()

    private let client: APIClient
    private let privacyRepository: PrivacyRepository
    private let defaults: UserDefaults
    private let storageKey = "kwils.community.telemetry.pending"
    private var pending: [CommunityTelemetryEvent]
    private var semanticDeduplication = Set<String>()
    private var flushTask: Task<Void, Never>?
    private var consent: Bool?

    init(
        client: APIClient = APIClient(),
        privacyRepository: PrivacyRepository = PrivacyRepository(backend: ProfilePhase3BackendClient()),
        defaults: UserDefaults = .standard
    ) {
        self.client = client
        self.privacyRepository = privacyRepository
        self.defaults = defaults
        pending = (defaults.data(forKey: storageKey))
            .flatMap { try? JSONDecoder().decode([CommunityTelemetryEvent].self, from: $0) } ?? []
    }

    func record(
        _ type: CommunityEventType,
        postID: UUID?,
        context: [String: String] = [:],
        deduplicationKey: String? = nil
    ) async {
        guard await hasConsent() else { return }
        if let deduplicationKey, !semanticDeduplication.insert(deduplicationKey).inserted { return }
        pending.append(CommunityTelemetryEvent(
            eventId: UUID(),
            postId: postID,
            type: type,
            timestamp: .now,
            context: context
        ))
        persist()
        if pending.count >= 20 {
            await flush()
        } else {
            scheduleFlush()
        }
    }

    func flush() async {
        flushTask?.cancel()
        flushTask = nil
        guard !pending.isEmpty, await hasConsent() else { return }
        let batch = Array(pending.prefix(50))
        do {
            let _: CommunityTelemetryBatchResponse = try await client.post(
                "/community/events/batch",
                body: CommunityTelemetryBatch(events: batch)
            )
            let sent = Set(batch.map(\.eventId))
            pending.removeAll { sent.contains($0.eventId) }
            persist()
            if !pending.isEmpty { scheduleFlush() }
        } catch {
            scheduleFlush(delay: .seconds(30))
        }
    }

    private func hasConsent() async -> Bool {
        if let consent { return consent }
        if let preferences = try? await privacyRepository.fetch() {
            consent = preferences.analyticsConsent
        } else {
            consent = false
        }
        return consent == true
    }

    private func scheduleFlush(delay: Duration = .seconds(5)) {
        guard flushTask == nil else { return }
        flushTask = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await flush()
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(pending) {
            defaults.set(data, forKey: storageKey)
        }
    }
}

private struct CommunityTelemetryBatchResponse: Codable, Sendable {
    let accepted: Int
    let duplicates: Int
    let privacySuppressed: Bool
}

enum ReportReason: String, Codable, CaseIterable, Hashable, Sendable {
    case spam
    case harassment
    case unsafe
    case copyright
    case other
}
