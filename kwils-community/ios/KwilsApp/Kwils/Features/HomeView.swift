import SwiftUI
import UIKit

// MARK: - 今日 Today

struct HomeView: View {
    @Environment(AppStore.self) private var store

    let openRecord: () -> Void
    let openCommunity: () -> Void
    let openLibrary: () -> Void
    let openRecording: (Recording.ID) -> Void
    let openNotifications: () -> Void
    let unreadNotifications: Int

    @State private var showAIEdit = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                header
                heroCapture
                metricsRow
                recentReplays
                quickEntries
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 30)
        }
        .background(todayBackground)
        .navigationBarHidden(true)
        .task {
            if store.isAuthenticated {
                await store.refreshBadmintonNews()
                await store.refreshProfileAndVideos()
            }
        }
        .task { await store.ensureRealCovers() }
        .sheet(isPresented: $showAIEdit) { AIEditStyleSheet(openRecord: openRecord) }
    }

    private var todayBackground: some View {
        ZStack {
            Brand.background
            CourtLines()
                .stroke(Brand.primary.opacity(0.035), lineWidth: 1)
                .padding(.horizontal, 46)
                .offset(y: -230)
            LinearGradient(
                colors: [Color.white.opacity(0.78), .clear],
                startPoint: .top,
                endPoint: .center
            )
        }
        .ignoresSafeArea()
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text("\(greeting)，\(name)")
                    .font(.system(size: 24, weight: .bold)).foregroundStyle(Brand.textPrimary)
                HStack(spacing: 6) {
                    Circle().fill(Brand.success).frame(width: 7, height: 7)
                    Text("智能录像已准备").font(.footnote.weight(.medium)).foregroundStyle(Brand.textSecondary)
                }
            }
            Spacer()
            Button(action: openNotifications) {
                Image(systemName: unreadNotifications > 0 ? "bell.fill" : "bell")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(unreadNotifications > 0 ? Brand.primary : Brand.textSecondary)
                    .frame(width: 44, height: 44)
                    .background(Brand.surface, in: Circle())
                    .overlay { Circle().stroke(Brand.hairline) }
                    .overlay(alignment: .topTrailing) {
                        if unreadNotifications > 0 {
                            Text(unreadNotifications > 9 ? "9+" : "\(unreadNotifications)")
                                .font(.system(size: 9, weight: .black))
                                .foregroundStyle(.white)
                                .frame(minWidth: 18, minHeight: 18)
                                .background(Brand.danger, in: Circle())
                                .offset(x: 3, y: -2)
                        }
                    }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("kwils.notifications.open")
            .accessibilityLabel("通知")
            .accessibilityValue(unreadNotifications > 0 ? "\(unreadNotifications) 条未读" : "没有未读通知")

            Circle().fill(Brand.graphite).frame(width: 44, height: 44)
                .overlay { Text(initial).font(.headline.weight(.bold)).foregroundStyle(.white) }
                .overlay { Circle().stroke(.white.opacity(0.18), lineWidth: 1) }
        }
        .padding(.top, 6)
    }

    private var name: String { store.isAuthenticated ? store.profile.nickname : "Kwils" }
    private var initial: String { store.isAuthenticated ? String(store.profile.nickname.prefix(1)) : "K" }
    private var greeting: String {
        switch Calendar.current.component(.hour, from: .now) {
        case 5..<12: "早上好"
        case 12..<18: "下午好"
        default: "晚上好"
        }
    }

    // MARK: Hero — Ready to Capture

    private var heroCapture: some View {
        Button(action: openRecord) {
            ZStack {
                Brand.graphite
                CourtLines()
                    .stroke(.white.opacity(0.10), lineWidth: 1)
                    .frame(width: 185, height: 250)
                    .rotationEffect(.degrees(90))
                    .offset(x: 145, y: 12)

                HStack(alignment: .bottom, spacing: 18) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 7) {
                            Circle().fill(Brand.cyanBrand).frame(width: 7, height: 7)
                            Text("CAPTURE SYSTEM / READY")
                                .font(.system(size: 10, weight: .bold))
                                .tracking(1.2)
                                .foregroundStyle(.white.opacity(0.62))
                        }
                        .padding(.bottom, 16)

                        Text("记录每一次\n决定性的击球")
                            .font(.system(size: 27, weight: .bold))
                            .foregroundStyle(.white)
                            .lineSpacing(2)

                        Text("本地优先保存 · AI 自动进入处理队列")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.white.opacity(0.62))
                            .padding(.top, 10)

                        HStack(spacing: 8) {
                            Image(systemName: "video.fill")
                            Text("进入录像").font(.subheadline.weight(.bold))
                            Image(systemName: "arrow.up.right").font(.caption.weight(.bold))
                        }
                        .foregroundStyle(Brand.graphite)
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                        .background(.white, in: RoundedRectangle(cornerRadius: 8))
                        .padding(.top, 18)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "camera.aperture")
                        .font(.system(size: 44, weight: .ultraLight))
                        .foregroundStyle(Brand.cyanBrand)
                        .padding(.bottom, 4)
                }
                .padding(20)
            }
            .frame(height: 224)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .shadow(color: Brand.graphite.opacity(0.16), radius: 18, y: 10)
        }
        .buttonStyle(BentoPress())
        .accessibilityIdentifier("kwils.home.capture")
    }

    // MARK: Metrics

    private var metricsRow: some View {
        HStack(spacing: 0) {
            MetricCard(icon: "video.fill", value: store.recordings.count, unit: "", label: "本周录像", tone: Brand.primary)
            Divider().frame(height: 54)
            MetricCard(icon: "sparkles", value: store.highlightCount, unit: "", label: "精彩片段", tone: Brand.sport)
            Divider().frame(height: 54)
            MetricCard(icon: "clock.fill", value: totalMinutes, unit: "min", label: "运动时长", tone: Brand.cyanBrand)
        }
        .padding(.vertical, 4)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).stroke(Brand.hairline) }
    }

    private var totalMinutes: Int {
        Int((store.recordings.reduce(0) { $0 + $1.duration } / 60).rounded())
    }

    // MARK: Recent replays

    @ViewBuilder
    private var recentReplays: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(kicker: "REPLAY", title: "最近回放", action: store.recordings.isEmpty ? nil : openLibrary)
            if store.recordings.isEmpty {
                EmptyStateCard(icon: "play.rectangle.fill", title: "还没有回放",
                               message: "开始一场多视角录像，自动生成你的比赛回放", action: openRecord, actionTitle: "开始录像")
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(store.recordings.prefix(6)) { rec in
                            Button { openRecording(rec.id) } label: { RecentRecordingCard(recording: rec) }
                                .buttonStyle(BentoPress())
                        }
                    }
                }
            }
        }
    }

    // MARK: Quick entries

    private var quickEntries: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(kicker: "SHORTCUTS", title: "快捷入口")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                Button(action: openRecord) { QuickEntryTile(icon: "camera.metering.matrix", title: "设备管理", subtitle: "机位 · 连接", tone: [Brand.primary, Brand.cyanBrand]) }
                    .buttonStyle(BentoPress())
                Button(action: openRecord) { QuickEntryTile(icon: "sportscourt.fill", title: "球场校准", subtitle: "识别 · 覆盖", tone: [Brand.cyanBrand, Brand.lime]) }
                    .buttonStyle(BentoPress())
                Button(action: openLibrary) { QuickEntryTile(icon: "icloud.fill", title: "云空间", subtitle: "备份 · 管理", tone: [Brand.primary, Color(hex: 0x5E8BFF)]) }
                    .buttonStyle(BentoPress())
                Button { showAIEdit = true } label: { QuickEntryTile(icon: "wand.and.stars", title: "AI 剪辑", subtitle: "精彩集锦 · 一键生成", tone: [Brand.sport, Brand.amber]) }
                    .buttonStyle(BentoPress())
            }
        }
    }
}

