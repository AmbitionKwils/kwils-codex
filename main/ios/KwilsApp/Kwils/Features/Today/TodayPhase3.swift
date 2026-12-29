import Foundation
import SwiftUI

enum PrimaryActionKind: String, Codable, CaseIterable, Hashable, Sendable {
    case startRecording
    case continueRecording
    case reviewLatestSession
    case reviewHighlights
    case resolveDeviceIssue
    case resumeUpload
    case upcomingMatch
    case viewActivity
}

enum TodayHeroState: String, Codable, CaseIterable, Hashable, Sendable {
    case ready
    case active
    case degraded
    case upcoming
    case processing
    case highlightReady
    case recentSession

    var tone: Color {
        switch self {
        case .ready, .highlightReady, .recentSession: ReferenceDesign.statusSuccess
        case .active: ReferenceDesign.statusActiveCapture
        case .degraded, .upcoming, .processing: ReferenceDesign.statusWarning
        }
    }

    var eyebrow: String {
        switch self {
        case .ready, .degraded: "当前设备状态"
        case .active: "当前录制状态"
        case .upcoming: "下一场比赛"
        case .processing: "后台处理状态"
        case .highlightReady: "最新分析结果"
        case .recentSession: "刚刚这场"
        }
    }

    var supportingBadge: String {
        switch self {
        case .ready: "一键开录"
        case .active: "以录像页状态为准"
        case .degraded: "先处理最重要的问题"
        case .upcoming: "来自约球预约"
        case .processing: "本地录像不受影响"
        case .highlightReady: "智能分析已完成"
        case .recentSession: "完赛 15 分钟内"
        }
    }
}

struct PrimaryAction: Codable, Hashable, Sendable {
    let kind: PrimaryActionKind
    let heroState: TodayHeroState
    let badge: String
    let title: String
    let detail: String
    let buttonTitle: String
}

struct TodayActiveCapture: Codable, Hashable, Sendable {
    let sessionId: UUID
    let startedAt: Date
}

struct TodayUpcomingBooking: Codable, Hashable, Sendable {
    let id: UUID
    let startsAt: Date
    let venueName: String
    let context: CaptureContext
}

struct NextBestActionInput: Sendable {
    let readiness: RecordingReadiness
    let activeCapture: TodayActiveCapture?
    let recentSession: TodayLastSession?
    let processingJobs: [ProcessingJob]
    let deviceHealth: [DeviceHealth]
    let upcomingBooking: TodayUpcomingBooking?
    let pendingUpload: ProcessingJob?
    let featureFlags: FeatureFlagConfiguration
    let now: Date
}

struct NextBestActionEngine {
    static let defaultRecentSessionWindow: TimeInterval = 15 * 60

    private let bookingWindow: TimeInterval = 60 * 60
    private let recentSessionWindow: TimeInterval = NextBestActionEngine.defaultRecentSessionWindow

    /// 纯逻辑判定：最近一场录像是否在「刚刚这场」置顶时间窗内（默认 15 分钟，含 15:00 边界）。
    /// - 无录像：false
    /// - 未来时间戳（now < createdAt）：false
    /// - 0 <= elapsed <= window：true
    static func isRecentSessionPrioritized(
        session: TodayLastSession?,
        now: Date,
        window: TimeInterval = defaultRecentSessionWindow
    ) -> Bool {
        guard let session else { return false }
        let elapsed = now.timeIntervalSince(session.createdAt)
        return elapsed >= 0 && elapsed <= window
    }

