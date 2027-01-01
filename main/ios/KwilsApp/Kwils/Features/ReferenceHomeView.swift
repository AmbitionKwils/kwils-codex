import AVFoundation
import SwiftUI
import UIKit

struct ReferenceHomeView: View {
    @Environment(AppStore.self) private var store
    @Environment(MediaStore.self) private var media
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let openRecord: (CaptureContext) -> Void
    let openArena: () -> Void
    /// 预约卡「准备设备」：带着预约的 CaptureContext 交给组合根，
    /// 由 AppShell.open(.record) 走 Arena 签发凭证的正式路径。
    var openUpcomingCapture: ((CaptureContext) -> Void)? = nil
    let openProfile: () -> Void
    let openLibrary: () -> Void
    let openRecording: (Recording.ID) -> Void
    let openNotifications: () -> Void
    let unreadNotifications: Int
    var featureFlags: FeatureFlagConfiguration = .releaseDefault
    var activeCapture: TodayActiveCapture? = nil
    var upcomingBooking: TodayUpcomingBooking? = nil

    @StateObject private var discovery = CaptureSourceDiscovery()
    @State private var readinessProbeFinished = false
    @State private var batteryLevel: Float = -1
    @State private var cachedSnapshot = TodaySnapshotCache().load()
    @State private var showActivityCenter = false
    @State private var showDeviceDetail = false
    @State private var showRecordingHelp = false
    private let todayService = TodayService()
    private let snapshotCache = TodaySnapshotCache()

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                hero
                cacheStatus
                TodayTrainingSummaryCard(
                    openProfile: openProfile,
                    openRecord: { openRecord(Self.defaultCaptureContext) }
                )
                processingSummarySection
                timelineSection
                recentRecordingSection
                quickActionsSection
                todayStatsSection
                deviceSummarySection
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
            .animation(
                KwilsMotion.resolve(KwilsMotion.springLayout, reduceMotion: reduceMotion),
                value: snapshot.primaryAction.kind
            )
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            header
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .kwilsLiquidGlass(cornerRadius: Radius.lg, style: .navigationBar)
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 6)
        }
        .background(Brand.background)
        .navigationBarHidden(true)
        .sheet(isPresented: $showActivityCenter) {
            NavigationStack { ActivityCenterView(jobs: snapshot.processingJobs) }
        }
        .sheet(isPresented: $showRecordingHelp) {
            NavigationStack { RecordingHelpView() }
        }
        .sheet(isPresented: $showDeviceDetail) {
            NavigationStack {
                TodayDeviceDetailView(devices: snapshot.deviceSummary, health: snapshot.deviceHealth)
            }
        }
        .task {
            media.bridgeRecordings(store.recordings)
            await store.ensureRealCovers()
            refreshBatteryLevel()
            startReadinessProbeIfNeeded()
        }
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            refreshBatteryLevel()
            startReadinessProbeIfNeeded()
        }
        .onDisappear {
            discovery.stop()
            UIDevice.current.isBatteryMonitoringEnabled = false
            readinessProbeFinished = false
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            refreshBatteryLevel()
            discovery.restart()
        }
        .onChange(of: store.recordings) { _, recordings in
            media.bridgeRecordings(recordings)
        }
        .task(id: liveSnapshot.cacheFingerprint) {
            guard readinessProbeFinished else { return }
            snapshotCache.save(liveSnapshot)
            cachedSnapshot = liveSnapshot
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ReferenceWordmark()
            Spacer(minLength: 12)
            statusCapsule(
                text: readiness.headerLabel,
                tone: readiness.tone,
                icon: readiness.headerIcon
            )
            ReferenceIconButton(icon: "bell", badge: unreadNotifications > 0, action: openNotifications)
                .accessibilityIdentifier("kwils.notifications.open")
                .accessibilityValue(unreadNotifications > 0 ? "\(unreadNotifications) 条未读" : "没有未读通知")
            Button(action: openProfile) {
                ReferenceProfileAvatar(size: 42)
                    .accessibilityHidden(true)
            }
            .buttonStyle(.plain)
            .frame(width: 52, height: 52)
            .contentShape(Circle())
            .accessibilityLabel("打开我的页面")
            .accessibilityIdentifier("kwils.home.profile")
        }
    }

    private var hero: some View {
        Group {
            if snapshot.primaryAction.kind == .reviewLatestSession,
               let session = snapshot.lastSession {
                recentSessionHero(session)
            } else {
                Button(action: performPrimaryAction) {
                    heroCardChrome {
                        heroHeaderBlock
                        standardHeroActions
                    }
                }
                .buttonStyle(KwilsPressButtonStyle(pressedScale: 0.985))
                .accessibilityIdentifier("kwils.home.capture")
                .accessibilityHint(snapshot.primaryAction.detail)
            }
        }
    }

    private func recentSessionHero(_ session: TodayLastSession) -> some View {
        heroCardChrome {
            VStack(alignment: .leading, spacing: 8) {
                Text(snapshot.primaryAction.heroState.eyebrow)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(ReferenceDesign.onMedia.opacity(0.64))

                Text(snapshot.primaryAction.title)
                    .font(.largeTitle.weight(.black))
                    .foregroundStyle(ReferenceDesign.onMedia)

                if let courtName = currentCourtName {
                    Label(courtName, systemImage: "mappin.and.ellipse")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(ReferenceDesign.lime)
                        .lineLimit(1)
                }

                heroRecentSessionChips(session)

                Text(session.analysisStatusText)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(ReferenceDesign.onMedia.opacity(0.82))
                    .fixedSize(horizontal: false, vertical: true)
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    recentSessionReplayButton(session)
                    recentSessionRecordButton
                }
                VStack(alignment: .leading, spacing: 10) {
                    recentSessionReplayButton(session)
                    recentSessionRecordButton
                }
            }

            Text(snapshot.primaryMessage)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(ReferenceDesign.onMedia.opacity(0.7))
                .multilineTextAlignment(.leading)
        }
    }

    private func heroRecentSessionChips(_ session: TodayLastSession) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                if let scoreline = session.displayScoreline {
                    heroMetricChip(systemImage: "sportscourt", text: "比分 \(scoreline)")
                }
                heroMetricChip(systemImage: "timer", text: session.durationText)
                heroMetricChip(systemImage: "sparkles", text: session.highlightText)
            }
            VStack(alignment: .leading, spacing: 6) {
                if let scoreline = session.displayScoreline {
                    heroMetricChip(systemImage: "sportscourt", text: "比分 \(scoreline)")
                }
                HStack(spacing: 8) {
                    heroMetricChip(systemImage: "timer", text: session.durationText)
                    heroMetricChip(systemImage: "sparkles", text: session.highlightText)
                }
            }
        }
    }

    private func heroMetricChip(systemImage: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
            Text(text)
                .lineLimit(1)
        }
        .font(.caption.weight(.bold))
        .foregroundStyle(ReferenceDesign.onMedia)
        .padding(.horizontal, 10)
        .frame(minHeight: 28)
        .background(ReferenceDesign.onMedia.opacity(0.14), in: Capsule())
    }

    private func recentSessionReplayButton(_ session: TodayLastSession) -> some View {
        Button { openRecording(session.id) } label: {
            HStack(spacing: 8) {
                Image(systemName: "play.circle.fill")
                Text(snapshot.primaryAction.buttonTitle)
                    .lineLimit(1)
            }
            .font(.callout.weight(.bold))
            .foregroundStyle(ReferenceDesign.onAccent)
            .padding(.horizontal, 18)
            .frame(minHeight: 48)
            .background(ReferenceDesign.lime, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(KwilsPressButtonStyle())
        .accessibilityIdentifier("kwils.home.review-latest")
        .accessibilityHint(snapshot.primaryAction.detail)
    }

    private var recentSessionRecordButton: some View {
        Button { openRecord(Self.defaultCaptureContext) } label: {
            HStack(spacing: 8) {
                Image(systemName: "video.circle.fill")
                Text("开始录制")
                    .lineLimit(1)
            }
            .font(.callout.weight(.bold))
            .foregroundStyle(ReferenceDesign.onMedia)
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .kwilsLiquidGlass(cornerRadius: 14, style: .darkMediaOverlay, interactive: true)
        }
        .buttonStyle(KwilsPressButtonStyle())
        .accessibilityIdentifier("kwils.home.capture")
        .accessibilityHint(snapshot.primaryMessage)
    }

    private func heroCardChrome<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                statusCapsule(
                    text: snapshot.primaryAction.badge,
                    tone: snapshot.primaryAction.heroState.tone,
                    icon: readiness.headerIcon,
                    dark: true
                )
                Spacer()
                Text(snapshot.primaryAction.heroState.supportingBadge)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(ReferenceDesign.onMedia.opacity(0.84))
                    .padding(.horizontal, 10)
                    .frame(minHeight: 28)
                    .kwilsLiquidGlassCapsule(style: .darkMediaOverlay)
            }

            Spacer(minLength: 0)

            content()
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 294, alignment: .topLeading)
        .background {
            ZStack {
                Image(snapshot.lastSession == nil ? "FlowEmptyCourt" : "home_camera_product")
                    .resizable()
                    .scaledToFill()

                LinearGradient(
                    colors: [.black.opacity(0.82), .black.opacity(0.32), .black.opacity(0.7)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            .clipped()
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var heroHeaderBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(snapshot.primaryAction.heroState.eyebrow)
                .font(.caption.weight(.bold))
                .foregroundStyle(ReferenceDesign.onMedia.opacity(0.64))

            Text(snapshot.primaryAction.title)
                .font(.largeTitle.weight(.black))
                .foregroundStyle(ReferenceDesign.onMedia)

            if let courtName = currentCourtName {
                Label(courtName, systemImage: "mappin.and.ellipse")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(ReferenceDesign.lime)
                    .lineLimit(1)
            }

            if let activeCapture = snapshot.activeCapture {
                TimelineView(.periodic(from: activeCapture.startedAt, by: 1)) { context in
                    Text(Self.elapsedText(from: activeCapture.startedAt, to: context.date))
                        .font(.title3.monospaced().weight(.bold))
                        .foregroundStyle(ReferenceDesign.onMedia)
                }
            } else {
                Text(snapshot.primaryAction.detail)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(ReferenceDesign.onMedia.opacity(0.82))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var standardHeroActions: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "video.circle.fill")
                Text(snapshot.primaryAction.buttonTitle)
            }
            .font(.callout.weight(.bold))
            .foregroundStyle(ReferenceDesign.onAccent)
            .padding(.horizontal, 18)
            .frame(minHeight: 48)
            .background(ReferenceDesign.lime, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            Text(snapshot.primaryMessage)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(ReferenceDesign.onMedia.opacity(0.7))
                .multilineTextAlignment(.leading)
        }
    }

    @ViewBuilder
    private var cacheStatus: some View {
        if let cachedAt = snapshot.cacheTimestamp {
            HStack(spacing: 6) {
                Image(systemName: snapshot.isOffline ? "wifi.slash" : "clock.arrow.circlepath")
                Text(snapshot.isOffline ? "离线 · 展示缓存数据" : "缓存数据")
                Text(cachedAt.formatted(.dateTime.hour().minute()))
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(snapshot.isOffline ? ReferenceDesign.statusWarning : ReferenceDesign.tertiary)
            .accessibilityIdentifier("kwils.today.cache-status")
        }
    }

    @ViewBuilder
    private var processingSummarySection: some View {
        let activeCount = snapshot.processingJobs.filter(\.status.isActive).count
        let failedCount = snapshot.processingJobs.filter { $0.status == .failed }.count
        if activeCount > 0 || failedCount > 0 {
            Button { showActivityCenter = true } label: {
                ReferenceCard {
                    HStack(spacing: 12) {
                        Image(systemName: failedCount > 0 ? "exclamationmark.arrow.triangle.2.circlepath" : "arrow.triangle.2.circlepath")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(failedCount > 0 ? ReferenceDesign.statusCritical : ReferenceDesign.statusInfo)
                            .frame(width: 42, height: 42)
                            .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("后台活动")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(ReferenceDesign.ink)
                            Text(failedCount > 0 ? "\(failedCount) 个任务需要处理" : "\(activeCount) 个任务处理中")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(ReferenceDesign.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(ReferenceDesign.tertiary)
                    }
                    .padding(14)
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("kwils.today.activity")
        }
    }

    @ViewBuilder
    private var timelineSection: some View {
        if !snapshot.timeline.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                RowHeader(title: "今日时间线")
                ReferenceCard {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(snapshot.timeline.enumerated()), id: \.element.id) { index, event in
                            HStack(alignment: .top, spacing: 12) {
                                Text(event.timestamp.formatted(.dateTime.hour().minute()))
                                    .font(.caption2.monospaced().weight(.bold))
                                    .foregroundStyle(ReferenceDesign.secondary)
                                    .frame(minWidth: 42, alignment: .leading)
                                Circle()
                                    .fill(event.kind.tone)
                                    .frame(width: 8, height: 8)
                                    .padding(.top, 4)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(event.title)
                                        .font(.footnote.weight(.bold))
                                        .foregroundStyle(ReferenceDesign.ink)
                                    if let detail = event.detail {
                                        Text(detail)
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(ReferenceDesign.secondary)
                                    }
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 10)
                            if index < snapshot.timeline.count - 1 {
                                Divider().padding(.leading, 62)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                }
            }
            .accessibilityIdentifier("kwils.today.timeline")
        }
    }

    @ViewBuilder
    private var recentRecordingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            RowHeader(title: "最近一场", actionTitle: snapshot.lastSession == nil ? nil : "回放库", action: snapshot.lastSession == nil ? nil : openLibrary)
            if let session = snapshot.lastSession {
                latestRecordingCard(session)
            } else {
                emptyRecordingCard
            }
        }
    }

    private func latestRecordingCard(_ session: TodayLastSession) -> some View {
        return ReferenceCard {
            HStack(alignment: .top, spacing: 14) {
                Button(action: { openRecording(session.id) }) {
                    latestSessionCover(session)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(latestRecordingAccessibilityIdentifier)

                VStack(alignment: .leading, spacing: 8) {
                    Text(session.title)
                        .font(.callout.weight(.bold))
                        .foregroundStyle(ReferenceDesign.ink)
                        .lineLimit(2)

                    Label(session.venue ?? "未记录场地", systemImage: "mappin.and.ellipse")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(ReferenceDesign.secondary)
                        .lineLimit(1)

                    HStack(spacing: 10) {
                        infoChip(systemImage: "calendar", text: recordingTimeText(session.createdAt))
                        infoChip(systemImage: "timer", text: session.durationText)
                    }

                    HStack(spacing: 10) {
                        infoChip(systemImage: "sparkles", text: session.highlightText)
                        if let stateText = session.processingStateText {
                            infoChip(systemImage: session.processingState.isFailure ? "exclamationmark.triangle.fill" : "arrow.triangle.2.circlepath", text: stateText)
                        }
                    }

                    if let poseMetric = session.poseMetrics.first {
                        infoChip(systemImage: "figure.badminton", text: "\(poseMetric.name) \(poseMetric.formattedValue)")
                    }

                    Button(action: { openRecording(session.id) }) {
                        HStack(spacing: 6) {
                            Text("进入回放")
                            Image(systemName: "arrow.right")
                        }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(ReferenceDesign.onAccent)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(ReferenceDesign.lime.opacity(0.95), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
        }
    }

    @ViewBuilder
    private func latestSessionCover(_ session: TodayLastSession) -> some View {
        ZStack {
            if let recording = session.legacyRecording {
                RecordingCover(recording: recording, maxPixel: 480)
            } else {
                SportCover(seed: 11, glyph: "play.rectangle.fill")
            }
        }
        .frame(width: 128, height: 98)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(ReferenceDesign.onMedia.opacity(0.18), lineWidth: 1)
        }
        .overlay(alignment: .center) {
            Circle()
                .fill(ReferenceDesign.onMedia)
                .frame(width: 36, height: 36)
                .overlay {
                    Image(systemName: "play.fill")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Brand.graphite)
                        .offset(x: 1)
                }
        }
    }

    private var emptyRecordingCard: some View {
        ReferenceCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    SportCover(seed: 7, glyph: "video.fill")
                        .frame(width: 100, height: 78)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 6) {
                        Text("还没有最近一场")
                            .font(.callout.weight(.bold))
                            .foregroundStyle(ReferenceDesign.ink)
                        Text("先完成一段真实录像，首页会在这里保留最近一次素材和回放入口。")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(ReferenceDesign.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Button(action: { openRecord(Self.defaultCaptureContext) }) {
                    HStack(spacing: 7) {
                        Image(systemName: "video.circle.fill")
                        Text("开始第一次录制")
                    }
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(ReferenceDesign.onAccent)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .background(ReferenceDesign.lime, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(14)
        }
    }

    private var quickActionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            RowHeader(title: "快捷动作")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                quickAction(
                    icon: "sparkles.rectangle.stack.fill",
                    title: "AI 精彩",
                    detail: snapshot.lastSession == nil ? "先录一场再生成" : "查看高光与 AI 处理",
                    color: ReferenceDesign.limeDark,
                    action: openAIHighlights
                )
                quickAction(
                    icon: "play.rectangle.fill",
                    title: "本地回放",
                    detail: snapshot.lastSession == nil ? "暂无可回放素材" : "进入最近素材与回放库",
                    color: ReferenceDesign.statusSuccess,
                    action: openLibrary
                )
                quickAction(
                    icon: "square.and.arrow.up.fill",
                    title: "快速分享",
                    detail: snapshot.lastSession == nil ? "需要先有一条录像" : "从最近录像进入分享",
                    color: ReferenceDesign.statusInfo,
                    action: quickShare
                )
                quickAction(
                    icon: "questionmark.circle.fill",
                    title: "录制帮助",
                    detail: "权限、机位与中断恢复",
                    color: ReferenceDesign.accentGuide,
                    action: { showRecordingHelp = true }
                )
            }
        }
    }

    private func quickAction(
        icon: String,
        title: String,
        detail: String,
        color: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: icon)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(color)
                    .frame(width: 40, height: 40)
                    .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(ReferenceDesign.ink)

                Text(detail)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(ReferenceDesign.secondary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
            .background(ReferenceDesign.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(ReferenceDesign.line, lineWidth: 1)
            }
            .shadow(color: Brand.graphite.opacity(0.035), radius: 10, y: 4)
        }
        .buttonStyle(KwilsPressButtonStyle())
    }

    private var todayStatsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            RowHeader(title: "今日状态")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                statTile("录像", value: "\(snapshot.todayStats.recordingCount)", numericValue: snapshot.todayStats.recordingCount, suffix: "场")
                statTile("时长", value: snapshot.todayStats.durationText, numericValue: nil, suffix: nil)
                statTile("AI 精彩", value: "\(snapshot.todayStats.highlightCount)", numericValue: snapshot.todayStats.highlightCount, suffix: "个")
                statTile("活跃", value: "\(snapshot.todayStats.activeMinutes)", numericValue: snapshot.todayStats.activeMinutes, suffix: "分钟")
            }
        }
    }

    private func statTile(_ title: String, value: String, numericValue: Int?, suffix: String?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.caption2.weight(.bold))
                .foregroundStyle(ReferenceDesign.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if let numericValue {
                    KwilsRollingNumberText(value: numericValue)
                        .font(.title2.weight(.black))
                        .fontDesign(.rounded)
                        .foregroundStyle(ReferenceDesign.ink)
                } else {
                    Text(value)
                        .font(.title2.weight(.black))
                        .foregroundStyle(ReferenceDesign.ink)
                        .monospacedDigit()
                }
                if let suffix {
                    Text(suffix)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(ReferenceDesign.tertiary)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ReferenceDesign.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(ReferenceDesign.line, lineWidth: 1)
        }
    }

    private var deviceSummarySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            RowHeader(title: "设备摘要")
            Button { showDeviceDetail = true } label: {
                ReferenceCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(snapshot.deviceIssueCount == 0 ? "设备全部就绪" : "\(snapshot.deviceIssueCount) 项异常")
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(ReferenceDesign.ink)
                                Text("点击查看设备详情")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(ReferenceDesign.secondary)
                            }
                            Spacer()
                            statusCapsule(text: readiness.headerLabel, tone: readiness.tone, icon: readiness.headerIcon)
                        }
                        ForEach(snapshot.deviceSummary) { device in
                            deviceRow(device)
                        }
                    }
                    .padding(14)
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("kwils.today.device-summary")
        }
    }

    private func deviceRow(_ device: TodayDeviceSummary) -> some View {
        HStack(spacing: 10) {
            Image(systemName: device.icon)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(ReferenceDesign.onMedia)
                .frame(width: 34, height: 34)
                .background(device.tone.color, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(device.name)
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(ReferenceDesign.ink)
                    ReferencePill(
                        text: device.role,
                        foreground: device.tone.color,
                        background: device.tone.color.opacity(0.12)
                    )
                }

                HStack(spacing: 10) {
                    deviceMeta("battery.75", device.battery)
                    deviceMeta("viewfinder", device.quality)
                    deviceMeta("dot.radiowaves.left.and.right", device.signal)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(ReferenceDesign.canvas, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func deviceMeta(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
            Text(text)
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(ReferenceDesign.secondary)
    }

    @ViewBuilder
    private func statusCapsule(
        text: String,
        tone: Color,
        icon: String,
        dark: Bool = false
    ) -> some View {
        let label = HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.caption2.weight(.bold))
            Text(text)
                .font(.caption2.weight(.bold))
        }
        .foregroundStyle(dark ? ReferenceDesign.onMedia : tone)
        .padding(.horizontal, 10)
        .frame(height: 30)

        if dark {
            label.kwilsLiquidGlassCapsule(style: .darkMediaOverlay)
        } else {
            label
                .background(tone.opacity(0.12), in: Capsule())
                .overlay {
                    Capsule()
                        .stroke(tone.opacity(0.18), lineWidth: 1)
                }
        }
    }

    private func infoChip(systemImage: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: systemImage)
            Text(text)
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(ReferenceDesign.secondary)
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(ReferenceDesign.canvas, in: Capsule())
    }

    private var currentCourtName: String? {
        let courtName = (snapshot.upcomingBooking?.venueName ?? snapshot.lastSession?.venue)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return courtName?.isEmpty == false ? courtName : nil
    }

    private var readiness: TodayReadinessPresentation {
        snapshot.readiness.presentation
    }

    private var snapshot: TodaySnapshot {
        #if DEBUG
        if let fixtureName = ProcessInfo.processInfo.environment["KWILS_TODAY_FIXTURE"],
           let fixture = TodaySnapshot.fixture(named: fixtureName) {
            return fixture
        }
        #endif
        if !readinessProbeFinished, let cachedSnapshot {
            return cachedSnapshot.forInitialCachedDisplay()
        }
        if media.networkConnection == .offline, let cachedSnapshot {
            return liveSnapshot.mergingOfflineCache(cachedSnapshot)
        }
        return liveSnapshot
    }

    private var liveSnapshot: TodaySnapshot {
        todayService.snapshot(
            deviceStateStore: deviceStateStore,
            captureRepository: CaptureRepository(captureState: activeCapture == nil ? .idle : .recording),
            recordingSessionRepository: RecordingSessionRepository(
                sessions: media.sessions,
                assets: media.assets,
                aiJobs: media.aiJobs,
                uploadTasks: media.uploadTasks,
                exportTasks: media.exportTasks,
                analyses: [],
                legacyRecordings: store.recordings,
                pipelinePresentation: { media.recordingPipelinePresentation(for: $0) },
                legacyHighlightCount: { store.aiTask(for: $0)?.moments.count ?? 0 }
            ),
            activeCapture: activeCapture,
            upcomingBooking: upcomingBooking,
            featureFlags: featureFlags,
            now: Date()
        )
    }

    private var deviceStateStore: DeviceStateStore {
        let localDevice = Self.localVideoDevice()
        let localSources: [CameraSourceState]
        if let localDevice {
            localSources = [
                CameraSourceState(
                    source: CameraSource(
                        id: localDevice.uniqueID,
                        name: "机位 1",
                        type: localDevice.position == .front ? .localFrontCamera : .localBackCamera,
                        role: .primary,
                        connectionState: .ready
                    ),
                    resolution: Self.localQualityText(for: localDevice),
                    framesPerSecond: nil,
                    batteryLevel: batteryPercentage,
                    storageAvailableBytes: nil
                )
            ]
        } else {
            localSources = []
        }
        return DeviceStateStore(
            cameraSources: localSources + discovery.sources.map(Self.cameraSourceState),
            scanState: discovery.scanState,
            videoAuthorizationStatus: AVCaptureDevice.authorizationStatus(for: .video),
            audioAuthorizationStatus: AVCaptureDevice.authorizationStatus(for: .audio),
            networkConnection: media.networkConnection,
            availableStorageBytes: Self.availableFreeSpaceBytes(),
            isInitialProbeComplete: readinessProbeFinished
        )
    }

    private var batteryPercentage: Int? {
        guard batteryLevel >= 0 else { return nil }
        return Int((batteryLevel * 100).rounded())
    }

    private static func localVideoDevice() -> AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
        ?? AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .builtInUltraWideCamera, .builtInTelephotoCamera, .builtInTrueDepthCamera],
            mediaType: .video,
            position: .unspecified
        ).devices.first
    }

    private static func localQualityText(for device: AVCaptureDevice) -> String {
        let dimensions = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
        let fps = Int((device.activeFormat.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0).rounded())
        let resolution: String
        switch max(dimensions.width, dimensions.height) {
        case 3840...:
            resolution = "4K"
        case 1920...:
            resolution = "1080P"
        case 1280...:
            resolution = "720P"
        default:
            resolution = "\(max(dimensions.width, 0))x\(max(dimensions.height, 0))"
        }
        return fps > 0 ? "\(resolution)\(min(fps, 60))" : resolution
    }

    private static func cameraSourceState(for source: CaptureSourceDescriptor) -> CameraSourceState {
        CameraSourceState(
            source: CameraSource(
                id: source.id,
                name: source.name,
                type: .remoteKwilsCamera,
                role: cameraRole(for: source.kind),
                connectionState: cameraConnectionState(for: source.connectionState)
            ),
            resolution: source.detail,
            framesPerSecond: nil,
            batteryLevel: nil,
            storageAvailableBytes: nil
        )
    }

    private static func cameraRole(for kind: CaptureSourceKind) -> CameraRole {
        switch kind {
        case .venueCamera:
            return .overview
        case .edgeGateway, .industrialCamera:
            return .sideCourt
        case .djiCamera:
            return .auxiliary
        case .mobileDevice:
            return .auxiliary
        }
    }

    private static func cameraConnectionState(for state: CaptureSourceConnectionState) -> CameraConnectionState {
        switch state {
        case .ready:
            return .ready
        case .busy, .connecting:
            return .connecting
        case .discovered:
            return .discovered
        case .offline:
            return .disconnected
        case .unsupported:
            return .failed
        }
    }

    private static func availableFreeSpaceBytes() -> Int64 {
        guard
            let supportURL = try? FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            ),
            let attributes = try? FileManager.default.attributesOfFileSystem(forPath: supportURL.path),
            let value = attributes[.systemFreeSize] as? NSNumber
        else {
            return 0
        }
        return value.int64Value
    }

    private func quickShare() {
        guard let latestSession = snapshot.lastSession else {
            store.notice = "先完成一条录像，再从回放里进入分享。"
            return
        }
        openRecording(latestSession.id)
    }

    private func openAIHighlights() {
        guard snapshot.lastSession != nil else {
            store.notice = "还没有录像；完成第一场真实录像后，这里才会生成 AI 高光。"
            return
        }
        openLibrary()
    }

    private func performPrimaryAction() {
        switch snapshot.primaryAction.kind {
        case .startRecording, .continueRecording:
            openRecord(Self.defaultCaptureContext)
        case .upcomingMatch:
            if let booking = snapshot.upcomingBooking, let openUpcomingCapture {
                openUpcomingCapture(booking.context)
            } else {
                openArena()
            }
        case .reviewLatestSession, .reviewHighlights:
            if let session = snapshot.lastSession {
                openRecording(session.id)
            }
        case .resolveDeviceIssue:
            if snapshot.readiness.issues.contains(.cameraPermissionDenied),
               let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            } else {
                showDeviceDetail = true
            }
        case .resumeUpload, .viewActivity:
            showActivityCenter = true
        }
    }

    private static let defaultCaptureContext = CaptureContext(
        sessionIntent: .freeRecording,
        sportType: .badminton,
        venueId: nil,
        courtId: nil,
        matchId: nil,
        bookingId: nil,
        requestedCameraMode: nil,
        source: .today
    )

    private static func elapsedText(from start: Date, to end: Date) -> String {
        let total = max(0, Int(end.timeIntervalSince(start)))
        return String(format: "%02d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60)
    }

    private func refreshBatteryLevel() {
        batteryLevel = UIDevice.current.batteryLevel
    }

    private func startReadinessProbeIfNeeded() {
        guard !readinessProbeFinished else { return }
        discovery.start()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            readinessProbeFinished = true
        }
    }

    private var latestRecordingAccessibilityIdentifier: String {
        guard let session = snapshot.lastSession else { return "kwils.home.recent" }
        return "kwils.home.recording.\(session.id.uuidString.lowercased())"
    }

    private func recordingTimeText(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return "今天 \(date.formatted(.dateTime.hour().minute()))"
        }
        if calendar.isDateInYesterday(date) {
            return "昨天 \(date.formatted(.dateTime.hour().minute()))"
        }
        return date.formatted(.dateTime.month().day().hour().minute())
    }
}

