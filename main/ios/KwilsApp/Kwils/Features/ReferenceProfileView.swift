import SwiftUI

enum ProfileMembershipState: Equatable {
    case visitor
    case free
    case pro(expiresAt: Date?)
    case expired(expiredAt: Date?)

    var badgeText: String {
        switch self {
        case .visitor: "游客"
        case .free: "Free"
        case .pro: "Pro"
        case .expired: "已过期"
        }
    }

    var statusTitle: String {
        switch self {
        case .visitor: "未登录"
        case .free: "Free 计划"
        case .pro: "Kwils Pro 生效中"
        case .expired: "会员已过期"
        }
    }

    var detailText: String {
        switch self {
        case .visitor:
            "登录后查看会员状态，并同步作品、订单与设备。"
        case .free:
            "当前账号未开通 Pro，核心权益保持关闭。"
        case .pro:
            "核心权益已激活，可进入云空间、AI 精彩和高清导出。"
        case .expired:
            "会员权益已暂停，续期后恢复 AI 精彩、高清导出与专属服务。"
        }
    }

    var isPrivileged: Bool {
        if case .pro = self { return true }
        return false
    }

    var accent: Color {
        switch self {
        case .visitor: ReferenceDesign.secondary
        case .free: ReferenceDesign.ink
        case .pro: ReferenceDesign.limeDark
        case .expired: Color(hex: 0xB4572B)
        }
    }

    var background: Color {
        switch self {
        case .visitor: ReferenceDesign.canvas
        case .free: ReferenceDesign.canvas
        case .pro: ReferenceDesign.lime.opacity(0.16)
        case .expired: Color(hex: 0xFFF2E6)
        }
    }

    func expiryText(referenceDate: Date = .now) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy.MM.dd"
        switch self {
        case .visitor, .free:
            return "--"
        case .pro(let expiresAt):
            guard let expiresAt else { return "待会员中心返回" }
            return formatter.string(from: expiresAt)
        case .expired(let expiredAt):
            guard let expiredAt else { return "已过期" }
            if expiredAt > referenceDate {
                return formatter.string(from: expiredAt)
            }
            return "已于 \(formatter.string(from: expiredAt)) 到期"
        }
    }

    static func resolve(
        isAuthenticated: Bool,
        subscription: RemoteSubscription?,
        referenceDate: Date = .now
    ) -> Self {
        guard isAuthenticated else { return .visitor }
        guard let subscription else { return .free }

        if let expiresAt = subscription.expiresAt, expiresAt < referenceDate {
            return .expired(expiredAt: expiresAt)
        }

        switch subscription.status.lowercased() {
        case "active":
            return .pro(expiresAt: subscription.expiresAt)
        case "expired", "cancelled":
            return .expired(expiredAt: subscription.expiresAt)
        default:
            return .free
        }
    }
}

struct ProfileDebugOverrides: Equatable {
    var membership: ProfileMembershipState?
    var forceCloudFull = false

    static func current(processInfo: ProcessInfo = .processInfo) -> Self {
        var overrides = Self()
        #if DEBUG
        let calendar = Calendar(identifier: .gregorian)
        let now = Date()
        switch processInfo.environment["KWILS_PROFILE_MEMBERSHIP"]?.lowercased() {
        case "visitor":
            overrides.membership = .visitor
        case "free":
            overrides.membership = .free
        case "pro":
            overrides.membership = .pro(
                expiresAt: calendar.date(byAdding: .day, value: 30, to: now)
            )
        case "expired":
            overrides.membership = .expired(
                expiredAt: calendar.date(byAdding: .day, value: -7, to: now)
            )
        default:
            break
        }
        overrides.forceCloudFull = processInfo.environment["KWILS_PROFILE_CLOUD"]?.lowercased() == "full"
        #endif
        return overrides
    }
}

struct ProfileCloudSnapshot: Equatable {
    enum State: Equatable {
        case loginRequired
        case ready
        case full
    }

    let usedBytes: Int
    let quotaBytes: Int
    let percentage: Int
    let state: State

    var isFull: Bool { state == .full }

    static func resolve(
        isAuthenticated: Bool,
        usage: CloudUsage?,
        quotaOverrideBytes: Int? = nil,
        forceFull: Bool = false
    ) -> Self {
        let fallbackQuota = quotaOverrideBytes ?? CloudUsage.empty.quotaBytes
        let baseUsed = usage?.totalBytes ?? 0
        let quota = max(usage?.quotaBytes ?? fallbackQuota, 1)
        let used = forceFull ? quota : min(max(baseUsed, 0), quota)
        let ratio = quota == 0 ? 0 : Double(used) / Double(quota)
        let percentage = Int((ratio * 100).rounded())
        let state: State
        if !isAuthenticated {
            state = .loginRequired
        } else if forceFull || used >= quota {
            state = .full
        } else {
            state = .ready
        }
        return Self(usedBytes: used, quotaBytes: quota, percentage: min(max(percentage, 0), 100), state: state)
    }

    @MainActor
    static func resolve(
        store: AppStore,
        forceFull: Bool = ProfileDebugOverrides.current().forceCloudFull
    ) -> Self {
        resolve(
            isAuthenticated: store.isAuthenticated,
            usage: store.cloudUsage,
            quotaOverrideBytes: store.currentSubscription?.cloudQuotaBytes,
            forceFull: forceFull
        )
    }

    static func byteText(_ bytes: Int) -> String {
        if bytes >= 1_073_741_824 {
            return String(format: "%.2f GB", Double(bytes) / 1_073_741_824)
        }
        if bytes >= 1_048_576 {
            return String(format: "%.1f MB", Double(bytes) / 1_048_576)
        }
        if bytes >= 1024 {
            return String(format: "%.0f KB", Double(bytes) / 1024)
        }
        return "\(bytes) B"
    }
}

struct ProfileEntitlementFeature: Identifiable, Equatable {
    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let isEnabled: Bool
}

struct ProfileEntitlementSnapshot: Equatable {
    let membership: ProfileMembershipState
    let cloud: ProfileCloudSnapshot
    let features: [ProfileEntitlementFeature]

    static func resolve(
        authState: AuthState,
        subscription: RemoteSubscription?,
        cloudUsage: CloudUsage?,
        grantedEntitlements: Set<AppEntitlement>,
        overrides: ProfileDebugOverrides = .current()
    ) -> Self {
        let isAuthenticated = {
            if case .authenticated = authState { return true }
            return false
        }()
        let baseMembership = ProfileMembershipState.resolve(
            isAuthenticated: isAuthenticated,
            subscription: subscription
        )
        let membership = overrides.membership ?? baseMembership
        let fixtureIsAuthenticated = overrides.membership != nil && overrides.forceCloudFull
        let cloud = ProfileCloudSnapshot.resolve(
            isAuthenticated: membership != .visitor && (isAuthenticated || fixtureIsAuthenticated),
            usage: cloudUsage,
            quotaOverrideBytes: subscription?.cloudQuotaBytes,
            forceFull: overrides.forceCloudFull
        )
        let hasCloudBoost = grantedEntitlements.contains(.cloud200GB)
        let hasAIHighlights = grantedEntitlements.contains(.aiHighlights)
        let hasHighQualityExport = grantedEntitlements.contains(.highQualityExport)
        let hasPriorityService = grantedEntitlements.contains(.priorityProcessing)
        return Self(
            membership: membership,
            cloud: cloud,
            features: [
                ProfileEntitlementFeature(
                    id: "cloud",
                    title: "云空间",
                    subtitle: membership == .visitor
                        ? "登录后启用"
                        : (hasCloudBoost ? "200 GB 配额已启用" : "已绑定账户空间"),
                    icon: "icloud",
                    isEnabled: membership != .visitor
                ),
                ProfileEntitlementFeature(
                    id: "highlight",
                    title: "AI 精彩",
                    subtitle: hasAIHighlights ? "已激活" : "未开通",
                    icon: "sparkles.tv",
                    isEnabled: hasAIHighlights
                ),
                ProfileEntitlementFeature(
                    id: "export",
                    title: "高清导出",
                    subtitle: hasHighQualityExport ? "已激活" : "未开通",
                    icon: "square.and.arrow.up.on.square",
                    isEnabled: hasHighQualityExport
                ),
                ProfileEntitlementFeature(
                    id: "service",
                    title: "专属服务",
                    subtitle: hasPriorityService ? "已激活" : "未开通",
                    icon: "headphones",
                    isEnabled: hasPriorityService
                ),
            ]
        )
    }

    @MainActor
    static func resolve(
        store: AppStore,
        overrides: ProfileDebugOverrides = .current()
    ) -> Self {
        resolve(
            authState: store.authState,
            subscription: store.currentSubscription,
            cloudUsage: store.cloudUsage,
            grantedEntitlements: store.grantedEntitlements,
            overrides: overrides
        )
    }
}

struct ProfileAssetSnapshot: Equatable {
    let works: Int
    let favoritePosts: Int
    let favoriteGear: Int
    let gamesConnected: Bool
    let ordersConnected: Bool
    let devices: Int
    let activitiesConnected: Bool

    var favorites: Int { favoritePosts + favoriteGear }
    var games: Int? { gamesConnected ? 0 : nil }
    var orders: Int? { ordersConnected ? 0 : nil }
    var activities: Int? { activitiesConnected ? 0 : nil }
    var hasWorks: Bool { works > 0 }
    var hasDevices: Bool { devices > 0 }

    /// `activeDeviceCount` comes from the account's non-revoked DeviceBindings
    /// (ProfilePhase3ViewModel); AppStore does not own device bindings.
    @MainActor
    static func resolve(store: AppStore, activeDeviceCount: Int = 0) -> Self {
        let works = store.isAuthenticated ? (store.remoteProfile?.videoCount ?? store.recordings.count) : store.recordings.count
        return Self(
            works: works,
            favoritePosts: store.posts.filter(\.favorited).count,
            favoriteGear: store.gear.filter(\.favorited).count,
            gamesConnected: false,
            ordersConnected: false,
            devices: store.isAuthenticated ? max(activeDeviceCount, 0) : 0,
            activitiesConnected: false
        )
    }
}

