import SwiftUI

struct AIService: Sendable {
    private let client: APIClient

    init(client: APIClient) {
        self.client = client
    }

    func generateReviewSummary(_ request: ReviewSummaryRequest) async throws -> ReviewSummaryResponse {
        try await client.post("/api/ai/review-summary", body: request)
    }

    func generateVideoTitle(_ request: VideoTitleRequest) async throws -> VideoTitleResponse {
        try await client.post("/api/ai/video-title", body: request)
    }

    func generateCommunityCaption(_ request: CommunityCaptionRequest) async throws -> CommunityCaptionResponse {
        try await client.post("/api/ai/community-caption", body: request)
    }

    func generateTrainingTextAssistant(_ request: TrainingTextAssistantRequest) async throws -> TrainingTextAssistantResponse {
        try await client.post("/api/ai/training-text-assistant", body: request)
    }

    func requestCourtDetection(_ request: VideoAIStageRequest) async throws -> VideoAIStageResponse {
        try await client.post("/api/ai/court-detect", body: request)
    }

    func requestFramingSuggestion(_ request: VideoAIStageRequest) async throws -> VideoAIStageResponse {
        try await client.post("/api/ai/framing-suggestion", body: request)
    }

    func requestVideoAnalysis(_ request: VideoAIStageRequest) async throws -> VideoAIStageResponse {
        try await client.post("/api/ai/video-analyze", body: request)
    }

    func requestAutoEdit(_ request: VideoAIStageRequest) async throws -> VideoAIStageResponse {
        try await client.post("/api/ai/auto-edit", body: request)
    }

    func fetchAIJob(id: UUID) async throws -> RemoteAIJob {
        try await client.get("/api/ai/jobs/\(id)")
    }

    func downloadHighlightClip(clipID: UUID) async throws -> Data {
        try await client.downloadData("/api/ai/highlight-clips/\(clipID)/file")
    }

    func downloadHighlightCover(clipID: UUID) async throws -> Data {
        try await client.downloadData("/api/ai/highlight-clips/\(clipID)/cover")
    }

    static let live = AIService(client: APIClient(timeout: 180))
}

private struct AIServiceKey: EnvironmentKey {
    static let defaultValue = AIService.live
}

extension EnvironmentValues {
    var aiService: AIService {
        get { self[AIServiceKey.self] }
        set { self[AIServiceKey.self] = newValue }
    }
}
