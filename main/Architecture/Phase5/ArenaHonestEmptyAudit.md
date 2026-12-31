# Arena 正式版诚实空状态与模拟数据隔离审计

> 日期：2026-12-29 · 分支：`feat/arena-honest-empty` · 对照：`KWILS_MASTER_DIRECTIVE.md` §5.5、`main/AGENTS.md`

## 1. 审计结论

- **修复前严重风险**：主工程挂载的 `ReferenceArenaView` 在 Release 构建下默认注入 `ArenaPreviewRepository()`（读取硬编码 `ArenaFixtures.cityContent`），会直接向用户展示模拟场馆、假价格（¥64–¥92/小时起）、假营业状态、假场地空场、假球局、假赛事报名人数与假 `Kwils Capture` 支持状态；加入球局还会弹出「服务已确认加入」。
- **签到即开录 `prepareVenueCaptureRoute()` 核查**：
  - **未发现偷偷降级**：`ArenaCaptureFlowModel.prepareVenueCaptureRoute()`（`ReferenceArenaView.swift`）和 `AppShell.openArenaBookingCapture()`（`AppShell.swift:338-347`）均严格构造 `devicePreference: .venueCamera`，失败时返回 `nil` 并提示错误/切回 Arena，不会静默降级为 `.phone`。手机录像仅通过用户主动点击「使用 iPhone 录像」（`preparePhoneFallbackRoute()`）触发。
  - **发现隔离漏洞**：`ArenaCaptureFlowModel` 在 Release 下仍构造 `ArenaCapturePreviewRepository` + `VenueCaptureNetworkSimulator`；且 `checkIn()`、`prepareVenueCaptureRoute()`、`validateForRecord()`（非 `.phone`）未拦截 `!venueCaptureEnabled`。一旦远端误开 `venue_capture` flag，正式版会在无真实后端情况下伪造预约、签到与访问凭证。
- **未挂载遗留文件**：`CommunityView.swift`（旧 Arena）当前未被 `AppShell` 或任何视图挂载，但仍含硬编码模拟数据与假「已加入」弹窗。按总指令 §5.5 要求，改名拆出为独立 PR；本次仅记录审计、不扩散修改。

## 2. 审计表（修复前 vs 修复后）

| 模块 / 位置 | 数据来源 | 修复前正式版可见性 | 风险 | 修复后正式版行为 |
| --- | --- | --- | --- | --- |
| `ReferenceArenaView` 列表与地图 | `ArenaFixtures.cityContent`（6 模拟场馆、¥64–¥92 价格、假营业/评分/距离、5 模拟球局、3 模拟赛事与报名数） | **可见**（默认 `ArenaPreviewRepository()` 无开关） | 高：用户误当真实场馆与价格跑空 | **已隔离**：仅 `DEBUG` 且显式 `KWILS_PREVIEW=1` 或 `KWILS_ARENA_DEMO=1` 可见；正式版显示纯中文「即将开放」诚实空状态 |
| `ArenaVenue.resolvedCourts` | 硬编码兜底（1 号场 available / 2 号场 occupied 或 maintenance） | **随模拟场馆可见** | 高：假空场误导用户 | 正式版场馆列表为空，不进入详情页；`ArenaVenueDetailView` 不可达 |
| `ArenaPreviewRepository.joinMatch` / `leaveMatch` | 内存数组修改 + `joinDelayNanoseconds` 模拟延迟 | **可点击并提示「服务已确认加入」** | 高：假约球成功 | 正式版使用 `ArenaUnavailableRepository`，写操作抛出 `ArenaJoinError.serviceUnavailable` 并提示「约球服务即将开放」 |
| `ArenaCaptureFlowModel.createPreviewBooking` | `ArenaCapturePreviewRepository` + `VenueCaptureNetworkSimulator` | 受 `venueCaptureEnabled` 默认 `false` 阻断；但无真实后端校验 | 中：若远端误开 flag 会伪造预约 | 增加 `ArenaDemoPolicy.hasRealBackend == false` 门禁，正式版即使 flag 打开也保持关闭 |
| `ArenaCaptureFlowModel.checkIn` | `ArenaCapturePreviewRepository.issueCheckInPayload` + `checkIn` | **未校验 `venueCaptureEnabled`** | 高：有预留时可伪造签到成功 | 增加 `guard venueCaptureEnabled` 阻断，返回 `.reservationNotReady` 并诚实提示未开放 |
| `ArenaCaptureFlowModel.prepareVenueCaptureRoute` | `ArenaCapturePreviewRepository.issueAccessGrant` | **未校验 `venueCaptureEnabled`**；但无静默降级到手机录像 | 中：若绕过建单可签发模拟凭证 | 增加 `guard venueCaptureEnabled` 阻断，保持不静默降级为 `.phone` |
| `ArenaCaptureFlowModel.validateForRecord` | `ArenaCapturePreviewRepository.validateAccessGrant` | 未拦截 `!venueCaptureEnabled` 的 `.venueCamera` 校验 | 中：可能误验通过模拟场馆机位 | 非 `.phone` 且 `!venueCaptureEnabled` 时抛出 `.reservationNotReady`；`.phone` 不受阻（Capture First） |
| `ReferenceArenaView.applyRequestedRouteIfNeeded` | `kwils://venue/...`、`kwils://match/...` 深链 | 提示「未找到这个场馆，可能已下线」 | 低：文案不够诚实 | 正式版提示「场馆与约球服务即将开放，暂无法查看该内容。」 |
| `CommunityView.swift`（旧 Arena，**未挂载**） | `ArenaItem.mock`、`ArenaService.feed`、硬编码青岛文案与假加入弹窗 | **不可见（未挂载）** | 低（潜伏）：若误挂载会暴露模拟数据 | 本 PR 不改动未挂载遗留文件；待按 §5.5 单独 PR 改名/清理 |
| `AppShell.swift:403`（R5 硬编码 `"Arena 场馆"`） | `todayUpcomingBooking`（共享文件，未改动） | 仅当 `currentBooking != nil` 时可见；正式版因禁建单不会触发 | 低（待后续契约补齐） | 跨模块限制，待真实预约模型补齐场馆名与场地号 |

