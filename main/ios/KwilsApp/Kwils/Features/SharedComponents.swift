import AVKit
import ImageIO
import SwiftUI
import UIKit

// MARK: - Court line motif (used by covers / overlays)

struct CourtLines: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRect(rect)
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addRect(rect.insetBy(dx: rect.width * 0.16, dy: 0))
        return path
    }
}

// MARK: - Backgrounds

struct ScreenBackground: View {
    var body: some View {
        Brand.background.ignoresSafeArea()
    }
}

// MARK: - Section headers

struct SectionHeader: View {
    let eyebrow: String
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(eyebrow.uppercased())
                .font(.caption2.weight(.heavy)).tracking(1.5)
                .foregroundStyle(Brand.primary)
            Text(title).font(.title2.weight(.heavy)).foregroundStyle(Brand.textPrimary)
            if let subtitle {
                Text(subtitle).font(.footnote).foregroundStyle(Brand.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Compact list-section header with an optional trailing action.
struct RowHeader: View {
    let title: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 20, weight: .heavy)).foregroundStyle(Brand.textPrimary)
            Spacer()
            if let action {
                Button(action: action) {
                    HStack(spacing: 3) {
                        Text(actionTitle ?? "全部").font(.subheadline.weight(.semibold))
                        Image(systemName: "chevron.right").font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(Brand.textSecondary)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Premium graphic cover (replaces dashed placeholders)

/// Varied, photographic-feel generated cover. Every item differs by palette,
/// layout and treatment (spotlight / motion trails / silhouette / court).
/// (Real recordings use their real captured frame; this is for mock/empty states.)
struct SportCover: View {
    var seed: Int = 0
    var glyph: String = "figure.badminton"

    private static let hexPalettes: [[UInt]] = [
        [0x0A0A0A, 0x253500], [0x111111, 0x75B900], [0x172100, 0xB8FF00],
        [0x0A0A0A, 0x14A66A]
    ]

    var body: some View {
        let s = abs(seed)
        let palette = Self.hexPalettes[s % Self.hexPalettes.count].map { Color(hex: $0) }
        let layout = s % 4
        ZStack {
            LinearGradient(colors: palette, startPoint: layout % 2 == 0 ? .topLeading : .bottomLeading,
                           endPoint: layout % 2 == 0 ? .bottomTrailing : .topTrailing)
            RadialGradient(colors: [.white.opacity(0.22), .clear],
                           center: spotlight(layout), startRadius: 2, endRadius: 240)
            GeometryReader { geo in content(layout: layout, size: geo.size) }
            LinearGradient(colors: [.clear, .black.opacity(0.30)], startPoint: .center, endPoint: .bottom)
        }
        .clipped()
    }

    private func spotlight(_ layout: Int) -> UnitPoint {
        switch layout {
        case 0: .topTrailing
        case 1: .center
        case 2: .topLeading
        default: .bottomTrailing
        }
    }

    @ViewBuilder
    private func content(layout: Int, size: CGSize) -> some View {
        let w = size.width, h = size.height
        switch layout {
        case 0:
            // Big silhouette bottom-trailing + motion trails
            ZStack {
                motionTrails(size: size, opacity: 0.12)
                Image(systemName: glyph)
                    .font(.system(size: min(w, h) * 0.7, weight: .black))
                    .foregroundStyle(.white.opacity(0.9))
                    .position(x: w * 0.74, y: h * 0.66)
            }
        case 1:
            // Centered glyph on court
            ZStack {
                CourtLines().stroke(.white.opacity(0.20), lineWidth: 1)
                    .padding(.horizontal, w * 0.12).padding(.vertical, h * 0.16)
                Image(systemName: glyph)
                    .font(.system(size: min(w, h) * 0.34, weight: .bold))
                    .foregroundStyle(.white.opacity(0.92))
            }
        case 2:
            // Watermark + sharp badge, dynamic
            ZStack {
                Image(systemName: glyph)
                    .font(.system(size: min(w, h) * 0.95, weight: .black))
                    .foregroundStyle(.white.opacity(0.14))
                    .position(x: w * 0.5, y: h * 0.5)
                motionTrails(size: size, opacity: 0.10)
                Image(systemName: glyph)
                    .font(.system(size: 22, weight: .bold)).foregroundStyle(paletteAccent)
                    .frame(width: 42, height: 42).background(.white, in: Circle())
                    .position(x: w * 0.22, y: h * 0.26)
            }
        default:
            // Diagonal light field + offset glyph
            ZStack {
                motionTrails(size: size, opacity: 0.16)
                Image(systemName: glyph)
                    .font(.system(size: min(w, h) * 0.42, weight: .black))
                    .foregroundStyle(.white.opacity(0.92))
                    .position(x: w * 0.36, y: h * 0.44)
            }
        }
    }

    private var paletteAccent: Color {
        Color(hex: Self.hexPalettes[abs(seed) % Self.hexPalettes.count].first ?? 0x2563FF)
    }

    private func motionTrails(size: CGSize, opacity: Double) -> some View {
        Path { p in
            for i in 0..<6 {
                let y = size.height * (0.10 + Double(i) * 0.16)
                p.move(to: CGPoint(x: -30, y: y + 50)); p.addLine(to: CGPoint(x: size.width + 30, y: y - 50))
            }
        }
        .stroke(.white.opacity(opacity), lineWidth: 1.5)
    }
}

// MARK: - Chips & badges

struct TagChip: View {
    let text: String
    var tone: Color = Brand.primary

    var body: some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .foregroundStyle(tone)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(tone.opacity(0.10), in: Capsule())
    }
}

struct ProductStateBadge: View {
    let text: String
    var tone: Color = Brand.primary

    var body: some View {
        Text(text)
            .font(.caption2.weight(.heavy))
            .foregroundStyle(tone)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(tone.opacity(0.12), in: Capsule())
    }
}

struct StatusPill: View {
    let text: String
    var tone: Color = Brand.teal

    var body: some View {
        Text(text)
            .font(.caption2.weight(.heavy))
            .foregroundStyle(tone)
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(tone.opacity(0.12), in: Capsule())
    }
}

struct AIActivityBanner: View {
    let summary: AIActivitySummary
    let openTaskCenter: () -> Void

    var body: some View {
        Button(action: openTaskCenter) {
            HStack(spacing: 11) {
                Image(systemName: summary.phase == .needsAttention ? "exclamationmark.triangle.fill" : "sparkles")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(tone)
                    .frame(width: 32, height: 32)
                    .background(tone.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))

                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.title)
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(Brand.textPrimary)
                    Text(summary.detail)
                        .font(.caption2)
                        .foregroundStyle(Brand.textSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Brand.textTertiary)
            }
            .padding(.horizontal, 16)
            .frame(height: 56)
            .background(Brand.surface)
            .overlay(alignment: .bottom) {
                if let progress = summary.progress {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(tone)
                            .frame(width: proxy.size.width * progress, height: 2)
                    }
                    .frame(height: 2)
                }
            }
            .overlay(alignment: .top) {
                Rectangle().fill(Brand.hairline).frame(height: 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("kwils.ai.activity")
        .accessibilityLabel(summary.title)
        .accessibilityValue(summary.detail)
        .accessibilityHint("打开 AI 任务中心")
    }

    private var tone: Color {
        summary.phase == .needsAttention ? Brand.danger : Brand.cyanBrand
    }
}

// MARK: - In-app notification center

struct KwilsNotificationsView: View {
    @Environment(MediaStore.self) private var media
    let close: () -> Void
    let openDestination: (MediaNotification.Destination) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if media.notifications.isEmpty {
                    ContentUnavailableView(
                        "还没有通知",
                        systemImage: "bell",
                        description: Text("AI 与录像同步的重要结果会保留在这里。")
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            summary
                            ForEach(media.notifications) { notification in
                                Button {
                                    media.markNotificationRead(notification.id)
                                    openDestination(notification.destination)
                                } label: {
                                    NotificationRow(notification: notification)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("kwils.notification.\(notification.id.uuidString)")
                                .accessibilityLabel(notification.title)
                                .accessibilityValue(notification.detail)
                                .accessibilityHint("打开相关任务")
                                Divider().padding(.leading, 66)
                            }
                        }
                    }
                    .background(Brand.background)
                }
            }
            .navigationTitle("通知")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if media.unreadNotificationCount > 0 {
                        Button("全部已读") { media.markAllNotificationsRead() }
                            .font(.subheadline.weight(.semibold))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成", action: close)
                        .font(.subheadline.weight(.bold))
                }
            }
            .accessibilityIdentifier("kwils.notifications.center")
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var summary: some View {
        HStack(spacing: 10) {
            Image(systemName: media.unreadNotificationCount > 0 ? "bell.badge.fill" : "checkmark.circle.fill")
                .font(.headline)
                .foregroundStyle(media.unreadNotificationCount > 0 ? Brand.primary : Brand.success)
            Text(
                media.unreadNotificationCount > 0
                    ? "\(media.unreadNotificationCount) 条未读结果"
                    : "重要结果均已查看"
            )
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Brand.textPrimary)
            Spacer()
        }
        .padding(.horizontal, 18)
        .frame(height: 54)
        .background(Brand.surface)
        .overlay(alignment: .bottom) { Rectangle().fill(Brand.hairline).frame(height: 1) }
    }
}

private struct NotificationRow: View {
    let notification: MediaNotification

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(tone)
                .frame(width: 36, height: 36)
                .background(tone.opacity(0.11), in: RoundedRectangle(cornerRadius: 9))

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 7) {
                    Text(notification.title)
                        .font(.subheadline.weight(notification.isRead ? .semibold : .bold))
                        .foregroundStyle(Brand.textPrimary)
                    if !notification.isRead {
                        Circle().fill(Brand.primary).frame(width: 6, height: 6)
                    }
                    Spacer(minLength: 4)
                    Text(notification.createdAt, style: .relative)
                        .font(.caption2)
                        .foregroundStyle(Brand.textTertiary)
                }
                Text(notification.detail)
                    .font(.caption)
                    .foregroundStyle(Brand.textSecondary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
            }