struct ProfileIdentitySnapshot: Equatable {
    let nickname: String
    let kwilsID: String
    let bio: String
    let secondaryLine: String
    let avatarURL: URL?

    @MainActor
    static func resolve(store: AppStore) -> Self {
        if let remoteProfile = store.remoteProfile, store.isAuthenticated {
            return Self(
                nickname: remoteProfile.displayName,
                kwilsID: "@\(remoteProfile.username)",
                bio: remoteProfile.bio.isEmpty
                    ? "个人身份、个人资产与服务中心统一收拢在这里。"
                    : remoteProfile.bio,
                secondaryLine: remoteProfile.accountNumber ?? "旧账号待迁移",
                avatarURL: APIClient.absoluteURL(for: remoteProfile.avatarPath)
            )
        }
        return Self(
            nickname: "游客模式",
            kwilsID: "未登录",
            bio: "登录后同步作品、订单、设备与云空间，本地录像仍可独立保存。",
            secondaryLine: "Guest session",
            avatarURL: nil
        )
    }
}

private struct ProfileRemoteAvatar: View {
    let url: URL?
    let size: CGFloat

    var body: some View {
        if let url {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFill()
                default:
                    ReferenceProfileAvatar(size: size)
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
        } else {
            ReferenceProfileAvatar(size: size)
        }
    }
}

private struct ProfileStatItem: Identifiable {
    let id = UUID()
    let title: String
    let value: String
    let isConnected: Bool
}

private enum ProfileAssetKind: String {
    case works = "我的作品"
    case favorites = "我的收藏"
    case games = "我的球局"
    case orders = "我的订单"
    case devices = "我的设备"
    case activities = "活动记录"
}

private enum ProfileSettingKind: String {
    case accountSecurity = "账号与安全"
    case privacy = "隐私"
    case recordingPreferences = "录制偏好"
    case cache = "缓存"
    case helpFeedback = "帮助反馈"
    case about = "关于 Kwils"
}

private enum ProfileRoute: Hashable, Identifiable {
    case personalHome
    case membership
    case cloud
    case sports
    case devices
    case privacyData
    case settings

    var id: Self { self }
}

struct ReferenceProfileView: View {
    @Environment(AppStore.self) private var store
    @Environment(MediaStore.self) private var media
    @State private var route: ProfileRoute?
    @State private var phase3 = ProfilePhase3ViewModel()
    @State private var careerSnapshot: ProfileCareerSnapshot = .empty
    @State private var isCareerLoading = false
    @State private var cacheSummary: ProfileLocalCacheSummary?
    @State private var recordingPrefsSummary: ProfileRecordingPreferencesSummary = .current()
    private let careerLoader = ProfileCareerLocalLoader()

    let openRecord: () -> Void
    let openCommunity: () -> Void
    let openLibrary: () -> Void
    let openNotifications: () -> Void

