import SwiftUI
#if DEBUG
import os
#endif

enum AppTab: Hashable {
    case today      // 今日
    case community  // 社区
    case record     // 录像 (center)
    case arena      // Arena / 球场
    case profile    // 我的
    case replay     // 内部录像库入口，不占底栏
}

// MARK: - Creator 组合根

/// 社区通过环境拿到的「打开 Creator Studio」入口。默认实现直接回调 `.cancelled`，
/// 保证脱离 AppShell（如 Preview）时社区流程也能收到恰好一次结果。
private struct OpenCommunityCreatorKey: EnvironmentKey {
    static let defaultValue: OpenCommunityCreator = { _, completion in completion(.cancelled) }
}

extension EnvironmentValues {
    var openCommunityCreator: OpenCommunityCreator {
        get { self[OpenCommunityCreatorKey.self] }
        set { self[OpenCommunityCreatorKey.self] = newValue }
    }
}

/// 组合根持有的一次 Creator Studio 弹出。`completion` 只会被调用一次。
private final class CreatorPresentation: Identifiable {
    let id = UUID()
    let request: CommunityCreatorRequest
    let entry: CreatorStudioEntry
    private var completion: ((CommunityCreatorResult) -> Void)?

    init(request: CommunityCreatorRequest, entry: CreatorStudioEntry, completion: @escaping (CommunityCreatorResult) -> Void) {
        self.request = request
        self.entry = entry
        self.completion = completion
    }

    func finish(_ result: CommunityCreatorResult) {
        guard let completion else { return }
        self.completion = nil
        completion(result)
    }
}

struct AppShell: View {
    @Environment(AppStore.self) private var store
    @Environment(MediaStore.self) private var media
    @State private var selectedTab: AppTab = {
        #if DEBUG
        // Local UI preview convenience only (env var is never set in release builds).
        switch ProcessInfo.processInfo.environment["KWILS_TAB"] {
        case "arena": return .arena
        case "community": return .community
        case "replay": return .replay
        case "record": return .record
        case "profile": return .profile
        default: return .today
        }
        #else
        return .today
        #endif
    }()
    @State private var showSplash = true
    @State private var requestedMediaRoute: MediaRoute?
    @State private var showNotifications = false
    @State private var arenaCaptureFlow = ArenaCaptureFlowModel()
    @State private var arenaCaptureContext: CaptureContext?
    @State private var arenaCaptureAccessToken: CaptureAccessToken?
    @State private var todayActiveCapture: TodayActiveCapture?
    @State private var featureFlags = FeatureFlagConfiguration.releaseDefault
    @State private var requestedPostID: UUID?
    @State private var requestedArenaRoute: AppRoute?
    @State private var creatorPresentation: CreatorPresentation?

