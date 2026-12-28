import SwiftUI
import UIKit

// ============================================================================
// AI 任务中心 + 上传同步中心(实时状态、可重试、可解释、可恢复)
// ============================================================================

// MARK: - AI 任务中心

struct AIJobsCenterView: View {
    @Environment(MediaStore.self) private var media
    @State private var filter: AIJobFilter = .active
    @State private var pendingJobType: AIJob.JobType?
    @State private var jobToCancel: AIJobPresentation?

    var body: some View {
        @Bindable var media = media
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                networkCard(media: media)
                activityOverview
                newJobBar
                filterPicker
                if filteredJobs.isEmpty {
                    empty(emptyTitle, emptyDetail)
                } else {
                    ForEach(filteredJobs) { job in
                        jobCard(job, presentation: media.aiJobPresentation(for: job))
                    }
                }
            }
            .padding(16)
        }
        .background(Brand.background.ignoresSafeArea())
        .navigationTitle("AI 任务中心").navigationBarTitleDisplayMode(.inline)
        .task {
            if media.aiJobs.contains(where: { $0.state == .failed || $0.state == .waitingRetry }) {
                filter = .attention
            }
            await media.beginJobStatusUpdates()
        }
        .refreshable { await media.refreshRemoteAIJobs() }
        .sheet(
            isPresented: Binding(
                get: { pendingJobType != nil },
                set: { if !$0 { pendingJobType = nil } }
            )
        ) {
            if let pendingJobType {
                assetPicker(for: pendingJobType)
            }
        }
        .confirmationDialog(
            "取消“\(jobToCancel?.title ?? "AI 任务")”？",
            isPresented: Binding(
                get: { jobToCancel != nil },
                set: { if !$0 { jobToCancel = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let job = jobToCancel {
                Button("确认取消", role: .destructive) {
                    media.cancelJob(job.jobID)
                    jobToCancel = nil
                }
            }
            Button("继续执行", role: .cancel) { jobToCancel = nil }
        } message: {
            Text("已完成的进度不会生成结果；之后仍可重新创建同类型任务。")
        }
    }

    private var newJobBar: some View {
        Menu {
            ForEach(AIJob.JobType.allCases, id: \.self) { type in
                Button {
                    pendingJobType = type
                } label: { Label("\(type.label)\(type.canRunLocally ? " · 本地" : " · 云端")", systemImage: type.canRunLocally ? "iphone" : "cloud") }
            }
        } label: {
            Label("新建 AI 任务", systemImage: "plus.circle.fill")
                .font(.subheadline.weight(.heavy)).foregroundStyle(Brand.ink)
                .frame(maxWidth: .infinity).padding(.vertical, 12)
                .background(Brand.lime, in: RoundedRectangle(cornerRadius: 14))
        }
        .disabled(media.assets.isEmpty)
    }

    private var activityOverview: some View {
        let active = media.aiJobs.filter { $0.state.isActive && $0.state != .waitingRetry }.count
        let attention = media.aiJobs.filter { $0.state == .failed || $0.state == .waitingRetry }.count
        let completed = media.aiJobs.filter { $0.state == .completed }.count
        return HStack(spacing: 0) {
            metric("\(active)", "进行中", Brand.cyanBrand)
            metric("\(attention)", "需处理", attention > 0 ? Brand.danger : Brand.textTertiary)
            metric("\(completed)", "已完成", Brand.sport)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.md))
        .overlay { RoundedRectangle(cornerRadius: Radius.md).stroke(Brand.hairline) }
    }

    private func metric(_ value: String, _ label: String, _ tone: Color) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.title3.weight(.black)).foregroundStyle(tone)
            Text(label).font(.caption2.weight(.semibold)).foregroundStyle(Brand.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var filterPicker: some View {
        Picker("任务筛选", selection: $filter) {
            ForEach(AIJobFilter.allCases, id: \.self) { option in
                Text(option.label).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("kwils.ai.filter")
    }

    private var filteredJobs: [AIJob] {
        media.aiJobs
            .filter { filter.includes($0.state) }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    private func jobCard(_ job: AIJob, presentation: AIJobPresentation) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: icon(for: presentation.tone))
                    .font(.caption.weight(.bold))
                    .foregroundStyle(tone(for: presentation.tone))
                    .frame(width: 28, height: 28)
                    .background(tone(for: presentation.tone).opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                Text(presentation.title).font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                stateBadge(presentation.stateTitle, tone(for: presentation.tone))
                Spacer()
                Text(presentation.executionLabel)
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(presentation.executionLabel == "设备端" ? Brand.teal : Brand.cyanBrand)
            }

            if let assetTitle = presentation.assetTitle, let assetID = presentation.assetID {
                NavigationLink(value: MediaRoute.asset(assetID)) {
                    Label(assetTitle, systemImage: "play.rectangle")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Brand.textSecondary)
                        .lineLimit(1)
                }
            }

            Text(presentation.detail)
                .font(.caption)
                .foregroundStyle(presentation.tone == .error ? Brand.danger : Brand.textSecondary)

            if let progress = presentation.progress {
                ProgressView(value: progress)
                    .tint(tone(for: presentation.tone))
                    .accessibilityLabel("\(presentation.title)进度")
                    .accessibilityValue("\(Int(progress * 100))%")
            }

            if let provider = presentation.providerLabel {
                Text(provider)
                    .font(.caption2)
                    .foregroundStyle(Brand.textTertiary)
            }

            HStack(spacing: 8) {
                if presentation.canRetry {
                    Button("重试任务") { media.retryJob(job.id) }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Brand.sport)
                }
                if presentation.canCancel {
                    Button("取消任务") { jobToCancel = presentation }
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Brand.danger)
                }
                Spacer()
                if let c = job.costEstimate, c > 0 { Text("约 ¥\(c, specifier: "%.3f")").font(.caption2).foregroundStyle(Brand.textTertiary) }
                if job.retryCount > 0 { Text("重试 \(job.retryCount)").font(.caption2).foregroundStyle(Brand.textTertiary) }
            }
        }
        .padding(14).background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg).stroke(Brand.hairline) }
        .accessibilityIdentifier("kwils.ai.job.\(job.id.uuidString)")
    }

    private func assetPicker(for type: AIJob.JobType) -> some View {
        NavigationStack {
            List(media.assets.sorted { $0.createdAt > $1.createdAt }) { asset in
                Button {
                    media.enqueueAIJob(type: type, assetID: asset.id)
                    pendingJobType = nil
                    filter = .active
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(asset.title).font(.subheadline.weight(.semibold))
                        Text("\(asset.courtName) · \(asset.durationText)")
                            .font(.caption)
                            .foregroundStyle(Brand.textSecondary)
                    }
                }
            }
            .navigationTitle("选择“\(type.label)”素材")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { pendingJobType = nil }
                }
            }
        }
    }

    private var emptyTitle: String {
        switch filter {
        case .active: "没有进行中的任务"
        case .attention: "没有需要处理的任务"
        case .completed: "还没有完成的任务"
        case .all: "还没有 AI 任务"
        }
    }

    private var emptyDetail: String {
        switch filter {
        case .active: "新任务开始后会在这里显示实时进度。"
        case .attention: "失败或等待重试的任务会集中出现在这里。"
        case .completed: "完成结果会自动写入关联素材。"
        case .all: "先选择任务类型，再明确选择要处理的素材。"
        }
    }

    private func tone(for tone: AIJobPresentation.Tone) -> Color {
        switch tone {
        case .neutral: Brand.textTertiary
        case .active: Brand.cyanBrand
        case .warning: Brand.amber
        case .success: Brand.sport
        case .error: Brand.danger
        }
    }

    private func icon(for tone: AIJobPresentation.Tone) -> String {
        switch tone {
        case .neutral: "clock"
        case .active: "sparkles"
        case .warning: "clock.badge.exclamationmark"
        case .success: "checkmark.circle.fill"
        case .error: "exclamationmark.triangle.fill"
        }
    }
}

