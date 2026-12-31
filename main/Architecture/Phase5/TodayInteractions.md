# Today / 入口层 Phase 5 交互审计

范围：
- 由 `AppShell` 挂载的 `ReferenceHomeView` 及其 sheet（Activity Center、Device Detail）。
- 入口层文件：`AppShell.swift`、`Core/Domain/AppRoute.swift`、`KwilsApp.swift`。

`HomeView.swift` 是历史文件，没有任何调用点，不计入。审计日期 2026-12-06，源码为 `main/` 目录（Codex outputs 副本）。

状态定义沿用 `CommunityInteractions.md`：
- `REAL`：控件有归属，有领域 / 仓储调用，处理了加载和重复提交，有成功 / 失败表现，并有测试。
- `PARTIAL`：客户端路径已实现，但对应的后端或平台契约缺失或未验证。
- `BLOCKED`：实现跨越了模块边界，需要组合根接入。

本机没有 iOS 模拟器运行时，所有测试只编译、未执行。下表的 REAL 指代码和测试齐备，不等于已在模拟器或真机上跑过。

## 交互清单

| 区域 | ID | 控件 | 行为 | 归属 / 调用 | 测试 | 状态 |
|---|---|---|---|---|---|---|
| Header | T01 | 就绪胶囊 | 显示 `RecordingReadiness` | `TodayAggregator` | `TodayReadinessTests` | REAL |
| Header | T02 | 通知铃 | 打开 `KwilsNotificationsView` | AppShell sheet | — | REAL |
| Header | T03 | 头像 | 切到我的 | `select(.profile)` | UI `testTodayAvatarOpensProfileSurface` | REAL |
| Hero | T10 | startRecording / continueRecording | `open(.record(context: source=.today))` | AppShell → Record preflight | `NextBestActionEngineTests`、UI Today→Record | REAL |
| Hero | T11 | upcomingMatch「准备设备」 | 本轮改为带预约 context 走 `open(.record)` → Arena 签发凭证 → Record；拿不到凭证就回 Arena 并提示 | AppShell `openArenaBookingCapture` | 引擎单测；跨模块 E2E 待做 | PARTIAL（依赖 Arena Check In 与真实预约后端） |
| Hero | T12 | reviewLatestSession / reviewHighlights | 打开对应资产回放 | `openRecording` → Replay | UI `testTodayRecordingOpensItsAssetDetailDirectly` | REAL；高光需 `autoHighlight` flag，Release 默认关闭 |
| Hero | T13 | resolveDeviceIssue | 相机权限被拒时打开系统设置，否则打开 Device Detail | ReferenceHomeView | 引擎单测 | REAL |
| Hero | T14 | resumeUpload / viewActivity | 打开 Activity Center | ReferenceHomeView | 引擎单测 | REAL |
| Hero | T15 | 优先级 | 录制中 > 设备严重问题 > 1 小时内预约 > **15 分钟内刚结束的录像（含比分/时长/回放与显著开录双入口）** > 可录制 > 高光就绪 > 上传失败 > AI 处理中 | `NextBestActionEngine`、`NextBestActionEngine.isRecentSessionPrioritized` | `testFrozenPriorityOrderAcrossCompetingStates`、`testRecentSessionWindowBoundaries`、`testRecentSessionHeroIncludesRealScorelineAndOmitsPlaceholder` | REAL（R2 已按总指令 5.1 调整） |
| Activity | T20 | 上传「重试」 | `ActivityRetryService` 先读状态，只有 failed 才重试；再点返回 `alreadyRunning` | MediaStore `retryUpload` | `ActivityRetryServiceTests` | REAL |
| Activity | T21 | AI「重试」 | failed / waitingRetry 才重试；幂等 | MediaStore `retryJob` | `ActivityRetryServiceTests` | REAL |
| Activity | T22 | 导出「重试」 | 同一 timeline 有更新的进行中 / 已完成导出就直接返回它，否则只新建一次 | MediaStore `export(timelineID:)` | `ActivityRetryServiceTests` | REAL（媒体层没有原地重试，重试会产生新任务 id） |
| Activity | T23 | 排序 | 失败 → 进行中 → 已完成 / 取消；已完成按完成时间倒序 | `ActivityCenterOrdering` | `testOrderingPutsOldCompletedJobsLast` | REAL |
| Activity | T24 | 重试结果提示 | 行内显示结果文案，已生效后禁用按钮 | ActivityCenterView | UI `testTodayActivityCenterShowsFailedUploadAndRetry`（只断言按钮存在） | REAL |
| 离线 | T30 | 缓存提示 | 首帧先显示缓存，离线时合并缓存并标「离线 · 展示缓存数据」 | `TodaySnapshotCache` | `testOfflineCacheLoadsImmediatelyAndIsMarkedStale` | REAL；真实断网下录像未测 |
| 时间线 | T31 | 今日时间线 | 球局预约 / 录像已保存 / AI 高光就绪 | `TodayAggregator.timeline` | — | PARTIAL：实时数据传入 `analyses: []`，「AI 高光就绪」实际不会出现 |
| 最近一场 | T40 | 封面 / 进入回放 | 打开资产 | `openRecording` | UI | REAL |
| 最近一场 | T41 | 回放库 | 切到 Replay | `select(.replay)` | — | REAL |
| 最近一场 | T42 | 开始第一次录制 | `open(.record)` | AppShell | — | REAL |
| 快捷动作 | T50 | AI 精彩 / 本地回放 | 有真实录像时进入回放库；没有录像时 AI 精彩明确提示先完成第一场真实录像，本地回放进入回放库的真实空状态 | `ReferenceHomeView.openAIHighlights` / `select(.replay)` | `TodayReadinessTests`（无录像状态）；Media Workbench 空状态 | REAL（无录像不再把 AI 入口送进无上下文的泛回放路径） |
| 快捷动作 | T51 | 快速分享 | 有录像时打开最近录像，否则提示 | ReferenceHomeView | — | REAL |
| 快捷动作 | T52 | 录制帮助 | 独立帮助页尚未接通，入口展示「独立帮助页即将开放」，点击说明当前应从录像页查看权限与机位状态 | `ReferenceHomeView` notice | `TodayReadinessTests`（诚实空状态文案） | PARTIAL（诚实说明，待 Record 提供独立帮助承载） |
| 设备 | T60 | 设备摘要 / Device Detail | 显示机位与健康检查 | `TodayAggregator` | `TodayReadinessTests` | REAL；外部机位发现未在真机验证 |
| 入口 | T70 | 默认 Tab、Splash、底栏「今日」 | — | AppShell | UI | REAL |
| 入口 | T71 | `kwils://post|venue|match|session/{UUID}` | 打开对应页面 | `AppRoute(url:)` | `testTypedDeepLinksRoundTripForSharedResourceRoutes` | REAL；从 SpringBoard 外部唤起未做 UI 测试 |
| 入口 | T72 | `https://kwils.app/community/posts/{UUID}` | 解析为 `.post` | `AppRoute.universalLinkRoute` | `testCommunityUniversalLink*` | PARTIAL：缺 Associated Domains 授权文件、pbxproj 登记、`apple-app-site-association` 和真机验证；`www.kwils.app` 有意不接受 |
| 入口 | T73 | `kwils://today` | 不支持，会提示「无法识别」 | — | — | 未实现（产品未要求） |
| 组合根 | T80 | Creator Studio（社区 C61 / C69） | 社区发出 `CommunityCreatorRequest`，AppShell 弹出 Creator，回传 `CommunityCreatorResult` | `\.openCommunityCreator` 环境值、`CreatorStudioView(onResult:)` | 编译通过；跨模块 E2E（导入 → Creator → 渲染 → 发布）未测 | REAL（2026-12-06 社区已改用环境值，C61 / C69 解除） |

