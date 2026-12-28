import Foundation
import CryptoKit
import Network
import os
import SwiftUI

enum NetworkConnectionKind: Sendable {
    case unknown
    case offline
    case wifi
    case cellular
    case wired
    case other
}

enum JobStatusUpdateTransport: Sendable {
    case idle
    case connecting
    case realtime
    case pollingFallback
    case offline
    case loginRequired
}

struct MediaPersistedState: Codable {
    var sessions: [RecordingSession]
    var assets: [RecordingAsset]
    var timelines: [TimelineDraft]
    var aiJobs: [AIJob]
    var uploadTasks: [UploadTask]
    var exportTasks: [ExportTask]
    var providers: [AIProvider]
    var models: [ModelConfig]
    var notifications: [MediaNotification]?
    var remoteTerminationTasks: [RemoteTerminationTask]?
}

final class MediaPersistenceRepository: @unchecked Sendable {
    static let shared = MediaPersistenceRepository(url: defaultStateURL())

    private static let logger = Logger(subsystem: "com.kwils.app", category: "MediaPersistence")
    private let url: URL?
    private let queue: DispatchQueue
    private var pendingSnapshot: MediaPersistedState?
    private var writeScheduled = false

    init(url: URL?, label: String = "com.kwils.media.persistence") {
        self.url = url
        queue = DispatchQueue(label: label, qos: .utility)
    }

    func enqueue(_ snapshot: MediaPersistedState) {
        queue.async { [self] in
            pendingSnapshot = snapshot
            guard !writeScheduled else { return }
            writeScheduled = true
            queue.asyncAfter(deadline: .now() + 0.05) { [self] in
                writePendingSnapshot()
            }
        }
    }

    func saveImmediately(_ snapshot: MediaPersistedState) {
        queue.sync { [self] in
            pendingSnapshot = snapshot
            writePendingSnapshot()
        }
    }

    func flush() {
        queue.sync { [self] in
            writePendingSnapshot()
        }
    }

    func load() -> MediaPersistedState? {
        queue.sync { [self] in
            writePendingSnapshot()
            guard let url, let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(MediaPersistedState.self, from: data)
        }
    }

    private func writePendingSnapshot() {
        guard let snapshot = pendingSnapshot else {
            writeScheduled = false
            return
        }
        guard let url else {
            pendingSnapshot = nil
            writeScheduled = false
            return
        }
        do {
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: url, options: .atomic)
            pendingSnapshot = nil
        } catch {
            Self.logger.error("Media state write failed: \(error.localizedDescription, privacy: .public)")
        }
        writeScheduled = false
    }

    private static func defaultStateURL() -> URL? {
        guard let base = try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ) else { return nil }
        let directory = base.appendingPathComponent("KwilsMedia", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("media-state.json")
    }
}

// ============================================================================
// Kwils Media — MediaStore(统一媒体数据源 + 任务编排)
// ----------------------------------------------------------------------------
// App 与后台共享同一份语义。驱动状态机、跑 AI/上传/导出队列、写审计与实时事件、
// 整树持久化到磁盘。所有具体能力都来自可替换的 service(见 MediaServices/Pipeline)。
// ============================================================================

@MainActor
@Observable
final class MediaStore {

    // MARK: 实体(统一数据源)
    private(set) var sessions: [RecordingSession] = []
    private(set) var assets: [RecordingAsset] = []
    private(set) var timelines: [TimelineDraft] = []
    private(set) var aiJobs: [AIJob] = []
    private(set) var uploadTasks: [UploadTask] = []
    private(set) var exportTasks: [ExportTask] = []
    private(set) var providers: [AIProvider] = [.mockLocal, .mockCloud]
    private(set) var models: [ModelConfig] = []
    private(set) var auditLog: [MediaAuditLog] = []
    private(set) var recentEvents: [MediaRealtimeEvent] = []
    private(set) var notifications: [MediaNotification] = []
    private(set) var remoteTerminationTasks: [RemoteTerminationTask] = []

    var unreadNotificationCount: Int {
        notifications.lazy.filter { !$0.isRead }.count
    }

    var pendingRemoteTerminationCount: Int {
        remoteTerminationTasks.lazy.filter { $0.state != .completed }.count
    }

    /// 系统网络状态(同步中心 / AI Gateway 用),由 NWPathMonitor 驱动。
    var isOnline: Bool = true
    private(set) var networkConnection: NetworkConnectionKind = .unknown
    private(set) var jobStatusUpdateTransport: JobStatusUpdateTransport = .idle
    private(set) var uploadAuthorized = false
    var uploadPolicy: UploadTask.NetworkPolicy = .wifiAndCellular

    // MARK: 可替换 service
    let editor: any EditorServing = DefaultEditorService()
    let exporter: any ExportServing
    let uploader: any UploadServing = ChunkedUploadService()
    let syncer: any SyncServing = DefaultSyncService()
    let thumbnails: any ThumbnailServing = LocalThumbnailService()
    let waveforms: any WaveformServing = MockWaveformService()
    let player: any PlayerServing = DefaultPlayerService()
    /// 真实上传走 /media/uploads/* 分片续传,完成后返回云端 video id。
    private let uploadAPI: APIClient
    /// 媒体实体同步到后端(/media/sync),后台据此读真实数据。
    private let syncClient: APIClient
    private let persistence: MediaPersistenceRepository
    private var lastSyncAt = Date.distantPast
    /// 用户级 SSE 是主通道;轮询只在 SSE 不可用时作为降级。
    private var jobEventTask: Task<Void, Never>?
    private var jobPollTask: Task<Void, Never>?
    private var wantsJobStatusUpdates = false
    private var aiExecutions: [UUID: Task<Void, Never>] = [:]
    private var uploadExecutions: [UUID: Task<Void, Never>] = [:]
    private var pendingUploadDriveRequests: Set<UUID> = []
    #if DEBUG
    private var previewRecoverableUploadIDs: Set<UUID> = []
    #endif
    private var exportExecutions: [UUID: Task<Void, Never>] = [:]
    private var remoteTerminationExecutions: [UUID: Task<Void, Never>] = [:]
    private var pathMonitor: NWPathMonitor?
    private let pathMonitorQueue = DispatchQueue(label: "com.kwils.media.network-monitor")

    private let providerClients: [String: AIProviderClient] = {
        let local = LocalEngineProvider()
        let cloud = KwilsCloudAIProvider()   // 真实云端:调既有 /api/ai + /api/vision
        return [local.providerID: local, cloud.providerID: cloud]
    }()

    private var gateway: LocalFirstAIGateway {
        LocalFirstAIGateway(registry: AIProviderRegistry(providers: providers, clients: providerClients))
    }

    // MARK: 生命周期
    init(
        seedIfEmpty: Bool = false,
        uploadAPI: APIClient = APIClient(timeout: 1800),
        syncClient: APIClient = APIClient(timeout: 30),
        monitorConnectivity: Bool = true,
        exporter: any ExportServing = DefaultExportService(),
        persistence: MediaPersistenceRepository = .shared
    ) {
        self.uploadAPI = uploadAPI
        self.syncClient = syncClient
        self.exporter = exporter
        self.persistence = persistence
        load()
        if assets.isEmpty && seedIfEmpty { seedDemo() }
        if monitorConnectivity { startConnectivityMonitoring() }
    }

