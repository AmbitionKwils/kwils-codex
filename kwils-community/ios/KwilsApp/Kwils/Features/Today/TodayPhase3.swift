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

    var tone: Color {
        switch self {
        case .ready, .highlightReady: Color(hex: 0x1EAD63)
        case .active: Color(hex: 0xFF5C4D)
        case .degraded, .upcoming, .processing: Color(hex: 0xFFB547)
        }
    }

    var eyebrow: String {
        switch self {
        case .ready, .degraded: "当前设备状态"
        case .active: "当前录制状态"
        case .upcoming: "下一场比赛"
        case .processing: "后台处理状态"
        case .highlightReady: "最新分析结果"
        }
    }

    var supportingBadge: String {
        switch self {
        case .ready: "1 次点击进入 Record"
        case .active: "录像以 Record 为准"
        case .degraded: "先处理最重要的问题"
        case .upcoming: "Arena 上下文"
        case .processing: "本地录像不受影响"
        case .highlightReady: "结果来自 SessionAnalysis"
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
    private let bookingWindow: TimeInterval = 60 * 60
    private let recentSessionWindow: TimeInterval = 15 * 60

    func resolve(_ input: NextBestActionInput) -> PrimaryAction {
        if input.activeCapture != nil {
            return PrimaryAction(
                kind: .continueRecording,
                heroState: .active,
                badge: "ACTIVE",
                title: "比赛正在记录",
                detail: "本地录像正在进行",
                buttonTitle: "返回录制"
            )
        }

        if hasSevereDeviceIssue(input) {
            return PrimaryAction(
                kind: .resolveDeviceIssue,
                heroState: .degraded,
                badge: "DEGRADED",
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
                badge: "UPCOMING",
                title: "\(booking.startsAt.formatted(.dateTime.hour().minute())) · \(booking.venueName)",
                detail: captureCanStart(input.readiness)
                    ? "Kwils Capture 已准备好 · 距离比赛 \(minutes) 分钟"
                    : "距离比赛 \(minutes) 分钟 · 设备仍需检查",
                buttonTitle: "准备设备"
            )
        }

        if input.readiness.status == .ready || input.readiness.status == .degraded {
            let degraded = input.readiness.status == .degraded
            return PrimaryAction(
                kind: .startRecording,
                heroState: degraded ? .degraded : .ready,
                badge: degraded ? "DEGRADED" : "READY",
                title: degraded ? (input.readiness.warnings.first?.message ?? "可以录制") : "设备已经准备好",
                detail: degraded ? "仍可使用主机位录像" : "\(input.readiness.readyCameraCount) 个机位已连接",
                buttonTitle: degraded ? "使用主机位继续" : "开始记录"
            )
        }

        if let session = input.recentSession,
           input.now.timeIntervalSince(session.createdAt) >= 0,
           input.now.timeIntervalSince(session.createdAt) <= recentSessionWindow {
            return PrimaryAction(
                kind: .reviewLatestSession,
                heroState: .processing,
                badge: "SESSION COMPLETE",
                title: "\(session.durationText) 的比赛已保存",
                detail: session.analysisStatusText,
                buttonTitle: "查看回放"
            )
        }

        if let session = input.recentSession,
           input.featureFlags.isEnabled(.autoHighlight),
           session.isHighlightReady {
            let count = session.highlightCount
            return PrimaryAction(
                kind: .reviewHighlights,
                heroState: .highlightReady,
                badge: "HIGHLIGHT READY",
                title: "\(count) 个精彩瞬间已经准备好",
                detail: "本场分析已完成",
                buttonTitle: "查看精彩"
            )
        }

        if let pendingUpload = input.pendingUpload, pendingUpload.status == .failed {
            return PrimaryAction(
                kind: .resumeUpload,
                heroState: .processing,
                badge: "UPLOAD PAUSED",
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
                badge: "PROCESSING",
                title: "刚刚的比赛正在分析",
                detail: "AI \(Int((progress * 100).rounded()))%",
                buttonTitle: "查看进度"
            )
        }

        return PrimaryAction(
            kind: .resolveDeviceIssue,
            heroState: .degraded,
            badge: "CHECKING",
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
        case .booking: Color(hex: 0x2E8BFF)
        case .recordingCompleted: Color(hex: 0x1EAD63)
        case .highlightsReady: Color(hex: 0xFFB547)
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
        case .success: Color(hex: 0x1EAD63)
        case .warning: Color(hex: 0xFFB547)
        case .critical: Color(hex: 0xFF6B5A)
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
            badge: "CHECKING",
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

struct ActivityCenterView: View {
    @Environment(MediaStore.self) private var media
    let jobs: [ProcessingJob]

    var body: some View {
        List {
            if jobs.isEmpty {
                ContentUnavailableView("没有后台任务", systemImage: "checkmark.circle", description: Text("上传、AI 和导出任务会统一显示在这里。"))
            } else {
                ForEach(sortedJobs) { job in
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

                        if job.status == .failed, canRetry(job) {
                            Button("重试") { retry(job) }
                                .font(.caption.weight(.bold))
                                .foregroundStyle(ReferenceDesign.limeDark)
                                .accessibilityIdentifier("kwils.activity.retry.\(job.id.uuidString.lowercased())")
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .navigationTitle("Activity Center")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("kwils.activity.center")
    }

    private var sortedJobs: [ProcessingJob] {
        jobs.sorted {
            let left = statusRank($0.status)
            let right = statusRank($1.status)
            if left != right { return left < right }
            return $0.createdAt > $1.createdAt
        }
    }

    private func statusRank(_ status: ProcessingJobStatus) -> Int {
        switch status {
        case .failed: 0
        case .queued, .preparing, .running: 1
        case .completed, .cancelled: 2
        }
    }

    private func resourceTitle(for job: ProcessingJob) -> String {
        guard let id = UUID(uuidString: job.resourceId) else { return job.type.displayText }
        return media.asset(id)?.title ?? job.type.displayText
    }

    private func canRetry(_ job: ProcessingJob) -> Bool {
        job.type == .upload || job.type == .aiAnalysis
    }

    private func retry(_ job: ProcessingJob) {
        switch job.type {
        case .upload:
            media.retryUpload(job.id)
        case .aiAnalysis:
            media.retryJob(job.id)
        case .mediaValidation, .videoTranscode, .videoExport, .thumbnail, .poster, .communityPlayback, .hlsProcessing:
            break
        }
    }

    private func tone(for status: ProcessingJobStatus) -> Color {
        switch status {
        case .completed: Color(hex: 0x1EAD63)
        case .failed: Color(hex: 0xFF6B5A)
        case .cancelled: ReferenceDesign.tertiary
        case .queued, .preparing, .running: Color(hex: 0x2E8BFF)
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
                    Label("All Systems Ready", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Color(hex: 0x1EAD63))
                } else {
                    Label("\(issueCount) Issue", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color(hex: 0xFF6B5A))
                }
            }
        }
        .navigationTitle("Device Detail")
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("kwils.device.detail")
    }

    private var issueCount: Int {
        health.reduce(0) { $0 + $1.issues.count }
    }
}
