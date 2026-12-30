import SwiftUI

private struct ReferenceCommunitySearch: View {
    @Environment(\.dismiss) private var dismiss

    let openPost: (Post) -> Void

    @State private var query = ""
    @State private var model = CommunitySearchViewModel()

    var body: some View {
        NavigationStack {
            List {
                switch model.state {
                case .queryEmpty:
                    ContentUnavailableView("搜索 Community", systemImage: "magnifyingglass", description: Text("从服务器搜索帖子、话题和用户"))
                case .searching:
                    HStack { Spacer(); ProgressView("搜索中"); Spacer() }
                case .noResults:
                    ContentUnavailableView.search(text: query)
                case .error(let message):
                    ContentUnavailableView {
                        Label("搜索失败", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("重试") { model.retry() }
                            .buttonStyle(.borderedProminent)
                            .tint(ReferenceDesign.ink)
                    }
                case .results(let result):
                    if !result.topics.isEmpty {
                        Section("话题") {
                            ForEach(result.topics) { topic in
                                LabeledContent("#\(topic.displayName)", value: "\(topic.postCount) 篇")
                            }
                        }
                    }
                    if !result.users.isEmpty {
                        Section("用户") {
                            ForEach(result.users) { user in
                                LabeledContent(user.displayName ?? user.nickname, value: "\(user.postCount) 篇")
                            }
                        }
                    }
                    if !result.posts.isEmpty {
                        Section("帖子") {
                        ForEach(result.posts.map { $0.asPost() }) { post in
                        Button {
                            dismiss()
                            openPost(post)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(post.title)
                                    .font(.headline)
                                    .foregroundStyle(ReferenceDesign.ink)
                                Text(post.summary ?? post.body)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "搜索球友、训练、高光、装备")
            .navigationTitle("搜索")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .onChange(of: query) { _, value in model.submit(value) }
        }
    }
}

private func friendlyMessage(for error: Error) -> String {
    if let apiError = error as? APIError {
        switch apiError {
        case .offline:
            return "网络不可用，请检查连接后重试。"
        case .unauthorized:
            return "登录状态已失效，请重新登录。"
        case .serverUnavailable:
            return "服务暂时不可用，请稍后再试。"
        default:
            return apiError.errorDescription ?? "操作失败，请稍后重试。"
        }
    }
    return (error as? LocalizedError)?.errorDescription ?? "操作失败，请稍后重试。"
}