struct DeviceStateStore {
    var cameraSources: [CameraSourceState]
    var scanState: CaptureSourceDiscovery.ScanState
    var videoAuthorizationStatus: AVAuthorizationStatus
    var audioAuthorizationStatus: AVAuthorizationStatus
    var networkConnection: NetworkConnectionKind
    var availableStorageBytes: Int64
    var isInitialProbeComplete: Bool
}

struct CaptureRepository {
    var captureState: CaptureState
}

struct RecordingSessionRepository {
    var sessions: [RecordingSession]
    var assets: [RecordingAsset]
    var aiJobs: [AIJob]
    var uploadTasks: [UploadTask]
    var exportTasks: [ExportTask]
    var analyses: [SessionAnalysis]
    var legacyRecordings: [Recording]
    var pipelinePresentation: (UUID) -> RecordingPipelinePresentation?
    var legacyHighlightCount: (UUID) -> Int
}

struct TodayService {
    var mediaRepository: MediaRepository?

    func snapshot(
        deviceStateStore: DeviceStateStore,
        captureRepository: CaptureRepository,
        recordingSessionRepository: RecordingSessionRepository,
        activeCapture: TodayActiveCapture? = nil,
        upcomingBooking: TodayUpcomingBooking? = nil,
        featureFlags: FeatureFlagConfiguration = .releaseDefault,
        now: Date
    ) -> TodaySnapshot {
        TodayAggregator(
            deviceStateStore: deviceStateStore,
            captureRepository: captureRepository,
            recordingSessionRepository: recordingSessionRepository,
            mediaRepository: mediaRepository,
            activeCaptureOverride: activeCapture,
            upcomingBooking: upcomingBooking,
            featureFlags: featureFlags,
            now: now
        ).snapshot()
    }
}

