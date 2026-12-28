import SwiftUI

// MARK: - Arena 数据模型(运动社区中心)

enum ArenaChannel: String, CaseIterable, Identifiable {
    case recommend = "推荐", nearby = "附近", highlight = "高光", match = "约球", gear = "装备", lesson = "教学"
    var id: String { rawValue }
    var filters: [String] {
        switch self {
        case .recommend: []
        case .nearby: ["3km 内", "今天", "双打", "缺 1 人", "女生局", "新手友好", "中高级"]
        case .highlight: ["杀球", "防守", "多拍", "反手", "救球", "混双", "男双", "女双"]
        case .match: ["今天", "明天", "本周", "双打", "单打", "缺 1 人", "AA", "免费"]
        case .gear: ["球拍", "球鞋", "球线", "二手", "测评", "避坑", "推荐"]
        case .lesson: ["网前", "步伐", "发接发", "杀球", "防守", "反手", "新手"]
        }
    }
}

enum ArenaPostType: String {
    case highlight, match, venue, gear, training, lesson, tournament
    var label: String {
        switch self { case .highlight: "高光"; case .match: "约球"; case .venue: "场馆"
        case .gear: "装备"; case .training: "训练"; case .lesson: "教学"; case .tournament: "赛事" }
    }
    var color: Color {
        switch self {
        case .highlight: Brand.lime; case .lesson: Brand.cyanBrand; case .match: Brand.sport
        case .gear: Brand.primary; case .tournament: Brand.danger; case .training: Color(hex: 0x7C5CFF); case .venue: Brand.teal
        }
    }
}

/// Unified Arena feed item (mock-backed; mirrors backend ArenaPost/MatchInvite/Venue/... schema).
struct ArenaItem: Identifiable {
    let id = UUID()
    let type: ArenaPostType
    var title: String
    var author: String = ""
    var venue: String = ""
    var tags: [String] = []
    var likes: Int = 0
    var comments: Int = 0
    var coverSeed: Int = 0
    var fromKwils = false
    // match / tournament
    var time: String = ""
    var level: String = ""
    var fee: String = ""
    var players: Int = 0
    var maxPlayers: Int = 0
    // venue
    var distance: String = ""
    var active: Int = 0
    var courts: Int = 0
    // gear / lesson / training
    var sub: String = ""

    static let mock: [ArenaItem] = [
        .init(type: .highlight, title: "18 秒连续防守，最后一拍反杀", author: "教练 Lina", venue: "青岛羽羽中心 · 3号场", tags: ["防守", "多拍"], likes: 932, comments: 86, coverSeed: 1, fromKwils: true, sub: "00:18"),
        .init(type: .match, title: "今晚 7:30 双打缺 1 人", venue: "青岛羽羽中心 · 3号场", time: "今晚 7:30", level: "中级", fee: "AA", players: 3, maxPlayers: 4),
        .init(type: .highlight, title: "混双多拍 32 拍，防守质量拉满", author: "鱼跃的老王", venue: "成都高新", tags: ["多拍", "混双"], likes: 1564, comments: 98, coverSeed: 2, sub: "00:27"),
        .init(type: .venue, title: "青岛羽羽中心", coverSeed: 5, distance: "1.2km", active: 8, courts: 3),
        .init(type: .gear, title: "1000 元内进攻拍怎么选？适合双打后场进攻", author: "装备控大鹏", tags: ["球拍", "测评"], likes: 651, comments: 47, coverSeed: 3, sub: "测评"),
        .init(type: .lesson, title: "网前搓球不是靠手腕，是靠触球点", author: "教练 Lina", tags: ["网前", "进阶"], likes: 770, comments: 64, coverSeed: 4, sub: "进阶 · 3 分钟"),
        .init(type: .training, title: "反手多球训练 30 分钟，命中率提升到 72%", author: "你", tags: ["反手", "多球"], likes: 42, comments: 6, coverSeed: 6, fromKwils: true, sub: "训练复盘"),
        .init(type: .tournament, title: "周末混双交流赛", venue: "青岛羽羽中心", time: "周六 14:00", players: 24, maxPlayers: 32),
        .init(type: .highlight, title: "这拍网前封得太干净了", author: "羽神阿凯", venue: "青岛羽羽中心", tags: ["网前", "男双"], likes: 1280, comments: 120, coverSeed: 1, sub: "00:09"),
        .init(type: .match, title: "周六下午混双局，欢迎中级球友", venue: "朝阳全民健身中心", time: "周六 15:00", level: "中级", fee: "AA", players: 2, maxPlayers: 4),
        .init(type: .gear, title: "新手别盲买高磅数球线", author: "球友小满", tags: ["球线", "避坑"], likes: 388, comments: 33, coverSeed: 2, sub: "避坑"),
        .init(type: .lesson, title: "接杀不是硬挡，是借力和落点", author: "教练 Lina", tags: ["防守", "新手"], likes: 540, comments: 41, coverSeed: 3, sub: "新手 · 4 分钟")
    ]
}