    private var overrides: ProfileDebugOverrides { .current() }
    private var entitlements: ProfileEntitlementSnapshot { .resolve(store: store, overrides: overrides) }
    private var assets: ProfileAssetSnapshot { .resolve(store: store, activeDeviceCount: activeDeviceCount) }
    private var identity: ProfileIdentitySnapshot { .resolve(store: store) }
    private var activeDeviceCount: Int {
        phase3.deviceBindings.filter { $0.status != .revoked }.count
    }
    private var careerRefreshToken: ProfileCareerRefreshToken {
        .make(recordings: store.recordings, assets: media.assets)
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                topBar
                guestCallout
                identityCard
                socialStats
                statusStrip
                sportsCenterCard
                membershipCard
                cloudCard
                assetsCard
                serviceCard
                logoutButton
            }
            .padding(.horizontal, 17)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(Color.white)
        .accessibilityIdentifier("kwils.surface.profile")
        .navigationBarHidden(true)
        .navigationDestination(item: $route) { route in
            switch route {
            case .personalHome:
                ProfilePersonalHomeView(
                    activeDeviceCount: activeDeviceCount,
                    openRecord: openRecord,
                    openLibrary: openLibrary
                )
            case .membership:
                ProfileMembershipDetailView()
            case .cloud:
                ProfileCloudManagementView()
            case .sports:
                sportsDestinationView
            case .devices:
                ProfileDevicesView(model: phase3)
            case .privacyData:
                ProfilePrivacyDataView(model: phase3)
            case .settings:
                ProfileSettingsHubView(
                    openNotifications: openNotifications,
                    openRecord: openRecord,
                    model: phase3
                )
            }
        }
        .task { await bootstrapProfile() }
        .task(id: careerRefreshToken) { await reloadLocalCareerSnapshot() }
        .onAppear {
            recordingPrefsSummary = .current()
            Task { await refreshCacheSummary() }
        }
    }

    private var sportsDestinationView: some View {
        ProfileSportsCenterView(
            model: phase3,
            careerSnapshot: careerSnapshot,
            isCareerLoading: isCareerLoading || phase3.isLoading,
            isAuthenticated: store.isAuthenticated,
            onReloadCareer: {
                Task {
                    await reloadLocalCareerSnapshot()
                    if store.isAuthenticated {
                        await phase3.refreshSports(range: phase3.selectedRange)
                    }
                }
            }
        )
    }

    @MainActor
    private func refreshCacheSummary() async {
        let scanned = await Task.detached(priority: .utility) {
            ProfileLocalCacheService().scan()
        }.value
        guard !Task.isCancelled else { return }
        cacheSummary = scanned
    }

    @MainActor
    private func reloadLocalCareerSnapshot() async {
        let candidates = ProfileCareerInputCollector.collectCandidates(
            recordings: store.recordings,
            assets: media.assets
        )
        guard !candidates.isEmpty else {
            careerSnapshot = .empty
            isCareerLoading = false
            return
        }
        isCareerLoading = true
        let loaded = await careerLoader.loadSnapshot(candidates: candidates)
        guard !Task.isCancelled else { return }
        careerSnapshot = loaded
        isCareerLoading = false
    }

    @MainActor
    private func bootstrapProfile() async {
        guard store.isAuthenticated else {
            await phase3.load(authenticated: false)
            return
        }
        async let profileRefresh: Void = store.refreshProfileAndVideos()
        async let cloudRefresh: Void = store.refreshCloudSpace()
        async let phase3Refresh: Void = phase3.load(authenticated: true)
        _ = await (profileRefresh, cloudRefresh, phase3Refresh)
    }

    private var topBar: some View {
        HStack {
            ReferenceWordmark()
            Spacer()
            ReferenceIconButton(icon: "bell", badge: store.isAuthenticated, action: openNotifications)
            Button {
                route = .settings
            } label: {
                profileToolbarIcon("slider.horizontal.3")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("kwils.profile.settings")
        }
    }

    private var guestCallout: some View {
        Group {
            if store.isAuthenticated {
                EmptyView()
            } else {
                ReferenceCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: "person.crop.circle.badge.exclamationmark")
                                .font(.system(size: 24, weight: .semibold))
                                .foregroundStyle(ReferenceDesign.ink)
                                .frame(width: 44, height: 44)
                                .background(ReferenceDesign.lime.opacity(0.18), in: RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 4) {
                                Text("登录后同步个人资产")
                                    .font(.system(size: 18, weight: .bold))
                                Text("游客模式下仍可本地录像，但作品、订单、云空间和账号安全不会跨设备同步。")
                                    .font(.system(size: 12))
                                    .foregroundStyle(ReferenceDesign.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Button("登录 / 注册") {
                            store.requestAuthentication("登录后管理个人身份、个人资产与服务中心。")
                        }
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(ReferenceDesign.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(ReferenceDesign.lime, in: RoundedRectangle(cornerRadius: 13))
                        .accessibilityIdentifier("kwils.profile.login")
                    }
                    .padding(16)
                }
            }
        }
    }

    private var identityCard: some View {
        Button {
            route = .personalHome
        } label: {
            HStack(spacing: 17) {
                ProfileRemoteAvatar(url: identity.avatarURL, size: 78)
                    .overlay(alignment: .bottomTrailing) {
                        profileBadge(text: entitlements.membership.badgeText)
                            .offset(x: 6, y: 4)
                    }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 9) {
                        Text(identity.nickname)
                            .font(.system(size: 22, weight: .bold))
                        profileBadge(text: entitlements.membership.badgeText)
                    }
                    Text("Kwils ID · \(identity.kwilsID)")
                        .font(.system(size: 13))
                        .foregroundStyle(ReferenceDesign.secondary)
                    Text(identity.bio)
                        .font(.system(size: 13))
                        .foregroundStyle(ReferenceDesign.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(ReferenceDesign.secondary)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(ReferenceDesign.ink)
        .accessibilityIdentifier("kwils.profile.homepage")
    }

    private var socialStats: some View {
        ReferenceCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 0) {
                    ForEach(Array(headerStats.enumerated()), id: \.offset) { index, item in
                        profileStat(item)
                        if index < headerStats.count - 1 { statDivider }
                    }
                }
                .padding(.vertical, 16)
                if headerStats.contains(where: { !$0.isConnected }) {
                    Text("粉丝 / 关注将在账号关系服务接入后展示，不用本地占位数字冒充。")
                        .font(.system(size: 11))
                        .foregroundStyle(ReferenceDesign.secondary)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 14)
                }
            }
        }
    }

    private var headerStats: [ProfileStatItem] {
        let works = store.isAuthenticated ? (store.remoteProfile?.videoCount ?? assets.works) : assets.works
        let likes = store.isAuthenticated ? (store.remoteProfile?.likeCount ?? 0) : 0
        return [
            ProfileStatItem(title: "作品", value: "\(works)", isConnected: true),
            ProfileStatItem(title: "粉丝", value: "--", isConnected: false),
            ProfileStatItem(title: "关注", value: "--", isConnected: false),
            ProfileStatItem(title: "获赞", value: "\(likes)", isConnected: store.isAuthenticated),
        ]
    }

    private func profileStat(_ item: ProfileStatItem) -> some View {
        VStack(spacing: 6) {
            Text(item.value)
                .font(.system(size: 21, weight: .bold, design: .rounded))
                .foregroundStyle(ReferenceDesign.ink)
            Text(item.title)
                .font(.system(size: 12))
                .foregroundStyle(ReferenceDesign.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var statDivider: some View {
        Rectangle().fill(ReferenceDesign.line).frame(width: 1, height: 38)
    }

    private var statusStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                statusChip(entitlements.membership.statusTitle, tone: entitlements.membership.accent, background: entitlements.membership.background)
                if entitlements.cloud.isFull {
                    statusChip("云空间满", tone: Color(hex: 0xB4572B), background: Color(hex: 0xFFF2E6))
                }
                if !assets.hasWorks {
                    statusChip("无作品", tone: ReferenceDesign.secondary, background: ReferenceDesign.canvas)
                }
                if phase3.deviceBindings.filter({ $0.status != .revoked }).isEmpty {
                    statusChip("设备为空", tone: ReferenceDesign.secondary, background: ReferenceDesign.canvas)
                }
            }
            .padding(.vertical, 1)
        }
    }

    private var sportsCenterCard: some View {
        Button { route = .sports } label: {
            ProfileCareerEntryCardContent(
                careerSnapshot: careerSnapshot,
                remoteSummary: phase3.sportsSummary,
                isAuthenticated: store.isAuthenticated,
                isLoading: isCareerLoading
            )
        }
        .buttonStyle(.plain)
        .foregroundStyle(ReferenceDesign.ink)
        .accessibilityIdentifier("kwils.profile.sports")
    }

    private var membershipCard: some View {
        Button {
            route = .membership
        } label: {
            ReferenceCard {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Kwils Pro")
                                .font(.system(size: 22, weight: .black))
                                .italic()
                                .foregroundStyle(entitlements.membership == .visitor ? ReferenceDesign.ink : entitlements.membership.accent)
                            Text("统一 entitlement 层输出会员状态与权益，不在页面到处散落判断。")
                                .font(.system(size: 12))
                                .foregroundStyle(ReferenceDesign.secondary)
                        }
                        Spacer()
                        profileBadge(text: entitlements.membership.badgeText)
                    }

                    HStack(spacing: 10) {
                        membershipMetaCard(title: "状态", value: entitlements.membership.statusTitle)
                        membershipMetaCard(title: "到期时间", value: entitlements.membership.expiryText())
                    }

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(entitlements.features) { feature in
                            entitlementCell(feature)
                        }
                    }
                }
                .padding(16)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(ReferenceDesign.ink)
        .accessibilityIdentifier("kwils.profile.pro")
    }

    private func membershipMetaCard(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ReferenceDesign.secondary)
            Text(value)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(ReferenceDesign.ink)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 12))
    }

    private func entitlementCell(_ feature: ProfileEntitlementFeature) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: feature.icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(feature.isEnabled ? ReferenceDesign.limeDark : ReferenceDesign.secondary)
                .frame(width: 38, height: 38)
                .background(
                    feature.isEnabled ? ReferenceDesign.lime.opacity(0.16) : ReferenceDesign.canvas,
                    in: RoundedRectangle(cornerRadius: 11)
                )
            Text(feature.title)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(ReferenceDesign.ink)
            Text(feature.subtitle)
                .font(.system(size: 11))
                .foregroundStyle(feature.isEnabled ? ReferenceDesign.limeDark : ReferenceDesign.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 12))
    }

    private var cloudCard: some View {
        Button {
            route = .cloud
        } label: {
            ReferenceCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Cloud")
                            .font(.system(size: 18, weight: .bold))
                        Spacer()
                        Text("管理空间  ›")
                            .font(.system(size: 11))
                            .foregroundStyle(ReferenceDesign.secondary)
                    }
                    HStack(alignment: .lastTextBaseline, spacing: 5) {
                        Text(ProfileCloudSnapshot.byteText(entitlements.cloud.usedBytes))
                            .font(.system(size: 27, weight: .bold, design: .rounded))
                        Text("/ \(ProfileCloudSnapshot.byteText(entitlements.cloud.quotaBytes))")
                            .font(.system(size: 14))
                            .foregroundStyle(ReferenceDesign.secondary)
                    }
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(ReferenceDesign.canvas)
                            Capsule()
                                .fill(entitlements.cloud.isFull ? Color(hex: 0xB4572B) : ReferenceDesign.lime)
                                .frame(width: proxy.size.width * CGFloat(entitlements.cloud.percentage) / 100)
                        }
                    }
                    .frame(height: 7)
                    HStack(spacing: 8) {
                        cloudMetaChip(title: "usedBytes", value: "\(entitlements.cloud.usedBytes)")
                        cloudMetaChip(title: "quotaBytes", value: "\(entitlements.cloud.quotaBytes)")
                        cloudMetaChip(title: "percentage", value: "\(entitlements.cloud.percentage)%")
                    }
                    Text(cloudFootnote)
                        .font(.system(size: 11))
                        .foregroundStyle(entitlements.cloud.isFull ? Color(hex: 0xB4572B) : ReferenceDesign.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(ReferenceDesign.ink)
        .accessibilityIdentifier("kwils.profile.cloud")
    }

    private func cloudMetaChip(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(ReferenceDesign.tertiary)
            Text(value)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(ReferenceDesign.ink)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 10))
    }

    private var cloudFootnote: String {
        switch entitlements.cloud.state {
        case .loginRequired:
            return "登录后查看真实云空间使用情况。"
        case .ready:
            return "云端空间已接入真实用量显示，可进入独立页面管理文件。"
        case .full:
            return "云空间已满，请清理文件后再继续同步。"
        }
    }

    private var assetsCard: some View {
        ReferenceCard {
            VStack(alignment: .leading, spacing: 0) {
                Text("个人资产")
                    .font(.system(size: 18, weight: .bold))
                    .padding(.horizontal, 15)
                    .padding(.top, 16)
                    .padding(.bottom, 8)

                worksRow
                NavigationLink {
                    ProfileAssetDetailView(
                        kind: .favorites,
                        openRecord: openRecord,
                        openLibrary: openLibrary,
                        sportsDestination: { sportsDestinationView }
                    )
                } label: {
                    profileMenuRow("star", ProfileAssetKind.favorites.rawValue, assets.favorites == 0 ? "空" : "\(assets.favorites)")
                }
                .buttonStyle(.plain)
                NavigationLink {
                    ProfileAssetDetailView(
                        kind: .games,
                        openRecord: openRecord,
                        openLibrary: openLibrary,
                        sportsDestination: { sportsDestinationView }
                    )
                } label: {
                    profileMenuRow("figure.badminton", ProfileAssetKind.games.rawValue, ProfileBlockedEntryKind.games.menuValue)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("kwils.profile.games")
                NavigationLink {
                    ProfileAssetDetailView(
                        kind: .orders,
                        openRecord: openRecord,
                        openLibrary: openLibrary,
                        sportsDestination: { sportsDestinationView }
                    )
                } label: {
                    profileMenuRow("bag", ProfileAssetKind.orders.rawValue, ProfileBlockedEntryKind.orders.menuValue)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("kwils.profile.orders")
                Button {
                    route = .devices
                } label: {
                    let count = phase3.deviceBindings.filter { $0.status != .revoked }.count
                    profileMenuRow("video", ProfileAssetKind.devices.rawValue, count == 0 ? "空" : "\(count)")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("kwils.profile.devices")
                NavigationLink {
                    ProfileAssetDetailView(
                        kind: .activities,
                        openRecord: openRecord,
                        openLibrary: openLibrary,
                        sportsDestination: { sportsDestinationView }
                    )
                } label: {
                    profileMenuRow("clock.arrow.circlepath", ProfileAssetKind.activities.rawValue, ProfileBlockedEntryKind.activities.menuValue)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("kwils.profile.activities")
            }
        }
    }

    private var worksRow: some View {
        Group {
            if assets.hasWorks {
                Button(action: openLibrary) {
                    profileMenuRow("play.rectangle", ProfileAssetKind.works.rawValue, "\(assets.works)")
                }
                .buttonStyle(.plain)
            } else {
                NavigationLink {
                    ProfileAssetDetailView(
                        kind: .works,
                        openRecord: openRecord,
                        openLibrary: openLibrary,
                        sportsDestination: { sportsDestinationView }
                    )
                } label: {
                    profileMenuRow("play.rectangle", ProfileAssetKind.works.rawValue, "空")
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var serviceCard: some View {
        ReferenceCard {
            VStack(alignment: .leading, spacing: 0) {
                Text("服务中心")
                    .font(.system(size: 18, weight: .bold))
                    .padding(.horizontal, 15)
                    .padding(.top, 16)
                    .padding(.bottom, 8)
                ProfileSettingsList(
                    openNotifications: openNotifications,
                    openPrivacy: { route = .privacyData },
                    openRecord: openRecord,
                    recordingSummaryText: recordingPrefsSummary.rowSummaryText,
                    cacheSummaryText: cacheSummary.map { ProfileLocalCacheService.formatBytes($0.totalPurgeableBytes) },
                    model: phase3
                )
            }
        }
    }

    private var logoutButton: some View {
        Group {
            if store.isAuthenticated {
                Button(role: .destructive) {
                    Task { await store.logout() }
                } label: {
                    Text("退出登录")
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                }
                .font(.system(size: 13, weight: .semibold))
                .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 13))
            } else {
                EmptyView()
            }
        }
    }

    private func profileMenuRow(_ icon: String, _ title: String, _ value: String?) -> some View {
        HStack(spacing: 13) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .frame(width: 24)
            Text(title)
                .font(.system(size: 14, weight: .medium))
            Spacer()
            if let value {
                Text(value)
                    .font(.system(size: 12))
                    .foregroundStyle(ReferenceDesign.secondary)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(ReferenceDesign.tertiary)
        }
        .foregroundStyle(ReferenceDesign.ink)
        .padding(.horizontal, 15)
        .frame(height: 48)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(ReferenceDesign.line)
                .frame(height: 0.7)
                .padding(.leading, 37)
        }
    }

    private func profileToolbarIcon(_ icon: String) -> some View {
        Image(systemName: icon)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(ReferenceDesign.ink)
            .frame(width: 42, height: 42)
            .background(ReferenceDesign.canvas, in: Circle())
    }

    private func profileBadge(text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .black))
            .foregroundStyle(.white)
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(ReferenceDesign.ink, in: Capsule())
    }

    private func statusChip(_ title: String, tone: Color, background: Color) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(tone)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(background, in: Capsule())
    }
}

private struct ProfileSettingsList: View {
    let openNotifications: () -> Void
    let openPrivacy: (() -> Void)?
    let openRecord: (() -> Void)?
    let recordingSummaryText: String?
    let cacheSummaryText: String?
    let model: ProfilePhase3ViewModel

    init(
        openNotifications: @escaping () -> Void,
        openPrivacy: (() -> Void)? = nil,
        openRecord: (() -> Void)? = nil,
        recordingSummaryText: String? = nil,
        cacheSummaryText: String? = nil,
        model: ProfilePhase3ViewModel
    ) {
        self.openNotifications = openNotifications
        self.openPrivacy = openPrivacy
        self.openRecord = openRecord
        self.recordingSummaryText = recordingSummaryText
        self.cacheSummaryText = cacheSummaryText
        self.model = model
    }

    var body: some View {
        Button(action: openNotifications) {
            row(icon: "bell", title: "消息通知", value: nil)
        }
        .buttonStyle(.plain)

        NavigationLink {
            ProfileSettingsDetailView(kind: .accountSecurity, openRecord: openRecord)
        } label: {
            row(icon: "lock.shield", title: "账号与安全", value: nil)
        }
        .buttonStyle(.plain)

        if let openPrivacy {
            Button(action: openPrivacy) {
                row(icon: "hand.raised", title: "隐私", value: nil)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("kwils.profile.privacy")
        } else {
            NavigationLink {
                ProfilePrivacyDataView(model: model)
            } label: {
                row(icon: "hand.raised", title: "隐私", value: nil)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("kwils.profile.privacy")
        }

        NavigationLink {
            ProfileSettingsDetailView(kind: .recordingPreferences, openRecord: openRecord)
        } label: {
            row(icon: "dial.medium", title: "录制偏好", value: recordingSummaryText)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("kwils.profile.settings.recording")

        NavigationLink {
            ProfileCloudManagementView()
        } label: {
            row(icon: "internaldrive", title: "存储管理", value: nil)
        }
        .buttonStyle(.plain)

        NavigationLink {
            ProfileSettingsDetailView(kind: .cache, openRecord: openRecord)
        } label: {
            row(icon: "trash", title: "缓存", value: cacheSummaryText)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("kwils.profile.settings.cache")

        NavigationLink {
            ProfileSettingsDetailView(kind: .helpFeedback, openRecord: openRecord)
        } label: {
            row(icon: "questionmark.circle", title: "帮助反馈", value: ProfileBlockedEntryKind.helpFeedback.menuValue)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("kwils.profile.settings.feedback")

        NavigationLink {
            ProfileSettingsDetailView(kind: .about, openRecord: openRecord)
        } label: {
            row(icon: "info.circle", title: "关于 Kwils", value: nil)
        }
        .buttonStyle(.plain)
    }

    private func row(icon: String, title: String, value: String?) -> some View {
        HStack(spacing: 13) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .frame(width: 24)
            Text(title)
                .font(.system(size: 14, weight: .medium))
            Spacer()
            if let value {
                Text(value)
                    .font(.system(size: 12))
                    .foregroundStyle(ReferenceDesign.secondary)
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(ReferenceDesign.tertiary)
        }
        .foregroundStyle(ReferenceDesign.ink)
        .padding(.horizontal, 15)
        .frame(height: 48)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(ReferenceDesign.line)
                .frame(height: 0.7)
                .padding(.leading, 37)
        }
    }
}

private struct ProfilePersonalHomeView: View {
    @Environment(AppStore.self) private var store

    let activeDeviceCount: Int
    let openRecord: () -> Void
    let openLibrary: () -> Void

    private var entitlements: ProfileEntitlementSnapshot { .resolve(store: store) }
    private var identity: ProfileIdentitySnapshot { .resolve(store: store) }
    private var assets: ProfileAssetSnapshot { .resolve(store: store, activeDeviceCount: activeDeviceCount) }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                profileHero
                ReferenceCard {
                    VStack(alignment: .leading, spacing: 14) {
                        detailRow("昵称", identity.nickname)
                        detailRow("Kwils ID", identity.kwilsID)
                        detailRow("简介", identity.bio)
                        detailRow("账户状态", entitlements.membership.statusTitle)
                    }
                    .padding(16)
                }
                ReferenceCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("资产概览")
                            .font(.system(size: 18, weight: .bold))
                        detailRow("作品", "\(assets.works)")
                        detailRow("收藏", "\(assets.favorites)")
                        detailRow("设备", assets.hasDevices ? "\(assets.devices)" : "空")
                    }
                    .padding(16)
                }
                if assets.hasWorks {
                    Button("进入我的作品") { openLibrary() }
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(ReferenceDesign.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(ReferenceDesign.lime, in: RoundedRectangle(cornerRadius: 13))
                } else {
                    Button("开始录制第一条作品") { openRecord() }
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(ReferenceDesign.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(ReferenceDesign.lime, in: RoundedRectangle(cornerRadius: 13))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .background(Color.white)
        .navigationTitle("个人主页")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var profileHero: some View {
        ReferenceCard {
            HStack(spacing: 16) {
                ProfileRemoteAvatar(url: identity.avatarURL, size: 82)
                VStack(alignment: .leading, spacing: 6) {
                    Text(identity.nickname)
                        .font(.system(size: 24, weight: .bold))
                    Text(identity.secondaryLine)
                        .font(.system(size: 12))
                        .foregroundStyle(ReferenceDesign.secondary)
                    Text(entitlements.membership.detailText)
                        .font(.system(size: 12))
                        .foregroundStyle(ReferenceDesign.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
        }
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(ReferenceDesign.secondary)
                .frame(width: 72, alignment: .leading)
            Text(value)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(ReferenceDesign.ink)
            Spacer(minLength: 0)
        }
    }
}

private struct ProfileMembershipDetailView: View {
    @Environment(AppStore.self) private var store

    private var entitlements: ProfileEntitlementSnapshot { .resolve(store: store) }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                ReferenceCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("状态")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(ReferenceDesign.secondary)
                            Spacer()
                            Text(entitlements.membership.statusTitle)
                                .font(.system(size: 14, weight: .bold))
                        }
                        HStack {
                            Text("到期时间")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(ReferenceDesign.secondary)
                            Spacer()
                            Text(entitlements.membership.expiryText())
                                .font(.system(size: 14, weight: .bold))
                        }
                        Text(entitlements.membership.detailText)
                            .font(.system(size: 12))
                            .foregroundStyle(ReferenceDesign.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(16)
                }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(entitlements.features) { feature in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(feature.title)
                                .font(.system(size: 14, weight: .bold))
                            Text(feature.subtitle)
                                .font(.system(size: 12))
                                .foregroundStyle(feature.isEnabled ? ReferenceDesign.limeDark : ReferenceDesign.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 90, alignment: .leading)
                        .padding(14)
                        .background(feature.isEnabled ? ReferenceDesign.lime.opacity(0.16) : ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 14))
                    }
                }
                if !store.isAuthenticated {
                    Button("登录后查看真实会员状态") {
                        store.requestAuthentication("登录后查看 Kwils Pro 状态与权益。")
                    }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(ReferenceDesign.ink)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(ReferenceDesign.lime, in: RoundedRectangle(cornerRadius: 13))
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .background(Color.white)
        .navigationTitle("Kwils Pro")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ProfileCloudManagementView: View {
    @Environment(AppStore.self) private var store

    @State private var pendingDelete: CloudFile?
    @State private var deletingFileID: UUID?

    private var cloud: ProfileCloudSnapshot { .resolve(store: store) }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                usageCard
                if let error = store.cloudSpaceError {
                    Text(error).font(.footnote).foregroundStyle(Color.red)
                }
                if store.isAuthenticated {
                    storageState
                    fileList
                } else {
                    guestCloudCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .background(Color.white)
        .navigationTitle("管理空间")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("kwils.profile.cloud.page")
        .task {
            if store.isAuthenticated {
                await store.refreshCloudSpace()
            }
        }
        .refreshable {
            if store.isAuthenticated {
                await store.refreshCloudSpace()
            }
        }
        .confirmationDialog(
            "删除「\(pendingDelete?.title ?? "")」后不可恢复。",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let pendingDelete, deletingFileID == nil {
                    deletingFileID = pendingDelete.id
                    Task {
                        await store.deleteCloudFile(pendingDelete)
                        deletingFileID = nil
                    }
                }
                self.pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        }
    }

    private var usageCard: some View {
        ReferenceCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Cloud")
                        .font(.system(size: 18, weight: .bold))
                    Spacer()
                    Text("\(cloud.percentage)%")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                }
                Text("\(ProfileCloudSnapshot.byteText(cloud.usedBytes)) / \(ProfileCloudSnapshot.byteText(cloud.quotaBytes))")
                    .font(.system(size: 15, weight: .semibold))
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(ReferenceDesign.canvas)
                        Capsule()
                            .fill(cloud.isFull ? Color(hex: 0xB4572B) : ReferenceDesign.lime)
                            .frame(width: proxy.size.width * CGFloat(cloud.percentage) / 100)
                    }
                }
                .frame(height: 8)
                HStack(spacing: 8) {
                    cloudInfoPill("usedBytes", "\(cloud.usedBytes)")
                    cloudInfoPill("quotaBytes", "\(cloud.quotaBytes)")
                    cloudInfoPill("percentage", "\(cloud.percentage)%")
                }
            }
            .padding(16)
        }
    }

    private var storageState: some View {
        Group {
            if let error = store.cloudSpaceError, store.cloudFiles.isEmpty {
                EmptyStateCard(
                    icon: "wifi.exclamationmark",
                    title: "云空间加载失败",
                    message: error,
                    action: { Task { await store.refreshCloudSpace() } },
                    actionTitle: "重试"
                )
            } else if cloud.isFull {
                EmptyStateCard(
                    icon: "externaldrive.fill.badge.exclamationmark",
                    title: "云空间已满",
                    message: "请删除不再需要的云端文件，再继续同步录像或上传图片。",
                    action: nil,
                    actionTitle: ""
                )
            } else {
                EmptyStateCard(
                    icon: "checkmark.icloud",
                    title: "空间状态正常",
                    message: "这里展示真实云端用量与文件列表，不补假数据。",
                    action: nil,
                    actionTitle: ""
                )
            }
        }
    }

    private var fileList: some View {
        Group {
            if store.isCloudSpaceLoading && store.cloudFiles.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
            } else if store.cloudFiles.isEmpty {
                EmptyStateCard(
                    icon: "icloud",
                    title: "云空间还是空的",
                    message: "登录后产生的云端录像与图片会显示在这里。",
                    action: nil,
                    actionTitle: ""
                )
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(store.cloudFiles) { file in
                        ProfileCloudFileRow(file: file, onDelete: { pendingDelete = file })
                            .disabled(deletingFileID != nil)
                    }
                }
            }
        }
    }

    private var guestCloudCard: some View {
        ReferenceCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("登录后管理空间")
                    .font(.system(size: 18, weight: .bold))
                Text("游客模式下不显示虚构的云文件、云配额或云订单。")
                    .font(.system(size: 12))
                    .foregroundStyle(ReferenceDesign.secondary)
                Button("登录 / 注册") {
                    store.requestAuthentication("登录后查看和管理云空间。")
                }
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(ReferenceDesign.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(ReferenceDesign.lime, in: RoundedRectangle(cornerRadius: 13))
            }
            .padding(16)
        }
    }

    private func cloudInfoPill(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(ReferenceDesign.tertiary)
            Text(value)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(ReferenceDesign.ink)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct ProfileCloudFileRow: View {
    @Environment(AppStore.self) private var store

    let file: CloudFile
    let onDelete: () -> Void

    @State private var imageData: Data?

    var body: some View {
        HStack(spacing: 12) {
            thumb
            VStack(alignment: .leading, spacing: 4) {
                Text(file.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ReferenceDesign.ink)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(file.isVideo ? "视频" : "图片")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(file.isVideo ? ReferenceDesign.ink : ReferenceDesign.limeDark, in: Capsule())
                    Text(ProfileCloudSnapshot.byteText(file.sizeBytes))
                        .font(.system(size: 11))
                        .foregroundStyle(ReferenceDesign.secondary)
                    Text(file.createdAt.formatted(.dateTime.month().day()))
                        .font(.system(size: 11))
                        .foregroundStyle(ReferenceDesign.tertiary)
                }
            }
            Spacer(minLength: 0)
            Button(action: onDelete) {
                Image(systemName: "trash")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(hex: 0xB4572B))
                    .frame(width: 36, height: 36)
                    .background(Color(hex: 0xFFF2E6), in: Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(10)
        .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 14))
    }

    private var thumb: some View {
        Group {
            if file.isVideo {
                AsyncImage(url: APIClient.absoluteURL(for: file.thumbUrl)) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
            } else if let imageData, let uiImage = UIImage(data: imageData) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
            } else {
                placeholder
                    .task { imageData = await store.cloudImageData(file) }
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var placeholder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12).fill(ReferenceDesign.line)
            Image(systemName: file.isVideo ? "film" : "photo")
                .foregroundStyle(ReferenceDesign.secondary)
        }
    }
}