struct TodayAggregator {
    var deviceStateStore: DeviceStateStore
    var captureRepository: CaptureRepository
    var recordingSessionRepository: RecordingSessionRepository
    var mediaRepository: MediaRepository?
    var activeCaptureOverride: TodayActiveCapture?
    var upcomingBooking: TodayUpcomingBooking?
    var featureFlags: FeatureFlagConfiguration
    var now: Date

    func snapshot() -> TodaySnapshot {
        let lastSession = latestCompletedSession()
        let processingJobs = processingJobs()
        let readiness = RecordingReadiness.evaluate(
            deviceStateStore: deviceStateStore,
            captureState: captureRepository.captureState,
            sessions: recordingSessionRepository.sessions
        )
        let activeCapture = activeCaptureOverride ?? activeCapture()
        let deviceHealth = deviceHealth()
        let pendingUpload = processingJobs.first { $0.type == .upload && $0.status == .failed }
        let primaryAction = NextBestActionEngine().resolve(
            NextBestActionInput(
                readiness: readiness,
                activeCapture: activeCapture,
                recentSession: lastSession,
                processingJobs: processingJobs,
                deviceHealth: deviceHealth,
                upcomingBooking: upcomingBooking,
                pendingUpload: pendingUpload,
                featureFlags: featureFlags,
                now: now
            )
        )
        let deepState = resolveDeepState(for: primaryAction, readiness: readiness, hasLastSession: lastSession != nil)

        return TodaySnapshot(
            generatedAt: now,
            cacheTimestamp: nil,
            isFromCache: false,
            isOffline: deviceStateStore.networkConnection == .offline,
            deepState: deepState,
            readiness: readiness,
            primaryMessage: primaryMessage(for: readiness, deepState: deepState),
            primaryAction: primaryAction,
            activeCapture: activeCapture,
            upcomingBooking: upcomingBooking,
            deviceSummary: deviceSummary(),
            deviceHealth: deviceHealth,
            lastSession: lastSession,
            processingJobs: processingJobs,
            timeline: timeline(lastSession: lastSession),
            todayStats: todayStats(),
            alerts: alerts(for: readiness, jobs: processingJobs)
        )
    }