    func resolve(_ input: NextBestActionInput) -> PrimaryAction {
        if input.activeCapture != nil {
            return PrimaryAction(
                kind: .continueRecording,
                heroState: .active,
                badge: "录制中",
                title: "比赛正在记录",
                detail: "本地录像正在进行",
                buttonTitle: "返回录制"
            )
        }

        if hasSevereDeviceIssue(input) {
            return PrimaryAction(
                kind: .resolveDeviceIssue,
                heroState: .degraded,
                badge: "需处理",
                title: "设备需要处理",
                detail: input.readiness.issues.first?.message ?? "发现严重设备问题",
                buttonTitle: input.readiness.issues.contains(.cameraPermissionDenied) ? "去设置" : "查看问题"
            )
        }

        if let booking = input.upcomingBooking,
           booking.startsAt >= input.now,
           booking.startsAt.timeIntervalSince(input.now) <= bookingWindow {
            let minutes = max(0, Int(booking.startsAt.timeIntervalSince(input.now) / 60))
            return PrimaryAction(
                kind: .upcomingMatch,
                heroState: .upcoming,
                badge: "即将开场",
                title: "\(booking.startsAt.formatted(.dateTime.hour().minute())) · \(booking.venueName)",
                detail: captureCanStart(input.readiness)
                    ? "Kwils 录像已准备好 · 距离比赛 \(minutes) 分钟"
                    : "距离比赛 \(minutes) 分钟 · 设备仍需检查",
                buttonTitle: "准备设备"
            )
        }

        if Self.isRecentSessionPrioritized(
            session: input.recentSession,
            now: input.now,
            window: recentSessionWindow
        ), let session = input.recentSession {
            var summaryParts: [String] = []
            if let scoreline = session.displayScoreline {
                summaryParts.append("比分 \(scoreline)")
            }
            summaryParts.append("时长 \(session.durationText)")
            summaryParts.append(session.analysisStatusText)
            return PrimaryAction(
                kind: .reviewLatestSession,
                heroState: .recentSession,
                badge: "刚刚这场",
                title: "刚刚这场 · \(session.durationText)",
                detail: summaryParts.joined(separator: " · "),
                buttonTitle: "查看回放"
            )
        }

        if input.readiness.status == .ready || input.readiness.status == .degraded {
            let degraded = input.readiness.status == .degraded
            return PrimaryAction(
                kind: .startRecording,
                heroState: degraded ? .degraded : .ready,
                badge: degraded ? "降级可用" : "已就绪",
                title: degraded ? (input.readiness.warnings.first?.message ?? "可以录制") : "设备已经准备好",
                detail: degraded ? "仍可使用主机位录像" : "\(input.readiness.readyCameraCount) 个机位已连接",
                buttonTitle: degraded ? "使用主机位继续" : "开始记录"
            )
        }

        if let session = input.recentSession,
           input.featureFlags.isEnabled(.autoHighlight),
           session.isHighlightReady {
            let count = session.highlightCount
            return PrimaryAction(
                kind: .reviewHighlights,
                heroState: .highlightReady,
                badge: "高光就绪",
                title: "\(count) 个精彩瞬间已经准备好",
                detail: "本场分析已完成",
                buttonTitle: "查看精彩"
            )
        }

        if let pendingUpload = input.pendingUpload, pendingUpload.status == .failed {
            return PrimaryAction(
                kind: .resumeUpload,
                heroState: .processing,
                badge: "上传暂停",
                title: "录像上传需要处理",
                detail: "本地录像安全，恢复网络后可以重试",
                buttonTitle: "恢复上传"
            )
        }

        let activeJobs = input.processingJobs.filter(\.status.isActive)
        if !activeJobs.isEmpty {
            let progress = activeJobs.map(\.progress).reduce(0, +) / Double(activeJobs.count)
            return PrimaryAction(
                kind: .viewActivity,
                heroState: .processing,
                badge: "分析中",
                title: "刚刚的比赛正在分析",
                detail: "AI \(Int((progress * 100).rounded()))%",
                buttonTitle: "查看进度"
            )
        }

        return PrimaryAction(
            kind: .resolveDeviceIssue,
            heroState: .degraded,
            badge: "检查中",
            title: "正在确认录制状态",
            detail: input.readiness.issues.first?.message ?? input.readiness.warnings.first?.message ?? "正在检查设备",
            buttonTitle: "查看状态"
        )
    }

    private func hasSevereDeviceIssue(_ input: NextBestActionInput) -> Bool {
        if input.readiness.issues.contains(where: { $0 != .activeRecording }) {
            return true
        }
        let severeIssues: Set<DeviceHealthIssue> = [.lowStorage, .thermalPressure, .unavailable]
        return input.deviceHealth.contains { !$0.issues.filter(severeIssues.contains).isEmpty }
    }

    private func captureCanStart(_ readiness: RecordingReadiness) -> Bool {
        readiness.status == .ready || readiness.status == .degraded
    }
}

enum TodayTimelineEventKind: String, Codable, Hashable, Sendable {
    case booking
    case recordingCompleted
    case highlightsReady
}

struct TodayTimelineEvent: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let kind: TodayTimelineEventKind
    let timestamp: Date
    let title: String
    let detail: String?
}

extension TodayTimelineEventKind {
    var tone: Color {
        switch self {
        case .booking: ReferenceDesign.statusInfo
        case .recordingCompleted: ReferenceDesign.statusSuccess
        case .highlightsReady: ReferenceDesign.statusWarning
        }
    }
}

enum TodayStatusTone: String, Codable, Hashable, Sendable {
    case success
    case warning
    case critical
    case neutral