// MARK: - 上传同步中心

struct SyncCenterView: View {
    @Environment(MediaStore.self) private var media

    var body: some View {
        @Bindable var media = media
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                networkCard(media: media)
                policyCard(media: media)
                remoteTerminationSection
                startUploadBar
                bucket("上传中", media.uploadTasks.filter { $0.state == .uploading || $0.state == .pending || $0.state == .hashing })
                bucket("已暂停", media.uploadTasks.filter { $0.state == .paused })
                bucket("失败", media.uploadTasks.filter { $0.state == .failed })
                bucket("已完成", media.uploadTasks.filter { $0.state == .completed })
                if media.uploadTasks.isEmpty { empty("没有上传任务", "把本机素材加入上传队列,支持分片、暂停/续传、弱网与离线恢复。") }
            }
            .padding(16)
        }
        .background(Brand.background.ignoresSafeArea())
        .navigationTitle("上传同步中心").navigationBarTitleDisplayMode(.inline)
    }

    private func policyCard(media: MediaStore) -> some View {
        @Bindable var media = media
        return VStack(alignment: .leading, spacing: 8) {
            Text("网络策略").font(.caption.weight(.bold)).foregroundStyle(Brand.textSecondary)
            Picker("网络策略", selection: $media.uploadPolicy) {
                ForEach(UploadTask.NetworkPolicy.allCases, id: \.self) { Text($0.label).tag($0) }
            }.pickerStyle(.segmented)
        }
        .padding(14).background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg).stroke(Brand.hairline) }
    }

    private var startUploadBar: some View {
        Menu {
            ForEach(media.assets.filter { $0.uploadState != .completed }) { asset in
                Button(asset.title) { media.startUpload(assetID: asset.id) }
            }
        } label: {
            Label("加入上传队列", systemImage: "arrow.up.circle.fill")
                .font(.subheadline.weight(.heavy)).foregroundStyle(Brand.ink)
                .frame(maxWidth: .infinity).padding(.vertical, 12)
                .background(Brand.lime, in: RoundedRectangle(cornerRadius: 14))
        }
        .disabled(media.assets.allSatisfy { $0.uploadState == .completed })
    }

    @ViewBuilder
    private var remoteTerminationSection: some View {
        let tasks = media.remoteTerminationTasks
            .sorted { lhs, rhs in
                if lhs.state == .completed && rhs.state != .completed { return false }
                if lhs.state != .completed && rhs.state == .completed { return true }
                return lhs.updatedAt > rhs.updatedAt
            }
            .prefix(10)
        if !tasks.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("删除任务收尾")
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(Brand.textPrimary)
                    Spacer()
                    Text("云端录像保留")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Brand.textTertiary)
                }
                ForEach(Array(tasks)) { task in
                    remoteTerminationCard(task)
                }
            }
        }
    }

    private func remoteTerminationCard(_ task: RemoteTerminationTask) -> some View {
        let tone: Color = switch task.state {
        case .pending, .running: Brand.cyanBrand
        case .partialFailure: Brand.amber
        case .completed: Brand.sport
        }
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: task.state == .completed ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath")
                    .foregroundStyle(tone)
                Text(task.assetTitle)
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(Brand.textPrimary)
                    .lineLimit(1)
                Spacer()
                stateBadge(task.state.label, tone)
            }
            ProgressView(value: Double(task.confirmedCount), total: Double(max(1, task.totalCount)))
                .tint(tone)
            Text(task.state == .completed
                 ? "服务器已确认 \(task.confirmedCount) 项收尾，云端录像副本保持不变。"
                 : (task.lastError ?? "已确认 \(task.confirmedCount)/\(task.totalCount)，剩余 \(task.pendingCount) 项。"))
                .font(.caption)
                .foregroundStyle(Brand.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("尝试 \(task.attemptCount) 次")
                    .font(.caption2)
                    .foregroundStyle(Brand.textTertiary)
                Spacer()
                if task.state == .partialFailure || task.state == .pending {
                    Button {
                        media.retryRemoteTermination(task.id)
                    } label: {
                        Label("重试收尾", systemImage: "arrow.clockwise")
                    }
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Brand.sport)
                    .disabled(!media.isOnline)
                    .accessibilityIdentifier("kwils.remote-cleanup.retry.\(task.id.uuidString.lowercased())")
                }
            }
        }
        .padding(14)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg).stroke(tone.opacity(0.28)) }
        .accessibilityIdentifier("kwils.remote-cleanup.task.\(task.id.uuidString.lowercased())")
    }

    @ViewBuilder
    private func bucket(_ title: String, _ tasks: [UploadTask]) -> some View {
        if !tasks.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(title) (\(tasks.count))").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                ForEach(tasks) { task in taskCard(task) }
            }
        }
    }

    private func taskCard(_ task: UploadTask) -> some View {
        // 「已完成」分两种:真实分片上传(资产拿到云端 remoteID)与演示模拟推进
        // (无本地文件的 demo 素材,云端什么都没有)。合并显示会把演示说成云端完成。
        let isDemoCompletion = task.state == .completed && media.asset(task.assetID)?.remoteID == nil
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(task.fileName).font(.caption.weight(.semibold)).foregroundStyle(Brand.textPrimary).lineLimit(1)
                Spacer()
                stateBadge(
                    isDemoCompletion ? "已完成 · 演示未入云" : task.state.label,
                    task.state == .completed ? (isDemoCompletion ? Brand.amber : Brand.sport) : (task.state == .failed ? Brand.danger : Brand.cyanBrand)
                )
            }
            if task.state != .completed {
                ProgressView(value: task.progress).tint(Brand.lime)
                Text("\(byteText(task.uploadedBytes)) / \(byteText(task.totalBytes)) · \(task.completedParts.count) 片 · \(task.networkPolicy.label)")
                    .font(.caption2).foregroundStyle(Brand.textTertiary)
            }
            HStack(spacing: 10) {
                if task.state == .uploading { Button("暂停") { media.pauseUpload(task.id) }.font(.caption.weight(.bold)).foregroundStyle(Brand.amber) }
                if task.state == .paused { Button("继续") { media.resumeUpload(task.id) }.font(.caption.weight(.bold)).foregroundStyle(Brand.sport) }
                if task.state == .failed { Button("重试") { media.retryUpload(task.id) }.font(.caption.weight(.bold)).foregroundStyle(Brand.sport) }
                Spacer()
            }
        }
        .padding(14).background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg).stroke(Brand.hairline) }
    }

    private func byteText(_ b: Int64) -> String {
        let mb = Double(b) / 1024 / 1024
        return mb >= 1024 ? String(format: "%.1fGB", mb/1024) : String(format: "%.0fMB", mb)
    }
}