            Image(systemName: "chevron.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(Brand.textTertiary)
                .padding(.top, 12)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(notification.isRead ? Brand.background : Brand.surface)
        .contentShape(Rectangle())
    }

    private var icon: String {
        switch notification.kind {
        case .aiCompleted: "sparkles"
        case .aiFailed: "exclamationmark.triangle.fill"
        case .uploadCompleted: "icloud.and.arrow.up.fill"
        case .uploadFailed: "icloud.slash.fill"
        }
    }

    private var tone: Color {
        switch notification.kind {
        case .aiCompleted, .uploadCompleted: Brand.success
        case .aiFailed, .uploadFailed: Brand.danger
        }
    }
}

// MARK: - Media placeholder (premium graphic, no dashes)

struct MediaPlaceholder: View {
    var height: CGFloat = 160
    var icon: String = "figure.badminton"
    var caption: String? = nil

    var body: some View {
        ZStack {
            Brand.surface
            CourtLines()
                .stroke(Brand.teal.opacity(0.18), lineWidth: 1)
                .padding(.horizontal, 22).padding(.vertical, 26)
            VStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(Brand.lime)
                if let caption {
                    Text(caption).font(.caption.weight(.semibold))
                        .foregroundStyle(Brand.textSecondary).multilineTextAlignment(.center)
                }
            }
            .padding(16)
        }
        .frame(height: height).frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg, style: .continuous).stroke(Brand.hairline) }
    }
}

