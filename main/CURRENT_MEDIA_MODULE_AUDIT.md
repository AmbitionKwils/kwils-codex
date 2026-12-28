# CURRENT_MEDIA_MODULE_AUDIT

> 媒体模块（录像 / 播放 / 剪辑 / AI剪辑 / 上传同步）现状审计
> 生成时间：2026-06-18 · 审计对象：Kwils iOS App + Node 后端 + Next.js 后台

---

## 1. 技术栈

| 端 | 技术栈 | 证据 |
|---|---|---|
| **App** | **原生 iOS · SwiftUI**（Xcode 工程 `objectVersion=77`，26 个 .swift 文件，`@Observable` AppStore，无 Flutter/RN/Expo） | `ios/KwilsApp/Kwils.xcodeproj`，全量 Swift |
| 媒体底层 | AVFoundation（采集）、Vision（设备端识别）、AVAssetExportSession（裁剪导出）、HaishinKit（RTMP 推流） | `CaptureService.swift`、`LocalHighlightExporter.swift` |
| **后端** | Node 22 + Express + TypeScript（NodeNext）、node:sqlite（STRICT 表）、HS256 JWT | `server/src` |
| **后台** | Next.js（App Router，`apps/admin`） | `apps/admin/app/admin/(panel)` |

**结论**：原生 iOS，**有资格做产品级播放器/剪辑器**（AVFoundation/AVKit/AVAssetReader-Writer 全可用），无需跨平台桥接。这是最有利的前提。

---

## 2. 录像页面代码位置

| 文件 | 行数 | 角色 |
|---|---|---|
| `Features/RecordView.swift` | **2633** | 录像页 UI（含直播中心、机位、标记），**过载** |
| `Features/CaptureService.swift` | 913 | `CameraRecorder`：AVCaptureSession、多机位发现、Vision、实时标记、推流让渡 |
| `Features/RecordingReviewSheet.swift` | 2099 | 录后复盘 sheet（播放+AI复盘+运动数据），**过载** |
| `Features/HighlightPreviewSheet.swift` | 349 | 高光预览（含 AVPlayer） |
| `Core/LocalHighlightExporter.swift` | 129 | **真实**裁剪导出（AVAssetExportSession） |

**问题**：录像/复盘逻辑挤在 2 个 2000+ 行的巨型 View 文件里，UI 与采集/播放/导出强耦合，没有 service 抽象，无法独立测试或复用。

---

## 3. 是否已有自有播放器

**没有。** 仅在 4 个文件里零散使用系统 `AVPlayer` / `VideoPlayer`：
- `HighlightPreviewSheet.swift`、`RecordingReviewSheet.swift`、`ProfileView.swift`、`SharedComponents.swift`

均为**系统播放器外观**，无自定义控制条、无清晰度切换、无时间轴标记轨、无多机位、无逐帧/AB循环/PiP抽象、无错误恢复与缓存策略。**等于没有播放器产品。**

---

## 4. 是否已有自有剪辑器

**没有真正的剪辑器。** 仅有 `LocalHighlightExporter`：对单段做 `timeRange` 裁剪并 `AVAssetExportSession` 导出（最长 60s）。
- ✅ 这是**真实的导出能力**（可作为 Editor 导出层的基石）
- ❌ 无时间线、无多片段拼接、无 split/reorder/duplicate、无轨道模型、无草稿/版本、无 Inspector、无比例/水印/尾板。

---

## 5. 是否已有 AI service

**有，但是“无状态直调”式，不是任务系统。**
- App：`Core/AIService.swift`（66 行）——10 个方法，全部 `client.post("/api/ai/...")` 一次性请求/响应：`review-summary`、`video-title`、`community-caption`、`court-detect`、`framing-suggestion`、`video-analyze`、`auto-edit`、`jobs/:id`、`highlight-clips/:id/file|cover`。
- 后端：`routes/ai.routes.ts`（DeepSeek 文本 + 视频AI阶段 + 高光产物下载）、`routes/vision.routes.ts`（court/player/shuttle/highlight/rally 检测 + job 状态）。

**问题**：
- 没有统一 **AIJob 状态机**与**任务队列**；`jobs/:id` 存在但 App 没有一个 job 中心去轮询/重试/展示。
- **没有 Provider 抽象**：模型写死 DeepSeek，无法在 App/后台切换 OpenAI/Claude/Gemini/Ollama/vLLM。
- **没有本地优先/云端增强的路由层**（aiGateway 缺失）——这正是“AI剪辑连不上网就断流”的根因：离线时无降级、无待同步队列。

---

## 6. 是否已有上传 service

**有，但是“录完即传”的脆弱逻辑，不是同步系统。**
- `APIClient.uploadVideo(...)` / `uploadImage(...)`：单请求整文件 `URLSession.upload`。
- `AppStore.syncPendingRecordings()`：遍历 pending 录像逐个传。
- 直播录像走服务器 DVR → `on_dvr` 入云空间（已上线）。

