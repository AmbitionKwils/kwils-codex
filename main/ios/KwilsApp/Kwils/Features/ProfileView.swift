import AVKit
import PhotosUI
import StoreKit
import SwiftUI
import UIKit

// MARK: - 资料库 (Library)

struct LibraryView: View {
    @Environment(AppStore.self) private var store
    @Environment(MediaStore.self) private var media
    let openRecord: () -> Void

    @State private var filter: LibraryFilter = .all
    @State private var searchText = ""
    @State private var review: Recording?
    @State private var cloudPlayback: CloudVideo?
    @State private var pendingCloudDelete: CloudVideo?
    @State private var selectingCloud = false
    @State private var selectedCloud: Set<UUID> = []
    @State private var confirmBatchDelete = false
    @State private var openingRecordingID: Recording.ID?

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                header
                searchBox
                summary
                if motionSessions.count >= 2 { trendEntry }
                if !store.recordings.isEmpty { resyncButton }
                filterBar
                gallery
                cloudSection
            }
            .padding(.horizontal, 18)
            .padding(.top, 6)
            .padding(.bottom, 24)
        }
        .background(AuroraBackground())
        .navigationBarHidden(true)
        .refreshable { await store.refreshProfileAndVideos() }
        .task {
            if store.isAuthenticated {
                await store.refreshProfileAndVideos()
            }
        }
        .task { await store.ensureRealCovers() }
        .sheet(item: $review) { RecordingReviewSheet(recordingID: $0.id) }
        .sheet(item: $cloudPlayback) { CloudPlaybackSheet(video: $0) }
        .alert("删除云端视频？", isPresented: Binding(
            get: { pendingCloudDelete != nil },
            set: { if !$0 { pendingCloudDelete = nil } }
        )) {
            Button("取消", role: .cancel) { pendingCloudDelete = nil }
            Button("删除", role: .destructive) {
                if let v = pendingCloudDelete { Task { await store.deleteCloudVideo(id: v.id) } }
                pendingCloudDelete = nil
            }
        } message: { Text("将从云端永久删除该视频，无法恢复。") }
        .alert("删除选中的 \(selectedCloud.count) 个视频？", isPresented: $confirmBatchDelete) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                let ids = Array(selectedCloud)
                selectedCloud.removeAll()
                selectingCloud = false
                Task { await store.deleteCloudVideos(ids: ids) }
            }
        } message: { Text("将从云端永久删除这些视频，无法恢复。") }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("回放").font(.system(size: 30, weight: .black)).foregroundStyle(Brand.textPrimary)
            Text("REPLAY").font(.caption2.weight(.heavy)).tracking(2).foregroundStyle(Brand.cyanBrand)
            Spacer()
        }
        .padding(.top, 6)
    }

    private var searchBox: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.subheadline).foregroundStyle(Brand.textSecondary)
            TextField("搜索球场、日期或比赛", text: $searchText)
                .font(.subheadline).textInputAutocapitalization(.never)
            if !searchText.isEmpty {
                Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Brand.textTertiary) }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Brand.surface, in: Capsule())
        .overlay { Capsule().stroke(Brand.hairline) }
    }

    private var summary: some View {
        HStack(spacing: 10) {
            stat("\(store.recordings.count)", "本地录像")
            stat("\(store.highlightCount)", "AI 高光")
            stat("\(store.cloudVideos.count)", "云端")
            stat(totalDurationText, "总时长")
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 5) {
            Text(value).font(.kwilsNumber(20)).foregroundStyle(Brand.textPrimary)
            Text(label).font(.caption2).foregroundStyle(Brand.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.md, style: .continuous).stroke(Brand.hairline) }
    }

    /// All sessions that carry real, on-device motion data — oldest first.
    private var motionSessions: [Recording] {
        store.recordings
            .filter { $0.source != .demo && ($0.motionReport?.hasSignal ?? false) }
            .sorted { $0.createdAt < $1.createdAt }
    }

    private var trendEntry: some View {
        let reports = motionSessions.compactMap(\.motionReport)
        let avg = reports.isEmpty ? 0 : reports.map(\.movementIndex).reduce(0, +) / Double(reports.count)
        return NavigationLink {
            MotionTrendView()
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(Brand.primary.opacity(0.12)).frame(width: 42, height: 42)
                    Image(systemName: "chart.line.uptrend.xyaxis").foregroundStyle(Brand.primary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("运动趋势").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                    Text("\(motionSessions.count) 场实测数据 · 平均跑动强度 \(Int(avg.rounded()))")
                        .font(.caption).foregroundStyle(Brand.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Brand.textSecondary)
            }
            .padding(14)
            .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Radius.md, style: .continuous).stroke(Brand.hairline) }
        }
        .buttonStyle(.plain)
    }

    private var resyncButton: some View {
        Button { Task { await store.resyncAllToCloud() } } label: {
            HStack(spacing: 8) {
                if store.isSyncing { ProgressView().tint(Brand.primary) }
                else { Image(systemName: "arrow.triangle.2.circlepath.icloud") }
                Text(store.isSyncing ? "正在同步…" : "同步到云端")
                Spacer()
            }
            .font(.caption.weight(.bold)).foregroundStyle(Brand.primary)
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(Brand.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        }
        .buttonStyle(.plain).disabled(store.isSyncing)
    }

    private var filterBar: some View {
        HStack(spacing: 22) {
            ForEach(LibraryFilter.allCases) { f in
                let active = filter == f
                Button { withAnimation(.snappy(duration: 0.2)) { filter = f } } label: {
                    VStack(spacing: 6) {
                        Text(f.label)
                            .font(active ? .headline.weight(.black) : .subheadline.weight(.semibold))
                            .foregroundStyle(active ? Brand.textPrimary : Brand.textSecondary)
                        Capsule().fill(active ? Brand.lime : .clear).frame(width: 20, height: 3)
                    }
                }.buttonStyle(.plain)
            }
            Spacer()
        }
    }

    @ViewBuilder private var gallery: some View {
        if filtered.isEmpty {
            Button(action: openRecord) {
                MediaPlaceholder(height: 200, icon: "plus.viewfinder", caption: emptyCaption)
            }.buttonStyle(.plain)
        } else {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                ForEach(filtered) { rec in
                    Button { openRecording(rec) } label: {
                        GalleryCard(
                            recording: rec,
                            pipeline: media.recordingPipelinePresentation(for: rec.id)
                        )
                        .overlay {
                            if openingRecordingID == rec.id {
                                RoundedRectangle(cornerRadius: Radius.lg, style: .continuous)
                                    .fill(.black.opacity(0.28))
                                    .overlay { ProgressView().tint(.white) }
                            }
                        }
                    }
                    .buttonStyle(BentoPress())
                    .disabled(openingRecordingID != nil)
                }
            }
        }
    }

    @ViewBuilder private var cloudSection: some View {
        if !store.cloudVideos.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("云端视频").font(.system(size: 20, weight: .heavy)).foregroundStyle(Brand.textPrimary)
                    Spacer()
                    if selectingCloud {
                        Button(selectedCloud.count == store.cloudVideos.count ? "取消全选" : "全选") {
                            if selectedCloud.count == store.cloudVideos.count { selectedCloud.removeAll() }
                            else { selectedCloud = Set(store.cloudVideos.map(\.id)) }
                        }.font(.subheadline.weight(.semibold)).foregroundStyle(Brand.textSecondary)
                    }
                    Button(selectingCloud ? "完成" : "管理") {
                        withAnimation(.snappy(duration: 0.2)) {
                            selectingCloud.toggle()
                            if !selectingCloud { selectedCloud.removeAll() }
                        }
                    }.font(.subheadline.weight(.bold)).foregroundStyle(Brand.primary)
                }

                ForEach(store.cloudVideos) { v in
                    if selectingCloud {
                        Button {
                            if selectedCloud.contains(v.id) { selectedCloud.remove(v.id) } else { selectedCloud.insert(v.id) }
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: selectedCloud.contains(v.id) ? "checkmark.circle.fill" : "circle")
                                    .font(.title3).foregroundStyle(selectedCloud.contains(v.id) ? Brand.primary : Brand.textTertiary)
                                CloudVideoRow(video: v)
                            }
                        }.buttonStyle(.plain)
                    } else {
                        Button { cloudPlayback = v } label: { CloudVideoRow(video: v) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(role: .destructive) { pendingCloudDelete = v } label: {
                                    Label("删除该云端视频", systemImage: "trash")
                                }
                            }
                    }
                }

                if selectingCloud {
                    Button(role: .destructive) { if !selectedCloud.isEmpty { confirmBatchDelete = true } } label: {
                        Text(selectedCloud.isEmpty ? "选择要删除的视频" : "删除选中（\(selectedCloud.count)）")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(KwilsPrimaryButtonStyle(fill: Brand.danger))
                    .disabled(selectedCloud.isEmpty)
                    .opacity(selectedCloud.isEmpty ? 0.5 : 1)
                } else {
                    Text("点开播放 · 长按删除单个 · 「管理」批量删除").font(.caption2).foregroundStyle(Brand.textTertiary)
                }
            }
        }
    }

    private var filtered: [Recording] {
        var base = store.recordings
        switch filter {
        case .all: break
        case .match: base = base.filter { $0.tags.contains { $0.contains("比赛") || $0.contains("赛") } || $0.scoreline.contains("-") }
        case .training: base = base.filter { $0.tags.contains { $0.contains("训练") || $0.contains("专项") || $0.contains("步法") } }
        case .highlights: base = base.filter(\.isHighlight)
        case .processing:
            base = base.filter {
                if $0.pipelinePhase?.isProcessing == true || $0.pipelinePhase?.isFailure == true {
                    return true
                }
                guard let phase = $0.pipelinePhase else { return false }
                return [.authenticationRequired, .waitingForNetwork, .waitingForPolicy, .uploadPaused]
                    .contains(phase)
            }
        }
        let q = searchText.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            base = base.filter { $0.courtName.contains(q) || $0.title.contains(q) || $0.createdAt.kwilsShortText.contains(q) }
        }
        return base
    }

    private var emptyCaption: String {
        switch filter {
        case .all: "还没有回放 · 去记录第一场"
        case .match: "还没有比赛回放"
        case .training: "还没有训练记录"
        case .highlights: "还没有精彩片段 · 录像后自动生成"
        case .processing: "没有处理中的回放"
        }
    }

    private var totalDurationText: String {
        let total = store.recordings.reduce(0.0) { $0 + $1.duration }
        let m = Int(total) / 60
        if m >= 60 { return "\(m / 60)h\(m % 60)m" }
        return "\(m) 分"
    }

    private func openRecording(_ recording: Recording) {
        guard openingRecordingID == nil else { return }
        openingRecordingID = recording.id
        Task { @MainActor in
            await Task.yield()
            review = recording
            openingRecordingID = nil
        }
    }
}