// MARK: - Notice banner

struct NoticeBanner: View {
    let text: String
    let clear: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Brand.primary)
            Text(text).font(.footnote.weight(.semibold)).foregroundStyle(Brand.textPrimary)
            Spacer()
            Button(action: clear) {
                Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(Brand.textSecondary)
            }
        }
        .padding(14)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.md, style: .continuous).stroke(Brand.hairline) }
        .shadow(color: Color(hex: 0x0B1220).opacity(0.06), radius: 14, y: 8)
    }
}

// MARK: - AI job timeline (used by 复盘)

struct AIJobTimelineView: View {
    let job: RemoteAIJob
    var tone: Color = Brand.primary

    private var events: [RemoteAIJobStatusEvent] { job.statusHistory ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label("处理进度", systemImage: "clock.badge.checkmark")
                    .font(.caption.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                Spacer()
                ProductStateBadge(text: job.statusText, tone: tone)
            }
            if events.isEmpty {
                Text("Job \(job.shortID)：\(job.statusText)")
                    .font(.caption).foregroundStyle(Brand.textSecondary)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(events.enumerated()), id: \.offset) { index, event in
                        AIJobTimelineRow(event: event, isLast: index == events.count - 1, tone: tone)
                    }
                }
            }
            if let errorMessage = job.errorMessage, !errorMessage.isEmpty {
                Text(errorMessage).font(.caption).foregroundStyle(Brand.danger)
            }
        }
        .padding(12)
        .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).stroke(Brand.hairline) }
    }
}