private struct ProfileAssetDetailView<SportsDestination: View>: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let kind: ProfileAssetKind
    let openRecord: () -> Void
    let openLibrary: () -> Void
    @ViewBuilder let sportsDestination: () -> SportsDestination

    private var assets: ProfileAssetSnapshot { .resolve(store: store) }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                switch kind {
                case .works:
                    worksBody
                case .favorites:
                    favoritesBody
                case .games:
                    ProfileHonestEmptyCard(kind: .games) {
                        NavigationLink {
                            sportsDestination()
                        } label: {
                            primaryActionLabel("查看羽毛球生涯")
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("kwils.profile.games.openSports")

                        Button { openRecord() } label: {
                            secondaryActionLabel("去录制记录一场")
                        }
                        .buttonStyle(.plain)

                        Button { dismiss() } label: {
                            returnActionLabel("返回我的")
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("kwils.profile.games.back")
                    }
                    .accessibilityIdentifier("kwils.profile.games.page")
                case .orders:
                    ProfileHonestEmptyCard(kind: .orders) {
                        NavigationLink {
                            ProfileMembershipDetailView()
                        } label: {
                            primaryActionLabel("查看会员状态")
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("kwils.profile.orders.openMembership")

                        Button { dismiss() } label: {
                            returnActionLabel("返回我的")
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("kwils.profile.orders.back")
                    }
                    .accessibilityIdentifier("kwils.profile.orders.page")
                case .devices:
                    devicesBody
                case .activities:
                    ProfileHonestEmptyCard(kind: .activities) {
                        Button {
                            if assets.hasWorks {
                                openLibrary()
                            } else {
                                openRecord()
                            }
                        } label: {
                            primaryActionLabel(assets.hasWorks ? "打开我的作品" : "去录制第一条作品")
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("kwils.profile.activities.primary")

                        NavigationLink {
                            sportsDestination()
                        } label: {
                            secondaryActionLabel("查看羽毛球生涯")
                        }
                        .buttonStyle(.plain)

                        Button { dismiss() } label: {
                            returnActionLabel("返回我的")
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("kwils.profile.activities.back")
                    }
                    .accessibilityIdentifier("kwils.profile.activities.page")
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .background(Color.white)
        .navigationTitle(kind.rawValue)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func primaryActionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(ReferenceDesign.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(ReferenceDesign.lime, in: RoundedRectangle(cornerRadius: 13))
    }

    private func secondaryActionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(ReferenceDesign.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 13))
    }

    private func returnActionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(ReferenceDesign.secondary)
            .frame(maxWidth: .infinity)
            .frame(height: 38)
    }

    private var worksBody: some View {
        Group {
            if assets.hasWorks {
                ReferenceCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("已有 \(assets.works) 条作品")
                            .font(.system(size: 20, weight: .bold))
                        Text("作品入口直接复用真实回放库，不在 Profile 里重复造一套 Today 或 Replay。")
                            .font(.system(size: 12))
                            .foregroundStyle(ReferenceDesign.secondary)
                        Button("打开我的作品") { openLibrary() }
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(ReferenceDesign.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(ReferenceDesign.lime, in: RoundedRectangle(cornerRadius: 13))
                    }
                    .padding(16)
                }
            } else {
                ReferenceCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("还没有作品")
                            .font(.system(size: 20, weight: .bold))
                        Text("无作品状态已接入真实 UI。先去录制，生成第一条可管理作品。")
                            .font(.system(size: 12))
                            .foregroundStyle(ReferenceDesign.secondary)
                        Button("去录制") { openRecord() }
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(ReferenceDesign.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(ReferenceDesign.lime, in: RoundedRectangle(cornerRadius: 13))
                    }
                    .padding(16)
                }
            }
        }
    }

    private var favoritesBody: some View {
        Group {
            if assets.favorites == 0 {
                placeholderBody(
                    icon: "star",
                    title: "还没有收藏",
                    message: "收藏会从真实社区交互同步到这里，不用预置假数字。"
                )
            } else {
                ReferenceCard {
                    VStack(alignment: .leading, spacing: 10) {
                        detailRow("收藏动态", "\(assets.favoritePosts)")
                        detailRow("收藏装备", "\(assets.favoriteGear)")
                        detailRow("合计", "\(assets.favorites)")
                    }
                    .padding(16)
                }
            }
        }
    }

    private var devicesBody: some View {
        Group {
            if assets.hasDevices {
                ReferenceCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("已绑定 \(assets.devices) 台设备")
                            .font(.system(size: 20, weight: .bold))
                    }
                    .padding(16)
                }
            } else {
                placeholderBody(
                    icon: "video",
                    title: "设备列表为空",
                    message: "当前还没有账户级设备资产；本机镜头仍可直接进入录像工作区。"
                )
            }
        }
    }

    private func placeholderBody(icon: String, title: String, message: String) -> some View {
        EmptyStateCard(icon: icon, title: title, message: message, action: nil, actionTitle: "")
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(ReferenceDesign.secondary)
            Spacer()
            Text(value)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(ReferenceDesign.ink)
        }
    }
}