enum LibraryFilter: String, CaseIterable, Identifiable {
    case all, match, training, highlights, processing
    var id: String { rawValue }
    var label: String {
        switch self {
        case .all: "全部"
        case .match: "比赛"
        case .training: "训练"
        case .highlights: "精彩片段"
        case .processing: "处理中"
        }
    }
}

private struct GalleryCard: View {
    let recording: Recording
    let pipeline: RecordingPipelinePresentation?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                RecordingCover(recording: recording).frame(height: 150).frame(maxWidth: .infinity).clipped()
                LinearGradient(colors: [.black.opacity(0.25), .clear, .black.opacity(0.35)], startPoint: .top, endPoint: .bottom)
                if recording.isHighlight {
                    Text("精彩").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Brand.highlightGradient, in: Capsule()).padding(8)
                }
                Text(recording.durationText)
                    .font(.caption2.monospacedDigit().weight(.bold)).foregroundStyle(.white)
                    .padding(.horizontal, 7).padding(.vertical, 3).background(.black.opacity(0.5), in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(8)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(recording.courtName).font(.subheadline.weight(.bold)).foregroundStyle(Brand.textPrimary).lineLimit(1)
                Text(recording.createdAt.kwilsShortText).font(.caption2).foregroundStyle(Brand.textSecondary)
                HStack(spacing: 8) {
                    metaTag("video.fill", "1 机位")
                    if recording.isHighlight { metaTag("sparkles", "精彩") }
                    Spacer(minLength: 0)
                    if let pipeline { RecordingPipelineStatusBadge(presentation: pipeline) }
                }
            }
            .padding(10)
        }
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).stroke(Brand.hairline) }
    }

    private func metaTag(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 8))
            Text(text).font(.system(size: 10, weight: .semibold))
        }
        .foregroundStyle(Brand.textSecondary)
    }

}

