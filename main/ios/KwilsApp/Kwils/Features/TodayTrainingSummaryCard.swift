import Foundation
import SwiftUI

enum TodayTrainingSummaryState: Equatable {
    case loading
    case empty
    case completed(ProfileTrainingPeriod)

    init(
        sessions: [ProfileCareerSessionRecord]?,
        referenceDate: Date,
        calendar: Calendar = .autoupdatingCurrent
    ) {
        guard let sessions else {
            self = .loading
            return
        }
        let week = ProfileTrainingSummary.aggregate(
            sessions: sessions, referenceDate: referenceDate, calendar: calendar
        ).week
        self = week.matchCount > 0 ? .completed(week) : .empty
    }
}

struct TodayTrainingSummaryCard: View {
    @Environment(AppStore.self) private var store
    @Environment(MediaStore.self) private var media
    @State private var sessions: [ProfileCareerSessionRecord]?
    private let loader = ProfileCareerLocalLoader()

    let openProfile: () -> Void
    let openRecord: () -> Void

    private var refreshToken: ProfileCareerRefreshToken {
        .make(recordings: store.recordings, assets: media.assets)
    }

    var body: some View {
        TimelineView(.everyMinute) { context in
            switch TodayTrainingSummaryState(sessions: sessions, referenceDate: context.date) {
            case .loading:
                card {
                    ProgressView("正在读取本机完赛记录…")
                        .font(.subheadline)
                }
            case .empty:
                Button(action: openRecord) {
                    card {
                        Text("暂无本机完赛记录")
                        Text("录制并记分，完赛后在这里查看。")
                        Label("开始录制", systemImage: "video")
                            .fontWeight(.semibold)
                            .foregroundStyle(ReferenceDesign.ink)
                    }
                }
                .buttonStyle(KwilsPressButtonStyle())
                .accessibilityIdentifier("kwils.home.trainingSummary.record")
            case .completed(let week):
                Button(action: openProfile) {
                    card(destination: "我的") {
                        Text("\(week.matchCount) 场完赛 · \(week.durationText)")
                            .foregroundStyle(ReferenceDesign.ink)
                        Text(week.resultText)
                    }
                    .monospacedDigit()
                }
                .buttonStyle(KwilsPressButtonStyle())
                .accessibilityIdentifier("kwils.home.trainingSummary.profile")
            }
        }
        .task(id: refreshToken) {
            let candidates = ProfileCareerInputCollector.collectCandidates(
                recordings: store.recordings, assets: media.assets
            )
            let snapshot = await loader.loadSnapshot(candidates: candidates)
            guard !Task.isCancelled else { return }
            sessions = snapshot.completedTrainingSessions
        }
    }

    private func card<Content: View>(
        destination: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        ReferenceCard {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(alignment: .firstTextBaseline) {
                    Text("本周训练汇总")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(ReferenceDesign.ink)
                    Spacer(minLength: Space.sm)
                    if let destination {
                        HStack(spacing: Space.xs) {
                            Text(destination)
                            Image(systemName: "chevron.right")
                                .accessibilityHidden(true)
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
                content()
                    .font(.subheadline)
            }
            .foregroundStyle(ReferenceDesign.secondary)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .contentShape(Rectangle())
        }
    }
}
