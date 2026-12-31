import SwiftUI

extension ReferenceCommunityView {
    internal var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        ForEach(CommunityPrimaryTab.allCases, id: \.self) { tab in
                            Button {
                                selectedPrimaryTab = tab
                            } label: {
                                VStack(spacing: 6) {
                                    Text(tab.rawValue)
                                        .font(.system(size: 18, weight: selectedPrimaryTab == tab ? .bold : .semibold))
                                        .foregroundStyle(selectedPrimaryTab == tab ? ReferenceDesign.ink : ReferenceDesign.tertiary)
                                    Capsule()
                                        .fill(selectedPrimaryTab == tab ? ReferenceDesign.limeDark : .clear)
                                        .frame(height: 3)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Text("真正联网的羽球内容社区")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ReferenceDesign.secondary)
                }
                Spacer()
                HStack(spacing: 8) {
                    headerIcon("magnifyingglass", action: { showSearch = true })
                    headerIcon("bell", action: openNotifications)
                }
            }

            Button(action: { showSearch = true }) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                    Text("搜索球友、训练、高光、装备评测")
                    Spacer()
                }
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(ReferenceDesign.secondary)
                .padding(.horizontal, 16)
                .frame(height: 46)
                .background(.white, in: Capsule())
                .overlay { Capsule().stroke(ReferenceDesign.line, lineWidth: 1) }
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 4)
    }

    fileprivate func headerIcon(_ systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(ReferenceDesign.ink)
                .frame(width: 42, height: 42)
                .background(.white, in: Circle())
                .overlay { Circle().stroke(ReferenceDesign.line, lineWidth: 1) }
        }
        .buttonStyle(.plain)
    }

    internal var categoryTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(CommunityCategoryTab.allCases, id: \.self) { category in
                    Button {
                        selectedCategory = category
                    } label: {
                        Text(category.rawValue)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(selectedCategory == category ? .white : ReferenceDesign.ink)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(selectedCategory == category ? ReferenceDesign.ink : .white, in: Capsule())
                            .overlay {
                                Capsule()
                                    .stroke(selectedCategory == category ? ReferenceDesign.ink : ReferenceDesign.line, lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    internal var trendingTopics: [String] {
        var ordered: [String] = []
        for item in currentPosts.flatMap(\.topics).sorted(by: { $0.postCount > $1.postCount }).map(\.displayName)
        where !item.isEmpty && !ordered.contains(item) {
            ordered.append(item)
        }
        return Array(ordered.prefix(8))
    }

    internal var trendingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Trending Topics")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(ReferenceDesign.ink)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(trendingTopics, id: \.self) { topic in
                        Text("#\(topic)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(ReferenceDesign.ink)
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(ReferenceDesign.lime.opacity(0.85), in: Capsule())
                    }
                }
            }
        }
    }

    @ViewBuilder
    internal var stateBanner: some View {
        switch feedModel.state(for: selectedPrimaryTab) {
        case .offlineWithCache:
            Label("网络不可用，当前显示缓存内容。", systemImage: "wifi.slash")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.orange)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(.white, in: Capsule())
        default:
            EmptyView()
        }
    }
}