private struct AIJobTimelineRow: View {
    let event: RemoteAIJobStatusEvent
    let isLast: Bool
    let tone: Color

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            VStack(spacing: 3) {
                Circle().fill(isLast ? tone : Brand.hairline).frame(width: 8, height: 8)
                if !isLast { Rectangle().fill(Brand.hairline).frame(width: 1, height: 18) }
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(event.statusText).font(.caption.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                    if let createdAt = event.createdAt {
                        Text(createdAt.kwilsShortText)
                            .font(.caption2.monospacedDigit().weight(.semibold)).foregroundStyle(Brand.textSecondary)
                    }
                }
                if let message = event.message, !message.isEmpty {
                    Text(message).font(.caption2).foregroundStyle(Brand.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

// MARK: - Stat tile

struct StatTile: View {
    let label: String
    let value: String
    var tag: String = ""
    var tone: Color = Brand.primary

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(value).font(.kwilsNumber(24)).foregroundStyle(Brand.textPrimary)
            Text(label).font(.caption).foregroundStyle(Brand.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.md, style: .continuous).stroke(Brand.hairline) }
    }
}

// MARK: - Recording card (used by the camera's quick library sheet)

struct RecordingCard: View {
    let recording: Recording
    var pipeline: RecordingPipelinePresentation? = nil
    var play: (() -> Void)?
    var review: (() -> Void)?
    var recover: (() -> Void)?
    var remove: (() -> Void)?

    private var tone: Color { recording.isHighlight ? Brand.primary : Brand.teal }
    private var recovery: RecordingPipelineRecovery? { pipeline?.recovery }

    var body: some View {
        HStack(spacing: 12) {
            cover
                .frame(width: 96, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous))
            VStack(alignment: .leading, spacing: 5) {
                Text(recording.title).font(.subheadline.weight(.bold)).foregroundStyle(Brand.textPrimary).lineLimit(1)
                Text(recording.courtName).font(.caption).foregroundStyle(Brand.textSecondary).lineLimit(1)
                HStack(spacing: 6) {
                    Text(recording.durationText).font(.caption2.monospacedDigit().weight(.bold)).foregroundStyle(tone)
                    if recording.isHighlight { TagChip(text: "AI 高光", tone: Brand.primary) }
                    if let pipeline { RecordingPipelineStatusBadge(presentation: pipeline) }
                }
                if let pipeline, pipeline.phase.isFailure || pipeline.recovery != nil {
                    Text(pipeline.detail)
                        .font(.caption2)
                        .foregroundStyle(Brand.textSecondary)
                        .lineLimit(2)
                }
                HStack(spacing: 8) {
                    if let play {
                        Button(action: play) { Label("回放", systemImage: "play.fill").font(.caption2.weight(.bold)) }
                            .buttonStyle(.plain).foregroundStyle(Brand.primary)
                    }
                    if let review {
                        Button(action: review) { Label("复盘", systemImage: "wand.and.stars").font(.caption2.weight(.bold)) }
                            .buttonStyle(.plain).foregroundStyle(Brand.teal)
                    }
                    if let recovery, let recover, recovery.action != nil, let actionTitle = recovery.actionTitle {
                        Button(action: recover) {
                            Label(actionTitle, systemImage: "arrow.clockwise")
                                .font(.caption2.weight(.bold))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(pipeline?.tone.color ?? Brand.amber)
                    }
                    if let remove {
                        Button(role: .destructive, action: remove) { Image(systemName: "trash").font(.caption2.weight(.bold)) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Radius.md, style: .continuous).stroke(Brand.hairline) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("kwils.recording.\(recording.id.uuidString.lowercased())")
        .accessibilityValue(pipeline.map { "\($0.title)。\($0.detail)" } ?? "")
    }

    @ViewBuilder private var cover: some View {
        RecordingCover(recording: recording)
    }
}

struct RecordingPipelineStatusBadge: View {
    let presentation: RecordingPipelinePresentation

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: presentation.tone.iconName)
                .font(.system(size: 9, weight: .bold))
            Text(presentation.title)
                .font(.system(size: 10, weight: .bold))
                .lineLimit(1)
        }
        .foregroundStyle(presentation.tone.color)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("处理状态")
        .accessibilityValue("\(presentation.title)。\(presentation.detail)")
    }
}

struct CaptureStatusPanel: View {
    let presentation: CapturePresentation
    var compact = false
    var perform: ((CapturePresentation.Action) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 5 : 9) {
            HStack(spacing: 8) {
                Image(systemName: presentation.tone.iconName)
                    .foregroundStyle(presentation.tone.color)
                Text(presentation.title)
                    .font((compact ? Font.caption : Font.subheadline).weight(.heavy))
                    .foregroundStyle(compact ? Color.white : Brand.textPrimary)
                Spacer(minLength: 6)
                if presentation.phase == .recording {
                    Circle()
                        .fill(Brand.danger)
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)
                }
            }
            Text(presentation.detail)
                .font(compact ? .caption2 : .caption)
                .foregroundStyle(compact ? Color.white.opacity(0.72) : Brand.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let action = presentation.action,
               let actionTitle = presentation.actionTitle,
               let perform {
                Button(actionTitle) { perform(action) }
                    .font(.caption.weight(.bold))
                    .buttonStyle(.borderedProminent)
                    .tint(presentation.tone.color)
            }
        }
        .padding(compact ? 0 : 14)
        .background {
            if !compact {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Brand.surface)
            }
        }
        .overlay {
            if !compact {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Brand.hairline)
            }
        }
        .overlay(alignment: .leading) {
            if !compact {
                RoundedRectangle(cornerRadius: 2)
                    .fill(presentation.tone.color)
                    .frame(width: 3)
                    .padding(.vertical, 10)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("kwils.capture.status")
        .accessibilityLabel("录像状态")
        .accessibilityValue("\(presentation.title)。\(presentation.detail)")
    }
}

struct RecordingPipelineStatusPanel: View {
    let presentation: RecordingPipelinePresentation
    var perform: ((RecordingPipelineRecovery.Action) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: presentation.tone.iconName)
                    .foregroundStyle(presentation.tone.color)
                Text(presentation.title)
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(Brand.textPrimary)
                Spacer(minLength: 8)
                if let progress = presentation.progress,
                   presentation.phase == .uploading || presentation.phase == .aiProcessing {
                    Text("\(Int(progress * 100))%")
                        .font(.caption.monospacedDigit().weight(.bold))
                        .foregroundStyle(presentation.tone.color)
                }
            }
            Text(presentation.detail)
                .font(.caption)
                .foregroundStyle(Brand.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let progress = presentation.progress,
               presentation.phase == .uploading || presentation.phase == .aiProcessing {
                ProgressView(value: progress)
                    .tint(presentation.tone.color)
            }
            if let recovery = presentation.recovery,
               let action = recovery.action,
               let actionTitle = recovery.actionTitle,
               let perform {
                Button(actionTitle) { perform(action) }
                    .font(.caption.weight(.bold))
                    .buttonStyle(.borderedProminent)
                    .tint(presentation.tone.color)
            }
        }
        .padding(14)
        .background(presentation.tone.color.opacity(0.08), in: RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                .stroke(presentation.tone.color.opacity(0.22))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("kwils.pipeline.\(presentation.recordingID.uuidString.lowercased())")
        .accessibilityLabel("录像处理状态")
        .accessibilityValue("\(presentation.title)。\(presentation.detail)")
    }
}

extension CapturePresentation.Tone {
    var color: Color {
        switch self {
        case .neutral: Brand.textSecondary
        case .active: Brand.primary
        case .recording: Brand.danger
        case .success: Brand.teal
        case .warning: Brand.amber
        case .error: Brand.danger
        }
    }