    var body: some View {
        ZStack {
            Brand.background.ignoresSafeArea()
            tabContent
                .environment(\.openCommunityCreator, openCommunityCreator)
                .allowsHitTesting(!showSplash)
                .accessibilityHidden(showSplash)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 0) {
                        if shouldShowAIActivity, let summary = media.aiActivitySummary {
                            AIActivityBanner(summary: summary, openTaskCenter: openAIJobs)
                        }
                        ReferenceTabBar(selected: selectedTab, onSelect: select)
                    }
                }
            if showSplash {
                SplashView()
                    .accessibilityIdentifier("kwils.splash")
                    .transition(.opacity)
                    .zIndex(10)
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.7) {
                            withAnimation(.easeOut(duration: 0.5)) { showSplash = false }
                        }
                    }
            }
        }
        .overlay(alignment: .top) {
            if let notice = store.notice {
                NoticeBanner(text: notice) { store.notice = nil }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: store.notice)
        .task(id: store.notice) {
            // 通知横幅之前没有自动消退,只能靠用户手动点右上角「x」,
            // 会一直遮挡内容。这里给每条新通知一个独立的 1.5 秒自动关闭计时;
            // .task(id:) 在 notice 变化(含新通知覆盖旧通知、或手动关闭为 nil)
            // 时会自动取消上一个计时,不会误关新通知或产生重复计时。
            guard store.notice != nil else { return }
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            store.notice = nil
        }
        .sheet(item: Bindable(store).authenticationPrompt) { prompt in
            AuthenticationView(message: prompt.message)
        }
        .sheet(item: $creatorPresentation) { presentation in
            CreatorStudioView(entry: presentation.entry) { result in
                presentation.finish(result)
            }
            .environment(\.openCommunityCreator, openCommunityCreator)
            // 下滑关闭等未经按钮的退出路径统一补一个 .cancelled；已回调过的不会重复。
            .onDisappear { presentation.finish(.cancelled) }
        }
        .sheet(isPresented: $showNotifications) {
            KwilsNotificationsView(
                close: { showNotifications = false },
                openDestination: openNotificationDestination
            )
        }
        .task {
            media.updateUploadAuthorization(store.isAuthenticated)
            async let flags = RemoteFeatureFlagService.shared.current()
            await store.bootstrap()
            featureFlags = await flags
            media.updateUploadAuthorization(store.isAuthenticated)
            store.applyMediaPipelineStates(media.recordingPipelineStates)
        }
        .onAppear {
            AppLaunchSignpostTracker.shared.finish()
        }
        .onOpenURL { url in
            guard let route = AppRoute(url: url) else {
                store.notice = "无法识别这个 Kwils 链接。"
                return
            }
            open(route)
        }
        .onChange(of: store.isAuthenticated) { _, authenticated in
            media.updateUploadAuthorization(authenticated)
        }
        .onChange(of: media.recordingPipelineStates) { _, states in
            store.applyMediaPipelineStates(states)
        }
        .tint(Brand.primary)
    }

    @ViewBuilder
    private var tabContent: some View {
        switch selectedTab {
        case .today:
            NavigationStack {
                ReferenceHomeView(
                    openRecord: { context in open(.record(context: context)) },
                    openArena: { select(.arena) },
                    openUpcomingCapture: { context in open(.record(context: context)) },
                    openProfile: { select(.profile) },
                    openLibrary: { select(.replay) },
                    openRecording: openRecording,
                    openNotifications: { showNotifications = true },
                    unreadNotifications: media.unreadNotificationCount,
                    featureFlags: featureFlags,
                    activeCapture: todayActiveCapture,
                    upcomingBooking: todayUpcomingBooking
                )
            }
            .accessibilityIdentifier("kwils.surface.home")
            .onAppear { smokeMark("today") }
        case .community:
            ReferenceScaledSurface(scale: 1) {
                NavigationStack {
                    ReferenceCommunityView(
                        openNotifications: { showNotifications = true },
                        requestedPostID: $requestedPostID
                    )
                }
            }
            .accessibilityIdentifier("kwils.surface.community")
            .onAppear { smokeMark("community") }
        case .replay:
            MediaWorkbenchView(
                openRecord: { select(.record) },
                requestedRoute: $requestedMediaRoute
            )
                .accessibilityIdentifier("kwils.surface.replay")
                .onAppear { smokeMark("replay") }
        case .record:
            ReferenceScaledSurface {
                ReferenceCaptureView(
                    onExit: closeRecord,
                    openReplay: openCapturedRecording,
                    openLibrary: { select(.replay) },
                    openAIJobs: openAIJobs,
                    featureFlags: featureFlags,
                    captureContext: arenaCaptureContext,
                    captureAccessToken: arenaCaptureAccessToken,
                    validateCaptureAccess: { context, token in
                        try await arenaCaptureFlow.validateForRecord(context: context, token: token)
                    },
                    onSessionStarted: { sessionId, context in
                        todayActiveCapture = TodayActiveCapture(sessionId: sessionId, startedAt: Date())
                        Task { await arenaCaptureFlow.markCaptureStarted(sessionId: sessionId, context: context) }
                    },
                    onSessionSaved: { session in
                        todayActiveCapture = nil
                        Task { await arenaCaptureFlow.completeCapture(session) }
                    }
                )
            }
            .onAppear { smokeMark("record") }
        case .arena:
            ReferenceScaledSurface {
                NavigationStack {
                    ReferenceArenaView(
                        captureFlow: arenaCaptureFlow,
                        openRoute: openArenaRoute,
                        requestedRoute: $requestedArenaRoute
                    )
                }
            }
                .accessibilityIdentifier("kwils.surface.arena")
                .onAppear { smokeMark("arena") }
        case .profile:
            ReferenceScaledSurface {
                NavigationStack {
                    ReferenceProfileView(
                        openRecord: { select(.record) },
                        openCommunity: { select(.community) },
                        openLibrary: { select(.replay) },
                        openNotifications: { showNotifications = true }
                    )
                }
            }
            .accessibilityIdentifier("kwils.surface.profile")
            .onAppear { smokeMark("profile", store.isAuthenticated ? "authenticated" : "unauthenticated") }
        }
    }

    #if DEBUG
    private static let smokeLogger = Logger(subsystem: "com.kwils.app", category: "LocalSmoke")
    #endif

    /// 本地产品面 smoke 专用标记(仅 DEBUG + 显式 KWILS_SMOKE=1 时打印,永不出现在
    /// Release 构建或普通开发日志里)。走统一日志(与代码库既有的 Logger 用法一致,
    /// 比裸 print() 更可靠地被 `simctl spawn log stream` 捕获)。
    /// ios/KwilsApp/scripts/local-smoke.sh 用 log stream 捕获后 grep 这行,
    /// 确定性验证某个产品面真的挂载渲染了,而不只是进程没崩溃。
    private func smokeMark(_ surface: String, _ detail: String = "") {
        #if DEBUG
        guard ProcessInfo.processInfo.environment["KWILS_SMOKE"] == "1" else { return }
        Self.smokeLogger.notice("KWILS_SMOKE_SURFACE=\(surface, privacy: .public) detail=\(detail, privacy: .public)")
        #endif
    }

    private func select(_ tab: AppTab) {
        if tab == .record {
            arenaCaptureContext = nil
            arenaCaptureAccessToken = nil
            withAnimation(.snappy(duration: 0.18)) { selectedTab = .record }
            return
        }
        withAnimation(.snappy(duration: 0.24)) { selectedTab = tab }
    }

    private func openArenaRoute(_ route: AppRoute) {
        switch route.destination {
        case .record:
            guard let context = route.captureContext else { return }
            arenaCaptureContext = context
            arenaCaptureAccessToken = arenaCaptureFlow.pendingAccessToken
            withAnimation(.snappy(duration: 0.18)) { selectedTab = .record }
        case .session, .sessionDetail:
            guard let id = route.resourceId else { return }
            requestedMediaRoute = .asset(id)
            withAnimation(.snappy(duration: 0.24)) { selectedTab = .replay }
        default:
            open(route)
        }
    }

    private func open(_ route: AppRoute) {
        switch route.destination {
        case .today:
            select(.today)
        case .community:
            select(.community)
        case .record:
            guard let context = route.captureContext else { return }
            if context.source == .arena, context.bookingId != nil {
                // 带 Arena 预约的入口（如 Today 预约卡）必须由 Arena 签发短期访问凭证并生成
                // 带 captureAccessReference 的 context；直接打开 Record 会在校验时必然失败。
                openArenaBookingCapture()
                return
            }
            openContextualRecord(context)
        case .arena:
            select(.arena)
        case .profile:
            select(.profile)
        case .replay:
            select(.replay)
        case .post:
            requestedPostID = route.resourceId
            select(.community)
        case .venue, .match:
            requestedArenaRoute = route
            select(.arena)
        case .session, .sessionDetail:
            guard let id = route.resourceId else { return }
            requestedMediaRoute = .asset(id)
            select(.replay)
        }
    }

    /// 走 Arena 的正式交接路径；拿不到可用凭证时回到 Arena 说明原因，不静默降级为手机录像。
    private func openArenaBookingCapture() {
        Task {
            if let route = await arenaCaptureFlow.prepareVenueCaptureRoute() {
                openArenaRoute(route)
            } else {
                store.notice = arenaCaptureFlow.lastError?.errorDescription
                    ?? "场馆录像暂不可用，请在 Arena 完成 Check In 后再开始。"
                select(.arena)
            }
        }
    }

    /// Creator 契约的组合根实现：把社区的请求还原成 Creator Studio 的入口并负责弹出。
    private func openCommunityCreator(
        _ request: CommunityCreatorRequest,
        completion: @escaping (CommunityCreatorResult) -> Void
    ) {
        guard creatorPresentation == nil else {
            // 已有一个 Creator 在前台：拒绝第二个请求，避免叠加弹出。
            completion(.cancelled)
            return
        }
        guard let asset = media.asset(request.sourceAssetID) else {
            store.notice = "找不到这段素材，无法打开 Creator Studio。"
            completion(.cancelled)
            return
        }
        let entry: CreatorStudioEntry
        if let highlightID = request.sourceHighlightID,
           let highlight = asset.highlights.first(where: { $0.id == highlightID }) {
            entry = .highlight(
                asset: asset,
                id: highlight.id,
                title: highlight.title,
                start: highlight.start,
                end: highlight.start + highlight.duration
            )
        } else {
            entry = .mediaAsset(asset)
        }
        creatorPresentation = CreatorPresentation(request: request, entry: entry, completion: completion)
    }

    private func openContextualRecord(_ context: CaptureContext) {
        arenaCaptureContext = context
        arenaCaptureAccessToken = nil
        withAnimation(.snappy(duration: 0.18)) { selectedTab = .record }
    }

    private var todayUpcomingBooking: TodayUpcomingBooking? {
        guard let booking = arenaCaptureFlow.currentBooking else { return nil }
        let context = CaptureContext(
            sessionIntent: booking.matchId == nil ? .venueSession : .match,
            sportType: .badminton,
            venueId: booking.venueId,
            courtId: booking.courtId,
            matchId: booking.matchId,
            bookingId: booking.id,
            captureReservationId: arenaCaptureFlow.currentReservation?.id,
            requestedCameraMode: booking.matchId == nil ? .record : .match,
            source: .arena
        )
        return TodayUpcomingBooking(
            id: booking.id,
            startsAt: booking.startAt,
            venueName: "Arena 场馆",
            context: context
        )
    }

    private func closeRecord() {
        let returnsToArena = arenaCaptureContext?.source == .arena
        todayActiveCapture = nil
        arenaCaptureContext = nil
        arenaCaptureAccessToken = nil
        select(returnsToArena ? .arena : .today)
    }

    private var shouldShowAIActivity: Bool {
        if selectedTab == .replay { return true }
        #if DEBUG
        return selectedTab == .today && ProcessInfo.processInfo.environment["KWILS_PREVIEW"] == "1"
        #else
        return false
        #endif
    }

    private func openAIJobs() {
        requestedMediaRoute = .aiJobs
        withAnimation(.snappy(duration: 0.24)) { selectedTab = .replay }
    }

    private func openCapturedRecording(_ id: Recording.ID) {
        requestedMediaRoute = .asset(id)
        withAnimation(.snappy(duration: 0.24)) { selectedTab = .replay }
    }

    private func openRecording(_ id: Recording.ID) {
        if let recording = store.recording(id: id) {
            _ = media.ingest(recording: recording)
        }
        guard media.asset(id) != nil else { return }
        requestedMediaRoute = .asset(id)
        withAnimation(.snappy(duration: 0.24)) { selectedTab = .replay }
    }

    private func openNotificationDestination(_ destination: MediaNotification.Destination) {
        showNotifications = false
        let route: MediaRoute
        switch destination {
        case .aiJobs:
            route = .aiJobs
        case .sync:
            route = .sync
        case .asset(let id):
            route = .asset(id)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            requestedMediaRoute = route
            withAnimation(.snappy(duration: 0.24)) { selectedTab = .replay }
        }
    }
}