private struct ProfileSettingsHubView: View {
    let openNotifications: () -> Void
    let openRecord: () -> Void
    let model: ProfilePhase3ViewModel
    @State private var cacheSummary: ProfileLocalCacheSummary?
    @State private var recordingPrefsSummary: ProfileRecordingPreferencesSummary = .current()

    var body: some View {
        ScrollView(showsIndicators: false) {
            ReferenceCard {
                VStack(alignment: .leading, spacing: 0) {
                    ProfileSettingsList(
                        openNotifications: openNotifications,
                        openRecord: openRecord,
                        recordingSummaryText: recordingPrefsSummary.rowSummaryText,
                        cacheSummaryText: cacheSummary.map { ProfileLocalCacheService.formatBytes($0.totalPurgeableBytes) },
                        model: model
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .background(Color.white)
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            recordingPrefsSummary = .current()
            Task {
                let scanned = await Task.detached(priority: .utility) {
                    ProfileLocalCacheService().scan()
                }.value
                guard !Task.isCancelled else { return }
                cacheSummary = scanned
            }
        }
    }
}

private struct ProfileSettingsDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let kind: ProfileSettingKind
    var openRecord: (() -> Void)? = nil

    @State private var framingPreferences: CaptureFramingGuidePreferences = CaptureFramingGuidePreferencesStore().load()
    @State private var cacheSummary: ProfileLocalCacheSummary?
    @State private var isCacheLoading = false
    @State private var isClearingCache = false
    @State private var showClearCacheConfirm = false
    @State private var cacheStatusMessage: String?
    @State private var diagnosticCopyMessage: String?

    private let framingStore = CaptureFramingGuidePreferencesStore()
    private let cacheService = ProfileLocalCacheService()

    private var identity: ProfileIdentitySnapshot { .resolve(store: store) }
    private var cloud: ProfileCloudSnapshot { .resolve(store: store) }
    private var recordingSummary: ProfileRecordingPreferencesSummary {
        ProfileRecordingPreferencesSummary(
            preferences: framingPreferences,
            targetProfile: .badmintonDefault1080p60
        )
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                switch kind {
                case .accountSecurity:
                    accountSecurityBody
                case .privacy:
                    copyBody(
                        title: "隐私",
                        lines: [
                            "Kwils 不会把未接入的账号关系、会员和订单伪装成已完成状态。",
                            "网络断开和云服务失败都不应阻止本地录像完成。",
                            "需要真实密钥、密码或令牌的能力必须走安全环境配置，不写入仓库。"
                        ]
                    )
                case .recordingPreferences:
                    recordingPreferencesBody
                case .cache:
                    cacheBody
                case .helpFeedback:
                    helpFeedbackBody
                case .about:
                    aboutBody
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .background(Color.white)
        .navigationTitle(kind.rawValue)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if kind == .cache {
                await refreshCache()
            } else if kind == .recordingPreferences {
                framingPreferences = framingStore.load()
            }
        }
        .refreshable {
            if kind == .cache {
                await refreshCache()
            }
        }
        .confirmationDialog(
            "确认清理本机磁盘缓存？",
            isPresented: $showClearCacheConfirm,
            titleVisibility: .visible
        ) {
            Button("清理 \(ProfileLocalCacheService.formatBytes(cacheSummary?.totalPurgeableBytes ?? 0))", role: .destructive) {
                Task { await clearCache() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("仅清理社区图片、网络请求缓存和临时文件。本地录像原片、记分分析与导出文件不会被删除。")
        }
    }

    private var recordingPreferencesBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            ProfileHonestEmptyCard(kind: .recordingPreferences) {
                if let openRecord {
                    Button { openRecord() } label: {
                        settingsPrimaryButtonLabel("去录制预览效果")
                    }
                    .buttonStyle(.plain)
                }
                Button { dismiss() } label: {
                    settingsReturnButtonLabel("返回设置")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("kwils.profile.settings.recording.back")
            }

            ReferenceCard {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("架机位引导（本地生效）")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(ReferenceDesign.ink)
                        Spacer()
                        Text(recordingSummary.detailSummaryText)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ReferenceDesign.secondary)
                            .multilineTextAlignment(.trailing)
                    }

                    Toggle("显示架机位参考线", isOn: framingBinding(\.isGuideVisible))
                        .font(.system(size: 14, weight: .medium))

                    if framingPreferences.isGuideVisible {
                        HStack {
                            Text("边线模式")
                                .font(.system(size: 14, weight: .medium))
                            Spacer()
                            Picker("边线模式", selection: framingBinding(\.courtLineMode)) {
                                ForEach(CaptureCourtLineMode.allCases, id: \.self) { mode in
                                    Text(mode.shortLabel).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 160)
                        }

                        HStack {
                            Text("机位视角")
                                .font(.system(size: 14, weight: .medium))
                            Spacer()
                            Picker("机位视角", selection: framingBinding(\.mountPerspective)) {
                                ForEach(CaptureCameraMountPerspective.allCases, id: \.self) { perspective in
                                    Text(perspective.shortLabel).tag(perspective)
                                }
                            }
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 180)
                        }

                        Toggle("显示取景安全区", isOn: framingBinding(\.showsSafeZone))
                            .font(.system(size: 14, weight: .medium))

                        Text(framingPreferences.mountPerspective.heightRecommendation)
                            .font(.system(size: 11))
                            .foregroundStyle(ReferenceDesign.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Divider()

                    Button("恢复参考线默认") {
                        framingStore.reset()
                        framingPreferences = .default
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ReferenceDesign.secondary)
                    .disabled(framingPreferences == .default)
                }
                .padding(16)
            }

            ReferenceCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("只读默认规格与保障")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(ReferenceDesign.ink)
                    detailRow("目标规格", recordingSummary.videoProfileTitle)
                    detailRow("切换状态", "固定默认（暂不支持手动修改）")
                    detailRow("音频保护", "麦克风不可用时自动保持无声录像")
                    Divider()
                    Text("AI 失败、网络断开或云服务异常都不会阻止本地录像完成。")
                        .font(.system(size: 12))
                        .foregroundStyle(ReferenceDesign.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
            }
        }
        .accessibilityIdentifier("kwils.profile.settings.recording.page")
    }

    private func framingBinding<Value>(_ keyPath: WritableKeyPath<CaptureFramingGuidePreferences, Value>) -> Binding<Value> {
        Binding(
            get: { framingPreferences[keyPath: keyPath] },
            set: { newValue in
                framingPreferences[keyPath: keyPath] = newValue
                framingStore.save(framingPreferences)
            }
        )
    }

    private var cacheBody: some View {
        let summary = cacheSummary ?? .empty
        let isBusy = isCacheLoading || isClearingCache

        return VStack(alignment: .leading, spacing: 14) {
            ProfileHonestEmptyCard(kind: .cache) {
                Button {
                    showClearCacheConfirm = true
                } label: {
                    Text(isClearingCache ? "正在清理…" : "清理可释放缓存")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(summary.canClear && !isBusy ? ReferenceDesign.ink : ReferenceDesign.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(
                            summary.canClear && !isBusy ? ReferenceDesign.lime : ReferenceDesign.canvas,
                            in: RoundedRectangle(cornerRadius: 13)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!summary.canClear || isBusy)
                .accessibilityIdentifier("kwils.profile.settings.cache.clear")

                Button {
                    Task { await refreshCache() }
                } label: {
                    settingsSecondaryButtonLabel(isCacheLoading ? "正在统计…" : "重新计算")
                }
                .buttonStyle(.plain)
                .disabled(isBusy)

                Button { dismiss() } label: {
                    settingsReturnButtonLabel("返回设置")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("kwils.profile.settings.cache.back")
            }

            ReferenceCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("可清理磁盘缓存")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(ReferenceDesign.ink)
                        Spacer()
                        if isCacheLoading && cacheSummary == nil {
                            ProgressView()
                        } else {
                            Text(ProfileLocalCacheService.formatBytes(summary.totalPurgeableBytes))
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                                .foregroundStyle(ReferenceDesign.ink)
                        }
                    }

                    if let cacheStatusMessage {
                        Text(cacheStatusMessage)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(ReferenceDesign.limeDark)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Divider()

                    ForEach(summary.items) { item in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(item.category.title)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(ReferenceDesign.ink)
                                Spacer()
                                Text(ProfileLocalCacheService.formatBytes(item.bytes))
                                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                                    .foregroundStyle(ReferenceDesign.ink)
                            }
                            Text("\(item.category.subtitle) · \(item.fileCount) 项")
                                .font(.system(size: 11))
                                .foregroundStyle(ReferenceDesign.secondary)
                        }
                    }
                }
                .padding(16)
            }

            ReferenceCard {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("受保护的本地录像与分析", systemImage: "lock.shield")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(ReferenceDesign.ink)
                        Spacer()
                        Text(ProfileLocalCacheService.formatBytes(summary.protectedMediaBytes))
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(ReferenceDesign.secondary)
                    }
                    Text("Application Support 下的 KwilsMedia、Sessions（原片与记分分析）和 KwilsMediaExports 不会计入可清理缓存，也不会被删除。")
                        .font(.system(size: 11))
                        .foregroundStyle(ReferenceDesign.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
            }
        }
        .accessibilityIdentifier("kwils.profile.settings.cache.page")
    }

    private var helpFeedbackBody: some View {
        let diagnostic = ProfileDiagnosticSnapshot.current(
            isAuthenticated: store.isAuthenticated,
            localRecordingsCount: store.recordings.count
        )

        return VStack(alignment: .leading, spacing: 14) {
            ProfileHonestEmptyCard(kind: .helpFeedback) {
                Button {
                    let copied = ProfilePasteboardHelper.copy(diagnostic.formattedText)
                    diagnosticCopyMessage = copied
                        ? "已复制基础诊断信息（不含账号密码或令牌）。"
                        : "当前平台暂不支持剪贴板复制。"
                } label: {
                    settingsPrimaryButtonLabel("复制基础诊断信息")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("kwils.profile.settings.feedback.copy")

                Button { dismiss() } label: {
                    settingsReturnButtonLabel("返回设置")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("kwils.profile.settings.feedback.back")
            }

            if let diagnosticCopyMessage {
                Text(diagnosticCopyMessage)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ReferenceDesign.limeDark)
                    .padding(.horizontal, 4)
            }

            ReferenceCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("基础诊断信息（无敏感凭据）")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(ReferenceDesign.ink)
                    Text(diagnostic.formattedText)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(ReferenceDesign.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(16)
            }

            copyBody(
                title: "反馈建议附带内容",
                lines: [
                    "优先聚焦录像、云空间、登录与账号安全问题。",
                    "描述重现步骤、发生时间与所在页面位置。",
                    "请勿在截图中包含密码、验证码或个人隐私信息。"
                ]
            )
        }
        .accessibilityIdentifier("kwils.profile.settings.feedback.page")
    }

    @MainActor
    private func refreshCache() async {
        isCacheLoading = true
        let service = cacheService
        let scanned = await Task.detached(priority: .utility) {
            service.scan()
        }.value
        guard !Task.isCancelled else { return }
        cacheSummary = scanned
        isCacheLoading = false
    }

    @MainActor
    private func clearCache() async {
        isClearingCache = true
        cacheStatusMessage = nil
        let service = cacheService
        let result = await Task.detached(priority: .utility) {
            service.clearPurgeable()
        }.value
        guard !Task.isCancelled else { return }
        cacheSummary = result.updatedSummary
        cacheStatusMessage = result.statusMessage
        isClearingCache = false
    }

    private func settingsPrimaryButtonLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 14, weight: .bold))
            .foregroundStyle(ReferenceDesign.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(ReferenceDesign.lime, in: RoundedRectangle(cornerRadius: 13))
    }