    var iconName: String {
        switch self {
        case .neutral: "video"
        case .active: "arrow.triangle.2.circlepath"
        case .recording: "record.circle.fill"
        case .success: "checkmark.circle.fill"
        case .warning: "pause.circle.fill"
        case .error: "exclamationmark.triangle.fill"
        }
    }
}

extension RecordingPipelinePresentation.Tone {
    var color: Color {
        switch self {
        case .neutral: Brand.textSecondary
        case .active: Brand.primary
        case .success: Brand.teal
        case .warning: Brand.amber
        case .error: Brand.danger
        }
    }

    var iconName: String {
        switch self {
        case .neutral: "internaldrive.fill"
        case .active: "arrow.triangle.2.circlepath"
        case .success: "checkmark.circle.fill"
        case .warning: "clock.badge.exclamationmark"
        case .error: "exclamationmark.circle.fill"
        }
    }
}

// MARK: - Post card (kept for compatibility)

struct PostCard: View {
    let post: CommunityPost
    var like: (() -> Void)? = nil
    var favorite: (() -> Void)? = nil
    var discuss: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            cover
            Text(post.title).font(.headline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
            Text(post.content).font(.subheadline).foregroundStyle(Brand.textSecondary).lineLimit(3)
            HStack(spacing: 18) {
                Label("\(post.likes)", systemImage: post.liked ? "heart.fill" : "heart")
                Label("\(post.comments)", systemImage: "bubble.right")
                Spacer()
                Text(post.createdAt.kwilsShortText)
            }
            .font(.caption).foregroundStyle(Brand.textSecondary)
        }
        .kwilsCard()
    }

