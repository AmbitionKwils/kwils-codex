import SwiftUI

struct VideoTitleAIButton: View {
    @Environment(\.aiService) private var aiService

    @Binding var title: String
    let type: String
    let tags: [String]
    let note: String

    @State private var viewModel = VideoTitleAIViewModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Task { await generate() }
            } label: {
                HStack {
                    if viewModel.isLoading {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Label("AI 生成标题", systemImage: "sparkles")
                }
            }
            .disabled(viewModel.isLoading || note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            if let errorMessage = viewModel.errorMessage {
                AIInlineError(message: errorMessage) {
                    Task { await retry() }
                }
            }
        }
    }

    @MainActor
    private func generate() async {
        await viewModel.generate(
            request: VideoTitleRequest(type: type, tags: tags, note: note),
            using: aiService
        )
        if let generatedTitle = viewModel.result?.title {
            title = generatedTitle
        }
    }

    @MainActor
    private func retry() async {
        await viewModel.retry(using: aiService)
        if let generatedTitle = viewModel.result?.title {
            title = generatedTitle
        }
    }
}

struct CommunityCaptionAIButton: View {
    @Environment(\.aiService) private var aiService

    @Binding var caption: String
    let title: String
    let tags: [String]
    var style = "young"

    @State private var viewModel = CommunityCaptionAIViewModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Task { await generate() }
            } label: {
                HStack {
                    if viewModel.isLoading {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Label("AI 生成文案", systemImage: "text.badge.star")
                }
            }
            .disabled(viewModel.isLoading || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            if let hashtags = viewModel.result?.hashtags, !hashtags.isEmpty {
                Text(hashtags.map { "#\($0)" }.joined(separator: " "))
                    .font(.caption)
                    .foregroundStyle(Brand.primary)
            }

            if let errorMessage = viewModel.errorMessage {
                AIInlineError(message: errorMessage) {
                    Task { await retry() }
                }
            }
        }
    }

    @MainActor
    private func generate() async {
        await viewModel.generate(
            request: CommunityCaptionRequest(title: title, tags: tags, style: style),
            using: aiService
        )
        applyGeneratedCaption()
    }

    @MainActor
    private func retry() async {
        await viewModel.retry(using: aiService)
        applyGeneratedCaption()
    }

    @MainActor
    private func applyGeneratedCaption() {
        guard let result = viewModel.result else { return }
        let hashtags = result.hashtags.map { "#\($0)" }.joined(separator: " ")
        caption = hashtags.isEmpty ? result.caption : "\(result.caption)\n\n\(hashtags)"
    }
}

struct AIInlineError: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(Brand.danger)
            Button("重新尝试", action: retry)
                .font(.caption.weight(.black))
        }
    }
}