// MARK: - Reference tab bar

private struct ReferenceTabBar: View {
    let selected: AppTab
    let onSelect: (AppTab) -> Void

    var body: some View {
        HStack(spacing: 0) {
            tab(.today, icon: "house.fill", title: "今日")
            tab(.community, icon: "person.2.fill", title: "社区")
            tab(.record, icon: "video.fill", title: "录像")
            tab(.arena, icon: "sportscourt.fill", title: "Arena")
            tab(.profile, icon: "person.fill", title: "我的")
        }
        .frame(height: 62)
        .padding(.horizontal, 8)
        .background(Color.white)
        .overlay(alignment: .top) { Rectangle().fill(ReferenceDesign.line).frame(height: 0.5) }
        .shadow(color: Color.black.opacity(0.05), radius: 10, y: -2)
    }

    private func tab(_ t: AppTab, icon: String, title: String) -> some View {
        let active = selected == t
        return Button { onSelect(t) } label: {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .bold))
                    .symbolVariant(active ? .fill : .none)
                    .frame(width: 30, height: 27)
                    .background(active ? ReferenceDesign.lime.opacity(0.2) : .clear, in: Circle())
                Text(title).font(.system(size: 10, weight: active ? .bold : .medium))
            }
            .foregroundStyle(active ? ReferenceDesign.ink : ReferenceDesign.tertiary)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .scaleEffect(active ? 1.04 : 1)
            .animation(.spring(response: 0.32, dampingFraction: 0.6), value: active)
        }
        .buttonStyle(.plain)
    }
}