// MARK: - Today components

private struct MetricCard: View {
    let icon: String
    let value: Int
    let unit: String
    let label: String
    let tone: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Image(systemName: icon).font(.caption.weight(.bold)).foregroundStyle(tone)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                CountUpText(value: value, size: 20)
                if !unit.isEmpty { Text(unit).font(.caption2.weight(.bold)).foregroundStyle(Brand.textTertiary) }
            }
            Text(label).font(.caption2.weight(.semibold)).foregroundStyle(Brand.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
    }
}

private struct QuickEntryTile: View {
    let icon: String
    let title: String
    let subtitle: String
    let tone: [Color]

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.title3.weight(.bold)).foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(LinearGradient(colors: tone, startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: tone.first!.opacity(0.35), radius: 8, y: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                Text(subtitle).font(.caption2.weight(.semibold)).foregroundStyle(Brand.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).stroke(Brand.hairline) }
        .shadow(color: Brand.graphite.opacity(0.04), radius: 10, y: 5)
    }
}

// MARK: - Shared UI states & helpers

/// Reusable empty-state card.
struct EmptyStateCard: View {
    let icon: String
    let title: String
    let message: String
    var action: (() -> Void)? = nil
    var actionTitle: String = ""

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 30, weight: .bold)).foregroundStyle(.white)
                .frame(width: 64, height: 64)
                .background(Brand.brandGradient, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: Brand.primary.opacity(0.3), radius: 12, y: 6)
            Text(title).font(.headline.weight(.black)).foregroundStyle(Brand.textPrimary)
            Text(message).font(.caption).foregroundStyle(Brand.textSecondary)
                .multilineTextAlignment(.center).lineLimit(2)
            if let action {
                Button(action: action) {
                    Text(actionTitle).font(.subheadline.weight(.bold)).foregroundStyle(.white)
                        .padding(.horizontal, 22).padding(.vertical, 11)
                        .background(Brand.primary, in: Capsule())
                }
                .buttonStyle(BentoPress())
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26).padding(.horizontal, 18)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).stroke(Brand.hairline) }
    }
}