@MainActor
@Observable
final class ArenaService {
    /// mock→后端:接 arenaService.getFeed() 时只换实现。
    func feed(channel: ArenaChannel, filter: String?) -> [ArenaItem] {
        var items = ArenaItem.mock
        switch channel {
        case .recommend: break
        case .nearby: items = items.filter { $0.type == .match || $0.type == .venue }
        case .highlight: items = items.filter { $0.type == .highlight }
        case .match: items = items.filter { $0.type == .match || $0.type == .tournament }
        case .gear: items = items.filter { $0.type == .gear }
        case .lesson: items = items.filter { $0.type == .lesson }
        }
        if let f = filter { items = items.filter { $0.tags.contains(f) || $0.level == f || $0.sub.contains(f) || $0.fee == f } }
        return items
    }
}

// MARK: - DEBUG 预览/自检开关(发布版全为编译期常量,完全惰性)

enum ArenaDebug {
    #if DEBUG
    private static let env = ProcessInfo.processInfo.environment
    static var channel: ArenaChannel? {
        guard let raw = env["KWILS_CHANNEL"] else { return nil }
        return ArenaChannel.allCases.first { "\($0)" == raw }
    }
    static var startAtBottom: Bool { env["KWILS_SCROLL_BOTTOM"] == "1" }
    static var onlyType: String? { env["KWILS_ONLY_TYPE"] }
    static var searchSeed: String? { env["KWILS_SEARCH"] }
    static var openCreate: Bool { env["KWILS_OPEN_CREATE"] == "1" }
    #else
    static var channel: ArenaChannel? { nil }
    static var startAtBottom: Bool { false }
    static var onlyType: String? { nil }
    static var searchSeed: String? { nil }
    static var openCreate: Bool { false }
    #endif
}

// MARK: - Arena 页面

struct CommunityView: View {
    @Environment(AppStore.self) private var store
    @State private var service = ArenaService()
    @State private var channel: ArenaChannel = ArenaDebug.channel ?? .recommend
    @State private var filter: String?
    @State private var liked: Set<UUID> = []
    @State private var saved: Set<UUID> = []
    @State private var isPublishing = false
    @State private var showSearch = ArenaDebug.searchSeed != nil
    @State private var searchText = ArenaDebug.searchSeed ?? ""
    @State private var joinedMatch: ArenaItem?
    @State private var selectedNews: BadmintonNewsItem?

    private var debugStartAtBottom: Bool { ArenaDebug.startAtBottom }

    private var items: [ArenaItem] {
        var base = service.feed(channel: channel, filter: filter)
        let q = searchText.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty { base = base.filter { $0.title.contains(q) || $0.author.contains(q) || $0.venue.contains(q) || $0.tags.joined().contains(q) } }
        if let t = ArenaDebug.onlyType { base = base.filter { "\($0.type)" == t } }
        return base
    }

