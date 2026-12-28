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
| Hero | T15 | 优先级 | 录制中 > 设备严重问题 > 1 小时内预约 > 可录制 > 15 分钟内新录像 > 高光就绪 > 上传失败 > AI 处理中 | `NextBestActionEngine` | `testFrozenPriorityOrderAcrossCompetingStates` | REAL（见风险 R2） |
| Activity | T20 | 上传「重试」 | `ActivityRetryService` 先读状态，只有 failed 才重试；再点返回 `alreadyRunning` | MediaStore `retryUpload` | `ActivityRetryServiceTests` | REAL |
| Activity | T21 | AI「重试」 | failed / waitingRetry 才重试；幂等 | MediaStore `retryJob` | `ActivityRetryServiceTests` | REAL |
| Activity | T22 | 导出「重试」 | 同一 timeline 有更新的进行中 / 已完成导出就直接返回它，否则只新建一次 | MediaStore `export(timelineID:)` | `ActivityRetryServiceTests` | REAL（媒体层没有原地重试，重试会产生新任务 id） |
| Activity | T23 | 排序 | 失败 → 进行中 → 已完成 / 取消；已完成按完成时间倒序 | `ActivityCenterOrdering` | `testOrderingPutsOldCompletedJobsLast` | REAL |
| Activity | T24 | 重试结果提示 | 行内显示结果文案，已生效后禁用按钮 | ActivityCenterView | UI `testTodayActivityCenterShowsFailedUploadAndRetry`（只断言按钮存在） | REAL |
| 离线 | T30 | 缓存提示 | 首帧先显示缓存，离线时合并缓存并标「离线 · 展示缓存数据」 | `TodaySnapshotCache` | `testOfflineCacheLoadsImmediatelyAndIsMarkedStale` | REAL；真实断网下录像未测 |
| 时间线 | T31 | Today Timeline | 预约 / 录像完成 / 高光就绪 | `TodayAggregator.timeline` | — | PARTIAL：实时数据传入 `analyses: []`，「AI Highlights Ready」实际不会出现 |
| 最近一场 | T40 | 封面 / 进入回放 | 打开资产 | `openRecording` | UI | REAL |
| 最近一场 | T41 | 回放库 | 切到 Replay | `select(.replay)` | — | REAL |
| 最近一场 | T42 | 开始第一次录制 | `open(.record)` | AppShell | — | REAL |
| 快捷动作 | T50 | AI 精彩 / 本地回放 | 都进入回放库 | `select(.replay)` | — | REAL（两个入口目的地相同） |
| 快捷动作 | T51 | 快速分享 | 有录像时打开最近录像，否则提示 | ReferenceHomeView | — | REAL |
| 快捷动作 | T52 | 录制帮助 | 只弹一条提示 | — | — | PARTIAL（占位） |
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

## 风险与待办

- R1 性能（未验证）：`snapshot` 是计算属性，每次读取都会重算整份快照，包括相机设备查询、磁盘剩余空间和资产排序。`body` 里读取了数十次。
- R2 优先级：设备就绪时 Hero 固定是「开始记录」，刚录完、高光、上传失败、处理中只会出现在次级卡片。这是测试冻结的设计，需要产品确认。
- R3 就绪探测是固定 350ms 延时，并没有等待局域网设备发现完成。
- R4 `TodayDeviceSummary.id` 每次构造都是新 UUID，列表身份不稳定。
- R5 预约场馆名硬编码为「Arena 场馆」（`AppShell.todayUpcomingBooking`）。
- R6 中英文混用：Today Timeline、All Systems Ready、Device Detail、Activity Center。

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