    private func settingsSecondaryButtonLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(ReferenceDesign.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 13))
    }

    private func settingsReturnButtonLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(ReferenceDesign.secondary)
            .frame(maxWidth: .infinity)
            .frame(height: 38)
    }

    private var accountSecurityBody: some View {
        ReferenceCard {
            VStack(alignment: .leading, spacing: 12) {
                detailRow("状态", store.isAuthenticated ? "已登录" : "游客")
                detailRow("Kwils ID", identity.kwilsID)
                detailRow("账号", store.remoteProfile?.accountNumber ?? (store.isAuthenticated ? "旧账号待迁移" : "未登录"))
                detailRow("云空间", "\(cloud.percentage)% 已使用")
                if store.isAuthenticated {
                    Button("退出登录", role: .destructive) {
                        Task { await store.logout() }
                    }
                    .font(.system(size: 14, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(Color(hex: 0xFFF2E6), in: RoundedRectangle(cornerRadius: 13))
                } else {
                    Button("登录 / 注册") {
                        store.requestAuthentication("登录后管理账号与安全。")
                    }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(ReferenceDesign.ink)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(ReferenceDesign.lime, in: RoundedRectangle(cornerRadius: 13))
                }
            }
            .padding(16)
        }
    }

    private func copyBody(title: String, lines: [String]) -> some View {
        ReferenceCard {
            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(.system(size: 18, weight: .bold))
                ForEach(lines, id: \.self) { line in
                    Label(line, systemImage: "circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(ReferenceDesign.secondary)
                }
            }
            .padding(16)
        }
    }

    private var aboutBody: some View {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.kwils.app"
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "未知"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "未知"

        return ReferenceCard {
            VStack(alignment: .leading, spacing: 10) {
                detailRow("Bundle ID", bundleID)
                detailRow("Version", version)
                detailRow("Build", build)
                #if DEBUG
                Divider()
                Text("Beta Diagnostics").font(.system(size: 14, weight: .bold))
                detailRow("Environment", BackendRuntimeConfiguration.environment.rawValue)
                detailRow("Backend", BackendRuntimeConfiguration.baseURL?.host ?? "未配置")
                detailRow("Flags", "远程刷新 · 失败时安全缓存")
                detailRow("Device", "Kwils Protocol 1.x")
                detailRow("Schema", "4")
                #endif
                Text("Kwils 固定只有 Today / Community / Record / Arena / Profile 五个一级区域。")
                    .font(.system(size: 12))
                    .foregroundStyle(ReferenceDesign.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
        }
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(ReferenceDesign.secondary)
                .frame(width: 72, alignment: .leading)
            Text(value)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(ReferenceDesign.ink)
            Spacer(minLength: 0)
        }
    }
}

private struct ProfileDevicesView: View {
    @Environment(AppStore.self) private var store
    let model: ProfilePhase3ViewModel

    private var activeBindings: [DeviceBinding] {
        model.deviceBindings.filter { $0.status != .revoked }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                if !store.isAuthenticated {
                    EmptyStateCard(
                        icon: "person.crop.circle.badge.exclamationmark",
                        title: "登录后管理设备所有权",
                        message: "Bonjour 发现不代表你拥有设备。登录后才能通过一次性挑战建立账户级绑定。",
                        action: { store.requestAuthentication("登录后绑定和管理 Kwils 设备。") },
                        actionTitle: "登录 / 注册"
                    )
                } else {
                    NavigationLink {
                        DevicePairingView(model: model)
                    } label: {
                        Label("添加设备", systemImage: "plus.circle.fill")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(ReferenceDesign.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(ReferenceDesign.lime, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("kwils.profile.device.add")

                    if activeBindings.isEmpty {
                        EmptyStateCard(
                            icon: "video",
                            title: "设备列表为空",
                            message: "当前没有账户级 DeviceBinding。本机镜头仍可直接录像。",
                            action: nil,
                            actionTitle: ""
                        )
                    } else {
                        ForEach(activeBindings) { binding in
                            NavigationLink {
                                ProfileDeviceDetailView(model: model, bindingID: binding.id)
                            } label: {
                                ReferenceCard {
                                    HStack(spacing: 13) {
                                        Image(systemName: "video.fill")
                                            .frame(width: 44, height: 44)
                                            .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 12))
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(binding.displayName).font(.system(size: 16, weight: .bold))
                                            Text("\(binding.device.model ?? "型号未上报") · \(binding.status.rawValue)")
                                                .font(.system(size: 12))
                                                .foregroundStyle(ReferenceDesign.secondary)
                                        }
                                        Spacer()
                                        Circle()
                                            .fill(binding.status == .paired ? ReferenceDesign.limeDark : Color.orange)
                                            .frame(width: 8, height: 8)
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(ReferenceDesign.tertiary)
                                    }
                                    .padding(14)
                                }
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(ReferenceDesign.ink)
                        }
                    }
                }
            }
            .padding(16)
        }
        .accessibilityIdentifier("kwils.profile.devices.page")
        .background(Color.white)
        .navigationTitle("我的设备")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.load(authenticated: store.isAuthenticated) }
    }
}