    @ViewBuilder private var cover: some View {
        Group {
            if post.hasVideoCover == true, let url = APIClient.absoluteURL(for: post.videoCoverPath) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFill()
                    default: ActionPhoto(seed: post.id.hashValue)
                    }
                }
            } else {
                ActionPhoto(seed: post.id.hashValue)
            }
        }
        .frame(height: 160).frame(maxWidth: .infinity).clipped()
        .clipShape(RoundedRectangle(cornerRadius: Radius.md, style: .continuous))
    }
}

// MARK: - Playback

struct PlaybackSheet: View {
    let recording: Recording
    @State private var player: AVPlayer?
    @State private var unavailable = false

    var body: some View {
        NavigationStack {
            Group {
                if let player {
                    VideoPlayer(player: player).background(.black)
                } else if unavailable {
                    ContentUnavailableView(
                        "本地录像文件不可用",
                        systemImage: "video.slash",
                        description: Text("请使用相机录制或从相册导入一段视频。")
                    )
                } else {
                    ZStack { Color.black.ignoresSafeArea(); ProgressView().tint(.white) }
                }
            }
            .navigationTitle(recording.title)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if let url = recording.localURL, FileManager.default.fileExists(atPath: url.path) {
                    let p = AVPlayer(url: url)
                    player = p
                    p.play()
                } else {
                    unavailable = true
                }
            }
            .onDisappear { player?.pause() }
        }
    }
}

