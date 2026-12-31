import SwiftUI

struct RecordingRecoverySheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var viewModel: RecordViewModel
    @State private var confirmation: Confirmation?

    private struct Confirmation: Identifiable {
        let notice: RecordingRecoveryNotice
        let action: RecordingRecoveryNotice.Action

        var id: UUID { notice.id }

        var title: String {
            switch action {
            case .keep:
                notice.previewStatus == .incomplete ? "保存不完整录像？" : "保留可用分段？"
            case .discard:
                "丢弃恢复记录？"
            }
        }

        var message: String {
            switch action {
            case .keep:
                "将通过检查的分段保存到本地录像库。原始分段会保留。"
            case .discard:
                "这条记录将从恢复列表移除。原始文件仍保留在本机。"
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if let error = viewModel.recoveryActionError {
                    Text(error)
                        .foregroundStyle(.secondary)
                }
                if viewModel.isHandlingRecovery {
                    ProgressView("正在处理录像…")
                } else if viewModel.isScanningRecovery {
                    ProgressView("正在检查分段…")
                }
                if viewModel.recoveryNotices.isEmpty && !viewModel.isScanningRecovery {
                    Text("没有待处理的中断录像。")
                        .foregroundStyle(.secondary)
                }
                ForEach(viewModel.recoveryNotices) { notice in
                    Section {
                        Text(notice.detail)
                        Text("可保留 \(notice.keptSegmentIndices.count) · 异常 \(notice.reviewCount) · 重复 \(notice.duplicateCount) · 缺失 \(notice.missingCount)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if notice.actions.contains(.keep) {
                            Button("保留可用分段") {
                                confirmation = Confirmation(notice: notice, action: .keep)
                            }
                        }
                        Button("丢弃恢复记录", role: .destructive) {
                            confirmation = Confirmation(notice: notice, action: .discard)
                        }
                    } header: {
                        Text(notice.createdAt.formatted(date: .abbreviated, time: .shortened))
                    }
                    .disabled(viewModel.isHandlingRecovery || viewModel.isScanningRecovery || !viewModel.canReviewRecordingRecovery)
                }
            }
            .navigationTitle("中断录像恢复")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .disabled(viewModel.isHandlingRecovery)
                }
            }
            .alert(item: $confirmation) { confirmation in
                Alert(
                    title: Text(confirmation.title),
                    message: Text(confirmation.message),
                    primaryButton: confirmation.action == .discard
                        ? .destructive(Text("丢弃记录")) { confirm(confirmation) }
                        : .default(Text("确认保存")) { confirm(confirmation) },
                    secondaryButton: .cancel(Text("取消"))
                )
            }
        }
        .interactiveDismissDisabled(viewModel.isHandlingRecovery)
    }

    private func confirm(_ confirmation: Confirmation) {
        viewModel.handleRecordingRecovery(confirmation.notice, action: confirmation.action)
    }
}
