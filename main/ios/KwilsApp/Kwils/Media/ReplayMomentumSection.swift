import SwiftUI

struct ReplayMomentumSection: View {
    let state: ReplayScoreTimelineLoadState
    let games: [ReplayMomentumGame]
    let duration: TimeInterval
    let onSelect: (ReplayScoreEventItem) -> Void
    let onRetry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text("比赛势头")
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(Brand.textPrimary)
                .accessibilityAddTraits(.isHeader)

            switch state {
            case .loading:
                ProgressView("正在读取本机记分…")
            case .failed:
                Button("记分读取失败，点击重试", action: onRetry)
                    .frame(minHeight: 44)
            case .loaded:
                if games.isEmpty {
                    Text("本机暂无可用于分析势头的记分记录。")
                } else {
                    ForEach(games) { game in
                        gameSummary(game)
                    }
                }
            }
        }
        .font(.caption)
        .foregroundStyle(Brand.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.md)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.lg)
                .stroke(Brand.hairline, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .accessibilityIdentifier("kwils.replay.momentum")
    }

    private func gameSummary(_ game: ReplayMomentumGame) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("第 \(game.id) 局")
                .font(.subheadline.bold())
                .foregroundStyle(Brand.textPrimary)
                .accessibilityAddTraits(.isHeader)
            switch game.summary {
            case .incomplete:
                Text("本局记分不完整，无法判断势头。")
            case .insufficient:
                Text("本局得分记录不足，暂无法判断势头。")
            case .analyzed(let analysis, let turns):
                if turns.isEmpty {
                    Text("已记录 \(analysis.pointCount) 分，双方交替得分，暂无连续得分段。")
                } else {
                    Text("最长连得 · 我方 \(analysis.longestScoringRun(for: .home)) 分 · 对手 \(analysis.longestScoringRun(for: .away)) 分")
                    Text("关键转折 · 点击跳到连得的第一分")
                    ForEach(turns) { turn in
                        turnButton(turn)
                    }
                }
            }
        }
    }

    private func turnButton(_ turn: ReplayMomentumGame.Turn) -> some View {
        let side = ReplayScoreTimelineBuilder.sideDisplayName(turn.point.side)
        let canSeek = turn.canSeek(duration: duration)
        return Button {
            onSelect(turn.target)
        } label: {
            HStack(spacing: Space.sm) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("\(side)连得 \(turn.point.runLength) 分")
                        .fontWeight(.bold)
                        .foregroundStyle(Brand.textPrimary)
                    Text("\(turn.before.formatted) → \(turn.after.formatted) · \(turn.target.timestampText)")
                        .monospacedDigit()
                    if !canSeek { Text("当前片段无法定位") }
                }
                Spacer(minLength: 0)
                if canSeek {
                    Image(systemName: "play.circle.fill")
                        .font(.headline)
                        .foregroundStyle(Brand.sport)
                }
            }
            .padding(Space.sm)
            .frame(minHeight: 44)
            .background(Brand.surfaceAlt, in: RoundedRectangle(cornerRadius: Radius.sm))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canSeek)
        .accessibilityHint(canSeek ? "跳到连得的第一分" : "当前片段无法定位")
        .accessibilityIdentifier("kwils.replay.momentum.turn.\(turn.id.uuidString)")
    }
}
