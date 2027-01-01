import Foundation
import SwiftUI

struct ProfileTrainingPeriod: Equatable {
    private(set) var wins = 0
    private(set) var losses = 0
    private(set) var unknownResults = 0
    private(set) var knownDuration: TimeInterval = 0
    private(set) var hasUnknownDuration = false

    var matchCount: Int { wins + losses + unknownResults }

    fileprivate mutating func include(_ session: ProfileCareerSessionRecord) {
        wins += session.wins
        losses += session.losses
        unknownResults += session.completedMatchesWithoutResult
        // 时长来自原始录像。一段录像内重开多场时，录像时长只累计一次。
        knownDuration += session.duration
        hasUnknownDuration = hasUnknownDuration || session.duration <= 0
    }
}

struct ProfileTrainingSummary: Equatable {
    private(set) var week = ProfileTrainingPeriod()
    private(set) var month = ProfileTrainingPeriod()

    static func aggregate(
        sessions: [ProfileCareerSessionRecord],
        referenceDate: Date,
        calendar: Calendar = .autoupdatingCurrent
    ) -> Self {
        var summary = Self()
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: referenceDate)?.start
        let monthStart = calendar.dateInterval(of: .month, for: referenceDate)?.start
        for session in sessions where session.recordedAt <= referenceDate {
            guard session.completedMatchCount > 0 else { continue }
            if let weekStart, session.recordedAt >= weekStart {
                summary.week.include(session)
            }
            if let monthStart, session.recordedAt >= monthStart {
                summary.month.include(session)
            }
        }
        return summary
    }
}

struct ProfileTrainingSummaryCard: View {
    let sessions: [ProfileCareerSessionRecord]
    let isLoading: Bool

    var body: some View {
        TimelineView(.everyMinute) { context in
            let summary = ProfileTrainingSummary.aggregate(sessions: sessions, referenceDate: context.date)
            ReferenceCard {
                VStack(alignment: .leading, spacing: Space.sm) {
                    Text("训练汇总")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(ReferenceDesign.ink)
                    if isLoading && sessions.isEmpty {
                        ProgressView("正在读取本机完赛记录…")
                            .font(.caption)
                    } else {
                        periodRow("本周", period: summary.week)
                        periodRow("本月", period: summary.month)
                        if summary.week.matchCount > 0 || summary.month.matchCount > 0 {
                            Text("按录像日期归入本周或本月，时长为对应录像的总时长。")
                                .font(.caption)
                                .foregroundStyle(ReferenceDesign.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(15)
            }
        }
        .accessibilityIdentifier("kwils.profile.trainingSummary")
    }

    private func periodRow(_ title: String, period: ProfileTrainingPeriod) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ReferenceDesign.ink)
            if period.matchCount == 0 {
                Text("暂无本机完赛记录")
                    .foregroundStyle(ReferenceDesign.secondary)
            } else {
                Text("\(period.matchCount) 场完赛 · \(durationText(period))")
                    .foregroundStyle(ReferenceDesign.ink)
                    .monospacedDigit()
                Text(resultText(period))
                    .foregroundStyle(ReferenceDesign.secondary)
                    .monospacedDigit()
            }
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    private func durationText(_ period: ProfileTrainingPeriod) -> String {
        let duration = ProfileCareerDurationFormatter.fullText(period.knownDuration)
        guard period.hasUnknownDuration else { return "录像 \(duration)" }
        return period.knownDuration > 0 ? "已知录像 \(duration) · 部分时长未知" : "录像时长未知"
    }

    private func resultText(_ period: ProfileTrainingPeriod) -> String {
        guard period.wins + period.losses > 0 else { return "胜负未知" }
        let decided = "\(period.wins) 胜 \(period.losses) 负"
        guard period.unknownResults > 0 else { return decided }
        return "\(decided) · \(period.unknownResults) 场胜负未知"
    }
}