// MARK: - 现场发布 QA

struct FieldReleaseQACenterView: View {
    @Environment(MediaStore.self) private var media
    @State private var copied = false

    private var report: FieldReleaseQADiagnostics {
        media.fieldReleaseQADiagnostics()
    }

    private var evidenceGuide: FieldQAEvidenceGuide {
        media.fieldQAEvidenceGuide()
    }

    var body: some View {
        let report = report
        let guide = evidenceGuide
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                summaryCard(report)
                ForEach(report.items) { item in
                    qaItemCard(item)
                }
                evidenceSummaryCard(guide)
                ForEach(guide.items) { item in
                    evidenceItemCard(item)
                }
                copyCard(guide)
            }
            .padding(16)
        }
        .background(Brand.background.ignoresSafeArea())
        .navigationTitle("现场发布 QA").navigationBarTitleDisplayMode(.inline)
        .refreshable { await media.refreshRemoteAIJobs() }
    }

    private func summaryCard(_ report: FieldReleaseQADiagnostics) -> some View {
        let tone = qaTone(report.overallStatus)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: qaIcon(report.overallStatus))
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(tone)
                VStack(alignment: .leading, spacing: 2) {
                    Text(report.overallStatus.label)
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(Brand.textPrimary)
                    Text(report.assetTitle ?? "等待真机录像")
                        .font(.caption)
                        .foregroundStyle(Brand.textTertiary)
                }
                Spacer()
                stateBadge(report.overallStatus.label, tone)
            }
            Text("用于真机录制、上传、云端 AI、后台可见性这条闭环的发布前自检。")
                .font(.caption)
                .foregroundStyle(Brand.textSecondary)
        }
        .padding(16)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg).stroke(tone.opacity(0.35)) }
    }

    private func qaItemCard(_ item: FieldReleaseQADiagnostics.Item) -> some View {
        let tone = qaTone(item.status)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: qaIcon(item.status)).foregroundStyle(tone)
                Text(item.title).font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                Spacer()
                stateBadge(item.status.label, tone)
            }
            Text(item.detail).font(.caption).foregroundStyle(Brand.textSecondary)
            if let action = item.action {
                Label(action, systemImage: "arrow.right.circle.fill")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(tone)
            }
        }
        .padding(14)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg).stroke(Brand.hairline) }
    }

    private func evidenceSummaryCard(_ guide: FieldQAEvidenceGuide) -> some View {
        let tone = guide.overallState == .readyToExport ? Brand.sport : Brand.danger
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: guide.overallState == .readyToExport ? "doc.badge.checkmark" : "doc.badge.exclamationmark")
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(tone)
                VStack(alignment: .leading, spacing: 2) {
                    Text("7 项现场证据向导")
                        .font(.headline.weight(.heavy))
                        .foregroundStyle(Brand.textPrimary)
                    Text("与 device-field-qa.sh 和后台发布证据闸门对齐")
                        .font(.caption)
                        .foregroundStyle(Brand.textTertiary)
                }
                Spacer()
                stateBadge(guide.overallState.label, tone)
            }
            Text("App 只能导出文字摘要;权限、录制、上传、中继、后台可见性截图仍需真人真机采集。")
                .font(.caption)
                .foregroundStyle(Brand.textSecondary)
        }
        .padding(16)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg).stroke(tone.opacity(0.35)) }
    }

    private func evidenceItemCard(_ item: FieldQAEvidenceGuide.Item) -> some View {
        let tone = evidenceTone(item.state)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: evidenceIcon(item.state)).foregroundStyle(tone)
                Text(item.title).font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
                Spacer()
                stateBadge(item.scriptStatus.label, item.scriptStatus == .manual ? Brand.amber : Brand.danger)
            }
            Label(item.evidenceFile, systemImage: "folder")
                .font(.caption2.monospaced())
                .foregroundStyle(Brand.textTertiary)
            Text(item.operatorAction).font(.caption).foregroundStyle(Brand.textSecondary)
            Text(item.acceptance).font(.caption2).foregroundStyle(Brand.textTertiary)
            Text(item.detail).font(.caption2.weight(.bold)).foregroundStyle(tone)
        }
        .padding(14)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg).stroke(Brand.hairline) }
    }

    private func copyCard(_ guide: FieldQAEvidenceGuide) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("可复制证据摘要").font(.subheadline.weight(.heavy)).foregroundStyle(Brand.textPrimary)
            Text(guide.exportText)
                .font(.caption2.monospaced())
                .foregroundStyle(Brand.textSecondary)
                .textSelection(.enabled)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Brand.background, in: RoundedRectangle(cornerRadius: 12))
            Button {
                UIPasteboard.general.string = guide.exportText
                copied = true
            } label: {
                Label(copied ? "已复制" : "复制证据摘要", systemImage: copied ? "checkmark.circle.fill" : "doc.on.doc")
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(Brand.ink)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(Brand.lime, in: RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay { RoundedRectangle(cornerRadius: Radius.lg).stroke(Brand.hairline) }
    }

    private func qaTone(_ status: FieldReleaseQADiagnostics.Status) -> Color {
        switch status {
        case .ready: Brand.sport
        case .warning: Brand.amber
        case .blocked: Brand.danger
        }
    }

    private func qaIcon(_ status: FieldReleaseQADiagnostics.Status) -> String {
        switch status {
        case .ready: "checkmark.seal.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .blocked: "xmark.octagon.fill"
        }
    }

    private func evidenceTone(_ state: FieldQAEvidenceGuide.State) -> Color {
        switch state {
        case .readyToExport: Brand.sport
        case .manualPending: Brand.amber
        case .missing, .blocked: Brand.danger
        }
    }

    private func evidenceIcon(_ state: FieldQAEvidenceGuide.State) -> String {
        switch state {
        case .readyToExport: "doc.badge.checkmark"
        case .manualPending: "camera.viewfinder"
        case .missing: "camera.badge.ellipsis"
        case .blocked: "xmark.octagon.fill"
        }
    }
}

