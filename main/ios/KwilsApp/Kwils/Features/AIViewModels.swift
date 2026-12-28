import Foundation
import Observation

@MainActor
@Observable
final class AIReviewViewModel {
    var isLoading = false
    var errorMessage: String?
    var result: TrainingTextAssistantResponse?
    var latestJob: RemoteAIJob?

    private var lastText: String?

    func generate(text: String, using service: AIService) async {
        let cleanText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanText.isEmpty else {
            errorMessage = "请先填写训练或比赛描述。"
            return
        }

        lastText = cleanText
        await load(using: service) {
            try await service.generateTrainingTextAssistant(
                TrainingTextAssistantRequest(
                    trainingText: cleanText,
                    videoType: "训练复盘",
                    tags: ["羽毛球", "训练复盘"],
                    style: "真实球场笔记"
                )
            )
        }
    }

    func retry(using service: AIService) async {
        guard let lastText else { return }
        await generate(text: lastText, using: service)
    }

    private func load(
        using service: AIService,
        _ operation: () async throws -> TrainingTextAssistantResponse
    ) async {
        isLoading = true
        errorMessage = nil
        result = nil
        latestJob = nil
        defer { isLoading = false }

        do {
            let response = try await operation()
            result = response
            if let jobId = response.jobId {
                latestJob = try? await service.fetchAIJob(id: jobId)
            }
        } catch is CancellationError {
            return
        } catch let error as APIError {
            latestJob = error.aiJob
            errorMessage = error.errorDescription ?? "AI 复盘生成失败，请重试。"
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? "AI 复盘生成失败，请重试。"
        }
    }
}

@MainActor
@Observable
final class VideoTitleAIViewModel {
    var isLoading = false
    var errorMessage: String?
    var result: VideoTitleResponse?

    private var lastRequest: VideoTitleRequest?

    func generate(request: VideoTitleRequest, using service: AIService) async {
        guard !request.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = "请先填写片段说明。"
            return
        }

        lastRequest = request
        await load {
            try await service.generateVideoTitle(request)
        }
    }

    func retry(using service: AIService) async {
        guard let lastRequest else { return }
        await generate(request: lastRequest, using: service)
    }

    private func load(_ operation: () async throws -> VideoTitleResponse) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            result = try await operation()
        } catch is CancellationError {
            return
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? "标题生成失败，请重试。"
        }
    }
}

@MainActor
@Observable
final class CommunityCaptionAIViewModel {
    var isLoading = false
    var errorMessage: String?
    var result: CommunityCaptionResponse?

    private var lastRequest: CommunityCaptionRequest?

    func generate(request: CommunityCaptionRequest, using service: AIService) async {
        guard !request.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = "请先填写发布标题。"
            return
        }

        lastRequest = request
        await load {
            try await service.generateCommunityCaption(request)
        }
    }

    func retry(using service: AIService) async {
        guard let lastRequest else { return }
        await generate(request: lastRequest, using: service)
    }

    private func load(_ operation: () async throws -> CommunityCaptionResponse) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            result = try await operation()
        } catch is CancellationError {
            return
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? "文案生成失败，请重试。"
        }
    }
}
