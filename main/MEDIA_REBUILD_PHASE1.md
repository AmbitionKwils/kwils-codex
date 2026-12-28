# Kwils 媒体系统重构 · Phase 1 交付（媒体地基 / Spine）

> 目标:把“录像/播放/剪辑/AI剪辑/上传同步”重构为发布级媒体系统。
> 原则(来自需求):**先把数据结构 + service 层 + 状态机 + 任务队列做成“真实可替换”的骨架**,
> UI 与真实后端分阶段插上去 —— 换大模型 / 换媒体后端**不推倒重来**。
> 本次交付 = 这套骨架,**编译通过(BUILD SUCCEEDED, 0 error/0 warning)**,已并入 Xcode 工程。

---

## 1. 新增文件清单

| 文件 | 作用 |
|---|---|
| `CURRENT_MEDIA_MODULE_AUDIT.md` | 现状审计(需求第三节强制交付) |
| `ios/.../Kwils/Media/MediaDomain.swift` | **Canonical 领域模型** + 全部状态机 |
| `ios/.../Kwils/Media/MediaServices.swift` | **service 协议层** + AI Gateway + Provider 注册表 |
| `ios/.../Kwils/Media/MediaPipeline.swift` | 具体实现:真实缩略图/导出 + 可替换 mock(波形/上传/Provider 客户端) |
| `ios/.../Kwils/Media/MediaStore.swift` | **统一媒体数据源**(@Observable):状态机驱动 + 任务队列 + 持久化 + 审计 + 实时事件 |
| `MEDIA_REBUILD_PHASE1.md` | 本文档 |

## 2. 修改文件清单

| 文件 | 改动 |
|---|---|
| `ios/.../Kwils.xcodeproj/project.pbxproj` | 注册新的 `Media` 组 + 4 个源文件(PBXFileReference / PBXBuildFile / PBXGroup / Sources 阶段) |

> 现有 `RecordView.swift` / `CaptureService.swift` / `RecordingReviewSheet.swift` / `LocalHighlightExporter.swift` **未改动**,
> 由 `MediaStore.ingest(recording:)` 做桥接,后续阶段逐步迁移,不破坏现网功能。

## 3. 架构总览

```
┌─────────────────────────── UI 层(Phase 2-7 待建)───────────────────────────┐
│ CaptureStudio · KwilsPlayer · KwilsEditor · AIJobsCenter · SyncCenter · Admin │
└───────────────▲──────────────────────────────────────────────────────────────┘
                │ 只依赖 MediaStore + 领域类型
┌───────────────┴──────────── MediaStore(@Observable 统一数据源)────────────┐
│ 实体: sessions/assets/timelines/aiJobs/uploadTasks/exportTasks/providers     │
│ 驱动: 录制会话状态机 · AIJob 状态机 · 上传队列 · 导出队列                      │
│ 横切: 审计日志 · 实时事件总线 · 整树持久化(崩溃恢复) · 在线/网络策略         │
└───────────────▲───────────────────────────────────────────▲─────────────────┘
                │ 协议(可替换)                               │
   ┌────────────┴───────────┐                   ┌────────────┴─────────────┐
   │ Editor/Export/Thumbnail │                   │ AIGateway(本地优先+fallback)│
   │ Upload/Sync/Waveform    │                   │   ├─ LocalEngineProvider   │
   │ (Pipeline 具体实现)     │                   │   └─ MockCloudProvider      │
   │ 真实: AVFoundation 导出/缩略图              │   (真实版换成 /api/ai|vision)│
   └────────────────────────┘                   └─────────────────────────────┘
```

## 4. 当前“真实”功能清单(已可用)