## Creator 组合契约（已接入今日侧）

- 契约类型放在 `Core/Domain/AppRoute.swift`，与 `CommunityInteractions.md` 的定义一致。
- AppShell 在 `tabContent` 根部和 Creator sheet 内注入 `\.openCommunityCreator`。
- 还原请求：
  - 用 `media.asset(sourceAssetID)` 取资产。
  - 有 `sourceHighlightID` 时还原成 `.highlight`，否则用 `.mediaAsset`。
  - 找不到资产时回调 `.cancelled` 并提示。
  - 已有一个 Creator 在前台时，新请求直接回调 `.cancelled`。
- 回调恰好一次：
  - 「使用此版本」回调 `.rendered`。
  - 「关闭」或下滑退出回调 `.cancelled`，由 `onDisappear` 兜底。
- `CreatorStudioView` 的改动只增不改：`onResult` 为 nil 时行为不变，录像复盘和高光预览两处调用方不受影响。
- 社区侧已完成（2026-12-06，今日已核对）：`ReferenceCommunityPublishFlow` 不再构造 `CreatorStudioView`，改用 `@Environment(\.openCommunityCreator)`（`ReferenceCommunityView.swift:3312, 3776`）。
- 仍直接构造 `CreatorStudioView` 的地方：`HighlightPreviewSheet`、`RecordingReviewSheet`、`MediaWorkbenchView`。它们属于录像 / 回放内部流程，不在社区契约范围内，暂不改。