private struct CloudVideoRow: View {
    let video: CloudVideo
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                AsyncImage(url: APIClient.absoluteURL(for: "/videos/\(video.id.uuidString)/cover")) { phase in
                    switch phase {
                    case .success(let img): img.resizable().scaledToFill()
                    default: ActionPhoto(seed: video.id.hashValue)
                    }
                }
                Image(systemName: "play.circle.fill").font(.title3).foregroundStyle(.white).shadow(radius: 3)
            }
            .frame(width: 120, height: 80).clipped().clipShape(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(video.title).font(.subheadline.weight(.bold)).foregroundStyle(Brand.textPrimary).lineLimit(1)
                Text(video.courtName).font(.caption2).foregroundStyle(Brand.textSecondary).lineLimit(1)
                Text(String(format: "%.1f MB", Double(video.sizeBytes) / 1_000_000)).font(.caption2).foregroundStyle(Brand.textTertiary)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.md, style: .continuous).stroke(Brand.hairline) }
    }
}

private struct CloudPlaybackSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    let video: CloudVideo
    @State private var player: AVPlayer?
    @State private var failed = false
    @State private var errorText = "请检查登录与网络后重试。"

    var body: some View {
        NavigationStack {
            Group {
                if let player {
                    VideoPlayer(player: player).background(.black)
                } else if failed {
                    ContentUnavailableView("无法播放该视频", systemImage: "icloud.slash", description: Text(errorText))
                } else {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        VStack(spacing: 10) {
                            ProgressView().tint(.white)
                            Text("正在从云端加载…").font(.caption).foregroundStyle(.white.opacity(0.7))
                        }
                    }
                }
            }
            .navigationTitle(video.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
            .task { await load() }
            .onDisappear { player?.pause() }
        }
    }

    // Download with proper auth, then play the local file (reliable).
    private func load() async {
        guard store.isAuthenticated else {
            errorText = "请先登录：回到「我的」用账号登录后再看云端视频。"
            failed = true
            return
        }
        do {
            let data = try await APIClient().downloadData("/videos/\(video.id.uuidString)/file")
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("kwils-cloud-\(video.id.uuidString).mp4")
            try data.write(to: tmp, options: .atomic)
            let p = AVPlayer(url: tmp)
            player = p
            p.play()
        } catch let error as APIError {
            if case .unauthorized = error {
                errorText = "登录已失效，请回到「我的」重新登录后再看。"
            } else {
                errorText = error.errorDescription ?? "加载失败，请稍后重试。"
            }
            failed = true
        } catch {
            errorText = "加载失败，请检查网络后重试。"
            failed = true
        }
    }
}

// MARK: - 我的 (Profile)

struct ProfileView: View {
    @Environment(AppStore.self) private var store

    let openRecord: () -> Void
    let openCommunity: () -> Void
    var openLibrary: () -> Void = {}