- ✅ **录制会话状态机**:13 态 + 合法迁移校验 + 拒绝非法迁移并记审计。
- ✅ **AIJob 状态机**:8 态 + 队列 + 进度 + 重试(最多 2 次)+ 取消 + 失败可解释。
- ✅ **AI Gateway 路由**:按任务类型/在线状态选 Provider,**本地优先**,**fallback 链**,全程审计。
- ✅ **离线降级**:离线时本地引擎处理(画质评分/球场识别/封面/本地高光候选),云端任务入队待联网。
- ✅ **联网自动续跑**:`reconcileSync()` 在恢复网络后继续上传 + `resumeAIQueue()` 继续 AI。
- ✅ **真实缩略图**:`AVAssetImageGenerator` 按时间点出帧(供 scrubbing/封面)。
- ✅ **真实剪辑导出**:`AVMutableComposition` 拼接/trim/**变速(scaleTimeRange)**/静音 + `AVAssetExportSession` 出 MP4。
- ✅ **剪辑器编排**:split/trim/delete/duplicate/reorder/setSpeed/插入AI高光,自动重排时间线 + 版本历史。
- ✅ **上传队列**:分片推进 + 暂停/恢复/重试 + 网络策略 + 进度事件 + 崩溃恢复(重启降级到可恢复态)。
- ✅ **整树持久化**:全部实体 Codable → Application Support,重启恢复。
- ✅ **审计日志 + 实时事件总线**:13 种事件、500 条审计。
- ✅ **Provider/模型 数据模型**:可配 OpenAI/Claude/Gemini/DeepSeek/Ollama/vLLM/自定义。
- ✅ **后台总览快照**:资产数/时长/活跃上传/活跃AI/失败数/存储/AI成本估算。

## 5. 当前“Mock / 占位”功能清单(结构真实,实现待换)

- 🟡 **MockCloudProvider**:云端 AI 用本地 mock 模拟延迟与结果。**真实化** = 把 `execute()` 换成调用现有 `/api/ai/*`、`/api/vision/*`,上层不动。
- 🟡 **ChunkedUploadService**:分片推进是本地模拟(sleep 推进字节)。**真实化** = 换成后台 `URLSession` multipart + 服务端 `initiate/part/complete`。
- 🟡 **MockWaveformService**:确定性伪包络。**真实化** = `AVAssetReader` 读 PCM 求包络。
- 🟡 **LocalEngineProvider 结果**:返回结构化结论文本(不编造比分/人名)。**真实化** = 接 `CaptureService` 已有的 Vision 追踪产出真实 markers/segments。
- 🟡 **seedDemo**:首次启动注入 2 条演示资产(真实字段,无虚假统计),便于看链路;真实录制入库后即被真实数据取代。
- 🟡 **isOnline**:手动布尔。**真实化** = `NWPathMonitor`(区分 Wi-Fi/蜂窝)。

## 6. 关键状态机

**录制会话** `RecordingSessionState`(需求第五.4 节,状态固定):
```
idle → preflight → ready → recording ⇄ paused → finalizing → local_saved
     → uploading → uploaded → ai_queued → ai_processing → ai_ready
任意态 → failed(可恢复回稳定态)。非法迁移被 reducer 拒绝并记审计。
```

**AI 任务** `AIJobState`(需求第八.3 节,状态固定):
```
queued → uploading_inputs → processing → completed
                          ↘ waiting_model ↗
processing/uploading → waiting_retry → queued(重试)
任意活跃态 → cancelled;失败 → failed(error 可解释)。
```

**上传** `UploadState`: pending → hashing → uploading ⇄ paused → completed / failed / cancelled
**导出** `ExportState`: queued → rendering → writing → completed / failed / cancelled

## 7. API 设计(真实/Mock 同构,Phase 5-6 接通)

> 协议层已就位,下列接口在 Phase 5/6 替换 Provider/Upload 客户端时接通(后端 `/api/ai`、`/api/vision`、`/storage`、`/videos` 已存在,新增分片上传与媒体后台)。

```
用户端:
POST /api/media/recordings/start|:id/pause|:id/resume|:id/stop
GET  /api/media/assets | /assets/:id | /assets/:id/playback
POST /api/media/assets/:id/thumbnail | /ai/highlights | /export
GET/POST/PATCH /api/media/timelines(/:id) | /:id/export
GET  /api/media/ai-jobs(/:id) · POST /ai-jobs/:id/retry
POST /api/media/uploads/initiate | /:id/part | /:id/complete | /:id/abort
后台:
GET  /api/admin/media/dashboard|recordings|assets|ai-jobs|exports|providers|models|failed-jobs|audit
PATCH /api/admin/media/providers/:id
```

## 8. 数据结构(已建,需求第十二节全覆盖)