## 待处理的入口层需求

- E1（社区，2026-12-06）：社区搜索结果中的用户要能跳到公开用户主页。
  - 需要：`AppRouteDestination.user` + resourceId；可选解析 `kwils://user/{UUID}`；由 AppShell 决定承载页面。
  - 未定：公开主页放在 Profile 还是新页面，需要和 Profile 会话商量，由用户决定。
  - 后端依赖：`GET /community/users/:id`、`GET /community/users/:id/posts?cursor=` 尚不存在（`CommunityBackendRequirements.md` §3）。
  - 状态：未开始。社区在后端就绪前保持只读，不发出该路由。

## 5.1 羽毛球首屏能力审计（2026-12-28）

对照 `KWILS_MASTER_DIRECTIVE.md` §5.1「今日——我今天打球需要的一切」逐项核对 `main/` 真实现状：

| 场景（5.1） | 目标要求 | 现状判定 | 代码证据与缺口 |
|---|---|---|---|
| **1. 打球前** | 下一场预约（真实场馆名 + 场地号 + 倒计时）、设备是否就绪、大「开始录这场」按钮 | **部分有** | `NextBestActionEngine.resolve`（`TodayPhase3.swift:113-125`）在开场前 60 分钟内显示预约倒计时与「准备设备」（走 `AppShell.openArenaBookingCapture` 正式签发凭证）；`RecordingReadiness.evaluate`（`ReferenceHomeView.swift:1435-1491`）给出权限、存储与本机/局域网机位就绪判断。**缺口**：① `AppShell.swift:403` 硬编码 `"Arena 场馆"`（R5）；② `TodayUpcomingBooking`（`TodayPhase3.swift:67-72`）无场地号字段；③ 超过 60 分钟的预约不在 Hero 预告，就绪主按钮文案仍为「开始记录」而非「开始录这场」。 |
| **2. 打球中** | 实时计时卡片、当前比分、已录回合数 | **部分有** | `TodayActiveCapture` + `TimelineView(.periodic(..., by: 1))`（`ReferenceHomeView.swift:165-171`）已实现每秒刷新的 `HH:mm:ss` 实时计时卡片与「返回录制」Hero。**缺口**：`TodayActiveCapture`（`TodayPhase3.swift:62-65`）仅含 `sessionId` 和 `startedAt`，`AppShell.swift:219` 未向今日页同步实时比分与已录回合数。 |
| **3. 打完后** | 「刚刚这场」显示时长、回合数、比分、高光数；一键看「只看回合」或高光合集 | **部分有** | 「最近一场」卡片（`ReferenceHomeView.swift:298-366`）与 15 分钟内完赛 Hero（`TodayPhase3.swift:140-150`）已显示标题、场地、录制时间、时长（`durationText`）、高光数（`highlightText`）与处理状态。**缺口**：① `ReferenceHomeView.swift:699` 传入 `analyses: []`，且 `TodayLastSession` 未渲染 `SessionAnalysisSummary.rallyCount` 与 `scoreline`，回合数和比分缺失；② 只有单一「进入回放」按钮，缺少直达「只看回合」派生版与高光合集的独立快捷入口。 |
| **4. 本周** | 本周场次、总回合数、杀球次数、与上周对比 | **没有**（仅当日基础统计） | `todayStatsSection`（`ReferenceHomeView.swift:503-536`）与 `TodayAggregator.todayStats()`（`ReferenceHomeView.swift:1210-1227`）仅按 `isDate(..., inSameDayAs: now)` 统计**今日当天**场次、时长、AI 精彩数与活跃分钟；尚无自然周聚合、总回合数、杀球次数及上周环比。 |

## 风险与待办