    private func latestCompletedSession() -> TodayLastSession? {
        let legacyByID = Dictionary(uniqueKeysWithValues: recordingSessionRepository.legacyRecordings.map { ($0.id, $0) })
        if let asset = recordingSessionRepository.assets
            .filter({ $0.kind == .video })
            .sorted(by: { $0.createdAt > $1.createdAt })
            .first {
            let pipeline = recordingSessionRepository.pipelinePresentation(asset.id)
            let analysis = recordingSessionRepository.analyses.first {
                $0.sessionId == (asset.sessionID ?? asset.id)
            }
            return TodayLastSession(
                id: asset.id,
                title: asset.title,
                venue: asset.courtName.isEmpty ? nil : asset.courtName,
                createdAt: asset.createdAt,
                duration: asset.duration,
                highlightCount: max(analysis?.summary.highlightCount ?? 0, max(asset.highlights.count, legacyByID[asset.id].map { recordingSessionRepository.legacyHighlightCount($0.id) } ?? 0)),
                uploadState: asset.uploadState,
                aiState: asset.aiState,
                analysis: analysis,
                processingState: TodaySessionProcessingState.resolve(asset: asset, pipeline: pipeline),
                processingProgress: pipeline?.progress,
                legacyRecording: legacyByID[asset.id]
            )
        }
        if let recording = recordingSessionRepository.legacyRecordings.sorted(by: { $0.createdAt > $1.createdAt }).first {
            let pipeline = recordingSessionRepository.pipelinePresentation(recording.id)
            return TodayLastSession(
                id: recording.id,
                title: recording.title,
                venue: recording.courtName.isEmpty ? nil : recording.courtName,
                createdAt: recording.createdAt,
                duration: recording.duration,
                highlightCount: recordingSessionRepository.legacyHighlightCount(recording.id),
                uploadState: recording.remoteID == nil ? .pending : .completed,
                aiState: nil,
                analysis: recordingSessionRepository.analyses.first { $0.sessionId == recording.id },
                processingState: TodaySessionProcessingState.resolve(pipeline: pipeline, hasRemoteCopy: recording.remoteID != nil),
                processingProgress: pipeline?.progress,
                legacyRecording: recording
            )
        }
        return nil
    }