    @State private var info: ProfileInfo?
    @State private var membership = MembershipStore()
    @State private var showCloudSpace = {
        #if DEBUG
        return ProcessInfo.processInfo.environment["KWILS_OPEN_CLOUD"] == "1"
        #else
        return false
        #endif
    }()

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                identityHeader
                statsRow
                quickGrid
                storageCard
                membershipSection
                Button(role: .destructive) { Task { await store.logout() } } label: {
                    Text("退出登录").frame(maxWidth: .infinity)
                }
                .buttonStyle(KwilsSecondaryButtonStyle())
                Text("演示封面素材：Badminton Sphere · CC BY 3.0")
                    .font(.caption2).foregroundStyle(Brand.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            .padding(.horizontal, 18)
            .padding(.top, 6)
            .padding(.bottom, 28)
        }
        .background(AuroraBackground())
        .navigationBarHidden(true)
        .refreshable { await store.refreshProfileAndVideos() }
        .task { await store.refreshProfileAndVideos() }
        .sheet(item: $info) { ProfileInfoSheet(info: $0) }
        .sheet(isPresented: $showCloudSpace) { CloudSpaceSheet() }
    }

    // MARK: 运动主页 header

    private var identityHeader: some View {
        ZStack(alignment: .bottomLeading) {
            Brand.brandGradient
            CourtLines().stroke(.white.opacity(0.16), lineWidth: 1).padding(16)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    Circle().fill(.white.opacity(0.18)).frame(width: 64, height: 64)
                        .overlay { Text(String(store.profile.nickname.prefix(1))).font(.title.weight(.black)).foregroundStyle(.white) }
                        .overlay { Circle().stroke(.white.opacity(0.6), lineWidth: 1.5) }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(store.profile.nickname).font(.title3.weight(.black)).foregroundStyle(.white)
                        Text(store.remoteProfile?.accountNumber ?? "旧账号待迁移").font(.caption).foregroundStyle(.white.opacity(0.85))
                    }
                    Spacer()
                }
                HStack(spacing: 8) {
                    ForEach(["羽毛球", "右手 · 进攻型", level], id: \.self) { t in
                        Text(t).font(.caption2.weight(.bold)).foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(.white.opacity(0.18), in: Capsule())
                    }
                }
            }
            .padding(18)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipShape(RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))
        .shadow(color: Brand.primary.opacity(0.3), radius: 18, y: 10)
        .padding(.top, 6)
    }

    private var statsRow: some View {
        HStack(spacing: 0) {
            stat("\(store.recordings.count)", "总录像")
            divider
            stat("\(store.highlightCount)", "精彩片段")
            divider
            stat(totalDurationText, "运动时长")
        }
        .padding(.vertical, 18)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).stroke(Brand.hairline) }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.kwilsNumber(22)).foregroundStyle(Brand.textPrimary)
            Text(label).font(.caption2).foregroundStyle(Brand.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var divider: some View { Rectangle().fill(Brand.hairline).frame(width: 1, height: 28) }

    // MARK: 快捷入口

    private var quickGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            Button(action: openLibrary) { ProfileEntryTile(icon: "play.rectangle.fill", title: "我的回放", tone: [Brand.primary, Brand.cyanBrand]) }.buttonStyle(BentoPress())
            Button(action: openLibrary) { ProfileEntryTile(icon: "sparkles", title: "我的精彩", tone: [Brand.sport, Brand.amber]) }.buttonStyle(BentoPress())
            Button(action: openRecord) { ProfileEntryTile(icon: "iphone.gen3", title: "我的设备", tone: [Brand.cyanBrand, Brand.lime]) }.buttonStyle(BentoPress())
            Button { showCloudSpace = true } label: { ProfileEntryTile(icon: "icloud.fill", title: "云空间", tone: [Brand.primary, Color(hex: 0x5E8BFF)]) }.buttonStyle(BentoPress())
        }
    }

    // MARK: 云空间 storage card

    private var storageCard: some View {
        let usage = store.cloudUsage
        let used = Double(usage?.totalBytes ?? store.cloudVideos.reduce(0) { $0 + $1.sizeBytes }) / 1_073_741_824
        let total = Double(usage?.quotaBytes ?? 2_147_483_648) / 1_073_741_824
        let frac = min(1, max(0.02, used / max(total, 0.001)))
        return Button { showCloudSpace = true } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("云空间", systemImage: "icloud.fill").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                    Spacer()
                    Text(String(format: "%.2f / %.0f GB", used, total)).font(.caption.weight(.bold)).foregroundStyle(Brand.textSecondary)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Brand.surfaceAlt).frame(height: 10)
                        Capsule().fill(Brand.voltGradient).frame(width: geo.size.width * frac, height: 10)
                    }
                }
                .frame(height: 10)
                HStack {
                    Text("免费 \(Int(total.rounded()))GB · 已用 \(Int(frac * 100))% · 视频 \(usage?.videoCount ?? store.cloudVideos.count) · 图片 \(usage?.fileCount ?? 0)")
                        .font(.caption2).foregroundStyle(Brand.textTertiary)
                    Spacer()
                    Text("管理").font(.caption.weight(.bold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Brand.brandGradient, in: Capsule())
                }
            }
            .padding(16)
            .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).stroke(Brand.hairline) }
        }
        .buttonStyle(BentoPress())
    }

    // MARK: 会员中心

    private var membershipSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(kicker: "MEMBERSHIP", title: "会员中心")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(MemberPlan.all) { plan in
                        Button { Task { await membership.buy(plan) } } label: {
                            PlanCard(plan: plan, purchasing: membership.purchasing == plan.productId)
                        }
                        .buttonStyle(BentoPress())
                        .disabled(membership.purchasing != nil)
                    }
                }
                .padding(.horizontal, 2)
            }
        }
        .task { await membership.load() }
        .onChange(of: membership.message) { _, m in if let m { store.notice = m; membership.message = nil } }
    }

    private var level: String {
        let n = store.recordings.count
        let lv = min(9, 1 + n / 3)
        let name = n < 6 ? "进阶" : (n < 15 ? "高手" : "大师")
        return "运动等级 · \(name) Lv.\(lv)"
    }

    private var monthlyCount: Int {
        let cal = Calendar.current
        return store.recordings.filter { cal.isDate($0.createdAt, equalTo: .now, toGranularity: .month) }.count
    }

    private var totalDurationText: String {
        let total = store.recordings.reduce(0.0) { $0 + $1.duration }
        let m = Int(total) / 60
        if m >= 60 { return "\(m / 60)h\(m % 60)m" }
        return "\(m) 分"
    }
}