- R1 性能（待独立 PR 修复）：`snapshot`（`ReferenceHomeView.swift:658`）与 `readiness`（`ReferenceHomeView.swift:654`）均为无缓存计算属性，每次读取都会完整触发 `liveSnapshot` → `deviceStateStore`，同步执行 `AVCaptureDevice` 查询、音视频权限读取、`FileManager.attributesOfFileSystem` 磁盘剩余空间系统调用及资产/任务排序聚合；单次首屏 `body` 渲染求值达 39+ 次（文件内共 54 处引用）。
- R2 **已修复（2026-12-29，`feat/today-hero-r2-r6`）**：`NextBestActionEngine` 抽取纯逻辑静态判定 `isRecentSessionPrioritized(session:now:window:)`（默认 15 分钟，含 15:00 边界，排除无录像与未来时间戳），并将「刚刚这场」置顶到 `startRecording` 之前（仍低于录制中、严重设备问题与 1 小时内预约）。`TodayHeroState` 新增 `.recentSession`；Hero 在 15 分钟内显示真实比分（`TodayLastSession.displayScoreline`，过滤 `"待复盘"` / `"待补充"` 占位）、时长、高光数与「查看回放」主按钮，并保留非嵌套的 ≥48pt 显著「开始录制」入口（`kwils.home.capture`）；超过 15 分钟恢复常规 Hero。`ready` / `degraded` / `offline-cache` 预览 fixture 同步将历史录像时间设为 1 小时前，并新增 `recent-session` fixture。
- R3 就绪探测固定延时（待独立 PR 修复）：`startReadinessProbeIfNeeded()`（`ReferenceHomeView.swift:875-882`）调用 `discovery.start()` 后仅 `Task.sleep(350ms)` 即置 `readinessProbeFinished = true`；`CaptureSourceDiscovery`（`CaptureSources.swift:149-203`）在 `NWBrowser` 运行期 `scanState` 恒为 `.scanning`，尚无首轮局域网设备发现收敛回调。
- R4 **已修复（2026-12-28，`feat/today-design-tokens`）**：`TodayDeviceSummary.id` 原为 `UUID = UUID()`，每次 `snapshot` 求值都生成随机 UUID，导致 `ForEach` 行身份每次重绘被销毁重建且相同输入的 `TodaySnapshot` 无法相等。现改为必填稳定 `String`（`ReferenceHomeView.swift:1572-1616`），由 `CameraSource.id`（本机 `AVCaptureDevice.uniqueID` / 远端 Bonjour 端点标识，带空值与重复槽位兜底）、固定占位 ID（`"placeholder-cam-2"` / `"placeholder-no-device"`）或 `DeviceHealth.deviceId`（DEBUG fixture）确定性生成；JSON 仍编码为字符串，与 `TodaySnapshotCache` 既有缓存向后兼容。
- R5 写死场馆名（跨模块阻塞，待 Arena 契约补齐）：`AppShell.todayUpcomingBooking`（`AppShell.swift:387-405`）将 `venueName` 硬编码为「Arena 场馆」。根因是 `ArenaBooking`（`ReferenceArenaView.swift:2499`）仅含 `venueId` / `courtId` UUID，`ArenaCaptureFlowModel` 未持有已选场馆名，且不能用离线 `ArenaFixtures` mock 伪装真实预约场馆。需 Arena 模块在预约模型或仓储契约中暴露场馆名与场地号后联动修复。
- R6 **已修复（2026-12-29，`feat/today-hero-r2-r6`）**：已清理 `ReferenceHomeView.swift` 与 `TodayPhase3.swift` 全部用户可见英文残留（`Today Timeline` → 「今日时间线」、`Activity Center` → 「后台活动」、`Device Detail` → 「设备详情」、`All Systems Ready` → 「设备全部就绪」、`N Issue` → 「N 项异常」、`Booking` → 「球局预约」、`Recording Complete` → 「录像已保存」、`AI Highlights Ready` → 「AI 高光就绪」、`Cam 1/2` → 「机位 1/2」、Hero 英文徽标、`Record` / `Preflight` / `SessionAnalysis` / `Arena` / `Kwils Capture` 混排文案），并同步更新 `KwilsReplayUITests.swift:398` 导航栏断言为「后台活动」及新增单测 `testTodayHeroCopyContainsNoEnglishResidue`。

## Dark Mode 评估（只出方案，等确认后再改）

现状：
- `KwilsApp.swift:55` 全局强制 `.preferredColorScheme(.light)`。
- `RecordingReviewSheet` 和 `ProfessionalCaptureView` 局部强制深色。
- `Brand` / `ReferenceDesign` 的颜色 token 全部是固定 hex，资产目录里没有颜色集。
- 全工程约 404 处 `.white`、约 89 处 `Color(hex:)`。主要分布：

| 文件 | 处数 |
|---|---|
| ProfessionalCaptureView | 65 |
| ReferenceCommunityView | 48 |
| RecordView | 41 |
| RecordingReviewSheet | 37 |
| ProfileView | 32 |
| CommunityView | 25 |
| ReferenceProfileView | 26 |
| ReferenceHomeView | 26 |
| SharedComponents | 23 |

影响面：
- 五个模块的视图都要改，属于共享 DesignSystem 的变更。
- 直接去掉强制浅色，会出现白卡片配白字、深色文字落在深色背景上，品牌 lime 在浅底上的对比度也需要重新评估。

