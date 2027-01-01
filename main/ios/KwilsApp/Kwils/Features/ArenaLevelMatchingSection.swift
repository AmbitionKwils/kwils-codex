import Foundation
import SwiftUI

struct ArenaLevelMatchingSection: View {
    enum Source: Equatable {
        case local([ProfileCareerSessionCandidate])
        #if DEBUG
        case demo
        #endif
    }

    @Binding var selfAssessment: Int?
    let matchLevel: Binding<Int?>?
    let source: Source

    @State private var history: History = .loading
    @State private var retryCount = 0

    private enum History {
        case loading
        case loaded(ArenaLevelMatchHistory)
        case failed
        case offline
    }

    private struct LoadID: Equatable {
        let source: Source
        let retryCount: Int
    }

    init(selfAssessment: Binding<Int?>, matchLevel: Binding<Int?>? = nil, source: Source) {
        _selfAssessment = selfAssessment
        self.matchLevel = matchLevel
        self.source = source
    }

    var body: some View {
        Group {
            switch source {
            case .local:
                VStack(alignment: .leading, spacing: 10) {
                    Text("约球水平")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(ReferenceDesign.ink)
                    Text("依据本机比赛记分记录，自评保存在此设备。")
                        .font(.footnote)
                        .foregroundStyle(ReferenceDesign.secondary)
                    content
                }
            #if DEBUG
            case .demo:
                Section {
                    Text("演示模式 · 比赛记录为模拟样本")
                        .font(.footnote)
                        .foregroundStyle(ReferenceDesign.secondary)
                    content
                } header: {
                    Text("约球水平")
                }
            #endif
            }
        }
        .task(id: LoadID(source: source, retryCount: retryCount)) {
            await loadHistory()
        }
    }

    @ViewBuilder
    private var content: some View {
        Menu {
            Button("未选择") { selfAssessment = nil }
            ForEach(ArenaLevelRecommendationEngine.levelRange, id: \.self) { level in
                Button("\(level) 级") {
                    selfAssessment = level
                }
                .accessibilityAddTraits(selfAssessment == level ? .isSelected : [])
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("自评水平")
                        .font(.subheadline.weight(.semibold))
                    Text(selfAssessment.map { "\($0) 级" } ?? "未选择")
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down")
                    .font(.footnote)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("自评水平")
        .accessibilityValue(selfAssessment.map { "\($0) 级" } ?? "未选择")
        .accessibilityIdentifier("kwils.arena.level.self")

        if let matchLevel, let selfAssessment, matchLevel.wrappedValue != selfAssessment {
            rowButton("按自评 \(selfAssessment) 级筛选") {
                matchLevel.wrappedValue = selfAssessment
            }
        }

        recommendation

        if let matchLevel, let selectedLevel = matchLevel.wrappedValue {
            Text("当前按 \(selectedLevel) 级筛选球局")
                .font(.subheadline)
                .accessibilityIdentifier("kwils.arena.level.active")
            rowButton("清除水平筛选") {
                matchLevel.wrappedValue = nil
            }
        }
    }

    @ViewBuilder
    private var recommendation: some View {
        switch history {
        case .loading:
            ProgressView("正在读取比赛记录")
        case .offline:
            unavailable("当前离线，联网后可重试；仍可按自评筛选。")
        case .failed:
            unavailable("暂时无法读取比赛记录，请重试。")
        case .loaded(let history):
            let required = ArenaLevelRecommendationEngine.requiredMatchCount
            let progress = min(history.completedMatchLevels.count, required)
            Text("完赛进度 \(progress) / \(required) 场")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(ReferenceDesign.ink)
                .accessibilityIdentifier("kwils.arena.level.progress")

            switch Result(catching: { try history.recommendation(selfAssessment: selfAssessment) }) {
            case .success(nil):
                status("推荐水平未知 · 请先选择自评水平。")
            case .success(.some(.unknown(.fewerThanRequiredMatches))):
                status("推荐水平未知 · 需要至少 \(required) 场已完成记分的比赛。")
            case .success(.some(.unknown(.fewerThanRequiredLevelSamples(let required, let actual)))):
                status("推荐水平未知 · 有效水平记录 \(actual) / \(required) 场。")
            case .success(.some(.recommended(let level, let sampleCount))):
                status("推荐 \(level) 级 · 基于 \(sampleCount) 场有效记录。")
                if let matchLevel, matchLevel.wrappedValue != level {
                    rowButton("按推荐 \(level) 级筛选") {
                        matchLevel.wrappedValue = level
                    }
                    .accessibilityIdentifier("kwils.arena.level.apply")
                }
            case .failure:
                status("推荐水平未知 · 水平记录超出 1–7 级，请检查自评。")
            }

            if history.hasUnreadableAnalysis {
                Text("部分本机记分记录无法读取，完赛进度仅含已确认的比赛。")
                    .font(.footnote)
                    .foregroundStyle(ReferenceDesign.secondary)
                retryButton
            }
        }
    }

    private func status(_ message: String) -> some View {
        Text(message)
            .font(.subheadline)
            .foregroundStyle(ReferenceDesign.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("kwils.arena.level.status")
    }

    private func unavailable(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            status(message)
            retryButton
        }
    }

    private var retryButton: some View {
        rowButton("重试") {
            retryCount += 1
        }
    }

    private func rowButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
    }

    @MainActor
    private func loadHistory() async {
        history = .loading
        do {
            let loaded: ArenaLevelMatchHistory
            switch source {
            case .local(let candidates):
                loaded = try await ArenaLevelLocalHistoryLoader().load(candidates: candidates)
            #if DEBUG
            case .demo:
                loaded = ArenaLevelMatchHistory(completedMatchLevels: try await ArenaLevelDemoHistory.load())
            #endif
            }
            try Task.checkCancellation()
            history = .loaded(loaded)
        } catch {
            guard !Task.isCancelled else { return }
            if let networkError = error as? URLError,
               [.notConnectedToInternet, .networkConnectionLost].contains(networkError.code) {
                history = .offline
            } else {
                history = .failed
            }
        }
    }
}

#if DEBUG
enum ArenaLevelDemoHistory {
    static func load() async throws -> [Int?] {
        switch ProcessInfo.processInfo.environment["KWILS_ARENA_LEVEL_DEMO"] {
        case "ready": return [3, 4, 4, 4, 6]
        case "missing": return [3, 4, nil, 4, 6]
        case "offline": throw URLError(.notConnectedToInternet)
        case "error": throw URLError(.badServerResponse)
        default: return []
        }
    }
}

#Preview("约球水平 · 深色 · AX3") {
    ReferenceCard {
        ArenaLevelMatchingSection(selfAssessment: .constant(3), source: .local([]))
            .padding(16)
    }
    .padding()
    .preferredColorScheme(.dark)
    .environment(\.dynamicTypeSize, .accessibility3)
}
#endif