// MARK: - Profile menu / info sheets

struct ProfileInfo: Identifiable {
    let id: Int
    let icon: String
    let title: String
    var opensSettings: Bool = false
    var lines: [String] = []

    static let menu: [ProfileInfo] = [
        .init(id: 1, icon: "iphone.gen3", title: "我的设备", lines: ["当前设备：iPhone（已连接）", "相机：后置广角 · 已授权", "麦克风：已授权", "存储可用：充足"]),
        .init(id: 2, icon: "icloud.fill", title: "云空间", lines: ["云端备份：已开启", "已用空间：示例数据", "策略：联网后自动上传未同步录像"]),
        .init(id: 3, icon: "crown.fill", title: "会员权益", lines: ["AI 高光优先处理", "更长云端保存时间", "无水印导出", "（示例权益，敬请期待）"]),
        .init(id: 4, icon: "mappin.and.ellipse", title: "我的球场", lines: ["青岛羽羽中心 · 3号场（常用）", "朝阳全民健身中心", "可在录像页保存当前球场"]),
        .init(id: 5, icon: "lock.shield.fill", title: "隐私与权限", opensSettings: true)
    ]
}

private struct ProfileEntryTile: View {
    let icon: String
    let title: String
    let tone: [Color]
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.headline.weight(.bold)).foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(LinearGradient(colors: tone, startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            Text(title).font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Brand.textTertiary)
        }
        .padding(14)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).stroke(Brand.hairline) }
    }
}

struct MemberPlan: Identifiable {
    let id = UUID()
    let name: String
    let price: String
    let perks: [String]
    let featured: Bool
    var productId: String? = nil   // App Store Connect product id (nil = free / contact sales)

    static let all: [MemberPlan] = [
        .init(name: "Free", price: "免费", perks: ["5GB 云空间", "标准录像", "基础回放"], featured: false),
        .init(name: "Pro", price: "¥25/月", perks: ["200GB 云空间", "AI 高光优先", "无水印导出", "4K 录像"], featured: true, productId: "com.kwils.app.pro.monthly"),
        .init(name: "Team", price: "¥98/月", perks: ["1TB 共享空间", "多机位协作", "团队相册"], featured: false, productId: "com.kwils.app.team.monthly"),
        .init(name: "Venue", price: "联系我们", perks: ["场馆固定机位", "无限存储", "品牌定制"], featured: false)
    ]
}

/// StoreKit 2 membership purchase service. Activates when the matching products
/// exist in App Store Connect (paid agreement + products = 你的账号操作);
/// 否则优雅提示"商品配置中"。不在代码里执行任何资金操作。
@MainActor
@Observable
final class MembershipStore {
    var products: [String: Product] = [:]
    var purchasing: String?
    var message: String?

    func load() async {
        let ids = MemberPlan.all.compactMap(\.productId)
        guard !ids.isEmpty else { return }
        do {
            let fetched = try await Product.products(for: ids)
            for p in fetched { products[p.id] = p }
        } catch {
            // 商品未配置或离线 — 不报错,购买时给友好提示
        }
    }

    func buy(_ plan: MemberPlan) async {
        guard let pid = plan.productId else { message = "该方案请联系商务开通"; return }
        guard let product = products[pid] else {
            message = "「\(plan.name)」会员商品配置中,稍后开放"; return
        }
        purchasing = pid; defer { purchasing = nil }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                if case .verified(let txn) = verification {
                    await txn.finish()
                    message = "「\(plan.name)」已开通,感谢支持!"
                } else {
                    message = "购买校验未通过,请重试"
                }
            case .userCancelled: break
            case .pending: message = "购买待确认(家庭共享/审批)"
            @unknown default: message = "购买未完成"
            }
        } catch {
            message = "购买失败,请稍后重试"
        }
    }
}