    var color: Color {
        switch self {
        case .success: ReferenceDesign.statusSuccess
        case .warning: ReferenceDesign.statusWarning
        case .critical: ReferenceDesign.statusCritical
        case .neutral: ReferenceDesign.secondary
        }
    }
}

struct TodaySnapshotCache {
    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = "kwils.today.snapshot.v3") {
        self.defaults = defaults
        self.key = key
    }

    func load() -> TodaySnapshot? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(TodaySnapshot.self, from: data)
    }

    func save(_ snapshot: TodaySnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: key)
    }

    func remove() {
        defaults.removeObject(forKey: key)
    }
}

extension TodaySnapshot {
    func forInitialCachedDisplay() -> TodaySnapshot {
        var value = self
        value.cacheTimestamp = generatedAt
        value.isFromCache = true
        value.activeCapture = nil
        value.readiness = RecordingReadiness(
            status: .checking,
            issues: [],
            warnings: [.permissionPending],
            readyCameraCount: readiness.readyCameraCount
        )
        value.primaryAction = PrimaryAction(
            kind: .resolveDeviceIssue,
            heroState: .degraded,
            badge: "检查中",
            title: "正在确认录制状态",
            detail: "先展示最近缓存，设备检查完成后立即更新",
            buttonTitle: "查看状态"
        )
        value.deepState = .initialLoading
        return value
    }

    func mergingOfflineCache(_ cached: TodaySnapshot) -> TodaySnapshot {
        var value = self
        if value.lastSession == nil { value.lastSession = cached.lastSession }
        if value.todayStats.recordingCount == 0 { value.todayStats = cached.todayStats }
        if value.timeline.isEmpty {
            value.timeline = cached.timeline.filter { Calendar.current.isDate($0.timestamp, inSameDayAs: generatedAt) }
        }
        value.cacheTimestamp = cached.generatedAt
        value.isFromCache = true
        value.isOffline = true
        return value
    }

    var cacheFingerprint: String {
        let jobs = processingJobs.map { "\($0.id):\($0.status.rawValue):\(Int($0.progress * 100))" }.joined(separator: "|")
        let devices = deviceHealth.map { "\($0.deviceId):\($0.connectionState.rawValue):\($0.issues.map(\.rawValue).joined(separator: ","))" }.joined(separator: "|")
        return [
            String(describing: readiness.status),
            lastSession?.id.uuidString ?? "none",
            activeCapture?.sessionId.uuidString ?? "idle",
            upcomingBooking?.id.uuidString ?? "none",
            jobs,
            devices,
        ].joined(separator: "#")
    }
}

extension ProcessingJobStatus {
    var isActive: Bool {
        self == .queued || self == .preparing || self == .running
    }

    var displayText: String {
        switch self {
        case .queued: "排队中"
        case .preparing: "准备中"
        case .running: "进行中"
        case .completed: "已完成"
        case .failed: "失败"
        case .cancelled: "已取消"
        }
    }
}

extension ProcessingJobType {
    var displayText: String {
        switch self {
        case .mediaValidation: "媒体校验"
        case .videoTranscode: "视频转码"
        case .aiAnalysis: "AI 分析"
        case .videoExport: "视频导出"
        case .thumbnail: "封面生成"
        case .poster: "海报生成"
        case .communityPlayback: "社区播放处理"
        case .hlsProcessing: "视频处理"
        case .upload: "上传"
        }
    }

    var icon: String {
        switch self {
        case .mediaValidation: "checkmark.shield"
        case .videoTranscode: "arrow.triangle.2.circlepath"
        case .aiAnalysis: "sparkles"
        case .videoExport: "square.and.arrow.up"
        case .thumbnail: "photo"
        case .poster: "rectangle.portrait"
        case .communityPlayback: "play.rectangle"
        case .hlsProcessing: "film.stack"
        case .upload: "icloud.and.arrow.up"
        }
    }
}

// MARK: - Activity Center 重试与排序

/// 一次重试请求的结果。同一个失败任务被重复点击时，返回的结果指向同一个任务 id，
/// 不会重复执行，也不会生成第二个任务（幂等）。
enum ActivityRetryOutcome: Hashable, Sendable {
    /// 已重新开始；导出重试会生成新的任务 id。
    case restarted(UUID)
    /// 已在排队或处理中（包括之前的重试已经生效）。
    case alreadyRunning(UUID)
    /// 已经完成，无需重试。
    case alreadyCompleted(UUID)
    /// 该任务类型或当前状态不支持重试（例如用户主动取消）。
    case notRetryable
    /// 找不到对应任务。
    case notFound