    private func startConnectivityMonitoring() {
        let monitor = NWPathMonitor()
        pathMonitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            let isOnline = path.status == .satisfied
            let connection: NetworkConnectionKind
            if !isOnline {
                connection = .offline
            } else if path.usesInterfaceType(.wifi) {
                connection = .wifi
            } else if path.usesInterfaceType(.cellular) {
                connection = .cellular
            } else if path.usesInterfaceType(.wiredEthernet) {
                connection = .wired
            } else {
                connection = .other
            }
            Task { @MainActor [weak self] in
                self?.applyConnectivity(isOnline: isOnline, connection: connection)
            }
        }
        monitor.start(queue: pathMonitorQueue)
    }

    private func applyConnectivity(isOnline: Bool, connection: NetworkConnectionKind) {
        let restored = !self.isOnline && isOnline
        let connectionChanged = networkConnection != connection
        self.isOnline = isOnline
        networkConnection = connection
        if !isOnline {
            jobEventTask?.cancel()
            jobEventTask = nil
            stopJobStatusPolling()
            jobStatusUpdateTransport = .offline
            reconcileSync()
            return
        }
        if restored || connectionChanged {
            reconcileSync()
            if wantsJobStatusUpdates { startJobStatusEventStream() }
        }
    }

    func updateUploadAuthorization(_ authorized: Bool) {
        guard uploadAuthorized != authorized else { return }
        uploadAuthorized = authorized
        reconcileSync()
    }

    // MARK: - 录制会话状态机

    @discardableResult
    func startSession(courtName: String, resolution: CaptureResolution = .p1080, frameRate: Int = 30) -> RecordingSession {
        let session = RecordingSession.new(courtName: courtName, resolution: resolution, frameRate: frameRate)
        sessions.append(session)
        audit(actor: "user", action: "session.create", subject: "RecordingSession", id: session.id.uuidString, detail: courtName)
        persist()
        return session
    }

    /// 合法迁移则更新、写审计、发实时事件;非法迁移被拒绝并记审计(可解释)。
    @discardableResult
    func transition(sessionID: UUID, to next: RecordingSessionState, error: MediaError? = nil) -> Bool {
        guard let idx = sessions.firstIndex(where: { $0.id == sessionID }) else { return false }
        let current = sessions[idx].state
        guard current.canTransition(to: next) else {
            audit(actor: "system", action: "session.transition.rejected", subject: "RecordingSession",
                  id: sessionID.uuidString, detail: "\(current.rawValue) ✗→ \(next.rawValue)")
            return false
        }
        sessions[idx].state = next
        sessions[idx].updatedAt = Date()
        if next == .recording && sessions[idx].startedAt == nil { sessions[idx].startedAt = Date() }
        if next == .recording {
            let signpost = PerformanceSignposter.shared.begin(.startCapture)
            PerformanceSignposter.shared.end(signpost)
        }
        if next == .finalizing {
            sessions[idx].endedAt = Date()
            let signpost = PerformanceSignposter.shared.begin(.stopCapture)
            PerformanceSignposter.shared.end(signpost)
        }
        if let error { sessions[idx].lastError = error }
        audit(actor: "user", action: "session.transition", subject: "RecordingSession",
              id: sessionID.uuidString, detail: "\(current.rawValue) → \(next.rawValue)")
        emit(.recordingSessionUpdated, sessionID.uuidString, message: next.label)
        persist()
        return true
    }

    func addMarker(sessionID: UUID, time: TimeInterval, kind: MediaMarker.Kind, label: String? = nil, payload: String? = nil) {
        guard let idx = sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        let marker = MediaMarker(id: UUID(), time: time, kind: kind, label: label ?? kind.label,
                                 payload: payload, createdBy: "user", createdAt: Date())
        sessions[idx].markers.append(marker)
        persist()
    }

    func updateSessionCaptureContext(
        sessionID: UUID,
        cameraSlotIDs: [String],
        activeSlotID: String?,
        captureMode: RecordingCaptureMode
    ) {
        guard let idx = sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        sessions[idx].cameraSlotIDs = cameraSlotIDs
        sessions[idx].activeSlotID = activeSlotID
        sessions[idx].captureMode = captureMode
        sessions[idx].updatedAt = Date()
        persist()
    }

    // MARK: - 资产入库(落盘后)

    @discardableResult
    func finalizeAsset(from session: RecordingSession, title: String, localPath: String?, duration: TimeInterval, byteSize: Int64) -> RecordingAsset {
        let now = Date()
        var asset = RecordingAsset(
            id: UUID(), sessionID: session.id, title: title, courtName: session.courtName,
            kind: .video, duration: duration, resolution: session.resolution, localPath: localPath,
            remoteID: nil, checksum: nil, byteSize: byteSize, coverFrame: nil, derived: [],
            markers: session.markers, segments: [], highlights: [], motionReportJSON: nil,
            uploadState: .pending, aiState: nil, createdAt: now, updatedAt: now)
        asset.frameRate = session.frameRate
        asset.sessionState = session.state
        asset.cameraSlotIDs = session.cameraSlotIDs
        asset.activeSlotID = session.activeSlotID
        asset.captureMode = session.captureMode
        asset.failureReason = session.lastError?.message
        assets.append(asset)
        if let si = sessions.firstIndex(where: { $0.id == session.id }) { sessions[si].producedAssetID = asset.id }
        audit(actor: "user", action: "asset.finalize", subject: "RecordingAsset", id: asset.id.uuidString, detail: title)
        emit(.recordingSaved, asset.id.uuidString, message: title)
        persist(forceSync: true)
        return asset
    }

    /// 桥接现有 App 的 Recording → 统一 RecordingAsset(逐步迁移用)。
    @discardableResult
    func ingest(recording: Recording) -> RecordingAsset {
        if let existing = asset(recording.id) { return existing }
        let asset = makeAsset(from: recording)
        upsertAsset(asset)
        persist()
        return asset
    }

    @discardableResult
    func ingestImage(localURL: URL, title: String) -> MediaAsset {
        if let existing = assets.first(where: { $0.kind == .image && $0.localPath == localURL.path }) {
            return existing
        }
        let now = Date()
        let image = MediaAsset(
            id: UUID(),
            sessionID: nil,
            title: title,
            courtName: "",
            kind: .image,
            duration: 0,
            resolution: .p1080,
            localPath: localURL.path,
            remoteID: nil,
            checksum: nil,
            byteSize: fileSize(localURL.path),
            coverFrame: nil,
            derived: [],
            markers: [],
            segments: [],
            highlights: [],
            motionReportJSON: nil,
            uploadState: .pending,
            aiState: nil,
            createdAt: now,
            updatedAt: now
        )
        upsertAsset(image)
        audit(actor: "user", action: "image.ingest", subject: "MediaAsset", id: image.id.uuidString, detail: title)
        persist(forceSync: true)
        return image
    }

    func markImageUploadCompleted(assetID: UUID, remoteID: UUID) {
        guard let index = assets.firstIndex(where: { $0.id == assetID && $0.kind == .image }) else { return }
        assets[index].remoteID = remoteID
        assets[index].uploadState = .completed
        assets[index].updatedAt = Date()
        audit(actor: "system", action: "image.upload.completed", subject: "MediaAsset", id: assetID.uuidString, detail: "remote=\(remoteID)")
        persist(forceSync: true)
    }

    private func makeAsset(from recording: Recording) -> RecordingAsset {
        let now = Date()
        let markers = (recording.liveMarkers ?? []).map {
            MediaMarker(id: UUID(), time: TimeInterval($0.second), kind: .highlight, label: $0.kind, payload: nil, createdBy: "user", createdAt: now)
        }
        let size = recording.localURLString.map { fileSize($0) } ?? 0
        let asset = RecordingAsset(
            id: recording.id, sessionID: nil, title: recording.title, courtName: recording.courtName,
            kind: .video, duration: recording.duration, resolution: .p1080, localPath: recording.localURLString,
            remoteID: recording.remoteID, checksum: nil, byteSize: size, coverFrame: nil, derived: [],
            markers: markers, segments: [], highlights: [], motionReportJSON: nil,
            uploadState: recording.remoteID == nil ? .pending : .completed, aiState: nil, createdAt: recording.createdAt, updatedAt: now)
        var capturedAsset = asset
        capturedAsset.captureMode = recording.captureMode
        return capturedAsset
    }

    /// 把既有 App 的真实录像(本机/导入,非演示)桥接进媒体工作台。幂等(按 id 去重)。
    func bridgeRecordings(_ recordings: [Recording]) {
        var seenIDs = Set(assets.map(\.id))
        let missing = recordings.filter { recording in
            recording.source != .demo && seenIDs.insert(recording.id).inserted
        }
        guard !missing.isEmpty else { return }
        assets.append(contentsOf: missing.map(makeAsset))
        persist()
    }

    private func fileSize(_ path: String) -> Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: path)
        return (attrs?[.size] as? Int64) ?? 0
    }

    func asset(_ id: UUID) -> RecordingAsset? { assets.first { $0.id == id } }

    @discardableResult
    func registerCommunityPlayback(sourceAssetID: UUID, localURL: URL, duration: TimeInterval) -> RecordingAsset? {
        guard let sourceIndex = assets.firstIndex(where: { $0.id == sourceAssetID }) else { return nil }
        let now = Date()
        let playbackID = UUID()
        let derived = DerivedMediaAsset(
            id: playbackID,
            parentAssetID: sourceAssetID,
            role: .communityPlayback,
            kind: .video,
            localPath: localURL.path,
            remotePath: nil,
            byteSize: fileSize(localURL.path),
            createdAt: now
        )
        assets[sourceIndex].derived.removeAll { $0.role == .communityPlayback }
        assets[sourceIndex].derived.append(derived)
        assets[sourceIndex].updatedAt = now

        let source = assets[sourceIndex]
        let playback = RecordingAsset(
            id: playbackID,
            sessionID: source.sessionID,
            title: "\(source.title) · Community",
            courtName: source.courtName,
            kind: .video,
            duration: duration,
            resolution: .p720,
            frameRate: min(source.frameRate ?? 30, 30),
            sessionState: source.sessionState,
            cameraSlotIDs: nil,
            activeSlotID: nil,
            captureMode: .highlight,
            failureReason: nil,
            localPath: localURL.path,
            remoteID: nil,
            checksum: nil,
            byteSize: derived.byteSize,
            coverFrame: source.coverFrame,
            derived: [],
            markers: [],
            segments: [],
            highlights: [],
            motionReportJSON: nil,
            uploadState: .pending,
            aiState: nil,
            createdAt: now,
            updatedAt: now
        )
        upsertAsset(playback)
        audit(actor: "user", action: "community.playback.created", subject: "RecordingAsset", id: playbackID.uuidString, detail: source.title)
        persist(forceSync: true)
        return playback
    }

    func deletionImpact(assetID: UUID) -> MediaAssetDeletionImpact? {
        guard let asset = asset(assetID) else { return nil }
        let timelineIDs = Set(timelines.filter { $0.assetIDs.contains(assetID) }.map(\.id))
        let relatedAIJobs = aiJobs.filter { job in
            job.assetID == assetID || (job.timelineID.map(timelineIDs.contains) ?? false)
        }
        let relatedUploads = uploadTasks.filter { $0.assetID == assetID }
        return MediaAssetDeletionImpact(
            assetID: assetID,
            title: asset.title,
            hasLocalFile: asset.localURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false,
            hasRemoteCopy: asset.remoteID != nil,
            localBytes: asset.byteSize,
            timelineCount: timelineIDs.count,
            aiJobCount: relatedAIJobs.count,
            uploadTaskCount: relatedUploads.count,
            exportTaskCount: exportTasks.filter { timelineIDs.contains($0.timelineID) }.count,
            remoteUploadAbortCount: relatedUploads.filter(Self.needsRemoteUploadAbort).count,
            remoteAIJobCancelCount: relatedAIJobs.filter(Self.needsRemoteAIJobCancel).count
        )
    }

    @discardableResult
    func removeAsset(_ id: UUID) -> MediaAssetDeletionImpact? {
        guard let impact = deletionImpact(assetID: id), let target = asset(id) else { return nil }
        let timelineIDs = Set(timelines.filter { $0.assetIDs.contains(id) }.map(\.id))
        let relatedExportIDs = Set(exportTasks.filter { timelineIDs.contains($0.timelineID) }.map(\.id))
        let relatedUploadIDs = Set(uploadTasks.filter { $0.assetID == id }.map(\.id))
        let relatedAIJobIDs = Set(aiJobs.filter { job in
            job.assetID == id || (job.timelineID.map(timelineIDs.contains) ?? false)
        }.map(\.id))
        let remoteUploadIDs = uploadTasks
            .filter { relatedUploadIDs.contains($0.id) && Self.needsRemoteUploadAbort($0) }
            .compactMap(\.remoteUploadID)
        let remoteAIJobIDs = aiJobs
            .filter { relatedAIJobIDs.contains($0.id) && Self.needsRemoteAIJobCancel($0) }
            .map(\.id)

        for exportID in relatedExportIDs {
            exportExecutions[exportID]?.cancel()
            exportExecutions[exportID] = nil
        }
        for uploadID in relatedUploadIDs {
            uploadExecutions[uploadID]?.cancel()
            uploadExecutions[uploadID] = nil
        }
        for jobID in relatedAIJobIDs {
            aiExecutions[jobID]?.cancel()
            aiExecutions[jobID] = nil
        }

        var filePaths = Set<String>()
        if let path = target.localPath { filePaths.insert(path) }
        for derived in target.derived {
            if let path = derived.localPath { filePaths.insert(path) }
        }
        for task in exportTasks where relatedExportIDs.contains(task.id) {
            if let path = task.outputPath { filePaths.insert(path) }
        }
        for path in filePaths where FileManager.default.fileExists(atPath: path) {
            try? FileManager.default.removeItem(atPath: path)
        }

        pendingUploadDriveRequests.subtract(relatedUploadIDs)
        exportTasks.removeAll { relatedExportIDs.contains($0.id) }
        uploadTasks.removeAll { $0.assetID == id }
        aiJobs.removeAll { job in
            job.assetID == id || (job.timelineID.map(timelineIDs.contains) ?? false)
        }
        timelines.removeAll { timelineIDs.contains($0.id) }
        assets.removeAll { $0.id == id }
        for index in sessions.indices where sessions[index].producedAssetID == id {
            sessions[index].producedAssetID = nil
        }

        let remoteTerminationTaskID: UUID?
        if remoteUploadIDs.isEmpty && remoteAIJobIDs.isEmpty {
            remoteTerminationTaskID = nil
        } else {
            let taskID = UUID()
            remoteTerminationTasks.insert(
                RemoteTerminationTask(
                    id: taskID,
                    assetID: id,
                    assetTitle: impact.title,
                    pendingUploadIDs: remoteUploadIDs,
                    pendingAIJobIDs: remoteAIJobIDs,
                    confirmedUploadCount: 0,
                    confirmedAIJobCount: 0,
                    state: .pending,
                    attemptCount: 0,
                    lastError: nil,
                    createdAt: Date(),
                    updatedAt: Date()
                ),
                at: 0
            )
            remoteTerminationTaskID = taskID
        }

        audit(
            actor: "user",
            action: "asset.delete_local",
            subject: "RecordingAsset",
            id: id.uuidString,
            detail: "timelines=\(impact.timelineCount); jobs=\(impact.aiJobCount); uploads=\(impact.uploadTaskCount); exports=\(impact.exportTaskCount); remote_preserved=\(impact.hasRemoteCopy)"
        )
        if remoteTerminationTaskID != nil {
            audit(
                actor: "user",
                action: "asset.remote_termination.requested",
                subject: "RecordingAsset",
                id: id.uuidString,
                detail: "uploads=\(remoteUploadIDs.count); ai_jobs=\(remoteAIJobIDs.count); cloud_asset_preserved=true"
            )
        }
        emit(.mediaAssetDeleted, id.uuidString, message: "已从本机删除 \(impact.title)")
        persist()
        if let remoteTerminationTaskID {
            retryRemoteTermination(remoteTerminationTaskID)
        }
        return impact
    }

    private static func needsRemoteUploadAbort(_ task: UploadTask) -> Bool {
        task.remoteUploadID != nil && task.state != .completed && task.state != .cancelled
    }

    private static func needsRemoteAIJobCancel(_ job: AIJob) -> Bool {
        !job.executedLocally && [.uploadingInputs, .processing, .waitingModel].contains(job.state)
    }

    func retryRemoteTermination(_ id: UUID) {
        guard
            let index = remoteTerminationTasks.firstIndex(where: { $0.id == id }),
            remoteTerminationTasks[index].pendingCount > 0,
            remoteTerminationTasks[index].state != .running,
            remoteTerminationExecutions[id] == nil
        else { return }

        remoteTerminationTasks[index].state = .running
        remoteTerminationTasks[index].attemptCount += 1
        remoteTerminationTasks[index].lastError = nil
        remoteTerminationTasks[index].updatedAt = Date()
        persist()

        remoteTerminationExecutions[id] = Task { [weak self] in
            await self?.performRemoteTermination(id)
        }
    }

    private func performRemoteTermination(_ id: UUID) async {
        guard let task = remoteTerminationTasks.first(where: { $0.id == id }) else { return }
        let uploadIDs = task.pendingUploadIDs
        let aiJobIDs = task.pendingAIJobIDs
        let uploadTotal = task.confirmedUploadCount + uploadIDs.count
        let aiJobTotal = task.confirmedAIJobCount + aiJobIDs.count
        var failures: [String] = []

        for uploadID in uploadIDs {
            guard !Task.isCancelled else { break }
            do {
                let response: MediaAbortResponse = try await uploadAPI.post(
                    "/media/uploads/\(uploadID)/abort",
                    body: EmptyRequest()
                )
                if response.aborted || response.alreadyAborted {
                    confirmRemoteUpload(taskID: id, uploadID: uploadID)
                } else {
                    failures.append("upload:\(uploadID)")
                }
            } catch {
                failures.append("upload:\(uploadID)")
            }
        }
        for jobID in aiJobIDs {
            guard !Task.isCancelled else { break }
            do {
                let response: MediaAICancelResponse = try await syncClient.post(
                    "/api/ai/jobs/\(jobID.uuidString)/cancel",
                    body: EmptyRequest()
                )
                if response.cancelled || response.alreadyCancelled {
                    confirmRemoteAIJob(taskID: id, jobID: jobID)
                } else {
                    failures.append("ai_job:\(jobID.uuidString)")
                }
            } catch {
                failures.append("ai_job:\(jobID.uuidString)")
            }
        }

        guard let index = remoteTerminationTasks.firstIndex(where: { $0.id == id }) else { return }
        let completed = remoteTerminationTasks[index].pendingCount == 0
        remoteTerminationTasks[index].state = completed ? .completed : .partialFailure
        remoteTerminationTasks[index].lastError = completed
            ? nil
            : "还有 \(remoteTerminationTasks[index].pendingCount) 项未得到服务器确认，请检查网络后重试。"
        remoteTerminationTasks[index].updatedAt = Date()
        let result = remoteTerminationTasks[index]
        audit(
            actor: "system",
            action: completed ? "asset.remote_termination.confirmed" : "asset.remote_termination.partial_failure",
            subject: "RecordingAsset",
            id: result.assetID.uuidString,
            detail: "uploads_confirmed=\(result.confirmedUploadCount)/\(uploadTotal); ai_jobs_confirmed=\(result.confirmedAIJobCount)/\(aiJobTotal); failures=\(failures.joined(separator: ",")); cloud_asset_preserved=true"
        )
        remoteTerminationExecutions[id] = nil
        persist(forceSync: true)
    }

    private func confirmRemoteUpload(taskID: UUID, uploadID: String) {
        guard
            let index = remoteTerminationTasks.firstIndex(where: { $0.id == taskID }),
            remoteTerminationTasks[index].pendingUploadIDs.contains(uploadID)
        else { return }
        remoteTerminationTasks[index].pendingUploadIDs.removeAll { $0 == uploadID }
        remoteTerminationTasks[index].confirmedUploadCount += 1
        remoteTerminationTasks[index].updatedAt = Date()
        persist()
    }

    private func confirmRemoteAIJob(taskID: UUID, jobID: UUID) {
        guard
            let index = remoteTerminationTasks.firstIndex(where: { $0.id == taskID }),
            remoteTerminationTasks[index].pendingAIJobIDs.contains(jobID)
        else { return }
        remoteTerminationTasks[index].pendingAIJobIDs.removeAll { $0 == jobID }
        remoteTerminationTasks[index].confirmedAIJobCount += 1
        remoteTerminationTasks[index].updatedAt = Date()
        persist()
    }

    /// Capture 保存后的 RC 标准管线:录像入库、保留现场打点、排队本地/云端阶段性 AI 任务。
    @discardableResult
    func startReleasePipeline(for recording: Recording) -> RecordingAsset {
        var asset = ingest(recording: recording)
        let jobs = enqueueReleaseJobs(assetID: asset.id)
        if asset.remoteID == nil {
            _ = startUpload(assetID: asset.id)
        }

        if !jobs.isEmpty, let idx = assets.firstIndex(where: { $0.id == asset.id }) {
            assets[idx].aiState = .queued
            assets[idx].updatedAt = Date()
            asset = assets[idx]
        }
        audit(actor: "system", action: "asset.release_pipeline", subject: "RecordingAsset",
              id: asset.id.uuidString, detail: "queued=\(jobs.map { $0.type.rawValue }.joined(separator: ",")); upload=ensured")
        emit(
            .mediaAssetUpdated,
            asset.id.uuidString,
            message: jobs.isEmpty ? "录像已保存；AI 自动分析未启用" : "发布候选 AI 管线已排队"
        )
        persist()
        return asset
    }

    @discardableResult
    func enqueueReleaseJobs(assetID: UUID) -> [AIJob] {
        guard AnalysisConsentStore.shared.allowsAutomaticAnalysis else {
            audit(
                actor: "system",
                action: "aijob.auto_skipped",
                subject: "RecordingAsset",
                id: assetID.uuidString,
                detail: "allow_analysis=false"
            )
            persist()
            return []
        }
        let requiredJobs: [AIJob.JobType] = [
            .qualityScore,
            .courtDetect,
            .highlightLocal,
            .rallySegment,
            .reelGenerate,
        ]

        return requiredJobs.compactMap { type in
            guard !hasQueuedReleaseJob(type, assetID: assetID) else { return nil }
            return enqueueAIJob(type: type, assetID: assetID)
        }
    }

    private func hasQueuedReleaseJob(_ type: AIJob.JobType, assetID: UUID) -> Bool {
        aiJobs.contains { job in
            job.assetID == assetID && job.type == type && job.state != .cancelled
        }
    }

    // MARK: - AI 任务系统(队列 + Gateway)

    @discardableResult
    func enqueueAIJob(type: AIJob.JobType, assetID: UUID?, timelineID: UUID? = nil) -> AIJob {
        var job = AIJob.new(type: type, assetID: assetID, timelineID: timelineID)
        // 注入执行上下文:provider 据此调真实后端(视频任务需 remoteVideoID = 已上传的云端 id)。
        if let aid = assetID, let asset = asset(aid) {
            job.context = AIJobContext(remoteVideoID: asset.remoteID, localRecordingID: aid,
                                       title: asset.title, courtName: asset.courtName, tags: [],
                                       reviewText: nil, targetDurationSeconds: 20)
        }
        if let decision = gateway.plan(job, online: isOnline) {
            job.providerID = decision.providerID
            job.executedLocally = decision.executedLocally
        }
        aiJobs.append(job)
        if let aid = assetID, let i = assets.firstIndex(where: { $0.id == aid }) { assets[i].aiState = .queued }
        audit(actor: "user", action: "aijob.enqueue", subject: "AIJob", id: job.id.uuidString, detail: type.label)
        persist()
        if Self.canRun(job) {
            launchJob(job.id)
        }
        return job
    }

    /// 推进队列里所有未完成任务(联网后调用以“自动继续 AI 处理”)。
    func resumeAIQueue() {
        for index in aiJobs.indices where aiJobs[index].state == .waitingRetry || aiJobs[index].state == .queued {
            hydrateExecutionContextIfPossible(at: index)
            let job = aiJobs[index]
            guard Self.canRun(job) else { continue }
            launchJob(job.id)
        }
    }

    private func launchJob(_ id: UUID) {
        guard aiExecutions[id] == nil else { return }
        aiExecutions[id] = Task { [weak self] in
            guard let self else { return }
            await self.runJob(id)
            self.aiExecutions[id] = nil
        }
    }

    private func hydrateExecutionContextIfPossible(at index: Int) {
        guard aiJobs.indices.contains(index),
              let assetID = aiJobs[index].assetID,
              let asset = asset(assetID)
        else { return }

        if aiJobs[index].context == nil {
            aiJobs[index].context = AIJobContext(remoteVideoID: asset.remoteID, localRecordingID: assetID,
                                                 title: asset.title, courtName: asset.courtName, tags: [],
                                                 reviewText: nil, targetDurationSeconds: 20)
        } else if aiJobs[index].context?.remoteVideoID == nil {
            aiJobs[index].context?.remoteVideoID = asset.remoteID
        }
    }

    static func canRun(_ job: AIJob) -> Bool {
        if job.type.canRunLocally { return true }
        switch job.type {
        case .titleSuggest, .captionSuggest:
            return true
        default:
            return job.context?.remoteVideoID != nil
        }
    }

    private func runJob(_ id: UUID) async {
        guard !Task.isCancelled else { return }
        guard
            var job = aiJobs.first(where: { $0.id == id }),
            job.state == .queued || job.state == .waitingRetry,
            Self.canRun(job)
        else { return }
        let online = isOnline

        // queued → (uploading_inputs 云端) → processing
        if !job.executedLocally && online {
            setJobState(id, .uploadingInputs)
        }
        setJobState(id, .processing)
        let ticker = startProgressTicker(jobID: id)

        let outcome = await gateway.run(job, online: online, progress: { _ in })
        ticker.cancel()

        guard !Task.isCancelled else { return }
        guard let liveIdx = aiJobs.firstIndex(where: { $0.id == id }) else { return }
        if aiJobs[liveIdx].state == .cancelled {
            if let assetID = aiJobs[liveIdx].assetID { refreshAssetAIState(assetID) }
            persist()
            return
        }
        job = aiJobs[liveIdx]

        switch outcome.state {
        case .completed:
            job.progress = 1
            job.state = .completed
            job.resultSummary = outcome.result?.summary
            job.costEstimate = outcome.result?.costEstimate
            if let d = outcome.decision { job.providerID = d.providerID; job.executedLocally = d.executedLocally }
            job.updatedAt = Date()
            aiJobs[liveIdx] = job
            applyResult(outcome.result, to: job)
            audit(actor: "ai:\(job.providerID ?? "?")", action: "aijob.completed", subject: "AIJob", id: id.uuidString,
                  detail: "\(job.type.label) · \(outcome.decision?.reason ?? "")")
            emit(.aiJobCompleted, id.uuidString, progress: 1, message: job.type.label)
        default:
            job.error = outcome.error
            job.updatedAt = Date()
            if job.retryCount < 2 && (outcome.error?.recoverable ?? false) {
                job.retryCount += 1
                job.state = .waitingRetry
                aiJobs[liveIdx] = job
                audit(actor: "system", action: "aijob.retry_scheduled", subject: "AIJob", id: id.uuidString, detail: outcome.error?.message ?? "")
            } else {
                job.state = .failed
                aiJobs[liveIdx] = job
                audit(actor: "system", action: "aijob.failed", subject: "AIJob", id: id.uuidString, detail: outcome.error?.message ?? "")
                emit(.aiJobFailed, id.uuidString, message: outcome.error?.message)
            }
        }
        if let assetID = job.assetID { refreshAssetAIState(assetID) }
        persist()
    }

    func retryJob(_ id: UUID) {
        guard let i = aiJobs.firstIndex(where: { $0.id == id }), aiJobs[i].state == .failed || aiJobs[i].state == .waitingRetry else { return }
        aiJobs[i].state = .queued
        aiJobs[i].error = nil
        aiJobs[i].updatedAt = Date()
        hydrateExecutionContextIfPossible(at: i)
        audit(actor: "user", action: "aijob.retry", subject: "AIJob", id: id.uuidString, detail: aiJobs[i].type.label)
        persist()
        if Self.canRun(aiJobs[i]) {
            launchJob(id)
        }
    }

    func cancelJob(_ id: UUID) {
        guard let i = aiJobs.firstIndex(where: { $0.id == id }), aiJobs[i].state.canTransition(to: .cancelled) else { return }
        aiJobs[i].state = .cancelled
        aiExecutions[id]?.cancel()
        if let assetID = aiJobs[i].assetID { refreshAssetAIState(assetID) }
        audit(actor: "user", action: "aijob.cancel", subject: "AIJob", id: id.uuidString, detail: "")
        persist()
    }

    private func refreshAssetAIState(_ assetID: UUID) {
        guard let assetIndex = assets.firstIndex(where: { $0.id == assetID }) else { return }
        let jobs = aiJobs.filter { $0.assetID == assetID }
        guard !jobs.isEmpty else {
            assets[assetIndex].aiState = nil
            return
        }

        if jobs.contains(where: { $0.state == .failed }) {
            assets[assetIndex].aiState = .failed
        } else if jobs.allSatisfy({ $0.state == .completed }) {
            assets[assetIndex].aiState = .completed
        } else if jobs.contains(where: { $0.state == .processing || $0.state == .uploadingInputs }) {
            assets[assetIndex].aiState = .processing
        } else {
            assets[assetIndex].aiState = .queued
        }
        assets[assetIndex].updatedAt = Date()
    }

    private func applyResult(_ result: AIJobResult?, to job: AIJob) {
        guard let result, let aid = job.assetID, let i = assets.firstIndex(where: { $0.id == aid }) else { return }
        assets[i].markers.append(contentsOf: result.markers)
        assets[i].segments.append(contentsOf: result.segments)
        assets[i].highlights.append(contentsOf: result.highlights)
        assets[i].updatedAt = Date()
        emit(.mediaAssetUpdated, aid.uuidString, message: "AI 结果已合并")
    }

    private func setJobState(_ id: UUID, _ state: AIJobState) {
        guard let i = aiJobs.firstIndex(where: { $0.id == id }), aiJobs[i].state.canTransition(to: state) else { return }
        aiJobs[i].state = state
        aiJobs[i].updatedAt = Date()
    }

    private func startProgressTicker(jobID: UUID) -> Task<Void, Never> {
        Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 220_000_000)
                guard let i = aiJobs.firstIndex(where: { $0.id == jobID }) else { return }
                if aiJobs[i].state == .processing && aiJobs[i].progress < 0.9 {
                    aiJobs[i].progress = min(0.9, aiJobs[i].progress + 0.13)
                    emit(.aiJobProgress, jobID.uuidString, progress: aiJobs[i].progress)
                }
            }
        }
    }

    // MARK: - 上传 / 同步系统

    @discardableResult
    func startUpload(assetID: UUID) -> UploadTask? {
        guard let asset = asset(assetID) else { return nil }
        if let existing = uploadTasks.last(where: { $0.assetID == assetID && $0.state != .cancelled }) {
            return existing
        }
        var task = uploader.makeTask(for: asset, policy: uploadPolicy)
        let hasRealFile = asset.localURL != nil && FileManager.default.fileExists(atPath: asset.localURL!.path)
        task.totalBytes = max(asset.byteSize, 1)
        uploadTasks.append(task)
        audit(actor: "user", action: "upload.start", subject: "UploadTask", id: task.id.uuidString, detail: asset.title)
        persist()
        if hasRealFile {
            driveUpload(task.id)
        } else if let index = uploadIndex(task.id) {
            uploadTasks[index].state = .failed
            uploadTasks[index].error = MediaError(code: "NO_LOCAL_FILE", message: "本地原文件缺失，无法上传。", recoverable: false)
            persist()
        }
        return task
    }

    private func driveUpload(_ id: UUID) {
        guard uploadExecutions[id] == nil else {
            pendingUploadDriveRequests.insert(id)
            return
        }
        guard uploadTasks.contains(where: { $0.id == id }) else { return }
        uploadExecutions[id] = Task { [weak self] in
            guard let self else { return }
            await self.resumableUpload(id)
            let cancelled = Task.isCancelled
            self.uploadExecutions[id] = nil
            if cancelled {
                self.pendingUploadDriveRequests.remove(id)
                return
            }
            let replayRequested = self.pendingUploadDriveRequests.remove(id) != nil
            let state = self.uploadTasks.first(where: { $0.id == id })?.state
            if replayRequested && (state == .pending || state == .paused) {
                self.driveUpload(id)
            }
        }
    }

    /// 分片可续传上传:initiate → 逐片 PUT(断点续传:已传分片跳过)→ complete。
    /// 暂停/取消时退出循环,保留 remoteUploadID + completedParts;恢复时从断点续。
    private func resumableUpload(_ id: UUID) async {
        let uploadSignpost = PerformanceSignposter.shared.begin(.upload)
        defer { PerformanceSignposter.shared.end(uploadSignpost) }
        guard !Task.isCancelled else { return }
        guard canDriveUploads else { if let i = uploadIndex(id) { uploadTasks[i].state = .paused }; persist(); return }
        guard let i = uploadIndex(id), let asset = asset(uploadTasks[i].assetID), let url = asset.localURL,
              FileManager.default.fileExists(atPath: url.path) else {
            if let i = uploadIndex(id) {
                uploadTasks[i].state = .failed
                uploadTasks[i].error = MediaError(code: "NO_LOCAL_FILE", message: "本地文件缺失,无法上传。", recoverable: false)
            }
            persist(); return
        }
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        let total = values?.fileSize ?? 0
        guard total > 0 else {
            if let i = uploadIndex(id) {
                uploadTasks[i].state = .failed
                uploadTasks[i].error = MediaError(code: "EMPTY_LOCAL_FILE", message: "本地原文件为空，无法上传。", recoverable: false)
            }
            persist(); return
        }
        let partSize = max(256 * 1024, Int(uploadTasks[i].partSize))
        let totalParts = max(1, Int(ceil(Double(total) / Double(partSize))))
        uploadTasks[i].state = .uploading
        uploadTasks[i].totalBytes = Int64(total)

        do {
            let checksum = try Self.sha256(for: url)
            if let assetIndex = assets.firstIndex(where: { $0.id == asset.id }) {
                assets[assetIndex].checksum = checksum
            }
            var uploadId = uploadTasks[i].remoteUploadID
            var received = Set(uploadTasks[i].completedParts)
            if uploadId == nil {
                let initReq = MediaInitiateRequest(assetId: asset.id, contentIdentifier: checksum,
                                                   checksumSHA256: checksum, fileName: asset.title + ".mp4",
                                                   totalBytes: total, partSize: partSize, mimeType: "video/mp4",
                                                   title: asset.title, courtName: asset.courtName,
                                                   durationSeconds: asset.duration)
                let initRes: MediaInitiateResponse = try await uploadAPI.post("/media/uploads/initiate", body: initReq)
                guard !Task.isCancelled, uploadIndex(id) != nil, self.asset(asset.id) != nil else { return }
                uploadId = initRes.uploadId
                received = Set(initRes.receivedParts)
                if let j = uploadIndex(id) { uploadTasks[j].remoteUploadID = initRes.uploadId; uploadTasks[j].partSize = Int64(initRes.partSize) }
            }
            guard let uid = uploadId else { throw MediaError(code: "NO_UPLOAD_ID", message: "上传初始化失败。") }

            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            for index in 0..<totalParts {
                guard let cur = uploadIndex(id), uploadTasks[cur].state == .uploading else { return }   // 暂停/取消即退出
                if received.contains(index) { continue }
                let start = index * partSize
                try handle.seek(toOffset: UInt64(start))
                guard let chunk = try handle.read(upToCount: min(partSize, total - start)), !chunk.isEmpty else {
                    throw MediaError(code: "LOCAL_FILE_READ_FAILED", message: "读取上传分片失败。")
                }
                let _: MediaPartResponse = try await uploadAPI.putData("/media/uploads/\(uid)/part/\(index)", data: chunk)
                guard !Task.isCancelled, uploadIndex(id) != nil, self.asset(asset.id) != nil else { return }
                received.insert(index)
                if let j = uploadIndex(id) {
                    uploadTasks[j].completedParts = received.sorted()
                    uploadTasks[j].uploadedBytes = min(uploadTasks[j].totalBytes, Int64(received.count * partSize))
                    emit(.uploadProgress, id.uuidString, progress: uploadTasks[j].progress)
                }
                persist()
            }

            guard !Task.isCancelled, uploadIndex(id) != nil, self.asset(asset.id) != nil else { return }
            let done: MediaCompleteResponse = try await uploadAPI.post("/media/uploads/\(uid)/complete", body: MediaCompleteRequest(totalParts: totalParts, checksumSHA256: checksum))
            guard !Task.isCancelled, self.asset(asset.id) != nil else { return }
            guard let j = uploadIndex(id) else { return }
            uploadTasks[j].state = .completed
            uploadTasks[j].uploadedBytes = uploadTasks[j].totalBytes
            uploadTasks[j].updatedAt = Date()
            if let ai = assets.firstIndex(where: { $0.id == asset.id }) {
                assets[ai].uploadState = .completed
                assets[ai].remoteID = done.videoId
                assets[ai].updatedAt = Date()
            }
            for jobIndex in aiJobs.indices where aiJobs[jobIndex].assetID == asset.id {
                hydrateExecutionContextIfPossible(at: jobIndex)
            }
            resumeAIQueue()
            audit(actor: "system", action: "upload.completed", subject: "UploadTask", id: id.uuidString, detail: "remote=\(done.videoId) parts=\(totalParts)")
            emit(.uploadCompleted, id.uuidString, progress: 1)
        } catch {
            guard !Task.isCancelled else { return }
            guard let j = uploadIndex(id) else { return }
            uploadTasks[j].state = .failed
            uploadTasks[j].error = MediaError(code: "UPLOAD_FAILED", message: uploadFriendly(error), recoverable: true)
            audit(actor: "system", action: "upload.failed", subject: "UploadTask", id: id.uuidString, detail: uploadFriendly(error))
            emit(.uploadFailed, id.uuidString, message: uploadFriendly(error))
        }
        persist()
    }

    nonisolated private static func sha256(for url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let data = try handle.read(upToCount: 1024 * 1024), !data.isEmpty {
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func uploadIndex(_ id: UUID) -> Int? { uploadTasks.firstIndex { $0.id == id } }
    private func uploadFriendly(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "上传失败,请检查登录与网络后重试。"
    }

    private func pumpUpload(_ id: UUID) async {
        while true {
            guard !Task.isCancelled else { return }
            guard canDriveUploads else {
                if let i = uploadTasks.firstIndex(where: { $0.id == id }) { uploadTasks[i].state = .paused }
                return
            }
            guard let i = uploadTasks.firstIndex(where: { $0.id == id }), !uploadTasks[i].state.isTerminal, uploadTasks[i].state != .failed else { return }
            let updated = await uploader.uploadNextPart(uploadTasks[i], progress: { _ in })
            guard !Task.isCancelled else { return }
            guard let j = uploadTasks.firstIndex(where: { $0.id == id }) else { return }
            uploadTasks[j] = updated
            emit(.uploadProgress, id.uuidString, progress: updated.progress)
            if updated.state == .completed {
                if let aIdx = assets.firstIndex(where: { $0.id == updated.assetID }) { assets[aIdx].uploadState = .completed }
                audit(actor: "system", action: "upload.completed", subject: "UploadTask", id: id.uuidString, detail: updated.fileName)
                emit(.uploadCompleted, id.uuidString, progress: 1)
                persist()
                return
            }
            persist()
        }
    }

    func pauseUpload(_ id: UUID) {
        guard let i = uploadTasks.firstIndex(where: { $0.id == id }) else { return }
        uploadTasks[i].state = .paused
        audit(actor: "user", action: "upload.pause", subject: "UploadTask", id: id.uuidString, detail: "")
        persist()
    }

    func resumeUpload(_ id: UUID) {
        guard let i = uploadTasks.firstIndex(where: { $0.id == id }) else { return }
        uploadTasks[i].state = .pending
        uploadTasks[i].updatedAt = Date()
        audit(actor: "user", action: "upload.resume", subject: "UploadTask", id: id.uuidString, detail: uploadTasks[i].fileName)
        persist()
        driveUpload(id)   // 真实文件从断点续传;demo 继续模拟
    }

    func retryUpload(_ id: UUID) {
        guard let i = uploadTasks.firstIndex(where: { $0.id == id }), uploadTasks[i].state == .failed else { return }
        uploadTasks[i].state = .pending; uploadTasks[i].error = nil; uploadTasks[i].retryCount += 1
        uploadTasks[i].updatedAt = Date()
        audit(actor: "user", action: "upload.retry", subject: "UploadTask", id: id.uuidString, detail: uploadTasks[i].fileName)
        persist()
        #if DEBUG
        if previewRecoverableUploadIDs.contains(id) {
            uploadTasks[i].state = .uploading
            uploadExecutions[id] = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.2))
                guard let self, let index = self.uploadIndex(id) else { return }
                self.uploadTasks[index].state = .completed
                self.uploadTasks[index].uploadedBytes = self.uploadTasks[index].totalBytes
                self.uploadTasks[index].updatedAt = Date()
                self.uploadExecutions[id] = nil
                self.persist()
            }
            return
        }
        #endif
        driveUpload(id)
    }

    var networkPolicyAllows: Bool {
        Self.networkPolicyAllows(uploadPolicy, isOnline: isOnline, connection: networkConnection)
    }

    private var canDriveUploads: Bool {
        uploadAuthorized && networkPolicyAllows
    }

    static func networkPolicyAllows(
        _ policy: UploadTask.NetworkPolicy,
        isOnline: Bool,
        connection: NetworkConnectionKind
    ) -> Bool {
        switch policy {
        case .wifiOnly:
            isOnline && (connection == .wifi || connection == .wired)
        case .wifiAndCellular, .cellularConfirmed: isOnline
        }
    }

    /// 网络/策略变化后,推进待同步队列并自动继续 AI 处理(需求第九.+八节)。
    func reconcileSync() {
        uploadTasks = syncer.reconcile(tasks: uploadTasks, online: isOnline, policyAllows: canDriveUploads)
        for task in uploadTasks where task.state == .pending {
            driveUpload(task.id)   // 真实文件断点续传;demo 模拟
        }
        if isOnline { resumeAIQueue() }
        persist()
    }

    var recordingPipelineStates: [RecordingPipelineState] {
        assets.compactMap { asset in
            guard let presentation = recordingPipelinePresentation(for: asset.id) else { return nil }
            return RecordingPipelineState(
                recordingID: asset.id,
                remoteID: asset.remoteID,
                syncState: recordingSyncState(for: asset),
                phase: presentation.phase,
                progress: presentation.progress
            )
        }
    }

    func recordingPipelinePresentation(for recordingID: UUID) -> RecordingPipelinePresentation? {
        guard let asset = asset(recordingID) else { return nil }
        let latestUpload = uploadTasks
            .filter { $0.assetID == asset.id && $0.state != .cancelled }
            .max { $0.updatedAt < $1.updatedAt }

        if asset.remoteID == nil, let upload = latestUpload {
            if !uploadAuthorized {
                let recovery = RecordingPipelineRecovery(
                    title: "登录后继续云端处理",
                    detail: "录像已安全保存在本机。登录后将从断点继续上传，并自动恢复视频 AI。",
                    severity: .warning, actionTitle: "登录并继续", action: .requestAuthentication
                )
                return RecordingPipelinePresentation(
                    recordingID: asset.id, phase: .authenticationRequired,
                    title: "登录后继续云端处理", detail: recovery.detail,
                    progress: upload.progress, tone: .warning, recovery: recovery
                )
            }
            if !isOnline {
                let recovery = RecordingPipelineRecovery(
                    title: "等待网络恢复", detail: "录像已保存在本机；联网后会自动继续上传，无需重新录制。",
                    severity: .warning, actionTitle: nil, action: nil
                )
                return RecordingPipelinePresentation(
                    recordingID: asset.id, phase: .waitingForNetwork,
                    title: recovery.title, detail: recovery.detail,
                    progress: upload.progress, tone: .warning, recovery: recovery
                )
            }
            if !networkPolicyAllows {
                let recovery = RecordingPipelineRecovery(
                    title: "等待符合上传策略的网络",
                    detail: "当前上传策略为“\(uploadPolicy.label)”。网络符合条件后会自动续传。",
                    severity: .warning, actionTitle: nil, action: nil
                )
                return RecordingPipelinePresentation(
                    recordingID: asset.id, phase: .waitingForPolicy,
                    title: recovery.title, detail: recovery.detail,
                    progress: upload.progress, tone: .warning, recovery: recovery
                )
            }
            if upload.state == .failed {
                let recoverable = upload.error?.recoverable ?? true
                let recovery = RecordingPipelineRecovery(
                    title: "云端同步失败",
                    detail: upload.error?.message ?? "上传未完成，请重试。",
                    severity: .error,
                    actionTitle: recoverable ? "重试同步" : nil,
                    action: recoverable ? .retryUpload(upload.id) : nil
                )
                return RecordingPipelinePresentation(
                    recordingID: asset.id, phase: .uploadFailed,
                    title: recovery.title, detail: recovery.detail,
                    progress: upload.progress, tone: .error, recovery: recovery
                )
            }
            if upload.state == .paused {
                let recovery = RecordingPipelineRecovery(
                    title: "上传已暂停",
                    detail: "已完成 \(Int(upload.progress * 100))%，可以从断点继续。",
                    severity: .warning,
                    actionTitle: "继续上传",
                    action: .resumeUpload(upload.id)
                )
                return RecordingPipelinePresentation(
                    recordingID: asset.id, phase: .uploadPaused,
                    title: recovery.title, detail: recovery.detail,
                    progress: upload.progress, tone: .warning, recovery: recovery
                )
            }
            if upload.state == .uploading || upload.state == .hashing {
                return RecordingPipelinePresentation(
                    recordingID: asset.id, phase: .uploading,
                    title: upload.state == .hashing ? "正在校验录像" : "正在同步录像",
                    detail: "已完成 \(Int(upload.progress * 100))%，上传完成后将自动继续视频 AI。",
                    progress: upload.progress, tone: .active, recovery: nil
                )
            }
            if upload.state == .completed {
                return RecordingPipelinePresentation(
                    recordingID: asset.id, phase: .localOnly,
                    title: "本地处理已完成", detail: "本次演示未写入云端；真实文件上传后会生成云端副本。",
                    progress: 1, tone: .neutral, recovery: nil
                )
            }
            return RecordingPipelinePresentation(
                recordingID: asset.id, phase: .uploadQueued,
                title: "录像等待同步", detail: "已保存在本机，队列就绪后会自动上传。",
                progress: upload.progress, tone: .active, recovery: nil
            )
        }

        let failedJobs = aiJobs.filter { $0.assetID == asset.id && $0.state == .failed }
        if !failedJobs.isEmpty {
            let recoverableJobs = failedJobs.filter { $0.error?.recoverable ?? true }
            let taskNames = failedJobs.map(\.type.label).joined(separator: "、")
            let reason = failedJobs.compactMap(\.error?.message).first ?? "服务未能完成处理。"
            let recovery = RecordingPipelineRecovery(
                title: "视频 AI 处理失败",
                detail: "\(taskNames)：\(reason)",
                severity: .error,
                actionTitle: recoverableJobs.isEmpty ? nil : (recoverableJobs.count == 1 ? "重试 AI" : "重试 \(recoverableJobs.count) 项任务"),
                action: recoverableJobs.isEmpty ? nil : .retryAI(recoverableJobs.map(\.id))
            )
            return RecordingPipelinePresentation(
                recordingID: asset.id, phase: .aiFailed,
                title: recovery.title, detail: recovery.detail,
                progress: aggregateAIProgress(for: asset.id), tone: .error, recovery: recovery
            )
        }

        let jobs = aiJobs.filter { $0.assetID == asset.id && $0.state != .cancelled }
        if !jobs.isEmpty && jobs.allSatisfy({ $0.state == .completed }) {
            return RecordingPipelinePresentation(
                recordingID: asset.id, phase: .ready,
                title: "视频 AI 已完成", detail: "分析结果与高光候选已准备好。",
                progress: 1, tone: .success, recovery: nil
            )
        }
        if jobs.contains(where: { $0.state == .processing || $0.state == .uploadingInputs }) {
            let activeNames = jobs
                .filter { $0.state == .processing || $0.state == .uploadingInputs }
                .map(\.type.label)
                .joined(separator: "、")
            return RecordingPipelinePresentation(
                recordingID: asset.id, phase: .aiProcessing,
                title: "视频 AI 处理中", detail: activeNames.isEmpty ? "正在生成分析结果。" : "正在处理：\(activeNames)",
                progress: aggregateAIProgress(for: asset.id), tone: .active, recovery: nil
            )
        }
        if !jobs.isEmpty {
            let waitingForUpload = asset.remoteID == nil && jobs.contains {
                !$0.type.canRunLocally && ($0.state == .queued || $0.state == .waitingRetry)
            }
            return RecordingPipelinePresentation(
                recordingID: asset.id,
                phase: waitingForUpload ? .uploadQueued : .aiQueued,
                title: waitingForUpload ? "等待录像同步" : "视频 AI 已排队",
                detail: waitingForUpload ? "云端任务将在录像上传完成后自动开始。" : "任务会按队列顺序自动执行。",
                progress: aggregateAIProgress(for: asset.id), tone: .active, recovery: nil
            )
        }
        if asset.remoteID != nil {
            return RecordingPipelinePresentation(
                recordingID: asset.id, phase: .cloudReady,
                title: "录像已同步", detail: "云端副本可用，可以开始视频 AI 分析。",
                progress: 1, tone: .success, recovery: nil
            )
        }

        return RecordingPipelinePresentation(
            recordingID: asset.id, phase: .localOnly,
            title: "本地录像已保存", detail: "开始同步后可在多设备访问并运行云端视频 AI。",
            progress: nil, tone: .neutral, recovery: nil
        )
    }

    func recordingPipelineRecovery(for recordingID: UUID) -> RecordingPipelineRecovery? {
        recordingPipelinePresentation(for: recordingID)?.recovery
    }

    private func recordingSyncState(for asset: RecordingAsset) -> RecordingSyncState {
        if asset.remoteID != nil { return .uploaded }
        let state = uploadTasks
            .filter { $0.assetID == asset.id }
            .max { $0.updatedAt < $1.updatedAt }?
            .state ?? asset.uploadState
        switch state {
        case .uploading, .hashing:
            return .uploading
        case .failed:
            return .failed
        default:
            return .pending
        }
    }

    private func aggregateAIProgress(for assetID: UUID) -> Double? {
        let jobs = aiJobs.filter { $0.assetID == assetID && $0.state != .cancelled }
        guard !jobs.isEmpty else { return nil }
        return jobs.reduce(0) { result, job in
            result + (job.state == .completed ? 1 : job.progress)
        } / Double(jobs.count)
    }

    func performRecordingPipelineRecovery(_ action: RecordingPipelineRecovery.Action) {
        switch action {
        case .requestAuthentication:
            break
        case .resumeUpload(let id):
            resumeUpload(id)
        case .retryUpload(let id):
            retryUpload(id)
        case .retryAI(let ids):
            ids.forEach(retryJob)
        }
    }

    // MARK: - 剪辑器

    @discardableResult
    func createDraft(assetID: UUID, name: String? = nil) -> TimelineDraft? {
        guard let asset = asset(assetID) else { return nil }
        let draft = editor.newDraft(name: name ?? "\(asset.title) · 剪辑", asset: asset)
        timelines.append(draft)
        audit(actor: "user", action: "timeline.create", subject: "TimelineDraft", id: draft.id.uuidString, detail: draft.name)
        persist()
        return draft
    }

    func updateDraft(_ draft: TimelineDraft) {
        guard let i = timelines.firstIndex(where: { $0.id == draft.id }) else { timelines.append(draft); return }
        timelines[i] = draft
        emit(.timelineUpdated, draft.id.uuidString, message: "v\(draft.version)")
        persist()
    }

    func timeline(_ id: UUID) -> TimelineDraft? { timelines.first { $0.id == id } }

    // MARK: - 导出

    @discardableResult
    func export(timelineID: UUID) -> ExportTask? {
        guard let draft = timeline(timelineID) else { return nil }
        let now = Date()
        let task = ExportTask(id: UUID(), timelineID: timelineID, preset: draft.exportPreset,
                              aspectRatio: draft.exportPreset.canonicalAspectRatio, state: .queued, progress: 0,
                              outputAssetID: nil, outputPath: nil, error: nil, createdAt: now, updatedAt: now)
        exportTasks.append(task)
        audit(actor: "user", action: "export.start", subject: "ExportTask", id: task.id.uuidString, detail: draft.name)
        persist()
        exportExecutions[task.id] = Task { [weak self] in
            await self?.runExport(task.id)
        }
        return task
    }

    private func runExport(_ id: UUID) async {
        defer { exportExecutions[id] = nil }
        guard let i = exportTasks.firstIndex(where: { $0.id == id }), let draft = timeline(exportTasks[i].timelineID) else { return }
        exportTasks[i].state = .rendering
        let relevant = assets.filter { draft.assetIDs.contains($0.id) }
        let result = await exporter.export(draft, assets: relevant, progress: { [weak self] progress in
            Task { @MainActor [weak self] in
                self?.recordExportProgress(id: id, progress: progress)
            }
        })
        guard let j = exportTasks.firstIndex(where: { $0.id == id }) else { return }
        if exportTasks[j].state == .cancelled {
            if case .success(let artifact) = result {
                try? FileManager.default.removeItem(atPath: artifact.localPath)
            }
            persist()
            return
        }
        switch result {
        case .success(let artifact):
            exportTasks[j].state = .completed
            exportTasks[j].progress = 1
            exportTasks[j].outputPath = artifact.localPath
            exportTasks[j].updatedAt = Date()
            audit(actor: "system", action: "export.completed", subject: "ExportTask", id: id.uuidString, detail: artifact.localPath)
            emit(.exportCompleted, id.uuidString, progress: 1)
        case .failure(let error):
            exportTasks[j].state = .failed
            exportTasks[j].error = error
            exportTasks[j].updatedAt = Date()
            audit(actor: "system", action: "export.failed", subject: "ExportTask", id: id.uuidString, detail: error.message)
            emit(.exportFailed, id.uuidString, message: error.message)
        }
        persist()
    }

    func cancelExport(_ id: UUID) {
        guard let index = exportTasks.firstIndex(where: { $0.id == id }),
              !exportTasks[index].state.isTerminal else { return }
        exportTasks[index].state = .cancelled
        exportTasks[index].updatedAt = Date()
        exportExecutions[id]?.cancel()
        audit(actor: "user", action: "export.cancel", subject: "ExportTask", id: id.uuidString, detail: exportTasks[index].preset.label)
        emit(.exportCancelled, id.uuidString, progress: exportTasks[index].progress, message: "用户取消导出")
        persist()
    }

    private func recordExportProgress(id: UUID, progress: Double) {
        guard let index = exportTasks.firstIndex(where: { $0.id == id }),
              !exportTasks[index].state.isTerminal else { return }
        let value = min(0.99, max(exportTasks[index].progress, progress))
        exportTasks[index].progress = value
        exportTasks[index].state = value >= 0.6 ? .writing : .rendering
        exportTasks[index].updatedAt = Date()
    }

    // MARK: - 后台总览快照

    var aiJobPresentations: [AIJobPresentation] {
        aiJobs.map { aiJobPresentation(for: $0) }
    }

    func aiJobPresentation(for job: AIJob) -> AIJobPresentation {
        AIJobPresentation.resolve(job, assetTitle: job.assetID.flatMap { asset($0) }?.title)
    }

    var aiActivitySummary: AIActivitySummary? {
        AIActivitySummary.resolve(jobs: aiJobs)
    }

    func dashboardSnapshot() -> MediaDashboardSnapshot {
        MediaDashboardSnapshot(
            totalAssets: assets.count,
            totalDurationSeconds: assets.reduce(0) { $0 + $1.duration },
            activeUploads: uploadTasks.filter { !$0.state.isTerminal }.count,
            activeAIJobs: aiJobs.filter { $0.state.isActive }.count,
            failedJobs: aiJobs.filter { $0.state == .failed }.count + exportTasks.filter { $0.state == .failed }.count,
            storageBytes: assets.reduce(0) { $0 + $1.byteSize },
            estimatedAICost: aiJobs.reduce(0) { $0 + ($1.costEstimate ?? 0) }
        )
    }

    func fieldReleaseQADiagnostics(assetID: UUID? = nil) -> FieldReleaseQADiagnostics {
        let selected = assetID.flatMap(asset) ?? assets.sorted { $0.createdAt > $1.createdAt }.first
        guard let asset = selected else {
            let item = FieldReleaseQADiagnostics.Item(
                id: "capture.saved",
                title: "真机录制入库",
                status: .blocked,
                detail: "还没有可验收的真实录像素材。",
                action: "先用真机录制一段 20 秒以上的视频"
            )
            return FieldReleaseQADiagnostics(overallStatus: .blocked, assetTitle: nil, items: [item], generatedAt: Date())
        }

        let assetUploads = uploadTasks.filter { $0.assetID == asset.id }
        let assetJobs = aiJobs.filter { $0.assetID == asset.id }
        let cloudJobs = assetJobs.filter { !$0.type.canRunLocally }
        let localJobs = assetJobs.filter { $0.type.canRunLocally }

        var items: [FieldReleaseQADiagnostics.Item] = [
            FieldReleaseQADiagnostics.Item(
                id: "capture.saved",
                title: "录像已入媒体库",
                status: asset.byteSize > 0 || asset.duration > 0 ? .ready : .blocked,
                detail: "\(asset.title) · \(asset.durationText) · \(asset.resolution.rawValue)\(asset.frameRate.map { " · \($0)fps" } ?? "")",
                action: nil
            )
        ]

        if let failedUpload = assetUploads.first(where: { $0.state == .failed }) {
            items.append(FieldReleaseQADiagnostics.Item(
                id: "upload.remote_video",
                title: "云端视频上传",
                status: .blocked,
                detail: failedUpload.error?.message ?? "上传任务失败,后台无法看到这条视频。",
                action: "在上传同步中心点击重试"
            ))
        } else if asset.remoteID != nil || asset.uploadState == .completed {
            items.append(FieldReleaseQADiagnostics.Item(
                id: "upload.remote_video",
                title: "云端视频上传",
                status: asset.remoteID == nil ? .warning : .ready,
                detail: asset.remoteID.map { "remoteVideoId: \($0.uuidString)" } ?? "上传显示完成,但缺少 remoteVideoId。",
                action: asset.remoteID == nil ? "刷新同步或重新上传以补齐云端 id" : nil
            ))
        } else if let activeUpload = assetUploads.first(where: { !$0.state.isTerminal }) {
            items.append(FieldReleaseQADiagnostics.Item(
                id: "upload.remote_video",
                title: "云端视频上传",
                status: .warning,
                detail: "\(activeUpload.state.label) · \(Int(activeUpload.progress * 100))%",
                action: "等待上传完成后刷新后台"
            ))
        } else {
            items.append(FieldReleaseQADiagnostics.Item(
                id: "upload.remote_video",
                title: "云端视频上传",
                status: .blocked,
                detail: "素材仍是本机状态,后台和云端 AI 暂时无法处理。",
                action: "进入上传同步中心加入上传队列"
            ))
        }

        if !isOnline {
            items.append(FieldReleaseQADiagnostics.Item(
                id: "network.online",
                title: "联网与同步",
                status: .warning,
                detail: "当前离线,本地任务可继续,云端上传和后台同步会暂停。",
                action: "联网后打开同步中心自动续跑"
            ))
        } else {
            items.append(FieldReleaseQADiagnostics.Item(
                id: "network.online",
                title: "联网与同步",
                status: .ready,
                detail: "设备在线,可继续上传、轮询 AI Job 并同步后台。",
                action: nil
            ))
        }

        if let failedJob = assetJobs.first(where: { $0.state == .failed }) {
            items.append(FieldReleaseQADiagnostics.Item(
                id: "ai.cloud_finish",
                title: "AI 发布任务",
                status: .blocked,
                detail: "\(failedJob.type.label) 失败: \(failedJob.error?.message ?? "未知错误")",
                action: "在 AI 任务中心重试或取消失败任务"
            ))
        } else if cloudJobs.contains(where: { $0.state.isActive }) {
            let active = cloudJobs.filter { $0.state.isActive }.map { "\($0.type.label) \(Int($0.progress * 100))%" }.joined(separator: ", ")
            items.append(FieldReleaseQADiagnostics.Item(
                id: "ai.cloud_finish",
                title: "云端 AI 发布任务",
                status: .warning,
                detail: active.isEmpty ? "云端 AI 任务仍在执行。" : active,
                action: "保持 AI 任务中心打开或稍后刷新"
            ))
        } else if cloudJobs.contains(where: { $0.state == .completed }) {
            items.append(FieldReleaseQADiagnostics.Item(
                id: "ai.cloud_finish",
                title: "云端 AI 发布任务",
                status: .ready,
                detail: "云端回放 / 高光 / 回合任务已有完成结果。",
                action: nil
            ))
        } else if asset.remoteID != nil {
            items.append(FieldReleaseQADiagnostics.Item(
                id: "ai.cloud_finish",
                title: "云端 AI 发布任务",
                status: .warning,
                detail: "视频已上传,但还没有云端发布任务完成记录。",
                action: "从素材详情发起一键高光或回放生成"
            ))
        } else {
            items.append(FieldReleaseQADiagnostics.Item(
                id: "ai.cloud_finish",
                title: "云端 AI 发布任务",
                status: .blocked,
                detail: "缺少 remoteVideoId,无法启动真实云端视频 AI。",
                action: "先完成上传"
            ))
        }

        items.append(FieldReleaseQADiagnostics.Item(
            id: "ai.local_signal",
            title: "本地 AI 预检信号",
            status: localJobs.contains(where: { $0.state == .failed }) ? .warning : .ready,
            detail: localJobs.isEmpty ? "未发现本地 AI 异常;可按需补跑画质评分和球场识别。" : "\(localJobs.count) 个本地任务已纳入验收。",
            action: localJobs.isEmpty ? "需要更严谨验收时补跑本地画质评分" : nil
        ))

        let overall: FieldReleaseQADiagnostics.Status
        if items.contains(where: { $0.status == .blocked }) {
            overall = .blocked
        } else if items.contains(where: { $0.status == .warning }) {
            overall = .warning
        } else {
            overall = .ready
        }

        return FieldReleaseQADiagnostics(overallStatus: overall, assetTitle: asset.title, items: items, generatedAt: Date())
    }

    func fieldQAEvidenceGuide(assetID: UUID? = nil) -> FieldQAEvidenceGuide {
        FieldQAEvidenceGuide(diagnostics: fieldReleaseQADiagnostics(assetID: assetID))
    }

    // MARK: - 同步到后端(后台读真实数据源)

    /// 把当前媒体实体推送到 /media/sync。best-effort:未登录/网络失败静默忽略,不影响本地。
    func syncToCloud(force: Bool = false) {
        guard force || Date().timeIntervalSince(lastSyncAt) > 5 else { return }
        lastSyncAt = Date()
        let iso = ISO8601DateFormatter()
        let payload = MediaSyncRequest(
            assets: assets.map { a in
                .init(id: a.id.uuidString, title: a.title, courtName: a.courtName,
                      durationSeconds: a.duration, byteSize: a.byteSize, uploadState: a.uploadState.rawValue,
                      aiState: a.aiState?.rawValue, highlightCount: a.highlights.count,
                      remoteVideoId: a.remoteID?.uuidString, createdAt: iso.string(from: a.createdAt),
                      resolution: a.resolution.rawValue, frameRate: a.frameRate,
                      sessionState: a.sessionState?.rawValue, cameraSlotIds: a.cameraSlotIDs ?? [],
                      activeSlotId: a.activeSlotID, captureMode: a.captureMode?.rawValue,
                      failureReason: a.failureReason)
            },
            aiJobs: aiJobs.map { j in
                .init(id: j.id.uuidString, type: j.type.rawValue, assetId: j.assetID?.uuidString,
                      providerId: j.providerID, modelName: j.modelName, executedLocally: j.executedLocally,
                      state: j.state.rawValue, progress: j.progress, costEstimate: j.costEstimate ?? 0,
                      retryCount: j.retryCount, error: j.error?.message, createdAt: iso.string(from: j.createdAt),
                      updatedAt: iso.string(from: j.updatedAt))
            },
            exports: exportTasks.map { e in
                .init(id: e.id.uuidString, timelineName: timeline(e.timelineID)?.name ?? "时间线",
                      preset: e.preset.label, aspectRatio: e.aspectRatio.rawValue, state: e.state.rawValue,
                      progress: e.progress, outputSizeBytes: nil, createdAt: iso.string(from: e.createdAt))
            },
            audit: auditLog.suffix(100).map { l in
                .init(id: l.id.uuidString, at: iso.string(from: l.at), actor: l.actor, action: l.action,
                      subjectType: l.subjectType, subjectId: l.subjectID, detail: l.detail)
            }
        )
        Task { [syncClient, payload] in
            let _: MediaSyncResponse? = try? await syncClient.post("/media/sync", body: payload)
        }
    }

    /// 从后端拉回当前登录用户的 AI job 状态。后台 retry/cancel 后,App 用这个入口合并状态。
    func refreshRemoteAIJobs() async {
        guard isOnline else { return }
        do {
            let response: MediaJobsResponse = try await syncClient.get("/media/jobs")
            mergeRemoteAIJobs(response.jobs)
            persist()
            // 闭环:后台 retry 把任务置为 queued 后,App 拉回即真正重新执行(不再停留在旧状态)。
            resumeAIQueue()
        } catch {
            audit(actor: "system", action: "aijob.remote_refresh.failed", subject: "AIJob", id: "-", detail: "远端 AI 任务状态拉取失败")
        }
    }

    // MARK: - JobStatusRefreshCoordinator(活跃任务状态轮询)
    //
    // 纯决策(可单测):哪些任务处于活跃态(可能被后台 retry/cancel 改变,需要拉回)。

    /// 活跃任务(active/queued/uploadingInputs/processing/waitingModel/waitingRetry)的 id。
    static func activeJobIDs(in jobs: [AIJob]) -> [UUID] {
        jobs.filter { $0.state.isActive }.map(\.id)
    }
    /// 是否需要继续轮询:存在任一活跃任务即需要。
    static func shouldPollJobStatus(_ jobs: [AIJob]) -> Bool {
        jobs.contains { $0.state.isActive }
    }

    /// App 前台调用:先立即拉一次,再建立用户隔离 SSE;失败时自动降级轮询。
    func beginJobStatusUpdates() async {
        wantsJobStatusUpdates = true
        await refreshRemoteAIJobs()
        startJobStatusEventStream()
    }

    static func shouldRefreshRemoteJobs(for event: APIEventStreamMessage) -> Bool {
        event.type == "media_ai_job.updated" && event.data?.source != "sync"
    }

    private func startJobStatusEventStream() {
        guard wantsJobStatusUpdates, jobEventTask == nil, isOnline else {
            if !isOnline { jobStatusUpdateTransport = .offline }
            return
        }
        jobStatusUpdateTransport = .connecting
        jobEventTask = Task { @MainActor [weak self] in
            var retryDelaySeconds: UInt64 = 2
            while !Task.isCancelled {
                guard let self, self.wantsJobStatusUpdates, self.isOnline else { break }
                do {
                    for try await event in self.syncClient.eventStream("/media/events") {
                        if Task.isCancelled { break }
                        self.jobStatusUpdateTransport = .realtime
                        self.stopJobStatusPolling()
                        retryDelaySeconds = 2
                        if Self.shouldRefreshRemoteJobs(for: event) {
                            await self.refreshRemoteAIJobs()
                        }
                    }
                    if Task.isCancelled { break }
                    self.jobStatusUpdateTransport = .pollingFallback
                    self.startJobStatusPolling()
                    try? await Task.sleep(nanoseconds: retryDelaySeconds * 1_000_000_000)
                    retryDelaySeconds = min(retryDelaySeconds * 2, 30)
                } catch let error as APIError {
                    if Task.isCancelled { break }
                    if error == .unauthorized {
                        self.jobStatusUpdateTransport = .loginRequired
                        self.jobEventTask = nil
                        return
                    }
                    if !self.isOnline {
                        self.jobStatusUpdateTransport = .offline
                        break
                    }
                    self.jobStatusUpdateTransport = .pollingFallback
                    self.startJobStatusPolling()
                    try? await Task.sleep(nanoseconds: retryDelaySeconds * 1_000_000_000)
                    retryDelaySeconds = min(retryDelaySeconds * 2, 30)
                } catch {
                    if Task.isCancelled { break }
                    self.jobStatusUpdateTransport = self.isOnline ? .pollingFallback : .offline
                    self.startJobStatusPolling()
                    try? await Task.sleep(nanoseconds: retryDelaySeconds * 1_000_000_000)
                    retryDelaySeconds = min(retryDelaySeconds * 2, 30)
                }
            }
        }
    }

    /// SSE 降级后,有活跃任务时每 interval 秒拉一次;无活跃任务自动停止。
    func startJobStatusPolling(intervalSeconds: UInt64 = 12) {
        guard jobPollTask == nil, isOnline else { return }
        jobPollTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, Self.shouldPollJobStatus(self.aiJobs), self.isOnline else { break }
                try? await Task.sleep(nanoseconds: intervalSeconds * 1_000_000_000)
                if Task.isCancelled { break }
                await self.refreshRemoteAIJobs()
            }
            self?.jobPollTask = nil
        }
    }

    func stopJobStatusPolling() {
        jobPollTask?.cancel()
        jobPollTask = nil
    }

    func stopJobStatusUpdates() {
        wantsJobStatusUpdates = false
        jobEventTask?.cancel()
        jobEventTask = nil
        stopJobStatusPolling()
        jobStatusUpdateTransport = isOnline ? .idle : .offline
    }

    private func mergeRemoteAIJobs(_ remoteJobs: [RemoteMediaAIJob]) {
        let parser = ISO8601DateFormatter()
        for remote in remoteJobs {
            guard
                let id = UUID(uuidString: remote.id),
                let type = AIJob.JobType(rawValue: remote.type),
                let state = AIJobState(rawValue: remote.state)
            else { continue }

            let assetID = remote.assetId.flatMap(UUID.init(uuidString:))
            if let assetID, asset(assetID) == nil {
                continue
            }
            let createdAt = remote.createdAt.flatMap { parser.date(from: $0) } ?? Date()
            let updatedAt = remote.updatedAt.flatMap { parser.date(from: $0) } ?? Date()
            let error = remote.error.map { MediaError(code: "REMOTE_AI_JOB_ERROR", message: $0) }

            let previousState = aiJobs.first(where: { $0.id == id })?.state
            if let index = aiJobs.firstIndex(where: { $0.id == id }) {
                aiJobs[index].type = type
                aiJobs[index].assetID = assetID
                aiJobs[index].providerID = remote.providerId
                aiJobs[index].modelName = remote.modelName
                aiJobs[index].executedLocally = remote.executedLocally
                aiJobs[index].state = state
                aiJobs[index].progress = remote.progress
                aiJobs[index].costEstimate = remote.costEstimate
                aiJobs[index].retryCount = remote.retryCount
                aiJobs[index].error = error
                aiJobs[index].updatedAt = updatedAt
            } else {
                aiJobs.append(
                    AIJob(id: id, type: type, assetID: assetID, timelineID: nil,
                          providerID: remote.providerId, modelName: remote.modelName,
                          inputFiles: [], state: state, progress: remote.progress,
                          executedLocally: remote.executedLocally, resultAssetIDs: [],
                          resultSummary: nil, costEstimate: remote.costEstimate,
                          retryCount: remote.retryCount, error: error,
                          createdAt: createdAt, updatedAt: updatedAt, context: nil)
                )
            }

            if let assetID, let assetIndex = assets.firstIndex(where: { $0.id == assetID }) {
                assets[assetIndex].aiState = state
                assets[assetIndex].updatedAt = updatedAt
            }

            if previousState != state {
                if state == .completed {
                    emit(.aiJobCompleted, id.uuidString, progress: 1, message: type.label)
                } else if state == .failed {
                    emit(.aiJobFailed, id.uuidString, message: error?.message)
                }
            }
        }
    }

    // MARK: - 审计 / 实时事件

    private func audit(actor: String, action: String, subject: String, id: String, detail: String) {
        auditLog.append(MediaAuditLog(id: UUID(), at: Date(), actor: actor, action: action, subjectType: subject, subjectID: id, detail: detail))
        if auditLog.count > 500 { auditLog.removeFirst(auditLog.count - 500) }
    }

    private func emit(_ type: MediaRealtimeEvent.EventType, _ subjectID: String, progress: Double? = nil, message: String? = nil) {
        let event = MediaRealtimeEvent(id: UUID(), type: type, subjectID: subjectID, progress: progress, message: message, at: Date())
        recentEvents.append(event)
        if recentEvents.count > 100 { recentEvents.removeFirst(recentEvents.count - 100) }
        if
            let notification = MediaNotification.resolve(
                event: event,
                jobs: aiJobs,
                uploads: uploadTasks,
                assets: assets
            ),
            !notifications.contains(where: { $0.eventKey == notification.eventKey })
        {
            notifications.insert(notification, at: 0)
            if notifications.count > 100 { notifications.removeLast(notifications.count - 100) }
        }
    }

    func markNotificationRead(_ id: UUID) {
        guard let index = notifications.firstIndex(where: { $0.id == id }), !notifications[index].isRead else { return }
        notifications[index].isRead = true
        persist()
    }

    func markAllNotificationsRead() {
        guard notifications.contains(where: { !$0.isRead }) else { return }
        for index in notifications.indices {
            notifications[index].isRead = true
        }
        persist()
    }

    private func upsertAsset(_ asset: RecordingAsset) {
        if let i = assets.firstIndex(where: { $0.id == asset.id }) { assets[i] = asset } else { assets.append(asset) }
    }

    // MARK: - 持久化(整树 Codable → Application Support)

    private func persist(forceSync: Bool = false) {
        let snapshot = MediaPersistedState(
            sessions: sessions,
            assets: assets,
            timelines: timelines,
            aiJobs: aiJobs,
            uploadTasks: uploadTasks,
            exportTasks: exportTasks,
            providers: providers,
            models: models,
            notifications: notifications,
            remoteTerminationTasks: remoteTerminationTasks
        )
        if forceSync {
            persistence.saveImmediately(snapshot)
        } else {
            persistence.enqueue(snapshot)
        }
        syncToCloud(force: forceSync)   // 节流推送到后端(后台读真实数据);关键落盘可强制同步。
    }

    private func load() {
        guard let snapshot = persistence.load() else { return }
        sessions = snapshot.sessions; assets = snapshot.assets; timelines = snapshot.timelines
        aiJobs = snapshot.aiJobs; uploadTasks = snapshot.uploadTasks; exportTasks = snapshot.exportTasks
        if !snapshot.providers.isEmpty { providers = snapshot.providers }
        models = snapshot.models
        notifications = snapshot.notifications ?? []
        remoteTerminationTasks = snapshot.remoteTerminationTasks ?? []
        // 重启后把“进行中”的任务降级到可恢复态(崩溃恢复)。
        for i in aiJobs.indices where aiJobs[i].state == .processing || aiJobs[i].state == .uploadingInputs {
            aiJobs[i].state = .waitingRetry
        }
        for i in uploadTasks.indices where uploadTasks[i].state == .uploading {
            uploadTasks[i].state = .paused
        }
        for i in remoteTerminationTasks.indices where remoteTerminationTasks[i].state == .running {
            remoteTerminationTasks[i].state = .partialFailure
            remoteTerminationTasks[i].lastError = "上次收尾被中断，请检查网络后重试。"
            remoteTerminationTasks[i].updatedAt = Date()
        }
    }

    func flushPersistence() {
        persistence.flush()
    }

    // MARK: - Demo 数据(首次启动,便于看到链路;非编造统计)

    private func seedDemo() {
        let now = Date()
        let a1 = RecordingAsset(id: UUID(), sessionID: nil, title: "周三双打训练回放", courtName: "青岛羽羽中心 · 3号场",
                                kind: .video, duration: 426, resolution: .p1080, localPath: nil, remoteID: nil, checksum: nil,
                                byteSize: 380 * 1024 * 1024, coverFrame: 12, derived: [], markers: [], segments: [], highlights: [],
                                motionReportJSON: nil, uploadState: .completed, aiState: .completed, createdAt: now.addingTimeInterval(-86_400), updatedAt: now)
        let a2 = RecordingAsset(id: UUID(), sessionID: nil, title: "反手接杀专项", courtName: "市北运动公园 · 2号场",
                                kind: .video, duration: 318, resolution: .p1080, localPath: nil, remoteID: nil, checksum: nil,
                                byteSize: 260 * 1024 * 1024, coverFrame: 5, derived: [], markers: [], segments: [], highlights: [],
                                motionReportJSON: nil, uploadState: .pending, aiState: nil, createdAt: now.addingTimeInterval(-172_800), updatedAt: now)
        assets = [a1, a2]
        persist()
    }
}