// MARK: - 专用播放器（AVPlayerLayer + 自绘控件，帧级精准定位）

final class PlayerContainerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct PlayerLayerView: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context: Context) -> PlayerContainerView {
        let v = PlayerContainerView()
        v.playerLayer.player = player
        v.playerLayer.videoGravity = .resizeAspect
        v.backgroundColor = .black
        return v
    }
    func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        uiView.playerLayer.player = player
    }
}

struct KwilsVideoPlayer: View {
    let player: AVPlayer

    @State private var isPlaying = false
    @State private var current: Double = 0
    @State private var duration: Double = 0
    @State private var scrubbing = false
    @State private var observer: Any?

    var body: some View {
        ZStack(alignment: .bottom) {
            PlayerLayerView(player: player)
            controls
        }
        .background(.black)
        .task { await loadDuration() }
        .onAppear { addObserver() }
        .onDisappear { removeObserver(); player.pause() }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Button { toggle() } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.subheadline.weight(.black)).foregroundStyle(.white)
                    .frame(width: 32, height: 32).background(.white.opacity(0.18), in: Circle())
            }.buttonStyle(.plain)
            Button { step(-1) } label: { Image(systemName: "backward.frame.fill").foregroundStyle(.white) }.buttonStyle(.plain)
            Text(timeStr(current)).font(.caption2.monospacedDigit().weight(.bold)).foregroundStyle(.white)
            Slider(
                value: Binding(get: { current }, set: { v in current = v; seek(to: v) }),
                in: 0...max(duration, 0.1),
                onEditingChanged: { editing in scrubbing = editing; if editing { player.pause() } }
            )
            .tint(Brand.teal)
            Text(timeStr(duration)).font(.caption2.monospacedDigit().weight(.bold)).foregroundStyle(.white.opacity(0.7))
            Button { step(1) } label: { Image(systemName: "forward.frame.fill").foregroundStyle(.white) }.buttonStyle(.plain)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(.ultraThinMaterial)
    }

    private func toggle() {
        if player.timeControlStatus == .playing { player.pause() } else { player.play() }
    }

    private func step(_ frames: Double) {
        let dt = 1.0 / 30.0 * frames
        seek(to: min(max(current + dt, 0), max(duration, 0)))
    }

    private func seek(to seconds: Double) {
        current = seconds
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func loadDuration() async {
        if let item = player.currentItem {
            let d = (try? await item.asset.load(.duration).seconds) ?? 0
            if d.isFinite { duration = d }
        }
    }

    private func addObserver() {
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.05, preferredTimescale: 600), queue: .main) { time in
            isPlaying = player.timeControlStatus == .playing
            if !scrubbing { current = time.seconds }
        }
    }

    private func removeObserver() {
        if let observer { player.removeTimeObserver(observer) }
        observer = nil
    }

    private func timeStr(_ s: Double) -> String {
        let t = max(0, s)
        return String(format: "%d:%02d.%01d", Int(t) / 60, Int(t) % 60, Int((t * 10).truncatingRemainder(dividingBy: 10)))
    }
}

/// Smooth movement heatmap rendered from normalized (0..1) cell intensities.
struct HeatmapGrid: View {
    let cols: Int
    let rows: Int
    let cells: [Double]   // row-major, normalized 0..1

    /// Blue (cold) → red (hot), opacity rising with intensity.
    static func color(_ t: Double) -> Color {
        let tt = max(0, min(1, t))
        return Color(hue: 0.6 * (1 - tt), saturation: 0.85, brightness: 0.95)
            .opacity(0.16 + 0.84 * tt)
    }