`RecordingSession` · `RecordingAsset` · `DerivedMediaAsset` · `MediaPlaybackSource` ·
`MediaSegment` · `MediaMarker` · `TimelineDraft` · `TimelineTrack` · `TimelineClip` ·
`HighlightSuggestion` · `AIJob` · `UploadTask` · `ExportTask` · `AIProvider` · `ModelConfig` ·
`MediaAuditLog`(+ `PreflightReport`、`MediaRealtimeEvent`、`MediaError`)。

**Canonical Timeline schema**(需求第七节):`timelineId/assetIds/tracks/clips/markers/
aiSuggestedSegments/audio/coverFrame/aspectRatio/exportPreset/version/revisions/createdAt/updatedAt`
—— 稳定 JSON,后续可向 OTIO 风格兼容。

## 9. 如何运行

```bash
# 编译(已验证 BUILD SUCCEEDED)
cd "ios/KwilsApp"
xcodebuild -project Kwils.xcodeproj -scheme Kwils -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath /tmp/kwils_dd build
```
代码用法(在任一宿主持有 `let media = MediaStore.shared()`):
```swift
let s = media.startSession(courtName: "青岛羽羽中心 · 3号场")
media.transition(sessionID: s.id, to: .preflight); media.transition(sessionID: s.id, to: .ready)
media.transition(sessionID: s.id, to: .recording); media.transition(sessionID: s.id, to: .finalizing)
let asset = media.finalizeAsset(from: s, title: "训练回放", localPath: url.path, duration: 120, byteSize: size)
media.enqueueAIJob(type: .highlightLocal, assetID: asset.id)   // 离线也能跑
media.startUpload(assetID: asset.id)                            // 分片队列
let draft = media.createDraft(assetID: asset.id)!               // 进剪辑器
media.export(timelineID: draft.id)                              // 真实导出 MP4
```

## 10. 后续如何接入真实 AI Provider

1. 写一个 `struct MyProvider: AIProviderClient`,`execute()` 里调用真实 API(如现有 `AIService` 的 `/api/ai/*`、`/api/vision/*`)。
2. 在 `MediaStore.providerClients` 注册;在 `providers` 里加一条 `AIProvider`(baseUrl/model/supportedTasks/fallbackProviderID)。
3. **完成。** Gateway 自动按任务类型/在线状态路由,失败走 fallback。后台 `/admin/media/providers` 可热切换。

## 11. 后续如何接入真实媒体后端

1. **上传**:把 `ChunkedUploadService.uploadNextPart` 换成后台 `URLSession` + `initiate/part/complete`(断点续传按 `completedParts`/`checksum` 续)。
2. **播放源**:`MediaAssetServing.playbackSources` 返回服务端 HLS/多档清晰度 URL,`DefaultPlayerService` 已做自动选档。
3. **派生件**:封面/HLS/导出写入 `DerivedMediaAsset`,后台 `/admin/media/assets` 消费。
4. 领域模型不变,UI 不变。

## 12. 后续如何接入本地模型

- `AIProvider.isLocalRuntime = true` + `baseUrl` 指向本地(如 `http://127.0.0.1:11434` Ollama / vLLM)。
- 写 `LocalLLMProvider: AIProviderClient` 调本地推理;`canRunLocally` 的任务离线优先走它。
- 设备端视觉(球场/球员/球路)已有 `CaptureService`,把其产出接入 `LocalEngineProvider.execute()` 即为真实本地 AI。

---

## 路线图(后续阶段,均建立在本 Spine 上,不推倒重来)

| Phase | 内容 | 依赖 |
|---|---|---|
| **1 ✅** | 媒体地基(领域+service+状态机+队列+Gateway+持久化) | — |
| 2 | Capture Studio(Preflight/Transport/会话状态机 UI,复用 CameraRecorder) | MediaStore |
| 3 | Kwils Player(控制条/时间轴/标记轨/速率/清晰度/多机位/PiP/逐帧/AB) | MediaPlaybackSource |
| 4 | Kwils Editor(时间线 UI/Inspector/AI候选轨/封面/导出预设) | TimelineDraft + Export |
| 5 | Sync Center(后台 URLSession 分片/断点续传/网络策略/审计) | UploadTask |
| 6 | AI Highlight Studio(接 /api/ai+vision 进 Gateway,本地候选+云端增强) | AIGateway |
| 7 | Admin Media Console(后台媒体闭环 + 6 个媒体 Agent) | dashboardSnapshot + API |