// MARK: - 同步 DTO(与后端 /media/sync schema 对齐)

private struct MediaSyncRequest: Encodable, Sendable {
    struct Asset: Encodable, Sendable {
        let id, title, courtName: String
        let durationSeconds: Double
        let byteSize: Int64
        let uploadState: String
        let aiState: String?
        let highlightCount: Int
        let remoteVideoId: String?
        let createdAt: String
        let resolution: String
        let frameRate: Int?
        let sessionState: String?
        let cameraSlotIds: [String]
        let activeSlotId: String?
        let captureMode: String?
        let failureReason: String?
    }
    struct Job: Encodable, Sendable { let id, type: String; let assetId, providerId, modelName: String?; let executedLocally: Bool; let state: String; let progress: Double; let costEstimate: Double; let retryCount: Int; let error: String?; let createdAt: String; let updatedAt: String }
    struct Export: Encodable, Sendable { let id, timelineName, preset, aspectRatio, state: String; let progress: Double; let outputSizeBytes: Int64?; let createdAt: String }
    struct Audit: Encodable, Sendable { let id, at, actor, action, subjectType, subjectId, detail: String }
    let assets: [Asset]; let aiJobs: [Job]; let exports: [Export]; let audit: [Audit]
}

private struct MediaSyncResponse: Decodable, Sendable {
    let synced: Synced
    struct Synced: Decodable, Sendable { let assets, aiJobs, exports, audit: Int }
}