// MARK: - 共享:网络卡 / 状态徽章 / 空态

@MainActor
private func networkCard(media: MediaStore) -> some View {
    return HStack(spacing: 12) {
        Image(systemName: media.isOnline ? "wifi" : "wifi.slash").foregroundStyle(media.isOnline ? Brand.sport : Brand.danger)
        VStack(alignment: .leading, spacing: 1) {
            Text(networkTitle(media)).font(.caption.weight(.bold)).foregroundStyle(Brand.textPrimary)
            Text(networkDetail(media)).font(.caption2).foregroundStyle(Brand.textTertiary)
        }
        Spacer()
        if media.jobStatusUpdateTransport == .realtime {
            stateBadge("实时", Brand.sport)
        } else if media.jobStatusUpdateTransport == .pollingFallback {
            stateBadge("自动轮询", Brand.amber)
        }
    }
    .padding(14).background(Brand.surface, in: RoundedRectangle(cornerRadius: Radius.lg))
    .overlay { RoundedRectangle(cornerRadius: Radius.lg).stroke(Brand.hairline) }
}

@MainActor
private func networkTitle(_ media: MediaStore) -> String {
    guard media.isOnline else { return "离线 · 本地优先" }
    switch media.networkConnection {
    case .wifi: return "Wi-Fi 在线"
    case .cellular: return "蜂窝网络在线"
    case .wired: return "有线网络在线"
    case .other, .unknown: return "网络在线"
    case .offline: return "离线 · 本地优先"
    }
}