    private var isSearching: Bool { !searchText.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Brand.background.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    if showSearch { searchField }
                    statusStrip
                    channelTabs
                    if !channel.filters.isEmpty { filterBar }
                    if channel == .recommend && !isSearching { featuredMatch }
                    if channel == .recommend && !isSearching { liveNewsSection }
                    feed
                }
                .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 150)
            }
            .defaultScrollAnchor(debugStartAtBottom ? .bottom : .top)
            .sheet(item: $selectedNews) { NewsDetailSheet(item: $0) }
            floatingCreate
        }
        .navigationBarHidden(true)
        .task { await store.refreshBadmintonNews() }
        .onAppear { if ArenaDebug.openCreate { isPublishing = true } }
        .sheet(isPresented: $isPublishing) { CreateArenaSheet() }
        .alert("加入球局", isPresented: Binding(get: { joinedMatch != nil }, set: { if !$0 { joinedMatch = nil } })) {
            Button("取消", role: .cancel) { joinedMatch = nil }
            Button("确认加入") { if let m = joinedMatch { store.notice = "已加入「\(m.title)」,记得准时到场!" }; joinedMatch = nil }
        } message: { if let m = joinedMatch { Text("\(m.venue) · \(m.time) · \(m.level) \(m.fee)") } }
    }

    // MARK: Header
    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("Arena").font(.system(size: 34, weight: .black)).foregroundStyle(Brand.textPrimary)
                    Text("球场").font(.caption.weight(.heavy)).foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 3).background(Brand.cyanBrand, in: Capsule())
                }
                Text("青岛 · 12 个球场正在活跃").font(.footnote.weight(.medium)).foregroundStyle(Brand.textSecondary)
            }
            Spacer()
            iconButton(showSearch ? "xmark" : "magnifyingglass") { withAnimation(.snappy) { showSearch.toggle() } }
            iconButton("location.fill") { store.notice = "开启定位,发现附近球友和球场" }
        }
        .padding(.top, 4)
    }

    private func iconButton(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.headline.weight(.semibold)).foregroundStyle(Brand.textPrimary)
                .frame(width: 40, height: 40).background(Brand.surface, in: Circle())
                .overlay { Circle().stroke(Brand.hairline) }
        }.buttonStyle(BentoPress())
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Brand.textSecondary)
            TextField("搜索高光 · 球友 · 场馆 · 约球", text: $searchText).font(.subheadline)
            if !searchText.isEmpty { Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Brand.textTertiary) }.buttonStyle(.plain) }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(Brand.surface, in: Capsule()).overlay { Capsule().stroke(Brand.hairline) }
    }

    // MARK: Status strip
    private var statusStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                statusPill("figure.badminton", "附近 6 个球局", Brand.sport)
                statusPill("sparkles", "23 条新高光", Brand.lime)
                statusPill("sportscourt.fill", "3 个场馆活跃", Brand.teal)
                statusPill("trophy.fill", "2 场比赛报名中", Brand.danger)
            }
            .padding(.horizontal, 2)
        }
    }

    private func statusPill(_ icon: String, _ text: String, _ tone: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(tone).frame(width: 6, height: 6)
            Image(systemName: icon).font(.caption2).foregroundStyle(tone)
            Text(text).font(.caption.weight(.bold)).foregroundStyle(Brand.textPrimary)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Brand.surface, in: Capsule()).overlay { Capsule().stroke(Brand.hairline) }
        .shadow(color: Brand.graphite.opacity(0.04), radius: 6, y: 3)
    }

    // MARK: Channel tabs
    private var channelTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ArenaChannel.allCases) { c in
                    let active = channel == c
                    Button { withAnimation(.snappy(duration: 0.2)) { channel = c; filter = nil } } label: {
                        Text(c.rawValue).font(.subheadline.weight(.bold))
                            .foregroundStyle(active ? .white : Brand.textSecondary)
                            .padding(.horizontal, 16).padding(.vertical, 9)
                            .background(active ? AnyShapeStyle(Brand.brandGradient) : AnyShapeStyle(Brand.surface), in: Capsule())
                            .overlay { if !active { Capsule().stroke(Brand.hairline) } }
                    }.buttonStyle(BentoPress())
                }
            }
            .padding(.horizontal, 2)
        }
    }

    // MARK: Dynamic filter bar
    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(channel.filters, id: \.self) { f in
                    let active = filter == f
                    Button { withAnimation(.snappy) { filter = active ? nil : f } } label: {
                        Text(f).font(.caption.weight(.bold))
                            .foregroundStyle(active ? Brand.cyanBrand : Brand.textSecondary)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(active ? Brand.cyanBrand.opacity(0.12) : Brand.surfaceAlt, in: Capsule())
                            .overlay { if active { Capsule().stroke(Brand.cyanBrand.opacity(0.5)) } }
                    }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)
        }
    }

    // MARK: Featured match (推荐顶部)
    private var featuredMatch: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [Brand.sport, Brand.amber], startPoint: .topLeading, endPoint: .bottomTrailing)
            CourtLines().stroke(.white.opacity(0.2), lineWidth: 1).padding(16)
            VStack(alignment: .leading, spacing: 6) {
                Text("今晚 · 缺 1 人").font(.caption.weight(.heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 9).padding(.vertical, 4).background(.white.opacity(0.22), in: Capsule())
                Text("今晚 7:30 双打缺 1 人").font(.title3.weight(.black)).foregroundStyle(.white)
                Text("青岛羽羽中心 · 3号场 · 中级 · AA · 3/4 人").font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.95))
                Button { joinedMatch = ArenaItem(type: .match, title: "今晚 7:30 双打缺 1 人", venue: "青岛羽羽中心 · 3号场", time: "今晚 7:30", level: "中级", fee: "AA", players: 3, maxPlayers: 4) } label: {
                    Text("立即加入").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.sport)
                        .padding(.horizontal, 18).padding(.vertical, 10).background(.white, in: Capsule())
                }.buttonStyle(BentoPress()).padding(.top, 4)
            }
            .padding(18)
        }
        .frame(height: 190)
        .clipShape(RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))
        .shadow(color: Brand.sport.opacity(0.3), radius: 16, y: 8)
    }

    // MARK: 体育热点(实时资讯,真实后端 RSS → 中文整理)
    @ViewBuilder private var liveNewsSection: some View {
        if !store.badmintonNews.isEmpty || store.isNewsLoading || store.newsError != nil {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 9) {
                    ZStack {
                        Circle().fill(Brand.danger.opacity(0.16)).frame(width: 28, height: 28)
                        Circle().fill(Brand.danger).frame(width: 8, height: 8)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text("体育热点").font(.headline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                        Text("实时更新 · 来自赛事资讯源").font(.caption2).foregroundStyle(Brand.textTertiary)
                    }
                    Spacer()
                    if store.isNewsLoading && !store.badmintonNews.isEmpty {
                        ProgressView().controlSize(.small)
                    }
                }
                newsRow
            }
        }
    }

    @ViewBuilder private var newsRow: some View {
        if store.badmintonNews.isEmpty {
            HStack(spacing: 10) {
                if store.isNewsLoading {
                    ProgressView().controlSize(.small)
                    Text("正在拉取最新体育资讯…").font(.caption).foregroundStyle(Brand.textSecondary)
                } else {
                    Image(systemName: "wifi.exclamationmark").foregroundStyle(Brand.textTertiary)
                    Text(store.newsError ?? "暂时没有新资讯,稍后再来看看").font(.caption).foregroundStyle(Brand.textSecondary)
                    Spacer(minLength: 0)
                    Button("重试") { Task { await store.refreshBadmintonNews() } }
                        .font(.caption.weight(.bold)).foregroundStyle(Brand.cyanBrand)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).padding(.vertical, 18)
            .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).stroke(Brand.hairline) }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(store.badmintonNews) { item in
                        NewsArenaCard(item: item) { selectedNews = item }
                    }
                }
                .padding(.horizontal, 2).padding(.vertical, 4)
            }
        }
    }

    // MARK: Feed
    @ViewBuilder private var feed: some View {
        if items.isEmpty {
            if isSearching {
                EmptyStateCard(icon: "magnifyingglass", title: "没有找到相关内容",
                               message: "换个关键词,或发起新的内容", action: { searchText = "" }, actionTitle: "清除搜索")
            } else {
                EmptyStateCard(icon: "sparkles", title: emptyTitle, message: emptyMsg, action: { isPublishing = true }, actionTitle: "去发布")
            }
        } else if channel == .highlight {
            // 双列瀑布:两列各占一半宽,避免卡片相互重叠/溢出
            HStack(alignment: .top, spacing: 12) {
                LazyVStack(spacing: 12) { ForEach(col(0)) { card($0) } }
                    .frame(maxWidth: .infinity, alignment: .top)
                LazyVStack(spacing: 12) { ForEach(col(1)) { card($0) } }
                    .frame(maxWidth: .infinity, alignment: .top)
            }
        } else {
            LazyVStack(spacing: 12) { ForEach(items) { card($0) } }
        }
    }

    private func col(_ i: Int) -> [ArenaItem] { items.enumerated().compactMap { $0.offset % 2 == i ? $0.element : nil } }
    private var emptyTitle: String { channel == .match ? "暂无附近球局" : (channel == .highlight ? "暂无高光" : "暂无内容") }
    private var emptyMsg: String { channel == .match ? "发起一个球局,让附近球友加入" : "从录像库发布你的第一个精彩片段" }

    @ViewBuilder private func card(_ item: ArenaItem) -> some View {
        switch item.type {
        case .highlight: HighlightPostCard(item: item, liked: liked.contains(item.id), saved: saved.contains(item.id), onLike: { toggle(&liked, item.id) }, onSave: { toggle(&saved, item.id) })
        case .match: MatchInviteCard(item: item) { joinedMatch = item }
        case .venue: VenueActiveCard(item: item)
        case .gear: GearPostCard(item: item, saved: saved.contains(item.id)) { toggle(&saved, item.id) }
        case .training: TrainingPostCard(item: item)
        case .lesson: LessonPostCard(item: item)
        case .tournament: TournamentCard(item: item)
        }
    }

    private func toggle(_ set: inout Set<UUID>, _ id: UUID) { if set.contains(id) { set.remove(id) } else { set.insert(id) } }

    // MARK: Floating create
    private var floatingCreate: some View {
        Button { isPublishing = true } label: {
            HStack(spacing: 7) {
                Image(systemName: "plus").font(.headline.weight(.black))
                Text("发起").font(.subheadline.weight(.heavy))
            }
            .foregroundStyle(Brand.ink)
            .padding(.horizontal, 18).padding(.vertical, 13)
            .background(Brand.lime, in: Capsule())
            .shadow(color: Brand.lime.opacity(0.5), radius: 14, y: 5)
        }
        .buttonStyle(BentoPress())
        .padding(.trailing, 18).padding(.bottom, 96)
    }
}