private struct PlanCard: View {
    let plan: MemberPlan
    var purchasing: Bool = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(plan.name).font(.headline.weight(.black)).foregroundStyle(plan.featured ? .white : Brand.textPrimary)
                Spacer()
                if plan.featured {
                    Text("推荐").font(.system(size: 9, weight: .heavy)).foregroundStyle(Brand.primary)
                        .padding(.horizontal, 7).padding(.vertical, 3).background(.white, in: Capsule())
                }
            }
            Text(plan.price).font(.title3.weight(.black)).foregroundStyle(plan.featured ? .white : Brand.primary)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(plan.perks, id: \.self) { perk in
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill").font(.caption2)
                            .foregroundStyle(plan.featured ? .white : Brand.teal)
                        Text(perk).font(.caption).foregroundStyle(plan.featured ? .white.opacity(0.95) : Brand.textSecondary)
                    }
                }
            }
            Spacer(minLength: 0)
            Group {
                if purchasing { ProgressView().controlSize(.small).tint(plan.featured ? Brand.primary : .white) }
                else { Text(plan.productId == nil ? (plan.name == "Free" ? "当前" : "联系商务") : (plan.featured ? "立即升级" : "选择")).font(.caption.weight(.bold)) }
            }
            .foregroundStyle(plan.featured ? Brand.primary : .white)
            .frame(maxWidth: .infinity).padding(.vertical, 9)
            .background(plan.featured ? AnyShapeStyle(Color.white) : AnyShapeStyle(Brand.primary), in: Capsule())
        }
        .padding(16)
        .frame(width: 180, height: 230, alignment: .topLeading)
        .background(plan.featured ? AnyShapeStyle(Brand.brandGradient) : AnyShapeStyle(Brand.surface),
                    in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).stroke(plan.featured ? .clear : Brand.hairline) }
        .shadow(color: plan.featured ? Brand.primary.opacity(0.3) : Brand.graphite.opacity(0.05), radius: 12, y: 6)
    }
}

private struct ProfileInfoSheet: View {
    @Environment(\.dismiss) private var dismiss
    let info: ProfileInfo

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(info.lines.enumerated()), id: \.offset) { _, line in
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.teal)
                            Text(line).font(.subheadline).foregroundStyle(Brand.textPrimary)
                            Spacer()
                        }
                        .padding(14)
                        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: Radius.md, style: .continuous).stroke(Brand.hairline) }
                    }
                }
                .padding(16)
            }
            .background(Brand.background.ignoresSafeArea())
            .navigationTitle(info.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}

// MARK: - Motion trend (multi-session comparison from real on-device data)

struct MotionTrendView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.aiService) private var aiService
    @State private var aiVM = AIReviewViewModel()

    private var sessions: [Recording] {
        store.recordings
            .filter { $0.source != .demo && ($0.motionReport?.hasSignal ?? false) }
            .sorted { $0.createdAt < $1.createdAt }
    }
    private var reports: [MotionReport] { sessions.compactMap(\.motionReport) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if sessions.count < 2 {
                    ContentUnavailableView("再录 1 场即可对比",
                        systemImage: "chart.line.uptrend.xyaxis",
                        description: Text("已有 \(sessions.count) 场实测数据，录满 2 场就能看到趋势对比。"))
                        .padding(.top, 40)
                } else {
                    statsGrid
                    barChart
                    if let d = deltaText { deltaRow(d) }
                    aiInsight
                }
            }
            .padding(18)
            .padding(.bottom, 28)
        }
        .background(Brand.background.ignoresSafeArea())
        .navigationTitle("运动趋势")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var statsGrid: some View {
        let avg = reports.map(\.movementIndex).reduce(0, +) / Double(max(1, reports.count))
        let best = reports.map(\.movementIndex).max() ?? 0
        let avgAct = reports.map(\.activityRate).reduce(0, +) / Double(max(1, reports.count))
        let cols = [GridItem(.flexible()), GridItem(.flexible())]
        return LazyVGrid(columns: cols, spacing: 10) {
            statTile("平均跑动强度", "\(Int(avg.rounded()))", "/100", Brand.primary)
            statTile("最高单场", "\(Int(best.rounded()))", "/100", Brand.orange)
            statTile("平均活跃度", "\(Int((avgAct*100).rounded()))", "%", Brand.cyan)
            statTile("实测场次", "\(sessions.count)", "场", Brand.teal)
        }
    }

    private func statTile(_ label: String, _ value: String, _ unit: String, _ tone: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption2.weight(.bold)).foregroundStyle(Brand.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(value).font(.kwilsNumber(24)).foregroundStyle(tone)
                Text(unit).font(.caption.weight(.bold)).foregroundStyle(Brand.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.md, style: .continuous).stroke(Brand.hairline) }
    }

    private var barChart: some View {
        let recent = Array(sessions.suffix(8))
        return VStack(alignment: .leading, spacing: 10) {
            Text("跑动强度走势").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(Array(recent.enumerated()), id: \.element.id) { idx, rec in
                    let m = rec.motionReport ?? MotionReport(durationSeconds: 0, samples: 0, detectionRate: 0, movementIndex: 0, activityRate: 0, horizontalRange: 0, verticalRange: 0, leftRatio: 0, midRatio: 0, rightRatio: 0)
                    let isLast = idx == recent.count - 1
                    VStack(spacing: 6) {
                        Text("\(Int(m.movementIndex.rounded()))")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(isLast ? Brand.primary : Brand.textSecondary)
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isLast ? AnyShapeStyle(Brand.primary) : AnyShapeStyle(Brand.primary.opacity(0.32)))
                            .frame(height: max(8, CGFloat(m.movementIndex / 100) * 120))
                        Text(shortDay(rec.createdAt))
                            .font(.system(size: 9)).foregroundStyle(Brand.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 165, alignment: .bottom)
        }
        .padding(14)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.md, style: .continuous).stroke(Brand.hairline) }
    }

    private var deltaText: String? {
        guard sessions.count >= 2,
              let last = sessions.last?.motionReport,
              let prev = sessions.dropLast().last?.motionReport else { return nil }
        let d = last.movementIndex - prev.movementIndex
        let sign = d >= 0 ? "+" : ""
        let dir = d >= 0 ? "比上一场更投入" : "比上一场略缓"
        return "本场跑动强度 \(sign)\(Int(d.rounded())) · \(dir)"
    }

    private func deltaRow(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: text.contains("+") ? "arrow.up.right.circle.fill" : "arrow.down.right.circle.fill")
                .foregroundStyle(text.contains("+") ? Brand.teal : Brand.orange)
            Text(text).font(.subheadline.weight(.bold)).foregroundStyle(Brand.textPrimary)
            Spacer()
        }
        .padding(14)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.md, style: .continuous).stroke(Brand.hairline) }
    }

    private var trendBrief: String {
        let recent = Array(sessions.suffix(8))
        var lines = ["以下是我最近 \(recent.count) 场羽毛球训练的设备端实测运动数据（按时间先后排列）："]
        for (i, r) in recent.enumerated() {
            guard let m = r.motionReport else { continue }
            var line = "第\(i+1)场（\(r.createdAt.kwilsShortText)）：跑动强度\(Int(m.movementIndex.rounded()))/100，活跃移动\(Int((m.activityRate*100).rounded()))%，横向覆盖\(Int((m.horizontalRange*100).rounded()))%，纵向覆盖\(Int((m.verticalRange*100).rounded()))%，主要\(m.dominantStance)"
            if let s = m.shotCount, s > 0 { line += "，击球约\(s)次" }
            line += "。"
            lines.append(line)
        }
        lines.append("请基于这些真实趋势数据，分析我的进步与不足，并给出下一阶段有针对性的训练重点。")
        return lines.joined(separator: "\n")
    }

    private var aiInsight: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").foregroundStyle(Brand.primary)
                Text("AI 趋势洞察").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                Spacer()
            }
            Text("把这几场的真实数据交给 AI 教练，给出趋势分析与下一步训练重点。")
                .font(.caption).foregroundStyle(Brand.textSecondary)
            Button {
                Task { await aiVM.generate(text: trendBrief, using: aiService) }
            } label: {
                HStack {
                    if aiVM.isLoading { ProgressView().controlSize(.small) }
                    Label(aiVM.result == nil ? "生成趋势洞察" : "重新生成", systemImage: "wand.and.stars")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(Brand.primary).foregroundStyle(Brand.onPrimary)
            .disabled(aiVM.isLoading)

            if let err = aiVM.errorMessage {
                Text(err).font(.caption).foregroundStyle(Brand.orange)
            }
            if let r = aiVM.result {
                VStack(alignment: .leading, spacing: 10) {
                    Text(r.review.summary).font(.subheadline).foregroundStyle(Brand.textSecondary)
                    if !r.review.suggestions.isEmpty {
                        insightList("训练建议", r.review.suggestions, Brand.primary)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("下一阶段重点").font(.caption.weight(.black)).foregroundStyle(Brand.cyan)
                        Text(r.review.nextTrainingFocus).font(.subheadline.weight(.bold)).foregroundStyle(Brand.textPrimary)
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(16)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.md, style: .continuous).stroke(Brand.primary.opacity(0.3)) }
    }

    private func insightList(_ title: String, _ items: [String], _ tone: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.black)).foregroundStyle(tone)
            ForEach(items, id: \.self) { item in
                Label(item, systemImage: "figure.badminton").font(.subheadline).foregroundStyle(Brand.textSecondary)
            }
        }
    }

    private func shortDay(_ date: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "M/d"; return f.string(from: date)
    }
}

