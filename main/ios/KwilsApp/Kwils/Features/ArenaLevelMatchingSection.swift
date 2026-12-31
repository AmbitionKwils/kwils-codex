import Foundation
import SwiftUI

#if DEBUG
struct ArenaLevelMatchingSection: View {
    @Binding var selfAssessment: Int?
    @Binding var matchLevel: Int?
    let loadCompletedMatchLevels: () async throws -> [Int?]

    @State private var history: History = .loading
    @State private var retryCount = 0

    private enum History {
        case loading
        case loaded([Int?])
        case failed
        case offline
    }

    init(
        selfAssessment: Binding<Int?>,
        matchLevel: Binding<Int?>,
        loadCompletedMatchLevels: @escaping () async throws -> [Int?]
    ) {
        _selfAssessment = selfAssessment
        _matchLevel = matchLevel
        self.loadCompletedMatchLevels = loadCompletedMatchLevels
    }

    var body: some View {
        Section {
            Text("演示模式 · 比赛记录为模拟样本")
                .font(.footnote)
                .foregroundStyle(ReferenceDesign.secondary)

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

            if let selfAssessment, matchLevel != selfAssessment {
                rowButton("按自评 \(selfAssessment) 级筛选") {
                    matchLevel = selfAssessment
                }
            }

            recommendation

            if let matchLevel {
                Text("当前按 \(matchLevel) 级筛选球局")
                    .font(.subheadline)
                    .accessibilityIdentifier("kwils.arena.level.active")
                rowButton("清除水平筛选") {
                    self.matchLevel = nil
                }
            }
        } header: {
            Text("约球水平")
        }
        .task(id: retryCount) {
            await loadHistory()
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
            unavailable("暂时无法获取水平推荐，请重试；仍可按自评筛选。")
        case .loaded(let levels):
            if let selfAssessment {
                switch Result(catching: {
                    try ArenaLevelRecommendationEngine.recommend(
                        selfAssessment: selfAssessment,
                        completedMatchLevels: levels
                    )
                }) {
                case .success(.unknown(.fewerThanRequiredMatches(let required, let actual))):
                    status("推荐水平未知 · 已完成 \(actual) / \(required) 场比赛。")
                case .success(.unknown(.fewerThanRequiredLevelSamples(let required, let actual))):
                    status("推荐水平未知 · 有效水平记录 \(actual) / \(required) 场。")
                case .success(.recommended(let level, let sampleCount)):
                    status("推荐 \(level) 级 · 基于 \(sampleCount) 场有效记录。")
                    if matchLevel != level {
                        rowButton("按推荐 \(level) 级筛选") {
                            matchLevel = level
                        }
                        .accessibilityIdentifier("kwils.arena.level.apply")
                    }
                case .failure:
                    unavailable("比赛水平记录有误，请重试；仍可按自评筛选。")
                }
            } else {
                status("推荐水平未知 · 请选择自评。完成至少 \(ArenaLevelRecommendationEngine.requiredMatchCount) 场且记录有效后可获得推荐。")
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
            rowButton("重试") {
                retryCount += 1
            }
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
            let levels = try await loadCompletedMatchLevels()
            try Task.checkCancellation()
            history = .loaded(levels)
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
    Form {
        ArenaLevelMatchingSection(
            selfAssessment: .constant(3),
            matchLevel: .constant(nil),
            loadCompletedMatchLevels: { [3, 4, 4, 4, 6] }
        )
    }
    .preferredColorScheme(.dark)
    .environment(\.dynamicTypeSize, .accessibility3)
}
#endif