    private func processingJobs() -> [ProcessingJob] {
        var jobs = recordingSessionRepository.uploadTasks.map { task in
            let status = processingStatus(task.state)
            return ProcessingJob(
                id: task.id,
                type: .upload,
                resourceId: task.assetID.uuidString,
                status: status,
                progress: task.progress,
                createdAt: task.createdAt,
                startedAt: status == .running ? task.createdAt : nil,
                completedAt: status == .completed ? task.updatedAt : nil,
                errorCode: task.error?.code
            )
        }
        jobs.append(contentsOf: recordingSessionRepository.aiJobs.map { job in
            let status = processingStatus(job.state)
            return ProcessingJob(
                id: job.id,
                type: .aiAnalysis,
                resourceId: (job.assetID ?? job.id).uuidString,
                status: status,
                progress: job.progress,
                createdAt: job.createdAt,
                startedAt: status == .running ? job.createdAt : nil,
                completedAt: status == .completed ? job.updatedAt : nil,
                errorCode: job.error?.code
            )
        })
        jobs.append(contentsOf: recordingSessionRepository.exportTasks.map { task in
            let status = processingStatus(task.state)
            return ProcessingJob(
                id: task.id,
                type: .videoExport,
                resourceId: task.timelineID.uuidString,
                status: status,
                progress: task.progress,
                createdAt: task.createdAt,
                startedAt: status == .running ? task.createdAt : nil,
                completedAt: status == .completed ? task.updatedAt : nil,
                errorCode: task.error?.code
            )
        })
        return jobs
            .filter { job in
                job.status.isActive
                    || job.status == .failed
                    || (job.status == .completed && Calendar.current.isDate(job.completedAt ?? job.createdAt, inSameDayAs: now))
            }
            .sorted { $0.createdAt > $1.createdAt }
    }

    private func processingStatus(_ state: UploadState) -> ProcessingJobStatus {
        switch state {
        case .pending: .queued
        case .hashing: .preparing
        case .uploading, .paused: .running
        case .completed: .completed
        case .failed: .failed
        case .cancelled: .cancelled
        }
    }

    private func processingStatus(_ state: AIJobState) -> ProcessingJobStatus {
        switch state {
        case .queued: .queued
        case .uploadingInputs: .preparing
        case .processing, .waitingModel, .waitingRetry: .running
        case .completed: .completed
        case .failed: .failed
        case .cancelled: .cancelled
        }
    }

    private func processingStatus(_ state: ExportState) -> ProcessingJobStatus {
        switch state {
        case .queued: .queued
        case .rendering, .writing: .running
        case .completed: .completed
        case .failed: .failed
        case .cancelled: .cancelled
        }
    }

    private func activeCapture() -> TodayActiveCapture? {
        if let session = recordingSessionRepository.sessions
            .filter({ $0.state == .recording || $0.state == .paused || $0.state == .finalizing })
            .sorted(by: { ($0.startedAt ?? $0.createdAt) > ($1.startedAt ?? $1.createdAt) })
            .first {
            return TodayActiveCapture(sessionId: session.id, startedAt: session.startedAt ?? session.createdAt)
        }
        guard captureRepository.captureState.isActiveCapture else { return nil }
        return TodayActiveCapture(sessionId: UUID(), startedAt: now)
    }

    private func deviceHealth() -> [DeviceHealth] {
        if deviceStateStore.cameraSources.isEmpty {
            return [
                DeviceHealth(
                    deviceId: "local-camera",
                    connectionState: .disconnected,
                    batteryLevel: nil,
                    storageAvailableBytes: deviceStateStore.availableStorageBytes,
                    temperatureCelsius: nil,
                    signalStrength: nil,
                    clockOffsetMilliseconds: nil,
                    lastSeenAt: nil,
                    issues: [.unavailable]
                )
            ]
        }
        return deviceStateStore.cameraSources.map { source in
            var issues: [DeviceHealthIssue] = []
            if source.source.connectionState == .disconnected || source.source.connectionState == .failed {
                issues.append(.unavailable)
            }
            if let battery = source.batteryLevel, battery < 20 { issues.append(.lowBattery) }
            let storage = source.storageAvailableBytes ?? (source.source.role == .primary ? deviceStateStore.availableStorageBytes : nil)
            if let storage, storage < CapturePreflightService.minimumFreeSpaceBytes { issues.append(.lowStorage) }
            return DeviceHealth(
                deviceId: source.source.id,
                connectionState: source.source.connectionState,
                batteryLevel: source.batteryLevel,
                storageAvailableBytes: storage,
                temperatureCelsius: nil,
                signalStrength: nil,
                clockOffsetMilliseconds: nil,
                lastSeenAt: source.source.connectionState == .ready ? now : nil,
                issues: issues
            )
        }
    }

    private func timeline(lastSession: TodayLastSession?) -> [TodayTimelineEvent] {
        var events: [TodayTimelineEvent] = []
        if let booking = upcomingBooking, Calendar.current.isDate(booking.startsAt, inSameDayAs: now) {
            events.append(TodayTimelineEvent(id: "booking-\(booking.id)", kind: .booking, timestamp: booking.startsAt, title: "球局预约", detail: booking.venueName))
        }
        if let lastSession, Calendar.current.isDate(lastSession.createdAt, inSameDayAs: now) {
            events.append(TodayTimelineEvent(id: "session-\(lastSession.id)", kind: .recordingCompleted, timestamp: lastSession.createdAt, title: "录像已保存", detail: lastSession.title))
            if let completedAt = lastSession.analysis?.completedAt,
               lastSession.analysis?.status == .completed,
               (lastSession.analysis?.summary.highlightCount ?? 0) > 0,
               Calendar.current.isDate(completedAt, inSameDayAs: now) {
                events.append(TodayTimelineEvent(id: "analysis-\(lastSession.id)", kind: .highlightsReady, timestamp: completedAt, title: "AI 高光就绪", detail: "\(lastSession.analysis?.summary.highlightCount ?? 0) 个精彩瞬间"))
            }
        }
        return events.sorted { $0.timestamp < $1.timestamp }
    }

    private func todayStats() -> TodayStats {
        let calendar = Calendar.current
        var assetsByID: [UUID: RecordingAsset] = [:]
        for asset in recordingSessionRepository.assets where calendar.isDate(asset.createdAt, inSameDayAs: now) {
            assetsByID[asset.id] = asset
        }
        let legacyToday = recordingSessionRepository.legacyRecordings.filter { calendar.isDate($0.createdAt, inSameDayAs: now) }
        let missingLegacy = legacyToday.filter { assetsByID[$0.id] == nil }
        let duration = assetsByID.values.reduce(0) { $0 + $1.duration } + missingLegacy.reduce(0) { $0 + $1.duration }
        let highlights = assetsByID.values.reduce(0) { $0 + $1.highlights.count }
            + missingLegacy.reduce(0) { $0 + recordingSessionRepository.legacyHighlightCount($1.id) }

        return TodayStats(
            recordingCount: assetsByID.count + missingLegacy.count,
            recordingDuration: duration,
            highlightCount: highlights,
            activeMinutes: Int((duration / 60).rounded())
        )
    }

    private func deviceSummary() -> [TodayDeviceSummary] {
        var usedIDs: Set<String> = []
        var rows = deviceStateStore.cameraSources.prefix(2).enumerated().map { index, source in
            TodayDeviceSummary(
                id: TodayDeviceSummary.stableID(for: source.source.id, slotIndex: index, usedIDs: &usedIDs),
                name: "机位 \(index + 1)",
                role: roleText(source.source.role, isPrimary: index == 0),
                battery: source.batteryLevel.map { "\($0)%" } ?? "--",
                quality: qualityText(source),
                signal: signalText(source.source.connectionState),
                tone: tone(for: source.source.connectionState),
                icon: source.source.role == .primary ? "iphone" : "video.fill"
            )
        }
        if rows.count == 1 {
            rows.append(
                TodayDeviceSummary(
                    id: TodayDeviceSummary.placeholderSecondaryCameraID,
                    name: "机位 2",
                    role: "待接入",
                    battery: "--",
                    quality: "未发现第二机位",
                    signal: deviceStateStore.scanState.scanStateMessage,
                    tone: .neutral,
                    icon: "plus.viewfinder"
                )
            )
        }
        if rows.isEmpty {
            rows.append(
                TodayDeviceSummary(
                    id: TodayDeviceSummary.placeholderNoDeviceID,
                    name: "没有可用设备",
                    role: "待检查",
                    battery: "--",
                    quality: "未检测到可录制镜头",
                    signal: "请检查权限或接入设备",
                    tone: .critical,
                    icon: "exclamationmark.triangle.fill"
                )
            )
        }
        return rows
    }