// MARK: - Cards

private struct cardChrome: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).stroke(Brand.hairline) }
            .shadow(color: Brand.graphite.opacity(0.04), radius: 10, y: 5)
    }
}
private extension View { func arenaCard() -> some View { modifier(cardChrome()) } }

private func typeTag(_ t: ArenaPostType) -> some View {
    Text(t.label).font(.system(size: 10, weight: .heavy)).foregroundStyle(t == .highlight ? Brand.ink : .white)
        .padding(.horizontal, 7).padding(.vertical, 3).background(t.color, in: Capsule())
}

private struct HighlightPostCard: View {
    let item: ArenaItem; let liked: Bool; let saved: Bool
    let onLike: () -> Void; let onSave: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                // Color.clear 占位:封面宽度完全由列宽决定,避免双列瀑布里图片固有宽度撑爆列宽
                Color.clear.frame(height: 160).frame(maxWidth: .infinity)
                    .overlay { ActionPhoto(seed: item.coverSeed) }
                    .clipped()
                LinearGradient(colors: [.black.opacity(0.25), .clear, .black.opacity(0.3)], startPoint: .top, endPoint: .bottom)
                typeTag(.highlight).padding(8)
                Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(.white).shadow(radius: 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                HStack(spacing: 4) {
                    if item.fromKwils { Text("来自 Kwils").font(.system(size: 8, weight: .bold)).foregroundStyle(.white).padding(.horizontal, 5).padding(.vertical, 2).background(.ultraThinMaterial, in: Capsule()) }
                    Spacer()
                    Text(item.sub).font(.caption2.monospacedDigit().weight(.bold)).foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(.black.opacity(0.5), in: Capsule())
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(8)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(item.title).font(.subheadline.weight(.semibold)).foregroundStyle(Brand.textPrimary).lineLimit(2)
                Text(item.venue).font(.caption2).foregroundStyle(Brand.textTertiary).lineLimit(1)
                HStack(spacing: 7) {
                    avatar(item.author)
                    Text(item.author).font(.caption2.weight(.semibold)).foregroundStyle(Brand.textSecondary).lineLimit(1)
                    Spacer(minLength: 0)
                    likeChip(liked, item.likes, onLike)
                    Button(action: onSave) { Image(systemName: saved ? "bookmark.fill" : "bookmark").font(.caption2).foregroundStyle(saved ? Brand.primary : Brand.textSecondary) }.buttonStyle(.plain)
                }
            }
            .padding(11)
        }
        .arenaCard().clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }
}