    var message: String {
        switch self {
        case .restarted: "已重新开始"
        case .alreadyRunning: "已在处理中"
        case .alreadyCompleted: "已完成"
        case .notRetryable: "该任务不能重试"
        case .notFound: "任务已不存在"
        }
    }
}

/// Activity Center 重试所需的最小媒体能力。`MediaStore` 直接满足；测试用 fake 实现。
@MainActor
protocol ActivityRetryPerforming: AnyObject {
    var uploadTasks: [UploadTask] { get }
    var aiJobs: [AIJob] { get }
    var exportTasks: [ExportTask] { get }
    func retryUpload(_ id: UUID)
    func retryJob(_ id: UUID)
    func export(timelineID: UUID) -> ExportTask?
}

extension MediaStore: ActivityRetryPerforming {}

/// 统一处理上传 / AI / 导出三类任务的重试，并保证重复点击的结果幂等。
/// 不持有额外状态，幂等性完全由媒体层的任务状态推导，所以 Activity Center 关闭重开后依然成立。
@MainActor
struct ActivityRetryService {
    let performer: ActivityRetryPerforming

    func retry(_ job: ProcessingJob) -> ActivityRetryOutcome {
        switch job.type {
        case .upload:
            return retryUpload(job.id)
        case .aiAnalysis:
            return retryAIJob(job.id)
        case .videoExport:
            return retryExport(job.id)
        case .mediaValidation, .videoTranscode, .thumbnail, .poster, .communityPlayback, .hlsProcessing:
            return .notRetryable
        }
    }

    static func canRetry(_ type: ProcessingJobType) -> Bool {
        type == .upload || type == .aiAnalysis || type == .videoExport
    }

    private func retryUpload(_ id: UUID) -> ActivityRetryOutcome {
        guard let task = performer.uploadTasks.first(where: { $0.id == id }) else { return .notFound }
        switch task.state {
        case .failed:
            performer.retryUpload(id)
            return .restarted(id)
        case .completed:
            return .alreadyCompleted(id)
        case .cancelled:
            return .notRetryable
        case .pending, .hashing, .uploading, .paused:
            return .alreadyRunning(id)
        }
    }

    private func retryAIJob(_ id: UUID) -> ActivityRetryOutcome {
        guard let job = performer.aiJobs.first(where: { $0.id == id }) else { return .notFound }
        switch job.state {
        case .failed, .waitingRetry:
            performer.retryJob(id)
            return .restarted(id)
        case .completed:
            return .alreadyCompleted(id)
        case .cancelled:
            return .notRetryable
        case .queued, .uploadingInputs, .processing, .waitingModel:
            return .alreadyRunning(id)
        }
    }

    /// 媒体层没有原地重试导出，重新导出会新建任务。这里先看同一条 timeline 上
    /// 比失败任务更新的导出：进行中或已完成就直接返回它，只有都失败了才新建一次。
    private func retryExport(_ id: UUID) -> ActivityRetryOutcome {
        guard let task = performer.exportTasks.first(where: { $0.id == id }) else { return .notFound }
        switch task.state {
        case .completed:
            return .alreadyCompleted(id)
        case .cancelled:
            return .notRetryable
        case .queued, .rendering, .writing:
            return .alreadyRunning(id)
        case .failed:
            break
        }
        let sameTimeline = performer.exportTasks.filter { $0.timelineID == task.timelineID && $0.id != id }
        if let active = sameTimeline.first(where: { Self.isActive($0.state) }) {
            return .alreadyRunning(active.id)
        }
        if let newerCompleted = sameTimeline
            .filter({ $0.state == .completed && $0.createdAt >= task.createdAt })
            .max(by: { $0.createdAt < $1.createdAt }) {
            return .alreadyCompleted(newerCompleted.id)
        }
        guard let replacement = performer.export(timelineID: task.timelineID) else { return .notFound }
        return .restarted(replacement.id)
    }

    private static func isActive(_ state: ExportState) -> Bool {
        state == .queued || state == .rendering || state == .writing
    }
}

/// Activity Center 的排序：需要处理的失败任务在最前，其次是进行中，
/// 最后是已完成 / 已取消；已完成的按完成时间倒序，旧任务自然降到底部。
enum ActivityCenterOrdering {
    static func sorted(_ jobs: [ProcessingJob]) -> [ProcessingJob] {
        jobs.sorted { left, right in
            let leftRank = rank(left.status)
            let rightRank = rank(right.status)
            if leftRank != rightRank { return leftRank < rightRank }
            let leftDate = sortDate(left)
            let rightDate = sortDate(right)
            if leftDate != rightDate { return leftDate > rightDate }
            return left.id.uuidString < right.id.uuidString
        }
    }