private struct DevicePairingView: View {
    @StateObject private var discovery = DeviceDiscoveryService()
    @State private var selected: DiscoveredKwilsDevice?
    @State private var manualDeviceID = ""
    @State private var code = ""
    @State private var nickname = ""
    @State private var credentialNote: String?

    let model: ProfilePhase3ViewModel

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                pairingStatus
                if !discovery.devices.isEmpty {
                    ReferenceCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("发现设备").font(.system(size: 17, weight: .bold))
                            ForEach(discovery.devices) { device in
                                Button {
                                    selected = device
                                    manualDeviceID = device.id
                                    model.pairingState = .discovered
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(device.deviceName).font(.system(size: 14, weight: .bold))
                                            Text(device.firmwareVersion.map { "固件 \($0)" } ?? "固件未上报")
                                                .font(.system(size: 11))
                                                .foregroundStyle(ReferenceDesign.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: selected?.id == device.id ? "checkmark.circle.fill" : "circle")
                                    }
                                    .padding(.vertical, 8)
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(ReferenceDesign.ink)
                            }
                        }
                        .padding(15)
                    }
                }

                ReferenceCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("手动输入 Pairing Code").font(.system(size: 17, weight: .bold))
                        TextField("设备 ID", text: $manualDeviceID)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textFieldStyle(.roundedBorder)
                        TextField("6 位一次性配对码", text: $code)
                            .keyboardType(.numberPad)
                            .textFieldStyle(.roundedBorder)
                        TextField("设备昵称（可选）", text: $nickname)
                            .textFieldStyle(.roundedBorder)
                        Button("验证并绑定") { Task { await pair() } }
                            .disabled(model.activeOperation != nil || manualDeviceID.trimmingCharacters(in: .whitespaces).isEmpty || code.count != 6)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(ReferenceDesign.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(ReferenceDesign.lime, in: RoundedRectangle(cornerRadius: 13))
                    }
                    .padding(15)
                }

                Text("Bonjour 只用于发现。长期 token、用户 token 和后台 secret 不进入 TXT；设备控制凭据只保存到本机 Keychain。二维码后续也只能承载一次性短期 challenge。")
                    .font(.system(size: 11))
                    .foregroundStyle(ReferenceDesign.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let credentialNote {
                    Text(credentialNote)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.orange)
                }
            }
            .padding(16)
        }
        .background(Color.white)
        .navigationTitle("添加设备")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            model.pairingState = .searching
            discovery.start()
        }
        .onDisappear { discovery.stop() }
        .onChange(of: discovery.devices) { _, devices in
            if !devices.isEmpty, model.pairingState == .searching { model.pairingState = .discovered }
        }
    }

    private var pairingStatus: some View {
        let text: String
        let icon: String
        switch model.pairingState {
        case .idle, .searching: (text, icon) = ("正在搜索", "dot.radiowaves.left.and.right")
        case .discovered: (text, icon) = ("发现设备", "video.badge.checkmark")
        case .verifying: (text, icon) = ("验证配对", "checkmark.shield")
        case .success: (text, icon) = ("配对成功", "checkmark.circle.fill")
        case .failed(let message): (text, icon) = ("配对失败 · \(message)", "xmark.octagon")
        }
        return Label(text, systemImage: icon)
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(ReferenceDesign.ink)
            .padding(.horizontal, 13)
            .frame(height: 38)
            .background(ReferenceDesign.canvas, in: Capsule())
    }

    private func pair() async {
        credentialNote = nil
        guard let binding = await model.pair(
            deviceId: manualDeviceID.trimmingCharacters(in: .whitespacesAndNewlines),
            code: code,
            nickname: nickname.isEmpty ? nil : nickname
        ) else { return }

        guard let selected, let host = selected.host, let port = selected.port,
              let url = URL(string: "http://\(host):\(port)") else {
            credentialNote = "账户所有权已建立；手动配对未获得局域网控制地址，因此没有保存设备控制凭据。"
            return
        }
        do {
            _ = try await EdgeGatewayClient(baseURL: url).pair(code: code, clientName: "Kwils iOS")
        } catch {
            credentialNote = "账户所有权已建立，但设备控制凭据未保存：\((error as? LocalizedError)?.errorDescription ?? "设备端不可达")"
        }
        _ = binding
    }
}