    private func roleText(_ role: CameraRole, isPrimary: Bool) -> String {
        if isPrimary { return "主机位" }
        switch role {
        case .primary: return "主机位"
        case .overview: return "全景"
        case .rearCourt: return "后场"
        case .sideCourt: return "侧边"
        case .auxiliary: return "辅助"
        }
    }

    private func qualityText(_ source: CameraSourceState) -> String {
        if let resolution = source.resolution?.trimmingCharacters(in: .whitespacesAndNewlines), !resolution.isEmpty {
            return resolution
        }
        if let fps = source.framesPerSecond {
            return "\(fps)fps"
        }
        return "待确认"
    }

    private func signalText(_ state: CameraConnectionState) -> String {
        switch state {
        case .ready: return "信号良好"
        case .connecting, .discovered: return "正在连接"
        case .disconnected: return "离线"
        case .failed: return "异常"
        }
    }

    private func tone(for state: CameraConnectionState) -> TodayStatusTone {
        switch state {
        case .ready: return .success
        case .connecting, .discovered: return .warning
        case .disconnected, .failed: return .critical
        }
    }

    private func resolveDeepState(
        for action: PrimaryAction,
        readiness: RecordingReadiness,
        hasLastSession: Bool
    ) -> TodayDeepState {
        if readiness.status == .checking { return .initialLoading }
        if readiness.issues.contains(.cameraPermissionDenied) || readiness.issues.contains(.microphonePermissionDenied) {
            return .noPermission
        }
        if readiness.issues.contains(.cameraUnavailable) { return .error }
        if readiness.issues.contains(.storageLow) { return .error }
        if readiness.warnings.contains(.offline) { return .offline }
        switch action.heroState {
        case .active: return .activeRecording
        case .degraded: return .degraded
        case .upcoming: return .upcoming
        case .recentSession: return .ready
        case .processing: return .processing
        case .highlightReady: return .highlightReady
        case .ready: return hasLastSession ? .ready : .noSession
        }
    }

    private func primaryMessage(for readiness: RecordingReadiness, deepState: TodayDeepState) -> String {
        if let issue = readiness.issues.first { return issue.message }
        if let warning = readiness.warnings.first { return warning.message }
        switch deepState {
        case .noSession: return "设备已就绪，可以开始第一场录像。"
        case .processing: return "录像处理中，但本地录制可以继续。"
        default: return "\(readiness.readyCameraCount) 个机位已连接"
        }
    }

    private func alerts(for readiness: RecordingReadiness, jobs: [ProcessingJob]) -> [TodayAlert] {
        var values = readiness.issues.map { TodayAlert(level: .critical, message: $0.message) }
        values.append(contentsOf: readiness.warnings.map { TodayAlert(level: .warning, message: $0.message) })
        values.append(contentsOf: jobs.filter(\.status.isActive).prefix(2).map {
            TodayAlert(level: .info, message: "\($0.type.displayText) \(Int(($0.progress * 100).rounded()))%")
        })
        return values
    }
}

enum TodayDeepState: String, Codable, CaseIterable, Hashable, Sendable {
    case initialLoading
    case ready
    case degraded
    case offline
    case noPermission
    case noSession
    case activeRecording
    case processing
    case upcoming
    case highlightReady
    case error
}

struct TodaySnapshot: Codable, Hashable {
    var generatedAt: Date
    var cacheTimestamp: Date?
    var isFromCache: Bool
    var isOffline: Bool
    var deepState: TodayDeepState
    var readiness: RecordingReadiness
    var primaryMessage: String
    var primaryAction: PrimaryAction
    var activeCapture: TodayActiveCapture?
    var upcomingBooking: TodayUpcomingBooking?
    var deviceSummary: [TodayDeviceSummary]
    var deviceHealth: [DeviceHealth]
    var lastSession: TodayLastSession?
    var processingJobs: [ProcessingJob]
    var timeline: [TodayTimelineEvent]
    var todayStats: TodayStats
    var alerts: [TodayAlert]

    var deviceIssueCount: Int {
        deviceHealth.reduce(0) { $0 + $1.issues.count }
    }
}

struct RecordingReadiness: Codable, Hashable, Sendable {
    enum Status: Codable, Hashable, Sendable {
        case ready
        case degraded
        case notReady
        case checking
    }

    enum Issue: Codable, Hashable, Sendable {
        case cameraPermissionDenied
        case microphonePermissionDenied
        case cameraUnavailable
        case storageLow
        case activeRecording
        case captureFailed(String)

        var message: String {
            switch self {
            case .cameraPermissionDenied: return "相机权限未开启"
            case .microphonePermissionDenied: return "麦克风权限未开启"
            case .cameraUnavailable: return "主摄像头不可用"
            case .storageLow: return "本地存储不足"
            case .activeRecording: return "已有录像正在进行"
            case .captureFailed(let message): return message
            }
        }
    }

    enum Warning: Codable, Hashable, Sendable {
        case auxiliaryCameraOffline
        case permissionPending
        case remoteDiscoveryUnavailable
        case offline

        var message: String {
            switch self {
            case .auxiliaryCameraOffline: return "辅助机位离线"
            case .permissionPending: return "权限状态待确认"
            case .remoteDiscoveryUnavailable: return "局域网设备发现不可用"
            case .offline: return "网络离线，本地录制可继续"
            }
        }
    }

    var status: Status
    var issues: [Issue]
    var warnings: [Warning]
    var readyCameraCount: Int

    static func evaluate(
        deviceStateStore: DeviceStateStore,
        captureState: CaptureState,
        sessions: [RecordingSession]
    ) -> RecordingReadiness {
        if !deviceStateStore.isInitialProbeComplete
            || deviceStateStore.videoAuthorizationStatus == .notDetermined
            || deviceStateStore.audioAuthorizationStatus == .notDetermined {
            return RecordingReadiness(status: .checking, issues: [], warnings: [.permissionPending], readyCameraCount: readyCameraCount(in: deviceStateStore))
        }

        var issues: [Issue] = []
        var warnings: [Warning] = []
        let readyCount = readyCameraCount(in: deviceStateStore)
        let primaryReady = deviceStateStore.cameraSources.contains {
            $0.source.role == .primary && $0.source.connectionState == .ready
        }

        if deviceStateStore.videoAuthorizationStatus == .denied || deviceStateStore.videoAuthorizationStatus == .restricted {
            issues.append(.cameraPermissionDenied)
        }
        if deviceStateStore.audioAuthorizationStatus == .denied || deviceStateStore.audioAuthorizationStatus == .restricted {
            issues.append(.microphonePermissionDenied)
        }
        if !primaryReady {
            issues.append(.cameraUnavailable)
        }
        if deviceStateStore.availableStorageBytes < CapturePreflightService.minimumFreeSpaceBytes {
            issues.append(.storageLow)
        }
        if captureState.isActiveCapture || sessions.contains(where: { $0.state == .recording || $0.state == .paused || $0.state == .finalizing }) {
            issues.append(.activeRecording)
        }
        if case .failed(let error) = captureState {
            issues.append(.captureFailed(error.errorDescription ?? "录像状态异常"))
        }

        if deviceStateStore.cameraSources.dropFirst().contains(where: { $0.source.connectionState != .ready }) {
            warnings.append(.auxiliaryCameraOffline)
        }
        if case .unavailable = deviceStateStore.scanState {
            warnings.append(.remoteDiscoveryUnavailable)
        }
        if deviceStateStore.networkConnection == .offline {
            warnings.append(.offline)
        }
        if !issues.isEmpty {
            return RecordingReadiness(status: .notReady, issues: issues, warnings: warnings, readyCameraCount: readyCount)
        }
        if !warnings.isEmpty {
            return RecordingReadiness(status: .degraded, issues: [], warnings: warnings, readyCameraCount: readyCount)
        }
        return RecordingReadiness(status: .ready, issues: [], warnings: [], readyCameraCount: readyCount)
    }

    private static func readyCameraCount(in store: DeviceStateStore) -> Int {
        store.cameraSources.filter { $0.source.connectionState == .ready }.count
    }