private struct MatchInviteCard: View {
    let item: ArenaItem; let onJoin: () -> Void
    private var full: Bool { item.players >= item.maxPlayers }
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(Brand.sport.opacity(0.12)).frame(width: 64, height: 64)
                CourtLines().stroke(Brand.sport.opacity(0.5), lineWidth: 1).frame(width: 50, height: 40)
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) { typeTag(.match); Text(full ? "已满" : "缺 \(item.maxPlayers - item.players) 人").font(.system(size: 10, weight: .heavy)).foregroundStyle(full ? Brand.textTertiary : Brand.sport) }
                Text(item.title).font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary).lineLimit(1)
                Text("\(item.venue) · \(item.level) · \(item.fee) · \(item.players)/\(item.maxPlayers)").font(.caption2).foregroundStyle(Brand.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Button(action: onJoin) {
                Text(full ? "已满" : "加入").font(.caption.weight(.heavy)).foregroundStyle(full ? Brand.textTertiary : .white)
                    .padding(.horizontal, 14).padding(.vertical, 9).background(full ? AnyShapeStyle(Brand.surfaceAlt) : AnyShapeStyle(Brand.sport), in: Capsule())
            }.buttonStyle(BentoPress()).disabled(full)
        }
        .padding(12).arenaCard()
    }
}

