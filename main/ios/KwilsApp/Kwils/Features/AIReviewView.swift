import SwiftUI

struct AIReviewView: View {
    @Environment(\.aiService) private var aiService
    @Environment(AppStore.self) private var store

    @State private var text: String
    @State private var viewModel = AIReviewViewModel()

    /// The most recent camera recording that carries real on-device motion data.
    private var latestMotion: (recording: Recording, report: MotionReport)? {
        for rec in store.recordings {
            if let m = rec.motionReport, m.hasSignal { return (rec, m) }
        }
        return nil
    }

    init(initialText: String = "") {
        _text = State(initialValue: initialText)
    }

    var body: some View {
        ZStack {
            ScreenBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    SectionHeader(
                        eyebrow: "训练助手",
                        title: "AI 训练复盘",
                        subtitle: "写下训练或比赛感受，生成可执行的下一次训练重点。"
                    )
                    privacyNote
                    if let m = latestMotion {
                        motionDataCard(recording: m.recording, report: m.report)
                    }
                    inputPanel
                    if viewModel.result == nil, let job = viewModel.latestJob {
                        AIJobTimelineView(job: job, tone: Brand.orange)
                    }
                    if let result = viewModel.result {
                        resultPanel(result)
                    } else if !viewModel.isLoading, viewModel.errorMessage == nil {
                        emptyState
                    }
                }
                .padding(18)
                .padding(.bottom, 18)
            }
        }
        .navigationTitle("AI 训练复盘")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var privacyNote: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lock.shield.fill")
                .foregroundStyle(Brand.primary)
            Text("提交后，这段文字会发送到 Kwils 后端，并由 DeepSeek 生成复盘结果。不会上传视频。请不要填写手机号、真实姓名或其他敏感信息。")
                .font(.caption)
                .foregroundStyle(Brand.muted)
        }
        .padding(14)
        .background(Brand.panel, in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).stroke(Brand.line) }
    }

    private func motionDataCard(recording: Recording, report m: MotionReport) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "figure.run.circle.fill").foregroundStyle(Brand.primary)
                Text("本场实测运动数据").font(.headline.weight(.black))
                Spacer()
                Text(m.intensityLabel)
                    .font(.caption.weight(.black))
                    .foregroundStyle(Brand.onPrimary)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Brand.primary, in: Capsule())
            }
            Text("来自《\(recording.title)》· 设备端 Vision 实时追踪，无需上传")
                .font(.caption).foregroundStyle(Brand.muted)

            let cols = [GridItem(.flexible()), GridItem(.flexible())]
            LazyVGrid(columns: cols, spacing: 10) {
                motionStat("跑动强度", "\(Int(m.movementIndex.rounded()))", "/100", Brand.primary)
                motionStat("活跃移动", "\(Int((m.activityRate*100).rounded()))", "%", Brand.cyan)
                motionStat("横向覆盖", "\(Int((m.horizontalRange*100).rounded()))", "%", Brand.orange)
                motionStat("纵向覆盖", "\(Int((m.verticalRange*100).rounded()))", "%", Brand.teal)
            }

            HStack(spacing: 6) {
                Image(systemName: "location.fill").font(.caption2).foregroundStyle(Brand.muted)
                Text("站位分布：左 \(Int((m.leftRatio*100).rounded()))% · 中 \(Int((m.midRatio*100).rounded()))% · 右 \(Int((m.rightRatio*100).rounded()))%（主要\(m.dominantStance)）")
                    .font(.caption).foregroundStyle(Brand.muted)
            }

            Button {
                let userText = text.trimmingCharacters(in: .whitespacesAndNewlines)
                let combined = userText.isEmpty
                    ? m.coachBrief
                    : m.coachBrief + "\n\n补充说明：\n" + userText
                Task { await viewModel.generate(text: combined, using: aiService) }
            } label: {
                HStack {
                    if viewModel.isLoading { ProgressView().controlSize(.small) }
                    Label("结合本场数据生成战术报告", systemImage: "sparkles")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Brand.primary)
            .foregroundStyle(Brand.onPrimary)
            .disabled(viewModel.isLoading)
        }
        .padding(16)
        .background(Brand.panel, in: RoundedRectangle(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).stroke(Brand.primary.opacity(0.35)) }
    }

    private func motionStat(_ label: String, _ value: String, _ unit: String, _ tone: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption2.weight(.bold)).foregroundStyle(Brand.muted)
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(value).font(.title2.weight(.black)).foregroundStyle(tone)
                Text(unit).font(.caption.weight(.bold)).foregroundStyle(Brand.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Brand.elevated, in: RoundedRectangle(cornerRadius: 14))
    }

    private var inputPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("训练或比赛描述")
                .font(.headline.weight(.black))
            TextEditor(text: $text)
                .frame(minHeight: 150)
                .padding(8)
                .scrollContentBackground(.hidden)
                .background(Brand.elevated, in: RoundedRectangle(cornerRadius: 14))
            Text("例如：今天双打打了两小时，反手失误多，防守接杀不稳定。")
                .font(.caption)
                .foregroundStyle(Brand.muted)
            Button {
                Task { await viewModel.generate(text: text, using: aiService) }
            } label: {
                HStack {
                    if viewModel.isLoading {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Label(
                        viewModel.result == nil ? "生成 AI 复盘" : "重新生成",
                        systemImage: "sparkles"
                    )
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Brand.primary)
            .foregroundStyle(Brand.onPrimary)
            .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewModel.isLoading)

            if let errorMessage = viewModel.errorMessage {
                AIInlineError(message: errorMessage) {
                    Task { await viewModel.retry(using: aiService) }
                }
            }
        }
        .padding(16)
        .background(Brand.panel, in: RoundedRectangle(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).stroke(Brand.line) }
    }

    private var emptyState: some View {
        ContentUnavailableView(
            "还没有 AI 复盘",
            systemImage: "text.badge.plus",
            description: Text("提交一段训练描述后，复盘结果会显示在这里。")
        )
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }

    private func resultPanel(_ result: TrainingTextAssistantResponse) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                ProductStateBadge(text: "AI Generated", tone: Brand.primary)
                Spacer()
                if let jobId = result.jobId {
                    Text("Job \(jobId.uuidString.prefix(8))")
                        .font(.caption2.weight(.black))
                        .foregroundStyle(Brand.muted)
                }
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Brand.primary)
            }
            if let job = viewModel.latestJob {
                AIJobTimelineView(job: job, tone: Brand.primary)
            } else if let jobStatus = result.jobStatus {
                Label("后端任务状态：\(jobStatusText(jobStatus))", systemImage: "checkmark.seal.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Brand.primary)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("推荐标题")
                    .font(.caption.weight(.black))
                    .foregroundStyle(Brand.orange)
                Text(result.title)
                    .font(.headline.weight(.black))
            }
            Text("本次复盘")
                .font(.title3.weight(.black))
            Text(result.review.summary)
                .font(.subheadline)
                .foregroundStyle(Brand.muted)
            resultList(title: "主要问题", items: result.review.problems, icon: "exclamationmark.triangle.fill", tone: Brand.orange)
            resultList(title: "训练建议", items: result.review.suggestions, icon: "figure.badminton", tone: Brand.primary)
            resultList(title: "AI 训练建议", items: result.trainingAdvice, icon: "checkmark.seal.fill", tone: Brand.cyan)
            VStack(alignment: .leading, spacing: 7) {
                Text("发布文案")
                    .font(.caption.weight(.black))
                    .foregroundStyle(Brand.primary)
                Text(result.caption)
                    .font(.subheadline)
                    .foregroundStyle(Brand.muted)
                HStack {
                    ForEach(result.hashtags, id: \.self) { tag in
                        Text("#\(tag)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Brand.primary)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("下一次训练重点")
                    .font(.caption.weight(.black))
                    .foregroundStyle(Brand.cyan)
                Text(result.review.nextTrainingFocus)
                    .font(.headline.weight(.black))
            }
        }
        .padding(18)
        .background(Brand.panel, in: RoundedRectangle(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).stroke(Brand.line) }
    }

    private func jobStatusText(_ status: String) -> String {
        switch status {
        case "completed": "已完成"
        case "processing": "处理中"
        case "running": "处理中"
        case "queued": "排队中"
        case "failed": "失败"
        default: status
        }
    }

    private func resultList(title: String, items: [String], icon: String, tone: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.black))
                .foregroundStyle(tone)
            ForEach(items, id: \.self) { item in
                Label(item, systemImage: icon)
                    .font(.subheadline)
                    .foregroundStyle(Brand.muted)
            }
        }
    }
}