    var presentation: TodayReadinessPresentation {
        switch status {
        case .checking:
            return TodayReadinessPresentation(
                headerLabel: "检查中",
                heroBadge: "设备检查中",
                heroTitle: "正在连接",
                heroDetail: "正在确认本机镜头、权限、存储和外部机位。",
                supportingBadge: "3 秒内给出录制判断",
                tone: ReferenceDesign.statusWarning,
                headerIcon: "arrow.triangle.2.circlepath",
                ctaTitle: "进入录像",
                ctaHint: "检查完成后可立即进入录像"
            )
        case .ready:
            return TodayReadinessPresentation(
                headerLabel: "可录制",
                heroBadge: "准备就绪",
                heroTitle: "准备就绪",
                heroDetail: "\(readyCameraCount) 个机位已连接",
                supportingBadge: "一键开录",
                tone: ReferenceDesign.statusSuccess,
                headerIcon: "checkmark.circle.fill",
                ctaTitle: "开始录制",
                ctaHint: "开始录制"
            )
        case .degraded:
            let message = warnings.first?.message ?? "部分能力降级"
            return TodayReadinessPresentation(
                headerLabel: "可录制",
                heroBadge: "降级可录制",
                heroTitle: "可以录制",
                heroDetail: message,
                supportingBadge: "使用主机位继续",
                tone: ReferenceDesign.statusWarning,
                headerIcon: "dot.radiowaves.left.and.right",
                ctaTitle: "开始录制",
                ctaHint: "使用主机位继续"
            )
        case .notReady:
            let message = issues.first?.message ?? "录像暂不可用"
            return TodayReadinessPresentation(
                headerLabel: "不可录制",
                heroBadge: "暂时无法录制",
                heroTitle: "暂时无法录制",
                heroDetail: message,
                supportingBadge: "进入录像页处理预检",
                tone: ReferenceDesign.statusCritical,
                headerIcon: "exclamationmark.triangle.fill",
                ctaTitle: issues.contains(.cameraPermissionDenied) ? "去设置" : "查看问题",
                ctaHint: "录像页将执行正式预检"
            )
        }
    }
}

struct TodayReadinessPresentation {
    let headerLabel: String
    let heroBadge: String
    let heroTitle: String
    let heroDetail: String
    let supportingBadge: String
    let tone: Color
    let headerIcon: String
    let ctaTitle: String
    let ctaHint: String
}

struct TodayDeviceSummary: Identifiable, Codable, Hashable, Sendable {
    static let placeholderSecondaryCameraID = "placeholder-cam-2"
    static let placeholderNoDeviceID = "placeholder-no-device"

    let id: String
    let name: String
    let role: String
    let battery: String
    let quality: String
    let signal: String
    let tone: TodayStatusTone
    let icon: String

    init(
        id: String,
        name: String,
        role: String,
        battery: String,
        quality: String,
        signal: String,
        tone: TodayStatusTone,
        icon: String
    ) {
        self.id = id
        self.name = name
        self.role = role
        self.battery = battery
        self.quality = quality
        self.signal = signal
        self.tone = tone
        self.icon = icon
    }

    static func stableID(for rawSourceID: String, slotIndex: Int, usedIDs: inout Set<String>) -> String {
        let trimmed = rawSourceID.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? "camera-slot-\(slotIndex + 1)" : trimmed
        let resolved = usedIDs.contains(base) ? "\(base)#slot-\(slotIndex + 1)" : base
        usedIDs.insert(resolved)
        return resolved
    }
}

struct TodayLastSession: Identifiable, Codable, Hashable {
    let id: UUID
    let title: String
    let venue: String?
    let createdAt: Date
    let duration: TimeInterval
    let highlightCount: Int
    let uploadState: UploadState
    let aiState: AIJobState?
    let analysis: SessionAnalysis?
    let processingState: TodaySessionProcessingState
    let processingProgress: Double?
    let legacyRecording: Recording?

    var displayScoreline: String? {
        if let raw = analysis?.summary.scoreline?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty {
            return raw
        }
        if let raw = legacyRecording?.scoreline.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty,
           raw != "待复盘",
           raw != "待补充" {
            return raw
        }
        return nil
    }

    var durationText: String {
        let total = max(0, Int(duration.rounded()))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    var processingStateText: String? {
        switch processingState {
        case .localOnly:
            return "仅本地"
        case .uploading:
            return "上传中\(processingProgress.map { " · \(Int(($0 * 100).rounded()))%" } ?? "")"
        case .processingAI:
            return "AI 正在生成精彩\(processingProgress.map { " · \(Int(($0 * 100).rounded()))%" } ?? "")"
        case .ready:
            return "已就绪"
        case .failed:
            return "处理失败"
        }
    }

    var highlightText: String {
        if let analysis, analysis.status == .processing || analysis.status == .partial {
            return "精彩候选 \(analysis.summary.highlightCount)"
        }
        return "AI 精彩 \(highlightCount)"
    }

    var analysisStatusText: String {
        guard let analysis else { return processingStateText ?? "分析尚未请求" }
        switch analysis.status {
        case .notRequested: return "分析尚未请求"
        case .queued: return "AI 分析已排队"
        case .processing: return "AI 正在生成精彩"
        case .partial: return "部分分析结果已可用"
        case .completed: return "分析已完成"
        case .failed: return "分析失败，本地录像不受影响"
        }
    }

    var poseMetrics: [PlayerMetric] {
        guard analysis?.modelVersions["pose"] != nil else { return [] }
        return analysis?.playerMetrics ?? []
    }

    var isHighlightReady: Bool {
        guard highlightCount > 0 else { return false }
        return analysis?.status == .completed || aiState == .completed
    }
}

enum TodaySessionProcessingState: String, Codable, Hashable, Sendable {
    case localOnly
    case uploading
    case processingAI
    case ready
    case failed

    var isFailure: Bool { self == .failed }

    static func resolve(asset: RecordingAsset, pipeline: RecordingPipelinePresentation?) -> TodaySessionProcessingState {
        if asset.uploadState == .failed || asset.aiState == .failed { return .failed }
        if asset.uploadState == .uploading || asset.uploadState == .hashing || asset.uploadState == .pending || asset.uploadState == .paused {
            return asset.remoteID == nil ? .localOnly : .uploading
        }
        if asset.aiState == .queued || asset.aiState == .processing || asset.aiState == .uploadingInputs || asset.aiState == .waitingModel || asset.aiState == .waitingRetry {
            return .processingAI
        }
        if pipeline?.phase.isProcessing == true { return .processingAI }
        return asset.remoteID == nil ? .localOnly : .ready
    }

    static func resolve(pipeline: RecordingPipelinePresentation?, hasRemoteCopy: Bool) -> TodaySessionProcessingState {
        if pipeline?.phase.isFailure == true { return .failed }
        if pipeline?.phase.isProcessing == true { return .processingAI }
        return hasRemoteCopy ? .ready : .localOnly
    }
}

private extension PlayerMetric {
    var formattedValue: String {
        let valueText = value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
        return unit.isEmpty ? valueText : "\(valueText)\(unit)"
    }
}

struct TodayStats: Codable, Hashable, Sendable {
    var recordingCount: Int
    var recordingDuration: TimeInterval
    var highlightCount: Int
    var activeMinutes: Int

    var durationText: String {
        let total = max(0, Int(recordingDuration.rounded()))
        if total >= 3600 {
            return String(format: "%d:%02d", total / 3600, (total % 3600) / 60)
        }
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}

struct TodayAlert: Codable, Hashable, Sendable {
    enum Level: Codable, Hashable, Sendable {
        case info
        case warning
        case critical
    }