private struct MediaJobsResponse: Decodable, Sendable {
    let jobs: [RemoteMediaAIJob]
}

private struct RemoteMediaAIJob: Decodable, Sendable {
    let id: String
    let type: String
    let assetId: String?
    let providerId: String?
    let modelName: String?
    let executedLocally: Bool
    let state: String
    let progress: Double
    let costEstimate: Double?
    let retryCount: Int
    let error: String?
    let createdAt: String?
    let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, type, state, progress, error
        case assetId = "asset_id"
        case providerId = "provider_id"
        case modelName = "model_name"
        case executedLocally = "executed_locally"
        case costEstimate = "cost_estimate"
        case retryCount = "retry_count"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        type = try c.decode(String.self, forKey: .type)
        assetId = try c.decodeIfPresent(String.self, forKey: .assetId)
        providerId = try c.decodeIfPresent(String.self, forKey: .providerId)
        modelName = try c.decodeIfPresent(String.self, forKey: .modelName)
        if let bool = try? c.decode(Bool.self, forKey: .executedLocally) {
            executedLocally = bool
        } else {
            executedLocally = (try c.decodeIfPresent(Int.self, forKey: .executedLocally) ?? 0) != 0
        }
        state = try c.decode(String.self, forKey: .state)
        progress = try c.decodeIfPresent(Double.self, forKey: .progress) ?? 0
        costEstimate = try c.decodeIfPresent(Double.self, forKey: .costEstimate)
        retryCount = try c.decodeIfPresent(Int.self, forKey: .retryCount) ?? 0
        error = try c.decodeIfPresent(String.self, forKey: .error)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
    }
}