private struct ProfileDeviceDetailView: View {
    let model: ProfilePhase3ViewModel
    let bindingID: UUID
    @State private var nickname = ""
    @State private var showUnbind = false

    private var binding: DeviceBinding? { model.deviceBindings.first { $0.id == bindingID } }

    var body: some View {
        ScrollView(showsIndicators: false) {
            if let binding {
                VStack(alignment: .leading, spacing: 14) {
                    ReferenceCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(binding.displayName).font(.system(size: 22, weight: .bold))
                            detail("Device name", binding.device.name)
                            detail("Model", binding.device.model ?? "未上报")
                            detail("Firmware", binding.device.firmware ?? "未上报")
                            detail("Last seen", binding.lastSeenAt?.formatted(date: .abbreviated, time: .shortened) ?? "未上报")
                            detail("Battery", binding.device.battery.map { "\($0)%" } ?? "未上报")
                            detail("Temperature", binding.device.temperature.map { String(format: "%.1f°C", $0) } ?? "未上报")
                            detail("Storage", binding.device.storagePercent.map { "\($0)% 已用" } ?? "未上报")
                            detail("Connection", binding.status.rawValue)
                            detail("Protocol", binding.device.protocolVersion ?? "未上报")
                            detail("Network", binding.device.network ?? "未上报")
                            detail("Health", binding.device.health ?? "未上报")
                            detail("Capabilities", binding.device.capabilities.isEmpty ? "未上报" : binding.device.capabilities.joined(separator: ", "))
                        }
                        .padding(15)
                    }
                    ReferenceCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("设备管理").font(.system(size: 17, weight: .bold))
                            TextField("设备昵称", text: $nickname).textFieldStyle(.roundedBorder)
                            Button("保存昵称") { Task { await model.rename(binding, nickname: nickname) } }
                                .disabled(model.activeOperation != nil || nickname.trimmingCharacters(in: .whitespaces).isEmpty)
                            Button("运行诊断") { Task { await model.runDiagnostics(binding) } }
                                .disabled(model.activeOperation != nil || !binding.supportsDiagnostics)
                            Text(binding.supportsDiagnostics ? "诊断基于设备最近一次真实上报，不会伪造设备端检查结果。" : "设备未声明 diagnostics capability。")
                                .font(.system(size: 11)).foregroundStyle(ReferenceDesign.secondary)
                            if let report = model.diagnosticReports[binding.id] {
                                Text(report.issueCount == 0 ? "状态正常" : "存在 \(report.issueCount) 个问题")
                                    .font(.system(size: 13, weight: .bold))
                                ForEach(report.checks) { check in
                                    detail(check.name, "\(check.status.rawValue) · \(check.detail)")
                                }
                            }
                            Text(binding.supportsFirmwareUpdate ? "设备声明了固件升级能力，但 OTA 后台尚未接入。" : "Firmware Update 当前仅保留 capability contract。")
                                .font(.system(size: 11)).foregroundStyle(ReferenceDesign.secondary)
                            Button("解除绑定", role: .destructive) { showUnbind = true }
                                .disabled(model.activeOperation != nil)
                            if let status = model.successMessage { Text(status).foregroundStyle(ReferenceDesign.limeDark) }
                            if let error = model.errorMessage { Text(error).foregroundStyle(Color.red) }
                        }
                        .padding(15)
                    }
                }
                .padding(16)
                .onAppear { nickname = binding.nickname }
            } else {
                EmptyStateCard(icon: "video.slash", title: "设备绑定不可用", message: "绑定可能已撤销或账号状态已变化。", action: nil, actionTitle: "")
                    .padding(16)
            }
        }
        .background(Color.white)
        .navigationTitle("设备详情")
        .navigationBarTitleDisplayMode(.inline)
        .alert("解除设备绑定？", isPresented: $showUnbind) {
            Button("取消", role: .cancel) {}
            Button("解除绑定", role: .destructive) {
                if let binding { Task { await model.revoke(binding) } }
            }
        } message: {
            Text("账户 DeviceBinding 将被撤销，本机 Keychain 中对应的设备控制凭据也会删除。")
        }
    }

    private func detail(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(ReferenceDesign.secondary)
            Spacer()
            Text(value).font(.system(size: 12, weight: .medium)).multilineTextAlignment(.trailing)
        }
    }
}

private struct ProfileSportsCenterView: View {
    let model: ProfilePhase3ViewModel
    let careerSnapshot: ProfileCareerSnapshot
    let isCareerLoading: Bool
    let isAuthenticated: Bool
    let onReloadCareer: () -> Void

    var body: some View {
        ScrollView(showsIndicators: false) {
            ProfileCareerDashboardSection(
                careerSnapshot: careerSnapshot,
                selectedRange: model.selectedRange,
                remoteSummary: model.sportsSummary,
                sportProfile: model.sportProfile,
                isAuthenticated: isAuthenticated,
                isLoading: isCareerLoading,
                errorMessage: model.errorMessage,
                onSelectRange: { range in
                    model.selectedRange = range
                    if isAuthenticated {
                        Task { await model.refreshSports(range: range) }
                    }
                },
                onRetry: onReloadCareer
            )
            .padding(16)
        }
        .accessibilityIdentifier("kwils.profile.sports.page")
        .background(Brand.background)
        .navigationTitle("羽毛球生涯")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ProfilePrivacyDataView: View {
    @Environment(AppStore.self) private var store
    let model: ProfilePhase3ViewModel
    @State private var draft = PrivacyPreferences.safeDefault
    @State private var showDeleteConfirmation = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                if !store.isAuthenticated {
                    EmptyStateCard(icon: "lock", title: "登录后管理隐私", message: "游客模式采用最保守默认值：录像私有、AI 分析关闭。", action: nil, actionTitle: "")
                } else {
                    ReferenceCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Privacy Preferences").font(.system(size: 18, weight: .bold))
                            Picker("默认录像可见性", selection: $draft.defaultRecordingVisibility) {
                                ForEach(MediaVisibility.allCases, id: \.self) { Text($0.title).tag($0) }
                            }
                            Toggle("自动上传云端", isOn: $draft.autoCloudUpload)
                            Toggle("允许未来录像进入 AI 分析", isOn: $draft.allowAnalysis)
                            Toggle("允许 Community 再利用", isOn: $draft.allowCommunityReuse)
                            Toggle("位置共享", isOn: $draft.locationSharing)
                            Toggle("产品分析数据同意", isOn: $draft.analyticsConsent)
                            Text("上传云端不会改变可见性。关闭 AI 只影响未来 Session；已有分析不会被偷偷删除。")
                                .font(.system(size: 11)).foregroundStyle(ReferenceDesign.secondary)
                            Button("保存隐私偏好") {
                                Task {
                                    _ = await model.savePrivacy(draft)
                                    draft = model.privacyPreferences
                                }
                            }
                                .disabled(model.activeOperation != nil)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(ReferenceDesign.ink)
                                .frame(maxWidth: .infinity).frame(height: 44)
                                .background(ReferenceDesign.lime, in: RoundedRectangle(cornerRadius: 13))
                        }
                        .padding(15)
                    }

                    ReferenceCard {
                        VStack(alignment: .leading, spacing: 11) {
                            Text("Data Lifecycle").font(.system(size: 18, weight: .bold))
                            Text("删除录像会先检查 Post、缩略图、分析与派生精彩依赖；删除 Post 本身不会删除原录像。")
                                .font(.system(size: 12)).foregroundStyle(ReferenceDesign.secondary)
                            Button("申请数据导出") { Task { await model.requestDataExport() } }
                                .disabled(model.activeOperation != nil)
                            if let job = model.exportJob {
                                Text(job.state == .notImplemented ? (job.message ?? "服务器尚未实现导出文件生成。") : "导出状态：\(job.state.rawValue)")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(job.state == .ready ? ReferenceDesign.limeDark : ReferenceDesign.secondary)
                            }
                            Button("删除账号", role: .destructive) { showDeleteConfirmation = true }
                                .disabled(model.activeOperation != nil)
                        }
                        .padding(15)
                    }
                }
                if let error = model.errorMessage {
                    Text(error).font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.red)
                }
                if let status = model.successMessage {
                    Text(status).font(.system(size: 11, weight: .semibold)).foregroundStyle(ReferenceDesign.limeDark)
                }
                if model.activeOperation != nil { ProgressView("正在处理…") }
            }
            .padding(16)
        }
        .accessibilityIdentifier("kwils.profile.privacy.page")
        .background(Color.white)
        .navigationTitle("隐私与数据")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await model.load(authenticated: store.isAuthenticated)
            draft = model.privacyPreferences
        }
        .alert("永久删除 Kwils 账号？", isPresented: $showDeleteConfirmation) {
            Button("取消", role: .cancel) {}
            Button("确认删除", role: .destructive) {
                Task {
                    await model.deleteAccount()
                    if model.accountDeletionJob?.state == .completed { await store.logout() }
                }
            }
        } message: {
            Text("后台会先进入 pending deletion，清理媒体与派生数据，最后删除认证账号。这不是退出登录。")
        }
    }
}
