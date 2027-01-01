import AVFoundation
import AVKit
import SwiftUI

// ============================================================================
// Kwils Player — 自有播放器(非系统外观)
// 控制条 / 时间轴 / 标记轨 / 速率 / 清晰度 / 逐帧 / AB 循环 / PiP / 多机位切换。
// 真实 AVPlayer 播放;无本地源时优雅降级展示时间轴与标记。
// ============================================================================

@MainActor
@Observable
final class KwilsPlayerModel {
    let asset: RecordingAsset
    var sources: [MediaPlaybackSource]
    var currentSource: MediaPlaybackSource?

    private(set) var player = AVPlayer()
    var isPlaying = false
    var current: TimeInterval = 0
    var duration: TimeInterval {
        didSet {
            if duration != oldValue { refreshHits() }
        }
    }
    var rate: Float = 1.0
    var hasPlayableSource: Bool

    // AB 循环
    var loopA: TimeInterval?
    var loopB: TimeInterval?

    // 记分事件时间轴（只读消费 SessionAnalysis）
    private(set) var scoreTimelineState: ReplayScoreTimelineLoadState = .loading
    private(set) var momentumGames: [ReplayMomentumGame] = []
    private var hitCandidates: [ReplayHitCandidate] = []
    private(set) var hits: [ReplayHitTimelineItem] = []

    private func refreshHits() {
        hits = ReplayHitTimelineBuilder.build(from: hitCandidates, playbackDuration: duration)
    }

    // 回放回合列表与筛选（复用同一份 SessionAnalysis 投影）
    private(set) var rallyListState: ReplayRallyListLoadState = .loading
    private(set) var rallyStatisticsState: ReplayRallyStatisticsLoadState = .loading

    var scoreTimeline: ReplayScoreTimeline? {
        if case .loaded(let timeline) = scoreTimelineState, !timeline.isEmpty {
            return timeline
        }
        return nil
    }

    var activeScoreItem: ReplayScoreEventItem? {
        scoreTimeline?.activeItem(at: current)
    }

    var rallyList: ReplayRallyList? {
        if case .loaded(let list) = rallyListState, !list.isEmpty {
            return list
        }
        return nil
    }

    var activeRally: ReplayRallyItem? {
        rallyList?.activeRally(at: current)
    }

    private let analysisReader: any SessionAnalysisReading
    private var pendingInitialSeekTime: TimeInterval?
    private var timeObserver: Any?

    init(
        asset: RecordingAsset,
        sources: [MediaPlaybackSource],
        initialSeekTime: TimeInterval? = nil,
        analysisReader: any SessionAnalysisReading = LocalSessionAnalysisReader()
    ) {
        self.asset = asset
        self.sources = sources
        self.duration = asset.duration
        self.analysisReader = analysisReader
        let initialSource = sources.first(where: { $0.isDefault }) ?? sources.first
        self.currentSource = initialSource
        self.hasPlayableSource = asset.localURL != nil || initialSource != nil
        configure()
        if let initialSeekTime {
            let safeTarget = initialSeekTime.isFinite ? max(0, initialSeekTime) : 0
            if duration <= 0 {
                pendingInitialSeekTime = safeTarget
            }
            seek(to: safeTarget)
        }
    }

    private func configure() {
        guard let url = playableURL() else { hasPlayableSource = false; return }
        hasPlayableSource = true
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        observePlayback()
    }

    private var rateObserver: NSKeyValueObservation?

