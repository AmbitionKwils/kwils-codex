import SwiftUI

// 资讯 — multi-sport content, embedded as the "资讯" segment inside 发现 (CommunityView).
// Real data comes from the backend news source (currently badminton); other sports
// are honestly marked "即将开放". No outer ScrollView — the parent feed scrolls.
struct NewsContent: View {
    @Environment(AppStore.self) private var store

    @State private var sport: SportFilter = .recommended
    @State private var selectedNews: BadmintonNewsItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            sportChips
            content
        }
        .sheet(item: $selectedNews) { NewsDetailSheet(item: $0) }
        .task { await store.refreshBadmintonNews() }
    }

    private var sportChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SportFilter.allCases) { item in
                    let active = sport == item
                    Button { sport = item } label: {
                        Text(item.label)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(active ? Color.white : Brand.textSecondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(active ? Brand.accent : Brand.surface, in: Capsule())
                            .overlay { Capsule().stroke(active ? .clear : Brand.hairline) }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private var content: some View {
        if sport.usesNews {
            newsFeed
        } else {
            comingSoon
        }
    }

    @ViewBuilder
    private var newsFeed: some View {
        if store.isNewsLoading && store.badmintonNews.isEmpty {
            MediaPlaceholder(height: 200, icon: "newspaper", caption: "正在拉取最新运动资讯…")
        } else if let error = store.newsError, store.badmintonNews.isEmpty {
            ContentUnavailableView {
                Label("资讯加载失败", systemImage: "wifi.exclamationmark")
            } description: {
                Text(error)
            } actions: {
                Button("重新加载") { Task { await store.refreshBadmintonNews() } }
            }
        } else if store.badmintonNews.isEmpty {
            MediaPlaceholder(height: 200, icon: "newspaper", caption: "暂时没有新内容，稍后再来看看")
        } else {
            HStack(alignment: .top, spacing: 12) {
                LazyVStack(spacing: 12) {
                    ForEach(leftColumn) { NewsFeedCard(item: $0) { selectedNews = $0 } }
                }
                LazyVStack(spacing: 12) {
                    ForEach(rightColumn) { NewsFeedCard(item: $0) { selectedNews = $0 } }
                }
            }
        }
    }

    private var comingSoon: some View {
        VStack(spacing: 14) {
            MediaPlaceholder(height: 220, icon: sport.icon, caption: "\(sport.label)内容即将开放")
            HStack(spacing: 8) {
                StatusPill(text: "即将开放", tone: Brand.cyan)
                Text("Kwils 正在接入更多运动项目的赛事与训练内容。")
                    .font(.caption)
                    .foregroundStyle(Brand.textSecondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    private var leftColumn: [BadmintonNewsItem] {
        store.badmintonNews.enumerated().compactMap { $0.offset.isMultiple(of: 2) ? $0.element : nil }
    }
    private var rightColumn: [BadmintonNewsItem] {
        store.badmintonNews.enumerated().compactMap { $0.offset.isMultiple(of: 2) ? nil : $0.element }
    }
}

enum SportFilter: String, CaseIterable, Identifiable {
    case recommended, badminton, tennis, running, cycling, football, basketball
    var id: String { rawValue }
    var label: String {
        switch self {
        case .recommended: "推荐"
        case .badminton: "羽毛球"
        case .tennis: "网球"
        case .running: "跑步"
        case .cycling: "骑行"
        case .football: "足球"
        case .basketball: "篮球"
        }
    }
    var icon: String {
        switch self {
        case .recommended: "sparkles"
        case .badminton: "figure.badminton"
        case .tennis: "figure.tennis"
        case .running: "figure.run"
        case .cycling: "figure.outdoor.cycle"
        case .football: "figure.soccer"
        case .basketball: "figure.basketball"
        }
    }
    var usesNews: Bool { self == .recommended || self == .badminton }
}

private struct NewsFeedCard: View {
    let item: BadmintonNewsItem
    let open: (BadmintonNewsItem) -> Void

    var body: some View {
        Button { open(item) } label: {
            VStack(alignment: .leading, spacing: 0) {
                cover
                VStack(alignment: .leading, spacing: 8) {
                    Text(displayTitle)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Brand.textPrimary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                    HStack(spacing: 5) {
                        Image(systemName: "newspaper.fill").font(.system(size: 9))
                        Text(item.source).lineLimit(1)
                        Spacer(minLength: 2)
                        Text(item.publishedAt.kwilsShortText)
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Brand.textTertiary)
                }
                .padding(11)
            }
            .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Radius.md, style: .continuous).stroke(Brand.hairline) }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var cover: some View {
        if let url = item.imageURL {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFill()
                default: MediaPlaceholder(height: 150, icon: "figure.badminton")
                }
            }
            .frame(height: 150)
            .frame(maxWidth: .infinity)
            .clipped()
        } else {
            MediaPlaceholder(height: 150, icon: "figure.badminton")
        }
    }

    private var displayTitle: String {
        item.localizedTitle?.isEmpty == false ? item.localizedTitle! : item.title
    }
}

// 资讯阅读弹窗:装备页与球场推荐页共用,避免重复实现。
struct NewsDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let item: BadmintonNewsItem

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    cover
                    VStack(alignment: .leading, spacing: 10) {
                        StatusPill(text: "资讯", tone: Brand.accent)
                        Text(displayTitle)
                            .font(.system(size: 26, weight: .heavy))
                            .foregroundStyle(Brand.textPrimary)
                        HStack(spacing: 6) {
                            Image(systemName: "newspaper.fill")
                            Text(item.source)
                            Text("·")
                            Text(item.publishedAt.kwilsShortText)
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Brand.textTertiary)
                    }
                    Text(displayBody)
                        .font(.body)
                        .lineSpacing(6)
                        .foregroundStyle(Brand.textPrimary)
                    Text("本文由 Kwils 编辑整理。来源仅作记录，不在 App 内打开外部链接。")
                        .font(.caption)
                        .foregroundStyle(Brand.textTertiary)
                        .padding(.top, 4)
                }
                .padding(18)
                .padding(.bottom, 24)
            }
            .background(Brand.background.ignoresSafeArea())
            .navigationTitle("资讯")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private var cover: some View {
        Group {
            if let url = item.imageURL {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFill()
                    default: MediaPlaceholder(height: 230, icon: "figure.badminton")
                    }
                }
                .frame(height: 230)
                .frame(maxWidth: .infinity)
                .clipped()
            } else {
                MediaPlaceholder(height: 230, icon: "figure.badminton")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }

    private var displayTitle: String {
        item.localizedTitle?.isEmpty == false ? item.localizedTitle! : item.title
    }
    private var displayBody: String {
        if let body = item.articleBody, !body.isEmpty { return body }
        if let s = item.localizedSummary, !s.isEmpty { return s }
        return item.summary
    }
}
