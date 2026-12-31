import Foundation

struct RecordingRecoveryNotice: Identifiable, Equatable, Sendable {
    let id: UUID
    let createdAt: Date
    let keptSegmentIndices: [Int]
    let reviewCount: Int
    let duplicateCount: Int
    let missingCount: Int
    let previewStatus: RecordingRecoveryPlan.PreviewStatus

    enum Action: Hashable {
        case keep
        case discard
    }

    init(sessionID: UUID, createdAt: Date, plan: RecordingRecoveryPlan) {
        id = sessionID
        self.createdAt = createdAt
        previewStatus = plan.previewStatus

        var kept: [(sequence: Int, index: Int)] = []
        var review = 0
        var duplicates = 0
        var missing = 0
        for action in plan.actions {
            switch action {
            case .keep(let sequence, let index):
                kept.append((sequence, index))
            case .review:
                review += 1
            case .isolateDuplicate:
                duplicates += 1
            case .missingPlaceholder:
                missing += 1
            }
        }
        keptSegmentIndices = kept.sorted { $0.sequence < $1.sequence }.map(\.index)
        reviewCount = review
        duplicateCount = duplicates
        missingCount = missing
    }

    var canKeep: Bool { previewStatus != .unavailable }
    var actions: [Action] { canKeep ? [.keep, .discard] : [.discard] }
    var detail: String {
        switch previewStatus {
        case .unavailable:
            "当前没有可保留的分段。可以暂缓处理，稍后重新检查。"
        case .incomplete:
            "可将通过检查的分段保存为不完整录像。其他分段不会纳入合成，原文件会保留。"
        case .complete:
            "已找到的分段通过检查。可以保存这些分段，但无法确认是否覆盖整场。"
        }
    }
}
