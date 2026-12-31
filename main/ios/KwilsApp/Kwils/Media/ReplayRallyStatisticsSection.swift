import SwiftUI

enum ReplayRallyStatisticsLoadState: Equatable, Sendable {
    case loading
    case empty
    case loaded(ReplayRallyStatistics)
    case failed
}

struct ReplayRallyStatisticsSection: View {
    let state: ReplayRallyStatisticsLoadState
    let isOnline: Bool
    let onRetry: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("整场回合统计")
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(Brand.textPrimary)
                .accessibilityAddTraits(.isHeader)

            if !isOnline {
                Label("当前离线，统计读取本机记录。", systemImage: "wifi.slash")
                    .font(.caption)
                    .foregroundStyle(Brand.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.md)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.lg)
                .stroke(Brand.hairline, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .accessibilityIdentifier("kwils.replay.rally-statistics")
    }

    @ViewBuilder
    private var content: some View {
        switch state {
        case .loading:
            ProgressView("正在读取回合统计…")
                .font(.caption)
                .fixedSize(horizontal: false, vertical: true)
        case .loaded(let statistics) where !statistics.rallies.isEmpty:
            summary(statistics)
        case .empty, .loaded:
            message("本机暂无完整的回合起止记录。")
        case .failed:
            message("无法读取本机回合统计，请重试。")
            Button(action: onRetry) {
                Text("重试回合统计")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Brand.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Space.sm)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.sm))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func summary(_ statistics: ReplayRallyStatistics) -> some View {
        let mostShots = statistics.longestByShotCount?.shotCount
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.sm))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Space.md))

        return VStack(alignment: .leading, spacing: Space.sm) {
            message("\(statistics.rallies.count) 个完整回合 · 来源为本机回合起止记录（切分测试版）")
            layout {
                VStack(alignment: .leading, spacing: Space.sm) {
                    metric("平均时长", value: duration(statistics.averageDurationSeconds))
                    metric("最长时长", value: duration(statistics.longestByDuration?.durationSeconds))
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: Space.sm) {
                    metric("平均拍数", value: statistics.averageShotCount.map {
                        "\($0.formatted(.number.precision(.fractionLength(0...1)))) 拍"
                    } ?? "未知")
                    metric("最多拍数", value: mostShots.map { "\($0) 拍" } ?? "未知")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if statistics.ralliesWithKnownShotCount > 0 {
                message("拍数统计基于 \(statistics.ralliesWithKnownShotCount) 个有拍数记录的回合。")
            }
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(Brand.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            message(title)
            Text(value)
                .font(.body.monospacedDigit().weight(.semibold))
                .foregroundStyle(Brand.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func duration(_ seconds: TimeInterval?) -> String {
        seconds.map(ReplayRallyFilterEngine.formatDurationSeconds) ?? "未知"
    }
}

#if DEBUG
#Preview("回合统计 · 深色 AX3") {
    let sessionID = UUID()
    let events = [
        SessionEvent(sessionId: sessionID, timestamp: .init(seconds: 4), type: .rallyStarted, source: .system),
        SessionEvent(sessionId: sessionID, timestamp: .init(seconds: 19), type: .rallyEnded, source: .system),
        SessionEvent(sessionId: sessionID, timestamp: .init(seconds: 26), type: .rallyStarted, source: .system),
        SessionEvent(sessionId: sessionID, timestamp: .init(seconds: 33), type: .rallyEnded, source: .system)
    ]

    ScrollView {
        ReplayRallyStatisticsSection(
            state: .loaded(ReplayRallyStatistics.summarize(sessionID: sessionID, events: events)),
            isOnline: false,
            onRetry: {}
        )
        .padding(Space.md)
    }
    .background(Brand.background)
    .preferredColorScheme(.dark)
    .dynamicTypeSize(.accessibility3)
}
#endif