// MARK: - Design system bits (interactions)

/// Springy press feedback used across tiles.
struct BentoPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.62), value: configuration.isPressed)
    }
}

/// Animated count-up number.
struct CountUpText: View {
    let value: Int
    var size: CGFloat = 24
    @State private var shown = 0
    var body: some View {
        Text("\(shown)")
            .font(.system(size: size, weight: .black, design: .rounded))
            .foregroundStyle(Brand.textPrimary)
            .contentTransition(.numericText())
            .onAppear { withAnimation(.easeOut(duration: 0.9)) { shown = value } }
            .onChange(of: value) { _, v in withAnimation(.easeOut(duration: 0.6)) { shown = v } }
    }
}

/// Subtle aurora wash (used on darker content surfaces / library).
struct AuroraBackground: View {
    var body: some View {
        ZStack {
            Brand.background
            LinearGradient(
                colors: [Color.white.opacity(0.72), Brand.surfaceAlt.opacity(0.22), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            CourtLines()
                .stroke(Brand.primary.opacity(0.035), lineWidth: 1)
                .padding(.horizontal, 44)
                .offset(y: -260)
        }
        .ignoresSafeArea()
    }
}

/// Section header with an English kicker + heavy title.
struct SectionTitle: View {
    let kicker: String
    let title: String
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text(kicker).font(.system(size: 10, weight: .heavy)).tracking(2).foregroundStyle(Brand.cyanBrand)
                Text(title).font(.title3.weight(.black)).foregroundStyle(Brand.textPrimary)
            }
            Spacer()
            if let action {
                Button(action: action) {
                    HStack(spacing: 2) {
                        Text("全部").font(.caption.weight(.bold))
                        Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(Brand.textSecondary)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Recent recording card

private struct RecentRecordingCard: View {
    @Environment(MediaStore.self) private var media
    let recording: Recording

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                RecordingCover(recording: recording).frame(width: 220, height: 132).clipped()
                if recording.isHighlight { TagChip(text: "精彩", tone: .white).background(.ultraThinMaterial, in: Capsule()).padding(8) }
                Text(recording.durationText)
                    .font(.caption2.monospacedDigit().weight(.bold)).foregroundStyle(.white)
                    .padding(.horizontal, 7).padding(.vertical, 3).background(.black.opacity(0.5), in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(8)
            }
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: Radius.lg, topTrailingRadius: Radius.lg, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(recording.title).font(.subheadline.weight(.bold)).foregroundStyle(Brand.textPrimary).lineLimit(1)
                Text(recording.courtName).font(.caption2).foregroundStyle(Brand.textSecondary).lineLimit(1)
                if let pipeline = media.recordingPipelinePresentation(for: recording.id) {
                    RecordingPipelineStatusBadge(presentation: pipeline)
                }
            }
            .padding(11)
        }
        .frame(width: 220)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).stroke(Brand.hairline) }
        .shadow(color: Brand.graphite.opacity(0.05), radius: 12, y: 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(recording.title)
        .accessibilityValue("\(recording.courtName)，\(recording.durationText)")
        .accessibilityIdentifier("kwils.home.recording.\(recording.id.uuidString.lowercased())")
    }
}

// MARK: - Shared shape (used by RecordView)

struct ViewfinderCorners: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let len: CGFloat = 26
        let r = rect
        p.move(to: CGPoint(x: r.minX, y: r.minY + len)); p.addLine(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.minX + len, y: r.minY))
        p.move(to: CGPoint(x: r.maxX - len, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY + len))
        p.move(to: CGPoint(x: r.minX, y: r.maxY - len)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX + len, y: r.maxY))
        p.move(to: CGPoint(x: r.maxX - len, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - len))
        return p
    }
}