## 3. 开关与测试覆盖

- `ArenaDemoPolicy`（`ReferenceArenaView.swift`）：
  - `isDemoDataEnabled(isDebugBuild:environment:)`：非 DEBUG 永远返回 `false`；DEBUG 仅在 `KWILS_ARENA_DEMO=1` 或 `KWILS_PREVIEW=1` 时返回 `true`。
  - `hasRealBackend = false`：真实后端接入前固定为 `false`。
  - `isCaptureFlowAllowed(venueCaptureFlagEnabled:hasRealBackend:isDemoDataEnabled:)`：无真实后端时仅允许在显式演示开关下运行，正式版即使打开远端 `venue_capture` flag 也不启用模拟流程。
- 单元测试（`Phase3ContractTests.swift`）：
  - `testArenaDemoPolicyRequiresDebugAndExplicitSwitch`
  - `testArenaDemoPolicyBlocksCaptureWithoutRealBackendUnlessDemo`
  - `testArenaViewModelDefaultsToHonestEmptyStateWhenDemoDisabled`
  - `testArenaViewModelExplicitDemoModeLoadsPreviewData`
  - `testArenaUnavailableRepositoryRejectsMutationsHonestly`
  - `testArenaCaptureFlowBlocksBookingCheckInAndRouteWhenDisabled`
- 既有 UI 测试兼容：`KwilsReplayUITests` 中 5 个 Arena 用例均携带 `KWILS_PREVIEW=1`，继续走 DEBUG 演示模式。
- 诚实状态与风格检查：新增 `comingSoonContent` 使用纯中文文案与语义色/动态文本样式，无 `.white`、`Color(hex:)`、`.system(size:)`、`print()` 或强制解包；按钮高度 ≥ 48pt。

## 4. 尚未实现 / 后续 PR

1. `ReferenceArenaView.swift`（约 4000 行）模块化拆分（按总指令 §5.5，后续独立 PR）。
2. `CommunityView.swift` 重命名为 Arena 相关名称并隔离其遗留 mock（按总指令 §5.5，后续独立 PR）。
3. 真实 Arena 后端 API 接入（场馆、空场、约球、赛事、预约与签到事务、访问凭证），验收通过后再将 `ArenaDemoPolicy.hasRealBackend` 切换为真实配置并移除默认模拟仓储依赖。
4. `ArenaBooking` 补充真实场馆名与场地号后，联动修复 Today R5（`AppShell.swift:403`）。

## 5. 约球水平推荐（总指令 §5.5 第 2 项）

- Arena 的「筛选 → 约球水平」在显式开启的 DEBUG 演示中提供 1–7 级自评。用户可以按自评筛选，也可以主动采用推荐水平。球局命中条件是所选级别落在结构化水平区间内，保留原有距离、可加入状态和费用筛选。
- 推荐使用合并的 `ArenaLevelRecommendationEngine`。不足五场或不足五个有效水平样本时显示未知。界面分别呈现加载、样本不足、出错、离线状态，读取失败时仍可按自评筛选。
- 未接通真实比赛记录与 Arena 服务。常规运行展示「即将开放」。演示默认没有比赛记录，只有在显式开启 Arena DEBUG 演示后，`KWILS_ARENA_LEVEL_DEMO` 才能为推荐界面提供 `ready`、`missing`、`offline` 或 `error` 样本。
- 验收入口为 `ArenaLevelRecommendationTests`、`testArenaMatchRepositoryPushesFiltersIntoQuery`、`KwilsReplayUITests` 的两个推荐用例，以及 `ArenaLevelMatchingSection` 的深色 AX3 Preview。App 入口当前固定浅色，组件深色验收走 Preview。当前提交环境无 Xcode 和 iOS 模拟器，截图、VoiceOver 及 Staging 端到端验收待执行。