**缺失**：分片上传、断点续传、后台 `URLSession`、校验和、暂停/恢复、损坏检测、优先级队列、仅 Wi-Fi / 蜂窝确认、网络切换、批量重试、上传审计。**没有上传任务实体与队列。**

---

## 7. 是否已有后台 API / mock 层

- 后端真实接口：`/api/ai/*`、`/api/vision/*`、`/videos/*`、`/storage/*`、`/community/*`、`/live/*`。
- **后台（apps/admin）完全没有媒体模块**：`(panel)` 下只有 dashboard / mavis / settings / [section]，无 media/recordings/assets/ai-jobs/exports/providers/models。
- App 内有 `Fixtures`（演示快照）但**无 service 层的 mock/real 可替换结构**——mock 与真实调用混在 AppStore 里。

---

## 8. 与录像/视频/高光/AI任务相关的数据类型（现状）

`Core/Models.swift`：
- `Recording`（含 `liveMarkers`、`motionReport`、`syncState`、`source`）
- `RecordingMarker { second, kind }`
- `MotionReport`（**真实**设备端 Vision 运动分析）
- `AIAnalysisTask { stage, progress, moments }` + `AIAnalysisStage { queued/analyzing/reviewReady/failed }`
- `HighlightMoment`、`HighlightShareDraft`、`LocalHighlightExport`
- `AppSnapshot`（全 App 持久化快照）

**问题**：以“一条录像 = Recording”为中心，**没有区分**原始资产 / 派生资产（封面、缩略图、HLS、导出）/ 播放源 / 时间线草稿 / 任务实体；高光是“moment”而非可编排的 timeline clip；AI 只有单一 `AIAnalysisTask`，没有通用 `AIJob`（provider/model/inputFiles/cost/retry）。**数据模型不足以支撑播放器/剪辑器/任务系统/Provider 系统。**

---

## 9. 页面/路由结构（现状）

`AppShell.swift` 用 5 个 Tab（无深链路由）：
`today(今日)` · `replay(回放→LibraryView)` · `record(录像→RecordView)` · `arena(球场)` · `profile(我的)`

- 回放/播放/剪辑/导出/AI任务/同步**没有独立路由**，全靠 sheet 弹层堆在 RecordView/RecordingReviewSheet 里。
- 目标要求的 `/capture /library /player/:id /editor/:id /ai-jobs /sync-center` 等**均不存在**。

---

## 10. 最阻碍“产品级实现”的技术问题（按优先级）

1. **无领域模型分层**：Recording 一把抓，缺 Asset/Derived/PlaybackSource/Timeline/Job/UploadTask/ExportTask/Provider 等规范类型 → 任何上层（播放器/剪辑器/任务/后台）都没有可依赖的数据契约。
2. **无 service 层与状态机**：采集/播放/剪辑/上传/AI 直接写在 View 与 AppStore 里，无协议、无 mock/real 可替换、无统一状态机与任务队列。
3. **AI 无 Gateway / 无本地优先**：模型写死、离线即断、无 fallback、无 job 中心 → “连不上网就废”。
4. **上传无队列/无断点续传/无后台**：弱网或切后台即丢。
5. **巨型 View 文件**（RecordView 2633 / RecordingReviewSheet 2099）：耦合严重、不可测、不可演进。
6. **后台无媒体闭环**：录制/资产/AI/导出/Provider/模型/审计全缺。

---

## 重构策略（落地顺序）

> 原则（来自需求）：先把**数据结构 + service 层 + 状态机 + 任务队列**做成“真实可替换”的骨架（mock/local 实现，协议化），UI 与真实后端再分阶段插上去——这样后续换大模型/换媒体后端**不需要推倒重来**。

- **Phase 1（本次）· 媒体地基**：Canonical 领域模型（全部规范类型 + 状态机）、service 协议层、`MediaStore`（@Observable）+ 本地/Mock 实现、AI Gateway（provider 路由 + 本地/云端 + fallback + mock provider）、任务队列与持久化、Realtime 事件总线。**编译通过 + 单元可测。**
- **Phase 2 · Capture Studio**：Preflight 清单、Transport 控制台、会话状态机驱动 UI，复用现有 `CameraRecorder`。
- **Phase 3 · Kwils Player**：AVPlayer 之上的自有播放器（控制条 + 时间轴 + 标记轨 + 速率/清晰度/多机位/PiP/逐帧/AB）。
- **Phase 4 · Kwils Editor**：Canonical Timeline 驱动的时间线剪辑器（trim/split/reorder/duplicate/speed/比例/封面/草稿/版本）+ 基于 AVAssetExportSession/Reader-Writer 的导出。
- **Phase 5 · Sync Center**：分片/断点续传/后台 URLSession/网络策略/队列/审计。
- **Phase 6 · AI Highlight Studio**：把 vision/ai 接口接入 aiGateway，本地候选 + 云端增强 + job 中心。
- **Phase 7 · Admin Media Console**：后台媒体闭环 + 6 个媒体 Agent 入口。

每个 Phase 都建立在 Phase 1 的同一套领域模型与 service 协议上——这是“不推倒重来”的保证。
