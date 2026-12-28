import Foundation

enum ProcessingJobType: String, Codable, CaseIterable, Hashable, Sendable {
    case mediaValidation = "media_validation"
    case videoTranscode = "video_transcode"
    case aiAnalysis = "ai_analysis"
    case videoExport = "video_export"
    case thumbnail
    case poster
    case communityPlayback = "community_playback"
    case hlsProcessing = "hls_processing"
    case upload
}

enum ProcessingJobStatus: String, Codable, CaseIterable, Hashable, Sendable {
    case queued
    case preparing
    case running
    case completed
    case failed
    case cancelled
}

struct ProcessingJob: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    let type: ProcessingJobType
    let resourceId: String
    let status: ProcessingJobStatus
    let progress: Double
    let createdAt: Date
    let startedAt: Date?
    let completedAt: Date?
    let errorCode: String?

    init(
        id: UUID = UUID(),
        type: ProcessingJobType,
        resourceId: String,
        status: ProcessingJobStatus,
        progress: Double,
        createdAt: Date,
        startedAt: Date? = nil,
        completedAt: Date? = nil,
        errorCode: String? = nil
    ) {
        self.id = id
        self.type = type
        self.resourceId = resourceId
        self.status = status
        self.progress = min(max(progress, 0), 1)
        self.createdAt = createdAt
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.errorCode = errorCode
    }
}

protocol ActivityCenterRepositoryProtocol: Sendable {
    func jobs() async throws -> [ProcessingJob]
}

actor ActivityCenterRepository: ActivityCenterRepositoryProtocol {
    static let shared = ActivityCenterRepository()
    private let client: APIClient

    init(client: APIClient = APIClient()) {
        self.client = client
    }

    func jobs() async throws -> [ProcessingJob] {
        try await client.get("/activity/jobs")
    }

    static func merge(local: [ProcessingJob], remote: [ProcessingJob]) -> [ProcessingJob] {
        var jobs = Dictionary(uniqueKeysWithValues: remote.map { ($0.id, $0) })
        for job in local { jobs[job.id] = job }
        return jobs.values.sorted { $0.createdAt > $1.createdAt }
    }
}
