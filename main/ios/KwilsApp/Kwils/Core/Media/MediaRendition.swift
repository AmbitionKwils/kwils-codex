import Foundation

// RecordingAsset remains the persisted source of truth; MediaAsset is its Phase 4 contract name.
typealias MediaAsset = RecordingAsset

enum MediaRenditionStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case pending
    case processing
    case available
    case failed
    case cancelled
}

struct MediaRendition: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let assetId: UUID
    let variant: MediaVariant
    let codec: String
    let container: String
    let width: Int
    let height: Int
    let fps: Double
    let bitrate: Int
    let duration: TimeInterval
    let remotePath: String
    let localPath: String?
    let status: MediaRenditionStatus
    let createdAt: Date

    init(
        id: UUID = UUID(),
        assetId: UUID,
        variant: MediaVariant,
        codec: String,
        container: String,
        width: Int,
        height: Int,
        fps: Double,
        bitrate: Int,
        duration: TimeInterval,
        remotePath: String,
        localPath: String? = nil,
        status: MediaRenditionStatus,
        createdAt: Date
    ) {
        self.id = id
        self.assetId = assetId
        self.variant = variant
        self.codec = codec
        self.container = container
        self.width = max(0, width)
        self.height = max(0, height)
        self.fps = max(0, fps)
        self.bitrate = max(0, bitrate)
        self.duration = max(0, duration)
        self.remotePath = remotePath
        self.localPath = localPath
        self.status = status
        self.createdAt = createdAt
    }
}