// MARK: - 云空间管理(每用户免费 2GB,视频 + 图片统一储存与删除)

struct CloudSpaceSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private enum Filter: String, CaseIterable { case all = "全部", video = "视频", image = "图片" }
    @State private var filter: Filter = .all
    @State private var pendingDelete: CloudFile?
    @State private var photoItem: PhotosPickerItem?
    @State private var uploading = false

    private var files: [CloudFile] {
        switch filter {
        case .all: store.cloudFiles
        case .video: store.cloudFiles.filter(\.isVideo)
        case .image: store.cloudFiles.filter { !$0.isVideo }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    usageCard
                    filterChips
                    if store.isCloudSpaceLoading && store.cloudFiles.isEmpty {
                        ProgressView().frame(maxWidth: .infinity).padding(.vertical, 40)
                    } else if let err = store.cloudSpaceError, store.cloudFiles.isEmpty {
                        EmptyStateCard(icon: "wifi.exclamationmark", title: "云空间加载失败", message: err,
                                       action: { Task { await store.refreshCloudSpace() } }, actionTitle: "重试")
                    } else if files.isEmpty {
                        EmptyStateCard(icon: "icloud", title: "云空间还是空的",
                                       message: "上传录像或图片,随时随地访问",
                                       action: nil, actionTitle: "")
                    } else {
                        LazyVStack(spacing: 10) { ForEach(files) { fileRow($0) } }
                    }
                }
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 28)
            }
            .background(Brand.background.ignoresSafeArea())
            .navigationTitle("云空间")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("完成") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        if uploading { ProgressView() } else { Label("传图", systemImage: "photo.badge.plus") }
                    }
                    .disabled(uploading)
                }
            }
            .task { await store.refreshCloudSpace() }
            .refreshable { await store.refreshCloudSpace() }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task { await uploadPicked(item); photoItem = nil }
            }
            .confirmationDialog(
                "删除「\(pendingDelete?.title ?? "")」?云端文件删除后不可恢复。",
                isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                titleVisibility: .visible
            ) {
                Button("删除", role: .destructive) {
                    if let f = pendingDelete { Task { await store.deleteCloudFile(f) } }
                    pendingDelete = nil
                }
                Button("取消", role: .cancel) { pendingDelete = nil }
            }
        }
    }

    // MARK: 用量

    private var usageCard: some View {
        let u = store.cloudUsage ?? .empty
        let frac = min(1, max(0.015, Double(u.totalBytes) / Double(max(u.quotaBytes, 1))))
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("免费空间", systemImage: "icloud.fill").font(.subheadline.weight(.heavy)).foregroundStyle(.white)
                Spacer()
                Text("\(Self.size(u.totalBytes)) / \(Self.size(u.quotaBytes))")
                    .font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.9))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.22)).frame(height: 10)
                    Capsule().fill(Brand.voltGradient).frame(width: geo.size.width * frac, height: 10)
                }
            }
            .frame(height: 10)
            HStack(spacing: 12) {
                Label("视频 \(u.videoCount) · \(Self.size(u.videoBytes))", systemImage: "film")
                Label("图片 \(u.fileCount) · \(Self.size(u.fileBytes))", systemImage: "photo")
                Spacer()
                Text("剩余 \(Self.size(u.availableBytes))").fontWeight(.bold)
            }
            .font(.caption2).foregroundStyle(.white.opacity(0.85))
        }
        .padding(16)
        .background(Brand.brandGradient, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
    }

    private var filterChips: some View {
        HStack(spacing: 8) {
            ForEach(Filter.allCases, id: \.self) { f in
                let active = filter == f
                Button { withAnimation(.snappy) { filter = f } } label: {
                    Text(f.rawValue).font(.subheadline.weight(.bold))
                        .foregroundStyle(active ? .white : Brand.textSecondary)
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(active ? AnyShapeStyle(Brand.brandGradient) : AnyShapeStyle(Brand.surface), in: Capsule())
                        .overlay { if !active { Capsule().stroke(Brand.hairline) } }
                }.buttonStyle(BentoPress())
            }
            Spacer()
        }
    }

    // MARK: 文件行

    private func fileRow(_ file: CloudFile) -> some View {
        HStack(spacing: 12) {
            CloudFileThumb(file: file)
            VStack(alignment: .leading, spacing: 4) {
                Text(file.title).font(.subheadline.weight(.semibold)).foregroundStyle(Brand.textPrimary).lineLimit(1)
                HStack(spacing: 6) {
                    Text(file.isVideo ? "视频" : "图片")
                        .font(.system(size: 10, weight: .heavy)).foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(file.isVideo ? Brand.primary : Brand.teal, in: Capsule())
                    Text(Self.size(file.sizeBytes)).font(.caption2).foregroundStyle(Brand.textSecondary)
                    Text(file.createdAt.formatted(.dateTime.month().day())).font(.caption2).foregroundStyle(Brand.textTertiary)
                }
            }
            Spacer(minLength: 0)
            Button { pendingDelete = file } label: {
                Image(systemName: "trash").font(.subheadline).foregroundStyle(Brand.danger)
                    .frame(width: 36, height: 36).background(Brand.danger.opacity(0.1), in: Circle())
            }.buttonStyle(.plain)
        }
        .padding(10)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.md, style: .continuous).stroke(Brand.hairline) }
    }

    // MARK: 上传

    private func uploadPicked(_ item: PhotosPickerItem) async {
        uploading = true
        defer { uploading = false }
        guard let data = try? await item.loadTransferable(type: Data.self), !data.isEmpty else {
            store.notice = "读取相册图片失败"; return
        }
        // 简单嗅探格式(相册导出多为 JPEG/PNG/HEIC)
        let mime: String
        if data.starts(with: [0xFF, 0xD8]) { mime = "image/jpeg" }
        else if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { mime = "image/png" }
        else { mime = "image/heic" }
        let name = "相册图片 \(Date().formatted(.dateTime.month().day().hour().minute()))"
        await store.uploadImageToCloud(data: data, mimeType: mime, title: name)
    }

    static func size(_ bytes: Int) -> String {
        if bytes >= 1_073_741_824 { return String(format: "%.2f GB", Double(bytes) / 1_073_741_824) }
        if bytes >= 1_048_576 { return String(format: "%.1f MB", Double(bytes) / 1_048_576) }
        if bytes >= 1024 { return String(format: "%.0f KB", Double(bytes) / 1024) }
        return "\(bytes) B"
    }
}

/// 缩略图:视频走公开封面 URL;图片带鉴权拉取。
private struct CloudFileThumb: View {
    @Environment(AppStore.self) private var store
    let file: CloudFile
    @State private var imageData: Data?

    var body: some View {
        Group {
            if file.isVideo {
                AsyncImage(url: APIClient.absoluteURL(for: file.thumbUrl)) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() } else { placeholder }
                }
            } else if let imageData, let ui = UIImage(data: imageData) {
                Image(uiImage: ui).resizable().scaledToFill()
            } else {
                placeholder.task { imageData = await store.cloudImageData(file) }
            }
        }
        .frame(width: 56, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var placeholder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.surfaceAlt)
            Image(systemName: file.isVideo ? "film" : "photo")
                .font(.subheadline).foregroundStyle(Brand.textTertiary)
        }
    }
}