// MARK: - 分片可续传上传 DTO(对齐 /media/uploads/*)
private struct MediaInitiateRequest: Encodable, Sendable { let assetId: UUID; let contentIdentifier: String; let checksumSHA256: String; let fileName: String; let totalBytes: Int; let partSize: Int; let mimeType: String; let title: String; let courtName: String; let durationSeconds: Double }
private struct MediaInitiateResponse: Decodable, Sendable { let uploadId: String; let partSize: Int; let receivedParts: [Int] }
private struct MediaPartResponse: Decodable, Sendable { let index: Int; let receivedCount: Int }
private struct MediaCompleteRequest: Encodable, Sendable { let totalParts: Int; let checksumSHA256: String }
private struct MediaCompleteResponse: Decodable, Sendable { let videoId: UUID; let integrityVerified: Bool }
private struct MediaAbortResponse: Decodable, Sendable { let aborted: Bool; let alreadyAborted: Bool }
private struct MediaAICancelResponse: Decodable, Sendable { let cancelled: Bool; let alreadyCancelled: Bool }

// MARK: - 注入
//
// MediaStore 是 @MainActor @Observable;UI 阶段用 `.environment(mediaStore)` +
// `@Environment(MediaStore.self)` 注入(@Observable 原生方式),不走 EnvironmentKey,
// 以避免主 actor 数据竞争告警(Swift 6)。本阶段先提供工厂方法供宿主持有。
extension MediaStore {
    /// 宿主(App 根)创建并长期持有的共享实例。
    static func shared() -> MediaStore { MediaStore() }

#if DEBUG
    func prepareAIActivityUITest() {
        sessions = []
        timelines = []
        uploadTasks = []
        exportTasks = []
        notifications = []
        remoteTerminationTasks = []

        let now = Date()
        let assetID = UUID(uuidString: "20000000-0000-0000-0000-000000000001")!
        assets = [
            RecordingAsset(
                id: assetID,
                sessionID: nil,
                title: "UI 验收 · 羽球追踪素材",
                courtName: "自动化测试球场",
                kind: .video,
                duration: 188,
                resolution: .p1080,
                localPath: nil,
                remoteID: UUID(uuidString: "20000000-0000-0000-0000-000000000002"),
                checksum: nil,
                byteSize: 280 * 1024 * 1024,
                coverFrame: 8,
                derived: [],
                markers: [],
                segments: [],
                highlights: [],
                motionReportJSON: nil,
                uploadState: .completed,
                aiState: .processing,
                createdAt: now,
                updatedAt: now
            )
        ]

        var tracking = AIJob.new(type: .shuttleTrack, assetID: assetID)
        tracking.providerID = "kwils-cloud"
        tracking.modelName = "kwils-shuttle-v1"
        tracking.state = .processing
        tracking.progress = 0.62
        tracking.context = AIJobContext(
            remoteVideoID: assets[0].remoteID,
            localRecordingID: assetID,
            title: assets[0].title,
            courtName: assets[0].courtName
        )
        tracking.updatedAt = now

        var failedReplay = AIJob.new(type: .reelGenerate, assetID: assetID)
        failedReplay.providerID = "kwils-cloud"
        failedReplay.modelName = "kwils-replay-v1"
        failedReplay.state = .failed
        failedReplay.progress = 0.48
        failedReplay.error = MediaError(
            code: "UI_TEST_PROVIDER_TIMEOUT",
            message: "模型服务连接超时",
            recoverable: true
        )
        failedReplay.context = tracking.context
        failedReplay.updatedAt = now.addingTimeInterval(1)

        var completedQuality = AIJob.new(type: .qualityScore, assetID: assetID)
        completedQuality.state = .completed
        completedQuality.progress = 1
        completedQuality.executedLocally = true
        completedQuality.resultSummary = "画质稳定，适合继续进行羽球追踪。"
        completedQuality.context = tracking.context
        completedQuality.updatedAt = now.addingTimeInterval(-120)

        aiJobs = [failedReplay, tracking, completedQuality]
        emit(.aiJobCompleted, completedQuality.id.uuidString, progress: 1, message: completedQuality.type.label)
        emit(.aiJobFailed, failedReplay.id.uuidString, message: failedReplay.error?.message)
    }

