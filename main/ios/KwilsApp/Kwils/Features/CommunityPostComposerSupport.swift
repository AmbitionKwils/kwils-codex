import Foundation
import Observation
import UIKit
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