    var body: some View {
        GeometryReader { geo in
            let cw = geo.size.width / CGFloat(max(1, cols))
            let ch = geo.size.height / CGFloat(max(1, rows))
            ZStack {
                Color(hue: 0.6, saturation: 0.45, brightness: 0.35).opacity(0.14)
                ZStack(alignment: .topLeading) {
                    ForEach(0..<(rows * cols), id: \.self) { idx in
                        let r = idx / cols, c = idx % cols
                        let v = idx < cells.count ? cells[idx] : 0
                        Rectangle()
                            .fill(Self.color(v))
                            .frame(width: cw, height: ch)
                            .position(x: cw * (CGFloat(c) + 0.5), y: ch * (CGFloat(r) + 0.5))
                    }
                }
                .blur(radius: min(cw, ch) * 0.34)
                // Court guide overlay (crisp).
                Rectangle().stroke(Color.white.opacity(0.45), lineWidth: 1.5)
                Path { p in
                    p.move(to: CGPoint(x: 0, y: geo.size.height / 2))
                    p.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height / 2))
                }
                .stroke(Color.white.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
        }
    }
}

/// Real badminton action frames (CC BY, bundled) cycled by seed — used across the
/// app to replace abstract gradient placeholders with genuine imagery.
func actionAsset(_ seed: Int) -> String { "action\(abs(seed) % 6 + 1)" }

/// Energetic duotone treatment for action frames — desaturates then tints with a
/// brand gradient so busy broadcast graphics melt into a cohesive, intentional look.
struct ActionPhoto: View {
    let seed: Int
    var tone: [Color] = [Brand.primary, Brand.teal]
    var darken: Double = 0.18

    var body: some View {
        Image(actionAsset(seed)).resizable().scaledToFill()
            .saturation(0.0)
            .overlay {
                LinearGradient(colors: tone, startPoint: .topLeading, endPoint: .bottomTrailing)
                    .blendMode(.multiply)
            }
            .overlay {
                LinearGradient(colors: [.white.opacity(0.10), .clear], startPoint: .top, endPoint: .center)
                    .blendMode(.screen)
            }
            .overlay { Color.black.opacity(darken) }
            .compositingGroup()
    }
}

/// Unified recording cover: real video-frame thumbnail when available, a bundled
/// badminton frame for demo entries, else the generated gradient placeholder.
struct RecordingCover: View {
    let recording: Recording
    var maxPixel: CGFloat = 640
    @State private var frameImage: UIImage?

    var body: some View {
        Group {
            if let asset = recording.demoCoverAsset {
                Image(asset).resizable().scaledToFill()
            } else if let frameImage {
                Image(uiImage: frameImage).resizable().scaledToFill()
            } else {
                SportCover(seed: recording.title.hashValue,
                           glyph: recording.isHighlight ? "sparkles" : "figure.badminton")
            }
        }
        .task(id: "\(recording.coverURLString ?? "")|\(Int(maxPixel))") {
            frameImage = nil
            guard recording.demoCoverAsset == nil, let url = recording.coverURL else { return }
            let key = "\(url.path)|\(Int(maxPixel))" as NSString
            if let cached = RecordingCoverImageCache.shared.object(forKey: key) {
                frameImage = cached
                return
            }
            guard let cgImage = await RecordingCoverImageLoader.downsample(url: url, maxPixel: maxPixel),
                  !Task.isCancelled else { return }
            let image = UIImage(cgImage: cgImage)
            RecordingCoverImageCache.shared.setObject(
                image,
                forKey: key,
                cost: cgImage.bytesPerRow * cgImage.height
            )
            frameImage = image
        }
    }
}

@MainActor
private enum RecordingCoverImageCache {
    static let shared: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 80
        cache.totalCostLimit = 48 * 1024 * 1024
        return cache
    }()
}

enum RecordingCoverImageLoader {
    nonisolated static func downsample(url: URL, maxPixel: CGFloat) async -> CGImage? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
                    continuation.resume(returning: nil)
                    return
                }
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceThumbnailMaxPixelSize: max(1, Int(maxPixel.rounded()))
                ]
                continuation.resume(returning: CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary))
            }
        }
    }
}