    func prepareReplayFailureUITest(recording: Recording) {
        sessions = []
        assets = []
        timelines = []
        aiJobs = []
        uploadTasks = []
        exportTasks = []
        remoteTerminationTasks = []
        let now = Date()
        var asset = RecordingAsset(
            id: recording.id, sessionID: nil, title: recording.title, courtName: recording.courtName,
            kind: .video, duration: recording.duration, resolution: .p1080, localPath: nil,
            remoteID: nil, checksum: nil, byteSize: 160 * 1024 * 1024, coverFrame: nil,
            derived: [], markers: [], segments: [], highlights: [], motionReportJSON: nil,
            uploadState: .failed, aiState: nil, createdAt: now, updatedAt: now
        )
        asset.captureMode = recording.captureMode
        assets = [asset]
        uploadTasks = [
            UploadTask(
                id: UUID(uuidString: "10000000-0000-0000-0000-000000000002")!,
                assetID: recording.id,
                remoteUploadID: "ui-test-upload",
                fileName: "ui-replay.mov",
                totalBytes: 160 * 1024 * 1024,
                uploadedBytes: 8 * 1024 * 1024,
                partSize: 4 * 1024 * 1024,
                completedParts: [0, 1],
                checksum: nil,
                state: .failed,
                priority: 0,
                networkPolicy: .wifiAndCellular,
                retryCount: 1,
                error: MediaError(code: "UI_TEST_TIMEOUT", message: "上传连接超时", recoverable: true),
                createdAt: now,
                updatedAt: now
            )
        ]
        previewRecoverableUploadIDs = Set(uploadTasks.map(\.id))
    }