    let level: Level
    let message: String
}

#if DEBUG
extension TodaySnapshot {
    static func fixture(named name: String) -> TodaySnapshot? {
        let now = Date()
        switch name.lowercased() {
        case "initialloading", "loading":
            return fixture(deepState: .initialLoading, readiness: .init(status: .checking, issues: [], warnings: [.permissionPending], readyCameraCount: 0), lastSession: nil)
        case "nodevice", "no-device":
            return fixture(deepState: .error, readiness: .init(status: .notReady, issues: [.cameraUnavailable], warnings: [], readyCameraCount: 0), lastSession: nil, deviceHealth: [unavailableHealth])
        case "ready":
            return fixture(deepState: .ready, readiness: .init(status: .ready, issues: [], warnings: [], readyCameraCount: 2), lastSession: fixtureSession(createdAt: now.addingTimeInterval(-3_600)))
        case "degraded":
            return fixture(deepState: .degraded, readiness: .init(status: .degraded, issues: [], warnings: [.auxiliaryCameraOffline], readyCameraCount: 1), lastSession: fixtureSession(createdAt: now.addingTimeInterval(-3_600)))
        case "offline", "offlinecache", "offline-cache":
            var value = fixture(deepState: .offline, readiness: .init(status: .degraded, issues: [], warnings: [.offline], readyCameraCount: 1), lastSession: fixtureSession(createdAt: now.addingTimeInterval(-3_600)))
            value.isOffline = true
            value.isFromCache = true
            value.cacheTimestamp = now.addingTimeInterval(-300)
            return value
        case "recentsession", "recent-session":
            let session = fixtureSession(analysis: fixtureAnalysis(status: .completed, highlightCount: 6, completedAt: now.addingTimeInterval(-60), scoreline: "21-17, 21-18"), createdAt: now.addingTimeInterval(-180))
            return fixture(deepState: .ready, readiness: .init(status: .ready, issues: [], warnings: [], readyCameraCount: 1), lastSession: session)
        case "nopermission":
            return fixture(deepState: .noPermission, readiness: .init(status: .notReady, issues: [.cameraPermissionDenied], warnings: [], readyCameraCount: 0), lastSession: nil, deviceHealth: [unavailableHealth])
        case "nosession":
            return fixture(deepState: .noSession, readiness: .init(status: .ready, issues: [], warnings: [], readyCameraCount: 1), lastSession: nil)
        case "activerecording", "active-recording":
            return fixture(deepState: .activeRecording, readiness: .init(status: .notReady, issues: [.activeRecording], warnings: [], readyCameraCount: 1), activeCapture: TodayActiveCapture(sessionId: UUID(), startedAt: now.addingTimeInterval(-1_938)))
        case "bookingsoon", "booking-soon":
            let booking = TodayUpcomingBooking(id: UUID(), startsAt: now.addingTimeInterval(25 * 60), venueName: "一号羽毛球馆", context: CaptureContext(sessionIntent: .match, sportType: .badminton, venueId: UUID(), courtId: nil, matchId: UUID(), bookingId: UUID(), requestedCameraMode: nil, source: .arena))
            return fixture(deepState: .upcoming, readiness: .init(status: .checking, issues: [], warnings: [.permissionPending], readyCameraCount: 1), upcomingBooking: booking)
        case "processing":
            let job = ProcessingJob(type: .aiAnalysis, resourceId: fixtureSessionID.uuidString, status: .running, progress: 0.68, createdAt: now.addingTimeInterval(-120), startedAt: now.addingTimeInterval(-100))
            return fixture(deepState: .processing, readiness: .init(status: .checking, issues: [], warnings: [.permissionPending], readyCameraCount: 1), lastSession: nil, processingJobs: [job])
        case "highlightready", "highlight-ready":
            let session = fixtureSession(analysis: fixtureAnalysis(status: .completed, highlightCount: 12, completedAt: now.addingTimeInterval(-60)), createdAt: now.addingTimeInterval(-3_600))
            return fixture(deepState: .highlightReady, readiness: .init(status: .checking, issues: [], warnings: [.permissionPending], readyCameraCount: 1), lastSession: session)
        case "uploadfailed", "upload-failed":
            let job = ProcessingJob(type: .upload, resourceId: fixtureSessionID.uuidString, status: .failed, progress: 0.42, createdAt: now.addingTimeInterval(-300), startedAt: now.addingTimeInterval(-280), completedAt: now.addingTimeInterval(-30), errorCode: "NETWORK_UNAVAILABLE")
            return fixture(deepState: .processing, readiness: .init(status: .checking, issues: [], warnings: [.permissionPending], readyCameraCount: 1), lastSession: nil, processingJobs: [job])
        case "error":
            return fixture(deepState: .error, readiness: .init(status: .notReady, issues: [.storageLow], warnings: [], readyCameraCount: 1), lastSession: nil)
        default:
            return nil
        }
    }

    private static func fixture(
        deepState: TodayDeepState,
        readiness: RecordingReadiness,
        lastSession: TodayLastSession? = fixtureSession(),
        activeCapture: TodayActiveCapture? = nil,
        upcomingBooking: TodayUpcomingBooking? = nil,
        processingJobs: [ProcessingJob] = [],
        deviceHealth: [DeviceHealth] = [readyHealth]
    ) -> TodaySnapshot {
        let primaryAction = NextBestActionEngine().resolve(NextBestActionInput(readiness: readiness, activeCapture: activeCapture, recentSession: lastSession, processingJobs: processingJobs, deviceHealth: deviceHealth, upcomingBooking: upcomingBooking, pendingUpload: processingJobs.first { $0.type == .upload && $0.status == .failed }, featureFlags: FeatureFlagConfiguration(enabled: [.autoHighlight]), now: Date()))
        return TodaySnapshot(
            generatedAt: Date(),
            cacheTimestamp: nil,
            isFromCache: false,
            isOffline: readiness.warnings.contains(.offline),
            deepState: deepState,
            readiness: readiness,
            primaryMessage: readiness.issues.first?.message ?? readiness.warnings.first?.message ?? "1 个机位已连接",
            primaryAction: primaryAction,
            activeCapture: activeCapture,
            upcomingBooking: upcomingBooking,
            deviceSummary: fixtureDeviceSummary(readiness: readiness, health: deviceHealth),
            deviceHealth: deviceHealth,
            lastSession: lastSession,
            processingJobs: processingJobs,
            timeline: [],
            todayStats: TodayStats(recordingCount: lastSession == nil ? 0 : 1, recordingDuration: lastSession?.duration ?? 0, highlightCount: lastSession?.highlightCount ?? 0, activeMinutes: Int(((lastSession?.duration ?? 0) / 60).rounded())),
            alerts: []
        )
    }

    private static let fixtureSessionID = UUID(uuidString: "10000000-0000-0000-0000-000000000001")!

    private static func fixtureSession(analysis: SessionAnalysis? = nil, createdAt: Date = Date()) -> TodayLastSession {
        TodayLastSession(id: fixtureSessionID, title: "测试双打训练", venue: "自动化测试球场", createdAt: createdAt, duration: 188, highlightCount: analysis?.summary.highlightCount ?? 6, uploadState: .completed, aiState: .completed, analysis: analysis, processingState: analysis?.status == .processing ? .processingAI : .ready, processingProgress: analysis?.status == .processing ? 0.68 : nil, legacyRecording: nil)
    }

    private static func fixtureAnalysis(status: AnalysisStatus, highlightCount: Int, completedAt: Date?, scoreline: String? = nil) -> SessionAnalysis {
        SessionAnalysis(sessionId: fixtureSessionID, analysisVersion: "today-preview-v1", modelVersions: ["pose": "preview"], status: status, startedAt: Date().addingTimeInterval(-120), completedAt: completedAt, summary: SessionAnalysisSummary(rallyCount: 18, highlightCount: highlightCount, scoreline: scoreline, notes: []), events: [], highlights: [], playerMetrics: [PlayerMetric(id: UUID(), playerId: "preview-player", name: "活跃时间", value: 26, unit: "分钟", confidence: 0.92)], quality: AnalysisQuality(analyzedDuration: SessionTimelineTimestamp(seconds: 188), coverage: 0.94, calibrationConfidence: nil, warnings: []))
    }

    private static let readyHealth = DeviceHealth(deviceId: "cam-1", connectionState: .ready, batteryLevel: 85, storageAvailableBytes: CapturePreflightService.minimumFreeSpaceBytes + 1, temperatureCelsius: nil, signalStrength: 90, clockOffsetMilliseconds: 0, lastSeenAt: Date(), issues: [])
    private static let unavailableHealth = DeviceHealth(deviceId: "cam-1", connectionState: .disconnected, batteryLevel: nil, storageAvailableBytes: nil, temperatureCelsius: nil, signalStrength: nil, clockOffsetMilliseconds: nil, lastSeenAt: nil, issues: [.unavailable])

    private static func fixtureDeviceSummary(readiness: RecordingReadiness, health: [DeviceHealth]) -> [TodayDeviceSummary] {
        var usedIDs: Set<String> = []
        return health.enumerated().map { index, device in
            let ready = device.connectionState == .ready && device.issues.isEmpty
            return TodayDeviceSummary(
                id: TodayDeviceSummary.stableID(for: device.deviceId, slotIndex: index, usedIDs: &usedIDs),
                name: "机位 \(index + 1)",
                role: index == 0 ? "主机位" : "全景",
                battery: device.batteryLevel.map { "\($0)%" } ?? "--",
                quality: ready ? "1080P60" : "不可用",
                signal: ready ? "信号良好" : "离线",
                tone: ready ? .success : (readiness.status == .notReady ? .critical : .warning),
                icon: index == 0 ? "iphone" : "video.fill"
            )
        }
    }
}
#endif

private extension CaptureSourceDiscovery.ScanState {
    var scanStateMessage: String {
        switch self {
        case .idle:
            return "待扫描"
        case .scanning:
            return "正在连接"
        case .unavailable:
            return "局域网未就绪"
        }
    }
}