建议分三步：
1. 今日（DesignSystem 归属）把 `Brand` / `ReferenceDesign` 改成随系统切换的动态颜色（资产目录颜色集或 `UIColor { traits in }`），浅色值保持不变，视觉零变化。
2. 各模块会话按文件把 `.white` / `Color(hex:)` 换成语义 token（surface、textPrimary 等）。
3. 全部替换完、在浅色和深色下截图验收后，才去掉根视图的强制浅色。录像相关页面继续强制深色。

风险：
- 图片素材和渐变遮罩的对比度要重新验收。
- 截图验收需要可用的模拟器运行时。

### 进度：第一步已完成（2026-12-06）

- `Core/Brand.swift`：
  - 新增 `Palette`（中性色的浅 / 深取值）和 `Color.adaptive(light:dark:)`。思路参考 microsoft/SwiftStreamingMarkdown（MIT），按本项目重写。
  - `background`、`surfaceAlt`、`surface`、`hairline`、`textPrimary`、`textSecondary`、`textTertiary` 改为随深浅色切换；它们的别名（paper、panel、line、text、muted、ink 等）跟着一起变。
- `Features/ReferenceDesignComponents.swift`：`ink`、`secondary`、`tertiary`、`canvas`、`line` 改为随深浅色切换。
- 保持固定：品牌色和状态色（lime、teal、success、danger、amber 等）、`graphite`、`navy`、所有渐变。它们在强制深色的剪辑页（`VideoEditorView`）里也在用，改动会立刻影响现有界面。
- 浅色值与原固定值逐一相同，有测试锁定（`AdaptiveDesignTokenTests`）。根视图仍强制浅色，所以界面零变化。
- 深色取值：画布 0x0B0B0C、内嵌 0x161618、卡片 0x1C1C1E、分隔线 0x2C2C2E、主文字 0xF5F5F5、次文字 0xA1A1A6、三级文字 0x6E6E73。截图验收后可能还要微调。

### 第二步需要各模块处理的点

- 把文字色 `ink` / `textPrimary` 当成填充或 tint 用的地方，深色下会变成浅色块，需要改用固定的 `Brand.graphite`。
  - 分布：ReferenceCommunityView 5 处、CreatorStudioView 3 处、ReferenceProfileView 1 处、ReferenceArenaView 1 处、AuthenticationView 1 处、AppShell 1 处（启动页图标底色，归今日）。
- 写死的 `.white` 卡片底色要换成 `Brand.surface`，写死的深色文字要换成 `Brand.textPrimary`。

### 进度：第二步（今日模块 + 设计系统语义状态 token）已完成（2026-12-28）

- `Core/Brand.swift` 与 `Features/ReferenceDesignComponents.swift`：
  - 新增深色媒体前景 `onMedia`、亮色强调块前景 `onAccent`（绑定固定 `Brand.graphite`，避免深色模式下亮绿按钮文字翻白），以及语义状态色 `statusSuccess`（`0x1EAD63`）、`statusWarning`（`0xFFB547`）、`statusCritical`（`0xFF6B5A`）、`statusActiveCapture`（`0xFF5C4D`）、`statusInfo`（`0x2E8BFF`）、`accentGuide`（`0x8A63FF`），浅色模式取值与原硬编码逐一一致。
  - `ReferenceDesign.surface` 绑定 `Brand.surface`，`ReferenceCard` 背景由 `Color.white` 切为 `ReferenceDesign.surface`（浅色值仍为 `0xFFFFFF`，深色下自动切 `0x1C1C1E`）。
  - `ReferenceIconButton` 补齐 `minWidth: 44, minHeight: 44` 点击热区。
- `Features/ReferenceHomeView.swift` 与 `Features/Today/TodayPhase3.swift`：
  - 今日模块两文件内 `.white`（15 → 0）、`Color(hex:)`（24 → 0，其中 `ReferenceHomeView` 10 处、`TodayPhase3` 14 处）、`.system(size:)`（37 → 0）全部替换为语义 token 与 Dynamic Type 文本样式（`.largeTitle` / `.title2` / `.title3` / `.headline` / `.callout` / `.subheadline` / `.footnote` / `.caption` / `.caption2`）。
  - 亮绿主操作按钮（「开始记录」「进入回放」「开始第一次录制」）前景改为 `ReferenceDesign.onAccent`，卡片底色改为 `ReferenceDesign.surface`，并补齐「进入回放」（36 → ≥44pt）、「开始第一次录制」（40 → ≥44pt）与 Activity Center「重试」（≥44×44pt）的可点区域。