    func prepareRemoteTerminationUITest() {
        sessions = []
        assets = []
        timelines = []
        aiJobs = []
        uploadTasks = []
        exportTasks = []
        notifications = []
        let now = Date()
        remoteTerminationTasks = [
            RemoteTerminationTask(
                id: UUID(uuidString: "30000000-0000-0000-0000-000000000001")!,
                assetID: UUID(uuidString: "30000000-0000-0000-0000-000000000002")!,
                assetTitle: "UI 验收 · 双打训练",
                pendingUploadIDs: [],
                pendingAIJobIDs: [UUID(uuidString: "30000000-0000-0000-0000-000000000003")!],
                confirmedUploadCount: 1,
                confirmedAIJobCount: 0,
                state: .partialFailure,
                attemptCount: 1,
                lastError: "还有 1 项未得到服务器确认，请检查网络后重试。",
                createdAt: now,
                updatedAt: now
            )
        ]
    }

    func replaceAIJobsForTesting(_ jobs: [AIJob]) {
        aiJobs = jobs
    }

    func recordRealtimeEventForTesting(_ event: MediaRealtimeEvent) {
        emit(event.type, event.subjectID, progress: event.progress, message: event.message)
        persist()
    }

    func replaceUploadTasksForTesting(_ tasks: [UploadTask]) {
        uploadTasks = tasks
    }

    func markUploadCompletedForTesting(assetID: UUID, remoteVideoID: UUID) {
        if let assetIndex = assets.firstIndex(where: { $0.id == assetID }) {
            assets[assetIndex].uploadState = .completed
            assets[assetIndex].remoteID = remoteVideoID
            assets[assetIndex].updatedAt = Date()
        }
        for index in uploadTasks.indices where uploadTasks[index].assetID == assetID {
            uploadTasks[index].state = .completed
            uploadTasks[index].uploadedBytes = max(uploadTasks[index].uploadedBytes, uploadTasks[index].totalBytes)
            uploadTasks[index].updatedAt = Date()
        }
    }
#endif
}