private struct VenueActiveCard: View {
    let item: ArenaItem
    var body: some View {
        HStack(spacing: 12) {
            ActionPhoto(seed: item.coverSeed, tone: [Brand.teal, Brand.cyanBrand])
                .frame(width: 84, height: 84)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(alignment: .topTrailing) {
                    Circle().fill(Brand.teal).frame(width: 9, height: 9)
                        .overlay { Circle().stroke(.white, lineWidth: 2) }
                        .padding(6)
                }
            VStack(alignment: .leading, spacing: 5) {
                typeTag(.venue)
                Text(item.title).font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary).lineLimit(1)
                Text("\(item.distance) · \(item.active) 人活跃 · \(item.courts) 场可约").font(.caption2).foregroundStyle(Brand.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Brand.textTertiary)
        }
        .padding(12).arenaCard()
    }
}

private struct GearPostCard: View {
    let item: ArenaItem; let saved: Bool; let onSave: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            ActionPhoto(seed: item.coverSeed, tone: [Brand.primary, Color(hex: 0x5E8BFF)]).frame(width: 84, height: 84).clipShape(RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 5) {
                typeTag(.gear)
                Text(item.title).font(.subheadline.weight(.semibold)).foregroundStyle(Brand.textPrimary).lineLimit(2)
                HStack(spacing: 6) { avatar(item.author); Text(item.author).font(.caption2.weight(.semibold)).foregroundStyle(Brand.textSecondary) }
            }
            Spacer(minLength: 0)
            Button(action: onSave) { Image(systemName: saved ? "bookmark.fill" : "bookmark").font(.subheadline).foregroundStyle(saved ? Brand.primary : Brand.textTertiary) }.buttonStyle(.plain)
        }
        .padding(12).arenaCard()
    }
}