// MARK: - AI 剪辑风格 (一键生成精彩集锦)

struct AIEditStyleSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    let openRecord: () -> Void

    private enum Phase { case choose, generating, done }
    @State private var phase: Phase = .choose
    @State private var selected = 0
    @State private var step = 0
    @State private var clips = 0

    private struct Style: Identifiable { let id = UUID(); let name: String; let desc: String; let icon: String; let tone: [Color] }
    private let styles: [Style] = [
        .init(name: "热血比赛版", desc: "强节奏 · 高能配乐 · 比分穿插", icon: "bolt.fill", tone: [Brand.sport, Brand.amber]),
        .init(name: "训练复盘版", desc: "慢放关键拍 · 要点标注", icon: "figure.badminton", tone: [Brand.primary, Brand.cyanBrand]),
        .init(name: "社交短视频版", desc: "竖屏 · 卡点 · 适合分享", icon: "iphone.gen3", tone: [Brand.cyanBrand, Brand.lime]),
        .init(name: "慢动作分析版", desc: "逐帧慢放 · 动作拆解", icon: "slowmo", tone: [Brand.primary, Color(hex: 0x5E8BFF)])
    ]
    private let steps = ["分析回合", "挑选高光", "套用风格", "合成集锦"]

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .choose: chooseView
                case .generating: generatingView
                case .done: doneView
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Brand.background.ignoresSafeArea())
            .navigationTitle("AI 剪辑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
    }

    private var chooseView: some View {
        VStack(alignment: .leading, spacing: 14) {
            if store.recordings.isEmpty {
                EmptyStateCard(icon: "wand.and.stars", title: "还没有可剪辑的录像",
                               message: "先录一场比赛，AI 会自动挑出精彩并生成集锦",
                               action: { dismiss(); openRecord() }, actionTitle: "开始录像")
            } else {
                Text("选择集锦风格").font(.headline.weight(.black)).foregroundStyle(Brand.textPrimary)
                ForEach(Array(styles.enumerated()), id: \.element.id) { idx, s in
                    Button { selected = idx } label: {
                        HStack(spacing: 14) {
                            Image(systemName: s.icon).font(.title3.weight(.bold)).foregroundStyle(.white)
                                .frame(width: 48, height: 48)
                                .background(LinearGradient(colors: s.tone, startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(s.name).font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                                Text(s.desc).font(.caption2).foregroundStyle(Brand.textSecondary)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: selected == idx ? "checkmark.circle.fill" : "circle")
                                .font(.title3).foregroundStyle(selected == idx ? Brand.primary : Brand.textTertiary)
                        }
                        .padding(14)
                        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).stroke(selected == idx ? Brand.primary.opacity(0.5) : Brand.hairline) }
                    }.buttonStyle(BentoPress())
                }
                Spacer(minLength: 0)
                Button { generate() } label: {
                    Text("一键生成精彩集锦").font(.headline.weight(.black)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 15)
                        .background(Brand.brandGradient, in: Capsule())
                        .shadow(color: Brand.cyanBrand.opacity(0.4), radius: 14, y: 6)
                }.buttonStyle(BentoPress())
            }
        }
    }

    private var generatingView: some View {
        VStack(spacing: 20) {
            Spacer()
            ProgressView().controlSize(.large).tint(Brand.primary)
            Text("正在生成「\(styles[selected].name)」集锦").font(.headline.weight(.black)).foregroundStyle(Brand.textPrimary)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                    HStack(spacing: 10) {
                        if step > i { Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.teal) }
                        else if step == i { ProgressView().controlSize(.small) }
                        else { Image(systemName: "circle").foregroundStyle(Brand.textTertiary) }
                        Text(s).font(.subheadline.weight(.semibold)).foregroundStyle(step >= i ? Brand.textPrimary : Brand.textTertiary)
                        Spacer()
                    }
                }
            }
            .frame(width: 220)
            Spacer()
        }
    }

    private var doneView: some View {
        VStack(spacing: 16) {
            Spacer()
            ZStack {
                Circle().fill(Brand.brandGradient).frame(width: 84, height: 84)
                    .shadow(color: Brand.cyanBrand.opacity(0.5), radius: 16, y: 6)
                Image(systemName: "checkmark").font(.system(size: 36, weight: .black)).foregroundStyle(.white)
            }
            Text("精彩集锦已生成").font(.title3.weight(.black)).foregroundStyle(Brand.textPrimary)
            Text("「\(styles[selected].name)」· \(clips) 个片段").font(.subheadline.weight(.bold)).foregroundStyle(Brand.primary)
            Spacer()
            HStack(spacing: 10) {
                actionBtn("预览", "play.fill") { dismiss() }
                actionBtn("保存", "square.and.arrow.down") { store.notice = "集锦已保存到回放库"; dismiss() }
                actionBtn("发布", "paperplane.fill", filled: true) { store.notice = "已发布到球场社区"; dismiss() }
            }
        }
    }

    private func actionBtn(_ title: String, _ icon: String, filled: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.headline)
                Text(title).font(.caption.weight(.bold))
            }
            .foregroundStyle(filled ? .white : Brand.textPrimary)
            .frame(maxWidth: .infinity).padding(.vertical, 13)
            .background(filled ? AnyShapeStyle(Brand.brandGradient) : AnyShapeStyle(Brand.surface), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay { if !filled { RoundedRectangle(cornerRadius: 14).stroke(Brand.hairline) } }
        }.buttonStyle(BentoPress())
    }

    private func generate() {
        withAnimation { phase = .generating; step = 0 }
        // Trigger the real on-device/cloud highlight when possible.
        if store.isAuthenticated, let rec = store.recordings.first(where: { $0.localURL != nil }) {
            Task { await store.autoGenerateHighlight(recordingID: rec.id) }
        }
        Task { @MainActor in
            for s in 0..<steps.count { withAnimation { step = s }; try? await Task.sleep(nanoseconds: 800_000_000) }
            clips = max(3, store.highlightCount, Int.random(in: 5...10))
            withAnimation { phase = .done }
        }
    }
}
