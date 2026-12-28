import Foundation

// ============================================================================
// Kwils Media — Service Layer (协议优先,mock/local 可替换为真实实现)
// ----------------------------------------------------------------------------
// 每个能力都是一个协议。当前用本地/Mock 实现(见 MediaStore.swift),后续把任意一个
// 替换为“真实后端 / 真实模型”都不影响其它层——这是“换大模型/换媒体后端不推倒重来”
// 的结构保证。
// ============================================================================

// MARK: - 采集

protocol CaptureServing: Sendable {
    func runPreflight(courtName: String) async -> PreflightReport
    func availableCameraSlots() async -> [String]
}

// MARK: - 资产 / 缩略图 / 波形

protocol MediaAssetServing: Sendable {
    func playbackSources(for asset: RecordingAsset) async -> [MediaPlaybackSource]
}

protocol ThumbnailServing: Sendable {
    /// 在给定时间点生成一帧缩略图(供时间轴 scrubbing / 封面选择)。
    func thumbnail(assetLocalPath: String, at time: TimeInterval, maxPixel: CGFloat) async -> Data?
}

protocol WaveformServing: Sendable {
    /// 返回归一化音频包络(0..1),供剪辑器音频轨绘制。
    func waveform(assetLocalPath: String, buckets: Int) async -> [Float]
}

// MARK: - 播放器

protocol PlayerServing: Sendable {
    /// 选档:根据带宽/用户偏好挑选播放源(自动清晰度)。
    func selectSource(from sources: [MediaPlaybackSource], preferredQuality: String?) -> MediaPlaybackSource?
}

// MARK: - 剪辑器(纯数据编排,渲染在 ExportServing)

protocol EditorServing: Sendable {
    func newDraft(name: String, asset: RecordingAsset) -> TimelineDraft
    func split(_ draft: TimelineDraft, clipID: UUID, at timelineTime: TimeInterval) -> TimelineDraft
    func trim(_ draft: TimelineDraft, clipID: UUID, sourceIn: TimeInterval, sourceOut: TimeInterval) -> TimelineDraft
    func delete(_ draft: TimelineDraft, clipID: UUID) -> TimelineDraft
    func duplicate(_ draft: TimelineDraft, clipID: UUID) -> TimelineDraft
    func reorder(_ draft: TimelineDraft, trackID: UUID, clipIDs: [UUID]) -> TimelineDraft
    func setSpeed(_ draft: TimelineDraft, clipID: UUID, speed: Double) -> TimelineDraft
    func insertHighlights(_ draft: TimelineDraft, _ highlights: [HighlightSuggestion], asset: RecordingAsset) -> TimelineDraft
}

// MARK: - 上传 / 同步

protocol UploadServing: Sendable {
    func makeTask(for asset: RecordingAsset, policy: UploadTask.NetworkPolicy) -> UploadTask
    /// 推进一片(分片上传 + 断点续传)。返回更新后的任务。
    func uploadNextPart(_ task: UploadTask, progress: @Sendable @escaping (Double) -> Void) async -> UploadTask
}

protocol SyncServing: Sendable {
    /// 在线状态变化时,把待同步队列继续推进。
    func reconcile(tasks: [UploadTask], online: Bool, policyAllows: Bool) -> [UploadTask]
}

// MARK: - 导出

protocol ExportServing: Sendable {
    func export(_ draft: TimelineDraft, assets: [RecordingAsset], progress: @Sendable @escaping (Double) -> Void) async -> Result<ExportArtifact, MediaError>
}

struct ExportArtifact: Sendable {
    var localPath: String
    var duration: TimeInterval
    var byteSize: Int64
}

// MARK: - AI 任务系统 + Gateway(需求第八节核心)

/// Provider 客户端:每个真实/本地引擎实现它。Gateway 通过它执行 job。
protocol AIProviderClient: Sendable {
    var providerID: String { get }
    func supports(_ type: AIJob.JobType) -> Bool
    func execute(_ job: AIJob, progress: @Sendable @escaping (Double) -> Void) async throws -> AIJobResult
}

struct AIJobResult: Sendable {
    var summary: String?
    var markers: [MediaMarker] = []
    var segments: [MediaSegment] = []
    var highlights: [HighlightSuggestion] = []
    var resultAssetIDs: [UUID] = []
    var costEstimate: Double? = nil
}

/// 路由决策(可审计):为什么选这个 provider、本地还是云端。
struct AIRoutingDecision: Sendable {
    var providerID: String
    var executedLocally: Bool
    var reason: String
    var fallbackChain: [String]
}

/// AI 网关:根据任务类型 + 在线状态选择 provider,支持 fallback / 超时 / 重试 / 审计。
protocol AIGatewayServing: Sendable {
    func plan(_ job: AIJob, online: Bool) -> AIRoutingDecision?
    func run(_ job: AIJob, online: Bool, progress: @Sendable @escaping (Double) -> Void) async -> AIJobOutcome
}

struct AIJobOutcome: Sendable {
    var state: AIJobState
    var decision: AIRoutingDecision?
    var result: AIJobResult?
    var error: MediaError?
}

// MARK: - Provider 注册表