@MainActor
private func networkDetail(_ media: MediaStore) -> String {
    guard media.isOnline else { return "素材保留在本机,恢复联网后自动续跑" }
    switch media.jobStatusUpdateTransport {
    case .connecting: return "正在连接 AI 任务实时状态"
    case .realtime: return "AI 任务状态由用户专属实时通道更新"
    case .pollingFallback: return "实时通道暂不可用,已自动降级轮询"
    case .loginRequired: return "登录后可同步云端 AI 任务状态"
    case .offline: return "素材保留在本机,恢复联网后自动续跑"
    case .idle: return "网络状态由系统检测,任务与上传自动同步"
    }
}

@MainActor
private func stateBadge(_ text: String, _ tone: Color) -> some View {
    Text(text).font(.system(size: 10, weight: .heavy)).foregroundStyle(tone)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(tone.opacity(0.12), in: Capsule())
}

@MainActor
private func empty(_ title: String, _ msg: String) -> some View {
    VStack(spacing: 6) {
        Image(systemName: "tray").font(.largeTitle).foregroundStyle(Brand.textTertiary)
        Text(title).font(.subheadline.weight(.bold)).foregroundStyle(Brand.textSecondary)
        Text(msg).font(.caption).foregroundStyle(Brand.textTertiary).multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity).padding(.vertical, 40)
}