    static func rank(_ status: ProcessingJobStatus) -> Int {
        switch status {
        case .failed: 0
        case .queued, .preparing, .running: 1
        case .completed, .cancelled: 2
        }
    }

    private static func sortDate(_ job: ProcessingJob) -> Date {
        switch job.status {
        case .completed, .cancelled: job.completedAt ?? job.createdAt
        case .failed, .queued, .preparing, .running: job.createdAt
        }
    }
}

struct ActivityCenterView: View {
    @Environment(MediaStore.self) private var media
    let jobs: [ProcessingJob]

    @State private var outcomes: [UUID: ActivityRetryOutcome] = [:]

    var body: some View {
        List {
            if jobs.isEmpty {
                ContentUnavailableView("没有后台任务", systemImage: "checkmark.circle", description: Text("上传、AI 和导出任务会统一显示在这里。"))
            } else {
                ForEach(ActivityCenterOrdering.sorted(jobs)) { job in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Image(systemName: job.type.icon)
                                .foregroundStyle(tone(for: job.status))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(resourceTitle(for: job))
                                    .font(.subheadline.weight(.bold))
                                Text("\(job.type.displayText) · \(job.status.displayText)")
                                    .font(.caption)
                                    .foregroundStyle(ReferenceDesign.secondary)
                            }
                            Spacer()
                            Text("\(Int((job.progress * 100).rounded()))%")
                                .font(.caption.monospacedDigit().weight(.bold))
                        }

                        if job.status.isActive {
                            ProgressView(value: job.progress)
                                .tint(ReferenceDesign.limeDark)
                        }

                        if job.status == .failed, ActivityRetryService.canRetry(job.type) {
                            HStack(spacing: 10) {
                                Button {
                                    retry(job)
                                } label: {
                                    Text("重试")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(ReferenceDesign.limeDark)
                                        .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                                .disabled(isSettled(job))
                                .accessibilityIdentifier("kwils.activity.retry.\(job.id.uuidString.lowercased())")
                                if let outcome = outcomes[job.id] {
                                    Text(outcome.message)
                                        .font(.caption)
                                        .foregroundStyle(ReferenceDesign.secondary)
                                        .accessibilityIdentifier("kwils.activity.retry-outcome.\(job.id.uuidString.lowercased())")
                                }
                            }
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .navigationTitle("后台活动")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("kwils.activity.center")
    }

    private func resourceTitle(for job: ProcessingJob) -> String {
        guard let id = UUID(uuidString: job.resourceId) else { return job.type.displayText }
        return media.asset(id)?.title ?? job.type.displayText
    }

    /// 已经得到「重新开始 / 处理中 / 已完成」结果的行不再允许点击；
    /// 即使再点，服务层也会返回同一个结果。
    private func isSettled(_ job: ProcessingJob) -> Bool {
        switch outcomes[job.id] {
        case .restarted, .alreadyRunning, .alreadyCompleted: true
        case .notRetryable, .notFound, nil: false
        }
    }

    private func retry(_ job: ProcessingJob) {
        outcomes[job.id] = ActivityRetryService(performer: media).retry(job)
    }

    private func tone(for status: ProcessingJobStatus) -> Color {
        switch status {
        case .completed: ReferenceDesign.statusSuccess
        case .failed: ReferenceDesign.statusCritical
        case .cancelled: ReferenceDesign.tertiary
        case .queued, .preparing, .running: ReferenceDesign.statusInfo
        }
    }
}

struct TodayDeviceDetailView: View {
    let devices: [TodayDeviceSummary]
    let health: [DeviceHealth]

    var body: some View {
        List {
            Section("设备健康") {
                ForEach(devices) { device in
                    HStack(spacing: 12) {
                        Image(systemName: device.icon)
                            .foregroundStyle(device.tone.color)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(device.name).font(.subheadline.weight(.bold))
                            Text("\(device.role) · \(device.quality) · \(device.signal)")
                                .font(.caption)
                                .foregroundStyle(ReferenceDesign.secondary)
                        }
                    }
                }
            }

            Section("检查结果") {
                if issueCount == 0 {
                    Label("设备全部就绪", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(ReferenceDesign.statusSuccess)
                } else {
                    Label("\(issueCount) 项异常", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(ReferenceDesign.statusCritical)
                }
            }
        }
        .navigationTitle("设备详情")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("kwils.device.detail")
    }

    private var issueCount: Int {
        health.reduce(0) { $0 + $1.issues.count }
    }
}