private struct TrainingPostCard: View {
    let item: ArenaItem
    var body: some View {
        HStack(spacing: 12) {
            ZStack { RoundedRectangle(cornerRadius: 14).fill(Color(hex: 0x7C5CFF).opacity(0.14)).frame(width: 64, height: 64); Image(systemName: "figure.badminton").font(.title2).foregroundStyle(Color(hex: 0x7C5CFF)) }
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) { typeTag(.training); if item.fromKwils { Text("来自 Kwils 训练复盘").font(.system(size: 9, weight: .bold)).foregroundStyle(Brand.textTertiary) } }
                Text(item.title).font(.subheadline.weight(.semibold)).foregroundStyle(Brand.textPrimary).lineLimit(2)
                Text(item.author).font(.caption2.weight(.semibold)).foregroundStyle(Brand.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12).arenaCard()
    }
}

private struct LessonPostCard: View {
    let item: ArenaItem
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                Color.clear.frame(height: 120).frame(maxWidth: .infinity)
                    .overlay { ActionPhoto(seed: item.coverSeed, tone: [Brand.cyanBrand, Brand.primary]) }
                    .clipped()
                typeTag(.lesson).padding(8)
                Image(systemName: "play.circle.fill").font(.title2).foregroundStyle(.white).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(item.title).font(.subheadline.weight(.bold)).foregroundStyle(Brand.textPrimary).lineLimit(2)
                HStack(spacing: 6) { avatar(item.author); Text("\(item.author) · \(item.sub)").font(.caption2.weight(.semibold)).foregroundStyle(Brand.textSecondary) }
            }.padding(11)
        }
        .arenaCard().clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }
}

private struct TournamentCard: View {
    let item: ArenaItem
    var body: some View {
        HStack(spacing: 12) {
            ZStack { RoundedRectangle(cornerRadius: 14).fill(Brand.danger.opacity(0.12)).frame(width: 64, height: 64); Image(systemName: "trophy.fill").font(.title2).foregroundStyle(Brand.danger) }
            VStack(alignment: .leading, spacing: 5) {
                typeTag(.tournament)
                Text(item.title).font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary).lineLimit(1)
                Text("\(item.venue) · \(item.time) · \(item.players)/\(item.maxPlayers) 人已报名").font(.caption2).foregroundStyle(Brand.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Text("报名").font(.caption.weight(.heavy)).foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 9).background(Brand.danger, in: Capsule())
        }
        .padding(12).arenaCard()
    }
}