    func observePlayback() {
        guard timeObserver == nil else { return }
        rateObserver = player.observe(\.rate, options: [.initial, .new]) { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                self.isPlaying = self.player.rate != 0
            }
        }
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.2, preferredTimescale: 600), queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.current = time.seconds
                if let b = self.loopB, let a = self.loopA, self.current >= b { self.seek(to: a) }
                if let d = self.player.currentItem?.duration.seconds, d.isFinite, d > 0 {
                    self.duration = d
                    if let pendingSeek = self.pendingInitialSeekTime {
                        self.pendingInitialSeekTime = nil
                        self.seek(to: pendingSeek)
                    }
                }
            }
        }
    }

    private func playableURL() -> URL? {
        if let local = asset.localURL, FileManager.default.fileExists(atPath: local.path) { return local }
        if let s = currentSource, let u = URL(string: s.url), u.scheme != nil { return u }
        return nil
    }

    func togglePlay() {
        guard hasPlayableSource else { return }
        if isPlaying { player.pause() } else { player.playImmediately(atRate: rate) }
        isPlaying.toggle()
    }

    func seek(to t: TimeInterval) {
        let clamped = ReplayScoreTimelineBuilder.clampedSeekTime(for: t, duration: duration)
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        current = clamped
    }

    func loadScoreTimeline() async {
        momentumGames = []
        hitCandidates = []
        hits = []
        scoreTimelineState = .loading
        rallyListState = .loading
        rallyStatisticsState = .loading
        let outcome = await analysisReader.loadAnalysis(for: asset)
        guard !Task.isCancelled else { return }
        switch outcome {
        case .loaded(let analysis, _):
            let timeline = ReplayScoreTimelineBuilder.build(from: analysis)
            if asset.sessionID == nil || asset.sessionID == analysis.sessionId {
                hitCandidates = ReplayHitTimelineBuilder.candidates(sessionID: analysis.sessionId, events: analysis.events)
                refreshHits()
                let scores = analysis.events.allSatisfy { $0.sessionId == analysis.sessionId }
                    ? timeline
                    : ReplayScoreTimelineBuilder.build(from: analysis.events.filter { $0.sessionId == analysis.sessionId })
                momentumGames = ReplayMomentumGame.project(scores)
            }
            let statistics = ReplayRallyStatistics.summarize(sessionID: analysis.sessionId, events: analysis.events)
            scoreTimelineState = .loaded(timeline)
            rallyListState = .loaded(
                ReplayRallyListBuilder.build(from: timeline, events: analysis.events, statistics: statistics)
            )
            rallyStatisticsState = .loaded(statistics)
        case .missing:
            scoreTimelineState = .loaded(.empty)
            rallyListState = .loaded(.empty)
            rallyStatisticsState = .empty
        case .failed(let error):
            let message = error.errorDescription ?? "无法读取本场记分记录，请稍后重试。"
            scoreTimelineState = .failed(message)
            rallyListState = .failed(message)
            rallyStatisticsState = .failed
        }
    }

    func jumpToHit(_ hit: ReplayHitTimelineItem) {
        let target = hit.playbackSeekSeconds
        if let a = loopA, let b = loopB, target < a || target >= b { clearLoop() }
        pendingInitialSeekTime = nil
        seek(to: target)
        if hasPlayableSource, !isPlaying { togglePlay() }
    }

    func jumpToRally(_ rally: ReplayRallyItem) {
        seek(to: rally.playbackSeekSeconds)
        if hasPlayableSource, !isPlaying {
            togglePlay()
        }
    }

    func jumpToScoreEvent(_ item: ReplayScoreEventItem) {
        if let a = loopA, let b = loopB, item.timestampSeconds < a || item.timestampSeconds >= b {
            clearLoop()
        }
        pendingInitialSeekTime = nil
        seek(to: item.timestampSeconds)
        if hasPlayableSource, !isPlaying {
            togglePlay()
        }
    }

    func jumpToScoringRun(_ run: ReplayScoringRun) {
        seek(to: run.startSeconds)
        if hasPlayableSource, !isPlaying {
            togglePlay()
        }
    }

    func skip(_ delta: TimeInterval) { seek(to: current + delta) }

    func stepFrames(_ frames: Int) {
        player.pause(); isPlaying = false
        if let item = player.currentItem, item.canStepForward || item.canStepBackward {
            item.step(byCount: frames)
        } else {
            seek(to: current + Double(frames) / 30.0)
        }
    }

    func setRate(_ r: Float) {
        rate = r
        if isPlaying { player.rate = r }
    }

    func switchAngle(to source: MediaPlaybackSource) {
        currentSource = source
        let wasPlaying = isPlaying
        let t = current
        configure()
        seek(to: t)
        if wasPlaying { player.playImmediately(atRate: rate); isPlaying = true }
    }

    func markA() { loopA = current }
    func markB() { loopB = current }
    func clearLoop() { loopA = nil; loopB = nil }

    func teardown() {
        if let timeObserver { player.removeTimeObserver(timeObserver); self.timeObserver = nil }
        rateObserver = nil
        player.pause()
        isPlaying = false
    }
}

// MARK: - AVPlayerLayer 宿主

private final class PlayerLayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer? { layer as? AVPlayerLayer }
}

private struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    let pip: ReplayPictureInPicture
    func makeUIView(context: Context) -> PlayerLayerUIView {
        let v = PlayerLayerUIView()
        if let layer = v.playerLayer {
            layer.player = player
            layer.videoGravity = .resizeAspect
            Task { @MainActor [weak layer] in
                if let layer { pip.attach(layer) }
            }
        }
        v.backgroundColor = .black
        return v
    }
    func updateUIView(_ uiView: PlayerLayerUIView, context: Context) {
        uiView.playerLayer?.player = player
    }
}