/// Apple-style dynamic liquid glass (iOS 26 Liquid Glass; frosted-material fallback).
private struct LiquidGlassCapsule: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: Capsule(style: .continuous))
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule(style: .continuous))
                .overlay {
                    Capsule(style: .continuous).stroke(
                        LinearGradient(colors: [.white.opacity(0.75), .white.opacity(0.15)],
                                       startPoint: .top, endPoint: .bottom), lineWidth: 0.8)
                }
        }
    }
}

// MARK: - Splash 启动页

private struct SplashView: View {
    @State private var appear = false
    @State private var pulse = false

    var body: some View {
        ZStack {
            Color.white.ignoresSafeArea()

            VStack(spacing: 22) {
                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(ReferenceDesign.ink)
                        .frame(width: 86, height: 86)
                    Image(systemName: "video.fill")
                        .font(.system(size: 34, weight: .black))
                        .foregroundStyle(ReferenceDesign.lime)
                    Circle()
                        .stroke(ReferenceDesign.lime.opacity(pulse ? 0.12 : 0.55), lineWidth: 2)
                        .frame(width: pulse ? 126 : 92, height: pulse ? 126 : 92)
                }
                .scaleEffect(appear ? 1 : 0.82)
                .opacity(appear ? 1 : 0)

                ReferenceWordmark()
                    .scaleEffect(1.28)
                    .opacity(appear ? 1 : 0)
                    .offset(y: appear ? 0 : 8)

                VStack(spacing: 10) {
                    Text("记录每一场精彩")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(ReferenceDesign.ink)
                    Capsule()
                        .fill(ReferenceDesign.line)
                        .frame(width: 116, height: 3)
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(ReferenceDesign.lime)
                                .frame(width: appear ? 116 : 18, height: 3)
                        }
                }
                .opacity(appear ? 1 : 0)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.78)) { appear = true }
            withAnimation(.easeOut(duration: 1.15).repeatForever(autoreverses: false)) { pulse = true }
        }
    }
}