/// 持有所有 Provider 配置 + 客户端,负责按任务类型/在线状态挑选并给出 fallback 链。
struct AIProviderRegistry: Sendable {
    var providers: [AIProvider]
    var clients: [String: AIProviderClient]

    func client(_ id: String) -> AIProviderClient? { clients[id] }
    func provider(_ id: String) -> AIProvider? { providers.first { $0.id == id } }

    /// 选择 provider 链:本地优先(离线或本地能做)→ 云端(可做该任务且 enabled)→ fallback。
    func resolveChain(for type: AIJob.JobType, online: Bool) -> [String] {
        var chain: [String] = []
        let localFirst = !online || type.canRunLocally
        let locals = providers.filter { $0.enabled && $0.isLocalRuntime && $0.supportedTasks.contains(type) }
        let clouds = providers.filter { $0.enabled && !$0.isLocalRuntime && $0.supportedTasks.contains(type) }

        if localFirst {
            chain += locals.map(\.id)
            if online { chain += clouds.map(\.id) }
        } else {
            chain += clouds.map(\.id)
            chain += locals.map(\.id) // 云端全挂时的兜底
        }
        // 追加每个 provider 声明的 fallbackProviderID(去重)。
        for pid in chain {
            if let fb = provider(pid)?.fallbackProviderID, !chain.contains(fb) { chain.append(fb) }
        }
        var seen = Set<String>()
        return chain.filter { seen.insert($0).inserted && clients[$0] != nil }
    }

    static func mock(localClient: AIProviderClient, cloudClient: AIProviderClient) -> AIProviderRegistry {
        AIProviderRegistry(
            providers: [.mockLocal, .mockCloud],
            clients: [localClient.providerID: localClient, cloudClient.providerID: cloudClient]
        )
    }
}

// MARK: - Gateway 具体实现(本地优先 + fallback + 重试)

struct LocalFirstAIGateway: AIGatewayServing {
    var registry: AIProviderRegistry
    var maxAttemptsPerProvider: Int = 1

    func plan(_ job: AIJob, online: Bool) -> AIRoutingDecision? {
        let chain = registry.resolveChain(for: job.type, online: online)
        guard let first = chain.first else { return nil }
        let local = registry.provider(first)?.isLocalRuntime ?? false
        let reason = !online ? "离线 → 本地引擎"
            : (job.type.canRunLocally && local ? "可本地执行 → 本地优先" : "云端增强 → \(first)")
        return AIRoutingDecision(providerID: first, executedLocally: local, reason: reason, fallbackChain: chain)
    }

    func run(_ job: AIJob, online: Bool, progress: @Sendable @escaping (Double) -> Void) async -> AIJobOutcome {
        guard let decision = plan(job, online: online) else {
            return AIJobOutcome(state: .failed, decision: nil, result: nil,
                                error: MediaError(code: "NO_PROVIDER", message: "没有可用的 AI Provider 处理「\(job.type.label)」。", recoverable: true))
        }
        var lastError: MediaError?
        for providerID in decision.fallbackChain {
            if Task.isCancelled {
                return AIJobOutcome(state: .cancelled, decision: decision, result: nil, error: nil)
            }
            guard let client = registry.client(providerID) else { continue }
            let isLocal = registry.provider(providerID)?.isLocalRuntime ?? false
            for _ in 0..<max(1, maxAttemptsPerProvider) {
                if Task.isCancelled {
                    return AIJobOutcome(state: .cancelled, decision: decision, result: nil, error: nil)
                }
                do {
                    let result = try await client.execute(job, progress: progress)
                    let used = AIRoutingDecision(providerID: providerID, executedLocally: isLocal,
                                                 reason: decision.reason, fallbackChain: decision.fallbackChain)
                    return AIJobOutcome(state: .completed, decision: used, result: result, error: nil)
                } catch is CancellationError {
                    return AIJobOutcome(state: .cancelled, decision: decision, result: nil, error: nil)
                } catch let e as MediaError {
                    lastError = e
                } catch {
                    lastError = MediaError(code: "PROVIDER_ERROR", message: error.localizedDescription)
                }
            }
        }
        return AIJobOutcome(state: .failed, decision: decision, result: nil,
                            error: lastError ?? MediaError(code: "ALL_PROVIDERS_FAILED", message: "所有 Provider 均失败,可稍后重试。"))
    }
}

// MARK: - AI 任务编排(队列、进度、重试)— 协议;实现见 MediaStore

protocol AIJobServing: Sendable {
    func enqueue(type: AIJob.JobType, asset: RecordingAsset?) -> AIJob
}

// MARK: - Provider 配置服务(App / 后台共用)

protocol ProviderServing: Sendable {
    func listProviders() async -> [AIProvider]
    func listModels() async -> [ModelConfig]
}

// MARK: - 后台媒体服务 / 实时

protocol MediaAdminServing: Sendable {
    func dashboardSnapshot() async -> MediaDashboardSnapshot
}

struct MediaDashboardSnapshot: Codable, Sendable {
    var totalAssets: Int
    var totalDurationSeconds: Double
    var activeUploads: Int
    var activeAIJobs: Int
    var failedJobs: Int
    var storageBytes: Int64
    var estimatedAICost: Double
}

protocol MediaRealtimeServing: Sendable {
    func publish(_ event: MediaRealtimeEvent)
}