private struct NewsArenaCard: View {
    let item: BadmintonNewsItem
    let open: () -> Void
    private var displayTitle: String { item.localizedTitle?.isEmpty == false ? item.localizedTitle! : item.title }

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topLeading) {
                    Color.clear.frame(height: 132).frame(maxWidth: .infinity)
                        .overlay { cover }
                        .clipped()
                    LinearGradient(colors: [.black.opacity(0.05), .clear, .black.opacity(0.3)], startPoint: .top, endPoint: .bottom)
                    HStack(spacing: 4) {
                        Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 9, weight: .bold))
                        Text("实时").font(.system(size: 9, weight: .heavy))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Brand.danger, in: Capsule())
                    .padding(8)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(displayTitle).font(.subheadline.weight(.bold)).foregroundStyle(Brand.textPrimary)
                        .multilineTextAlignment(.leading).lineLimit(2)
                        .frame(height: 40, alignment: .top)
                    HStack(spacing: 5) {
                        Image(systemName: "newspaper.fill").font(.system(size: 9))
                        Text(item.source).lineLimit(1)
                        Spacer(minLength: 2)
                        Text(item.publishedAt.kwilsShortText)
                    }
                    .font(.caption2.weight(.semibold)).foregroundStyle(Brand.textTertiary)
                }
                .padding(11)
            }
            .frame(width: 244)
            .arenaCard().clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        }
        .buttonStyle(BentoPress())
    }

    @ViewBuilder private var cover: some View {
        if let url = item.imageURL {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image): image.resizable().scaledToFill()
                default: newsFallback
                }
            }
        } else {
            newsFallback
        }
    }

    private var newsFallback: some View {
        ZStack {
            LinearGradient(colors: [Brand.teal.opacity(0.25), Brand.cyanBrand.opacity(0.18)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "figure.badminton").font(.largeTitle).foregroundStyle(Brand.textTertiary)
        }
    }
}

private func avatar(_ name: String) -> some View {
    Circle().fill(Brand.brandGradient).frame(width: 20, height: 20)
        .overlay { Text(String(name.prefix(1))).font(.system(size: 9, weight: .heavy)).foregroundStyle(.white) }
}

private func likeChip(_ liked: Bool, _ count: Int, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
        HStack(spacing: 3) {
            Image(systemName: liked ? "heart.fill" : "heart").font(.caption2)
            Text("\(count + (liked ? 1 : 0))").font(.caption2.weight(.semibold))
        }.foregroundStyle(liked ? Brand.pink : Brand.textSecondary)
    }.buttonStyle(.plain)
}

// MARK: - Create Arena sheet (6 选项)

private struct CreateArenaSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store

    private struct Opt: Identifiable { let id = UUID(); let icon: String; let title: String; let desc: String; let tone: [Color] }
    private let opts: [Opt] = [
        .init(icon: "sparkles", title: "发布高光", desc: "从录像库选择精彩片段", tone: [Brand.sport, Brand.amber]),
        .init(icon: "figure.badminton", title: "发起约球", desc: "创建一个附近球局", tone: [Brand.sport, Brand.danger]),
        .init(icon: "bag.fill", title: "装备交流", desc: "分享测评或二手装备", tone: [Brand.primary, Brand.cyanBrand]),
        .init(icon: "chart.bar.fill", title: "发布训练", desc: "发布你的训练复盘", tone: [Color(hex: 0x7C5CFF), Brand.primary]),
        .init(icon: "trophy.fill", title: "创建比赛", desc: "组织小型比赛或活动", tone: [Brand.danger, Brand.sport]),
        .init(icon: "graduationcap.fill", title: "发布教学", desc: "分享技术经验", tone: [Brand.cyanBrand, Brand.lime])
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(opts) { o in
                        Button { store.notice = "「\(o.title)」编辑器即将打开(已接入发布流程)"; dismiss() } label: {
                            HStack(spacing: 14) {
                                Image(systemName: o.icon).font(.title3.weight(.bold)).foregroundStyle(.white)
                                    .frame(width: 50, height: 50).background(LinearGradient(colors: o.tone, startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(o.title).font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                                    Text(o.desc).font(.caption2).foregroundStyle(Brand.textSecondary)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Brand.textTertiary)
                            }
                            .padding(14).background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
                            .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).stroke(Brand.hairline) }
                        }.buttonStyle(BentoPress())
                    }
                }
                .padding(18)
            }
            .background(Brand.background.ignoresSafeArea())
            .navigationTitle("你想在球场做什么？")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