// MARK: - 主视图

struct KwilsPlayerView: View {
    @Environment(MediaStore.self) private var media
    @State private var model: KwilsPlayerModel
    @StateObject private var pip = ReplayPictureInPicture()
    @State private var showControls = true
    @State private var openEditor = false

    init(
        asset: RecordingAsset,
        sources: [MediaPlaybackSource],
        initialSeekTime: TimeInterval? = nil,
        analysisReader: any SessionAnalysisReading = LocalSessionAnalysisReader()
    ) {
        _model = State(initialValue: KwilsPlayerModel(
            asset: asset,
            sources: sources,
            initialSeekTime: initialSeekTime,
            analysisReader: analysisReader
        ))
    }

    private var markers: [MediaMarker] { model.asset.markers.sorted { $0.time < $1.time } }

    var body: some View {
        VStack(spacing: 0) {
            videoArea
            timelineArea
            Spacer(minLength: 0)
        }
        .background(Brand.background.ignoresSafeArea())
        .navigationTitle("Kwils 播放器")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: model.asset.id) { await model.loadScoreTimeline() }
        .onAppear {
            model.observePlayback()
            pip.appear()
        }
        .onDisappear {
            model.teardown()
            pip.disappear()
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { openEditor = true } label: { Label("剪辑", systemImage: "slider.horizontal.below.rectangle") }
            }
        }
        .navigationDestination(isPresented: $openEditor) {
            KwilsEditorView(assetID: model.asset.id)
        }
    }

    // MARK: 视频区
    private var videoArea: some View {
        ZStack {
            Rectangle().fill(.black)
            if model.hasPlayableSource {
                PlayerSurface(player: model.player, pip: pip)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "icloud.and.arrow.down").font(.largeTitle).foregroundStyle(.white.opacity(0.7))
                    Text("源文件不在本机").font(.subheadline).foregroundStyle(.white.opacity(0.8))
                    Text("时间轴与标记可预览;下载或同步后可播放").font(.caption2).foregroundStyle(.white.opacity(0.5))
                }
            }
            VStack {
                if let timeline = model.scoreTimeline {
                    HStack {
                        ReplayScoreLiveHUDView(timeline: timeline, activeItem: model.activeScoreItem)
                        Spacer(minLength: 0)
                    }
                    .padding(Space.sm)
                }
                Spacer()
                if showControls { controlBar.transition(.move(edge: .bottom).combined(with: .opacity)) }
            }
        }
        .frame(height: 240)
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.snappy) { showControls.toggle() } }
        .clipped()
    }

    private var controlBar: some View {
        VStack(spacing: 8) {
            // 进度条 + 标记点
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.25)).frame(height: 4)
                    Capsule().fill(Brand.lime).frame(width: progressWidth(geo.size.width), height: 4)
                    ForEach(markers) { m in
                        Circle().fill(color(for: m.kind)).frame(width: 7, height: 7)
                            .offset(x: position(m.time, geo.size.width) - 3.5)
                    }
                    if let timeline = model.scoreTimeline {
                        ForEach(timeline.items) { item in
                            if let progress = ReplayScoreTimelineBuilder.markerProgress(
                                for: item.timestampSeconds,
                                duration: model.duration
                            ) {
                                let diameter: CGFloat = item.isCritical ? 8 : 5
                                Circle()
                                    .fill(
                                        item.isCritical
                                            ? ReplayScoreTagStyle.color(for: item.primaryCriticalTag?.kind ?? .scoringRun)
                                            : Brand.lime
                                    )
                                    .frame(width: diameter, height: diameter)
                                    .offset(x: geo.size.width * CGFloat(progress) - diameter / 2)
                            }
                        }
                    }
                    if let a = model.loopA {
                        Rectangle().fill(Brand.cyanBrand.opacity(0.3))
                            .frame(width: max(2, position(model.loopB ?? model.current, geo.size.width) - position(a, geo.size.width)), height: 10)
                            .offset(x: position(a, geo.size.width))
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    let ratio = max(0, min(1, v.location.x / geo.size.width))
                    model.seek(to: ratio * model.duration)
                })
            }
            .frame(height: 12)

            HStack(spacing: 16) {
                Text(timeText(model.current)).font(.caption2.monospacedDigit()).foregroundStyle(.white)
                Spacer()
                Button { model.stepFrames(-1) } label: { Image(systemName: "backward.frame.fill") }
                Button { model.skip(-5) } label: { Image(systemName: "gobackward.5") }
                Button { model.togglePlay() } label: {
                    Image(systemName: model.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 38))
                }
                Button { model.skip(5) } label: { Image(systemName: "goforward.5") }
                Button { model.stepFrames(1) } label: { Image(systemName: "forward.frame.fill") }
                Spacer()
                Text(timeText(model.duration)).font(.caption2.monospacedDigit()).foregroundStyle(.white)
            }
            .font(.title3)
            .foregroundStyle(.white)
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom))
    }

    // MARK: 时间轴 / 标记轨 / 工具
    private var timelineArea: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    speedMenu
                    qualityMenu
                    if model.sources.count > 1 { angleMenu }
                    Spacer()
                    pipButton
                }
                if let reason = pipReason {
                    Text(reason).font(.caption).foregroundStyle(Brand.textSecondary)
                }
                abLoopRow
                hitTimeline
                ReplayRallyStatisticsSection(state: model.rallyStatisticsState, isOnline: media.isOnline) {
                    Task { await model.loadScoreTimeline() }
                }
                ReplayMomentumSection(
                    state: model.scoreTimelineState,
                    games: model.momentumGames,
                    duration: model.duration,
                    onSelect: { item in model.jumpToScoreEvent(item) },
                    onRetry: { Task { await model.loadScoreTimeline() } }
                )
                ReplayRallyListSectionView(
                    state: model.rallyListState,
                    activeRallyID: model.activeRally?.id,
                    onSelectRally: { rally in model.jumpToRally(rally) },
                    onRetry: { Task { await model.loadScoreTimeline() } }
                )
                ReplayScoreTimelineSectionView(
                    state: model.scoreTimelineState,
                    activeEventID: model.activeScoreItem?.id,
                    onSelectEvent: { item in model.jumpToScoreEvent(item) },
                    onSelectRun: { run in model.jumpToScoringRun(run) },
                    onRetry: { Task { await model.loadScoreTimeline() } }
                )
                markerList
            }
            .padding(16)
        }
    }

    private var hitTimeline: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("击球候选（测试版）")
                .font(.subheadline.bold()).foregroundStyle(Brand.textPrimary)
            switch model.scoreTimelineState {
            case .loading:
                ProgressView("正在读取击球候选")
            case .failed:
                Button("无法读取击球候选，点击重试") {
                    Task { await model.loadScoreTimeline() }
                }
                .frame(minHeight: 44)
            case .loaded:
                if model.hits.isEmpty {
                    Text(media.isOnline ? "暂无可定位的击球候选" : "离线 · 本机暂无可定位的击球候选")
                        .font(.caption).foregroundStyle(Brand.textSecondary)
                } else {
                    hitTrack
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 8) {
                            ForEach(model.hits) { hit in
                                Button { model.jumpToHit(hit) } label: {
                                    Label(hit.timeLabel, systemImage: "play.circle")
                                        .font(.callout.monospacedDigit())
                                        .foregroundStyle(Brand.textPrimary)
                                        .padding(.horizontal, 12)
                                        .frame(minWidth: 44, minHeight: 44)
                                        .background(Brand.surface, in: Capsule())
                                }
                                .accessibilityLabel("跳到击球候选 \(hit.timeLabel)")
                            }
                        }
                    }
                }
            }
        }
    }

    // Separate tap lane keeps the player's continuous scrub gesture intact.
    private var hitTrack: some View {
        GeometryReader { geo in
            let width = max(0, geo.size.width - 12)
            ZStack(alignment: .leading) {
                Capsule().fill(Brand.hairline).frame(height: 4)
                Path { path in
                    for hit in model.hits {
                        let x = position(hit.playbackSeekSeconds, width)
                        path.addEllipse(in: CGRect(x: x, y: 16, width: 12, height: 12))
                    }
                }
                .fill(Brand.statusInfo)
                Rectangle().fill(Brand.textPrimary)
                    .frame(width: 2, height: 22)
                    .offset(x: progressWidth(width) + 5)
            }
            .contentShape(Rectangle())
            .onTapGesture { location in
                guard width > 0 else { return }
                let scale = model.duration / Double(width)
                if let hit = ReplayHitTimelineBuilder.nearest(
                    in: model.hits, at: Double(location.x - 6) * scale, tolerance: 22 * scale
                ) {
                    model.jumpToHit(hit)
                }
            }
        }
        .frame(height: 44)
        .accessibilityHidden(true)
    }

    private var speedMenu: some View {
        Menu {
            ForEach([0.25, 0.5, 1.0, 1.5, 2.0, 3.0], id: \.self) { r in
                Button("\(r, specifier: "%.2g")x") { model.setRate(Float(r)) }
            }
        } label: { pill(String(format: "%.2gx", Double(model.rate)), "speedometer") }
    }

    private var qualityMenu: some View {
        Menu {
            ForEach(model.sources) { s in
                Button(s.qualityLabel) { model.switchAngle(to: s) }
            }
            if model.sources.isEmpty { Text("自动") }
        } label: { pill(model.currentSource?.qualityLabel ?? "自动", "rectangle.on.rectangle") }
    }

    private var angleMenu: some View {
        Menu {
            ForEach(model.sources) { s in
                Button(s.angleID ?? s.qualityLabel) { model.switchAngle(to: s) }
            }
        } label: { pill("机位", "camera.on.rectangle") }
    }

    private var pipReason: String? {
        if case .unavailable(let reason) = pip.state(hasSource: model.hasPlayableSource) {
            return reason
        }
        return pip.message
    }

    private var pipButton: some View {
        let state = pip.state(hasSource: model.hasPlayableSource)
        return Button { pip.toggle() } label: {
            pill(state.title, state == .active ? "pip.exit" : "pip.enter")
        }
        .disabled(!state.enabled)
        .opacity(state.enabled ? 1 : 0.5)
        .accessibilityHint(pipReason ?? "")
    }

    private var abLoopRow: some View {
        HStack(spacing: 8) {
            Text("AB 循环").font(.caption.weight(.bold)).foregroundStyle(Brand.textSecondary)
            Button("设 A") { model.markA() }.buttonStyle(.bordered)
            Button("设 B") { model.markB() }.buttonStyle(.bordered)
            Button("清除") { model.clearLoop() }.buttonStyle(.bordered)
            Spacer()
            if let a = model.loopA, let b = model.loopB {
                Text("\(timeText(a)) – \(timeText(b))").font(.caption2.monospacedDigit()).foregroundStyle(Brand.cyanBrand)
            }
        }
        .font(.caption)
    }

    private var markerList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("标记 / 回合 / AI 事件 (\(markers.count))").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
            if markers.isEmpty {
                Text("暂无标记。录制时打的回合/比分/高光,以及 AI 事件都会显示在这里。")
                    .font(.caption).foregroundStyle(Brand.textTertiary)
            } else {
                ForEach(markers) { m in
                    Button { model.seek(to: m.time); if !model.isPlaying { model.togglePlay() } } label: {
                        HStack(spacing: 10) {
                            Circle().fill(color(for: m.kind)).frame(width: 8, height: 8)
                            Text(m.label).font(.caption.weight(.semibold)).foregroundStyle(Brand.textPrimary)
                            Spacer()
                            Text(timeText(m.time)).font(.caption2.monospacedDigit()).foregroundStyle(Brand.textTertiary)
                        }
                        .padding(.vertical, 9).padding(.horizontal, 12)
                        .background(Brand.surface, in: RoundedRectangle(cornerRadius: 12))
                        .overlay { RoundedRectangle(cornerRadius: 12).stroke(Brand.hairline) }
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: helpers
    private func pill(_ text: String, _ icon: String) -> some View {
        HStack(spacing: 5) { Image(systemName: icon); Text(text) }
            .font(.caption.weight(.bold)).foregroundStyle(Brand.textPrimary)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Brand.surface, in: Capsule()).overlay { Capsule().stroke(Brand.hairline) }
    }
    private func progressWidth(_ w: CGFloat) -> CGFloat { model.duration > 0 ? w * CGFloat(model.current / model.duration) : 0 }
    private func position(_ t: TimeInterval, _ w: CGFloat) -> CGFloat { model.duration > 0 ? w * CGFloat(t / model.duration) : 0 }
    private func timeText(_ t: TimeInterval) -> String { let s = max(0, Int(t.rounded())); return String(format: "%02d:%02d", s/60, s%60) }
    private func color(for kind: MediaMarker.Kind) -> Color {
        switch kind {
        case .highlight: Brand.lime; case .score: Brand.danger; case .aiEvent: Brand.cyanBrand
        case .rallyStart, .rallyEnd: Brand.sport; case .fault: Brand.danger; default: Brand.teal
        }
    }
}
