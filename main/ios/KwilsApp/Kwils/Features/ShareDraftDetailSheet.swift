import SwiftUI

struct ShareDraftDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store

    let draftID: HighlightShareDraft.ID

    var body: some View {
        NavigationStack {
            ZStack {
                ScreenBackground()
                if let draft = store.shareDraft(id: draftID) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            header(draft)
                            source(draft)
                            truthPanel
                            exportedClipAction(draft)
                            publishAction(draft)
                        }
                        .padding(18)
                    }
                } else {
                    ContentUnavailableView("草稿已移除", systemImage: "doc.badge.minus")
                }
            }
            .navigationTitle("分享草稿")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func header(_ draft: HighlightShareDraft) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                ProductStateBadge(text: draft.stage.label, tone: draft.stage == .localDraft ? Brand.orange : Brand.primary)
                Spacer()
                Text(draft.createdAt.kwilsShortText)
                    .font(.caption)
                    .foregroundStyle(Brand.muted)
            }
            Text(draft.title)
                .font(.title2.weight(.black))
            Text(draft.caption)
                .font(.subheadline)
                .foregroundStyle(Brand.muted)
        }
        .padding(18)
        .background(Brand.panel, in: RoundedRectangle(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).stroke(Brand.line) }
    }

    private func source(_ draft: HighlightShareDraft) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("来源片段")
                .font(.headline.weight(.black))
            if
                let recording = store.recording(id: draft.recordingID),
                let moment = store.highlightMoment(recordingID: draft.recordingID, momentID: draft.momentID)
            {
                Label(recording.title, systemImage: "video")
                Label("\(moment.timestampText) · \(Int(moment.duration)) 秒", systemImage: "timer")
                Text(moment.reason)
                    .font(.caption)
                    .foregroundStyle(Brand.muted)
            } else {
                Text("来源录像或片段已移除。")
                    .font(.caption)
                    .foregroundStyle(Brand.muted)
            }
        }
        .font(.subheadline)
        .padding(16)
        .background(Brand.panel, in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).stroke(Brand.line) }
    }

    private var truthPanel: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lock.shield.fill")
                .foregroundStyle(Brand.primary)
            Text("当前草稿仅包含本机元数据和文案。视频不会上传，发布动作也只会加入本机演示社区。")
                .font(.caption)
                .foregroundStyle(Brand.muted)
        }
        .padding(14)
        .background(Brand.panel, in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).stroke(Brand.line) }
    }

    @ViewBuilder
    private func exportedClipAction(_ draft: HighlightShareDraft) -> some View {
        if let clipExport = store.clipExport(recordingID: draft.recordingID, momentID: draft.momentID) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    ProductStateBadge(text: "本机片段已就绪")
                    Spacer()
                    Image(systemName: "lock.shield.fill")
                        .foregroundStyle(Brand.primary)
                }
                Text("片段已经裁剪并保存在 App 沙盒中。点击后由你选择系统分享目标。")
                    .font(.caption)
                    .foregroundStyle(Brand.muted)
                ShareLink(
                    item: ShareableHighlightClip(url: clipExport.localURL),
                    subject: Text(draft.title),
                    message: Text(draft.caption),
                    preview: SharePreview(Text(draft.title), image: Image("FlowSharePoster"))
                ) {
                    Label("打开系统分享面板", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(Brand.primary)
            }
            .padding(16)
            .background(Brand.panel, in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).stroke(Brand.line) }
        }
    }

    @ViewBuilder
    private func publishAction(_ draft: HighlightShareDraft) -> some View {
        if draft.stage == .localDraft {
            Button {
                store.publishShareDraftLocally(draft.id)
            } label: {
                Label("加入本机演示社区", systemImage: "person.3.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Brand.primary)
            .foregroundStyle(Brand.onPrimary)
        } else {
            Label("已加入本机演示社区", systemImage: "checkmark.circle.fill")
                .font(.headline.weight(.black))
                .foregroundStyle(Brand.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Brand.panel, in: RoundedRectangle(cornerRadius: 18))
                .overlay { RoundedRectangle(cornerRadius: 18).stroke(Brand.line) }
        }
    }
}
