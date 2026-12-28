import Foundation

enum MediaProcessingJobType: String, Codable, CaseIterable, Hashable, Sendable {
    case thumbnail
    case proxy
    case highlightRender = "highlight_render"
    case communityTranscode = "community_transcode"
    case export
    case analysis
}

enum MediaProcessingJobStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case queued
    case preparing
    case processing
    case uploading
    case completed
    case failed
    case cancelled
}

struct MediaProcessingJob: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let type: MediaProcessingJobType
    let idempotencyKey: String
    let inputAssetId: UUID
    let outputAssetId: UUID?
    let processorVersion: String
    let status: MediaProcessingJobStatus
    let progress: Double
    let retryCount: Int
    let errorCode: String?
    let createdAt: Date
    let startedAt: Date?
    let completedAt: Date?

    init(
        id: UUID = UUID(),
        type: MediaProcessingJobType,
        idempotencyKey: String,
        inputAssetId: UUID,
        outputAssetId: UUID? = nil,
        processorVersion: String,
        status: MediaProcessingJobStatus,
        progress: Double,
        retryCount: Int = 0,
        errorCode: String? = nil,
        createdAt: Date,
        startedAt: Date? = nil,
        completedAt: Date? = nil
    ) {
        self.id = id
        self.type = type
        self.idempotencyKey = idempotencyKey
        self.inputAssetId = inputAssetId
        self.outputAssetId = outputAssetId
        self.processorVersion = processorVersion
        self.status = status
        self.progress = min(max(progress, 0), 1)
        self.retryCount = max(0, retryCount)
        self.errorCode = errorCode
        self.createdAt = createdAt
        self.startedAt = startedAt
        self.completedAt = completedAt
    }

    func retrying() -> MediaProcessingJob {
        MediaProcessingJob(
            id: id,
            type: type,
            idempotencyKey: idempotencyKey,
            inputAssetId: inputAssetId,
            outputAssetId: outputAssetId,
            processorVersion: processorVersion,
            status: .queued,
            progress: 0,
            retryCount: retryCount + 1,
            errorCode: nil,
            createdAt: createdAt
        )
    }

    var processingJob: ProcessingJob {
        ProcessingJob(
            id: id,
            type: type.processingJobType,
            resourceId: inputAssetId.uuidString,
            status: status.processingJobStatus,
            progress: progress,
            createdAt: createdAt,
            startedAt: startedAt,
            completedAt: completedAt,
            errorCode: errorCode
        )
    }
}

private extension MediaProcessingJobType {
    var processingJobType: ProcessingJobType {
        switch self {
        case .thumbnail: .thumbnail
        case .proxy: .videoTranscode
        case .highlightRender, .export: .videoExport
        case .communityTranscode: .communityPlayback
        case .analysis: .aiAnalysis
        }
    }
}

private extension MediaProcessingJobStatus {
    var processingJobStatus: ProcessingJobStatus {
        switch self {
        case .queued: .queued
        case .preparing: .preparing
        case .processing, .uploading: .running
        case .completed: .completed
        case .failed: .failed
        case .cancelled: .cancelled
        }
    }
}
