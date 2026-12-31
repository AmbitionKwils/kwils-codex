import SwiftUI

struct RecordingHelpView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                step("1. 检查相机和麦克风权限", icon: "camera") {
                    Text("进入录像页，允许使用相机。若之前拒绝过，请在系统设置中为本应用开启相机权限。")
                    Text("想录下击球声，请允许使用麦克风。麦克风未授权或不可用时，仍可拍摄画面，录像页会提示「无声录像」。")
                }
                step("2. 横屏架好手机", icon: "iphone.landscape") {
                    Text("建议把支架放在底线后方，居中架稳并抬高手机，避开球员跑动区域。")
                    Text("对照预览检查双打边线和前后底线是否都在画面内。请球友走到四角，确认人和球拍都能入镜。")
                }
                step("3. 先试录一小段", icon: "record.circle") {
                    Text("查看机位检查中的电量、存储空间和温度。等画面稳定后，点录制按钮开始，再点一次结束。")
                    Text("等本地保存完成再离开录像页。到今日页打开「本地回放」，检查取景和声音，再录整场。")
                }
                step("4. 录像中断后怎么处理", icon: "arrow.counterclockwise") {
                    Text("回到录像页，若看到「待处理的中断录像」，点开查看分段。若有「保留可用分段」选项，点选并确认保存。只有通过检查的分段会存入本地录像库，录像可能不完整。")
                    Text("「丢弃恢复记录」只会移除这条提示，原始文件仍保留在本机。")
                }
            }
            .padding(16)
        }
        .background(ReferenceDesign.canvas)
        .navigationTitle("录制帮助")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") { dismiss() }
            }
        }
    }

    private func step<Content: View>(
        _ title: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(ReferenceDesign.ink)
            } icon: {
                Image(systemName: icon)
                    .foregroundStyle(ReferenceDesign.accentGuide)
            }
            .accessibilityAddTraits(.isHeader)
            content()
                .font(.body)
                .foregroundStyle(ReferenceDesign.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(ReferenceDesign.surface, in: RoundedRectangle(cornerRadius: ReferenceDesign.cardRadius))
    }
}
