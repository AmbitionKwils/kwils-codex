# Kwils 项目协作规则

本文件是 Kwils 仓库内所有 Codex 对话的统一项目规则。进入实现前先读本文件，再读相关代码。默认先审计、再计划、再做最小必要改动。

## 1. 仓库真实结构

- 真实仓库根目录：`/Users/kwils/Documents/New project`
- 这是多端 monorepo，不是单一 iOS App。当前主要产品面包括：
- `ios/KwilsApp`：主 App，SwiftUI
- `server`：Node.js + TypeScript + Express API
- `apps/admin`：Next.js Admin
- `edge-gateway`：边缘采集网关
- `app` + `components`：官网/展示站
- `miniprogram`：微信小程序
- `ai` / `cloud` / `packages`：AI、云函数、共享包

当前产品优先级：

- `Capture First`
- `AI Second`
- `Cloud Third`

当前阶段优先 iOS 软件与录像能力。直播晚于录像。工业相机/大疆是后续正式采集设备，但手机镜头必须始终可直接录像。

## 2. 产品真相与安全边界

- 不得把 mock、占位、beta、未来能力写成“已完成”或“已连接”。
- AI 失败不能导致录像失败。
- 网络断开不能导致本地录像失败。
- 云服务失败不能阻止用户完成本地录像。
- 社区生产内容必须联网获取，不能用离线种子伪装实时内容。
- 禁止恢复或重新引入：`Mavis`、旧 AI 助手、旧 3D 多智能体、`Kinetic Cat Command Center`。
- 不要未经明确批准部署后端、开付费服务、接真实支付、修改生产凭据。
- 绝不打印、提交、复述真实密码、API Key、SSH 凭据、签名信息；需要示例时只用占位值。

## 3. 受保护区域

以下区域默认禁止修改，除非用户明确点名授权：

- 开场动画及相关保护脚本
- Beta Gate / 私有预览门禁
- App 入口与全局导航共享规则之外的任意大改
- 公开数据模型的大范围重构

网站相关保护继续生效：

- 改官网前先意识到 `npm run verify:opening` 与 `npm run verify:gate` 是硬性守卫。
- 没有明确指令，不得削弱或移除开场动画保护和 Beta Gate。

## 4. 固定产品架构

Kwils 固定只有 5 个一级区域：

### Today

- 设备是否就绪
- 一键开始录制
- 最近一次录像
- 今日状态
- 少量高频快捷动作

### Community

- 关注
- 推荐
- 附近
- 最新
- 瀑布流
- 内容详情
- 发布
- 点赞 / 收藏 / 评论 / 分享

### Record

- 全屏实时相机
- 手机录像
- 专业设备
- 多机位
- AI 识别
- AI Overlay
- 录制状态
- 专业拍摄参数

### Arena

- 场馆
- 球局
- 约球
- 赛事
- 地图
- 本地运动连接

### Profile

- 用户身份
- 作品
- 收藏
- Pro
- 云空间
- 设备资产
- 订单
- 设置

补充规则：

- `Replay`、`AI Jobs`、`Sync`、`Field QA` 是内部流程，不是一级区域。
- 禁止跨页面重复核心功能。
- 如果某功能已经属于某个一级区域，其他页面只能复用、跳转或展示摘要，不得再造一套完整主流程。

## 5. 当前代码现状与临时映射

仓库尚未完成理想目录拆分。当前 iOS 代码同时存在“正式实现 + Reference 实现 + 历史混合文件”。在拆分完成前，按下面映射执行所有权。

### Today 当前映射

- 主文件：`ios/KwilsApp/Kwils/Features/ReferenceHomeView.swift`
- 历史 Today：`ios/KwilsApp/Kwils/Features/HomeView.swift`
- 可修改共享：`ios/KwilsApp/Kwils/Features/AppShell.swift`
- 可修改共享：`ios/KwilsApp/Kwils/Core/Brand.swift`
- 可修改共享：`ios/KwilsApp/Kwils/Features/ReferenceDesignComponents.swift`
- 可修改共享：`ios/KwilsApp/Kwils/Features/SharedComponents.swift`

### Record 当前映射

- `ios/KwilsApp/Kwils/Features/ReferenceCaptureView.swift`
- `ios/KwilsApp/Kwils/Features/ProfessionalCaptureView.swift`
- `ios/KwilsApp/Kwils/Features/RecordView.swift`
- `ios/KwilsApp/Kwils/Features/CaptureService.swift`
- `ios/KwilsApp/Kwils/Features/CaptureSources.swift`
- `ios/KwilsApp/Kwils/Features/EdgeGatewayService.swift`
- `ios/KwilsApp/Kwils/Media/CaptureStudioView.swift`

### Community 当前映射

- `ios/KwilsApp/Kwils/Features/ReferenceCommunityView.swift`
- 社区相关联网契约：`ios/KwilsApp/Kwils/Core/AppStore.swift`
- 社区相关模型：`ios/KwilsApp/Kwils/Core/Models.swift`
- 社区相关网络模型：`ios/KwilsApp/Kwils/Core/NetworkModels.swift`

### Arena 当前映射

- `ios/KwilsApp/Kwils/Features/ReferenceArenaView.swift`
- `ios/KwilsApp/Kwils/Features/CommunityView.swift`

注意：

- `CommunityView.swift` 当前实际承载的是旧 Arena 逻辑，未完成正名。

### Profile 当前映射

- `ios/KwilsApp/Kwils/Features/ReferenceProfileView.swift`
- `ios/KwilsApp/Kwils/Features/ProfileView.swift`
- `ios/KwilsApp/Kwils/Features/AuthenticationView.swift`

注意：

- `ProfileView.swift` 是混合文件，内部同时包含 `LibraryView`、`ProfileView`、`MotionTrendView`、`CloudSpaceSheet`。
- 未经明确批准，不要顺手改动同文件里不属于本模块的区域。

## 6. 代码所有权

### Today 对话可以修改

- `Features/Today`
- `AppShell`
- `Navigation`
- `DesignSystem`
- `SharedUI`

按当前仓库映射，等价于：

- `ReferenceHomeView.swift`
- `HomeView.swift`
- `AppShell.swift`
- `Brand.swift`
- `ReferenceDesignComponents.swift`
- `SharedComponents.swift`

### Record 对话可以修改

- `Features/Record`
- `Core/Capture`
- `Core/Device`
- `Core/AI`

### Community 对话可以修改

- `Features/Community`
- `Core/Media`
- `Community domain/repository`

### Arena 对话可以修改

- `Features/Arena`
- `Core/Location`
- `Arena domain/repository`

### Profile 对话可以修改

- `Features/Profile`
- `Core/Account`
- `Membership`

### 默认禁止随意修改的共享区域

- `ios/KwilsApp/Kwils/KwilsApp.swift`
- `AppShell` 之外的 App entry 逻辑
- TabBar
- DesignSystem
- 公共导航
- 公共数据模型

如果确实需要修改共享代码：

1. 先在任务报告中说明原因
2. 明确影响哪些模块
3. 只做最小必要改动
4. 不得借机做共享层大重构

## 7. 工程分层原则

UI 层不得直接承载大量业务逻辑。默认分层：

- `View`
- `ViewModel`
- `Service`
- `Repository`
- `Data Source`

录像主链路目标结构：

- `RecordView`
- `RecordViewModel`
- `CaptureCoordinator`
- `CaptureEngine / DeviceManager / AIEngine`

现状尚未完全达到该结构时：

- 可以渐进迁移
- 不允许一次任务中借机重写整条链路
- 新逻辑优先放在更清晰的服务层，而不是继续堆进巨型 View

## 8. 开发规则

每次修改前必须执行：

1. 先扫描相关代码
2. 给出实施计划
3. 再修改
4. 编译
5. 测试
6. 报告修改文件
7. 报告尚未实现内容

禁止为了通过编译而做以下操作：

- 删除真实功能
- 写大量假数据覆盖真实逻辑
- 注释掉错误代码
- 随意改变公开接口

附加要求：

- 只改本任务直接相关代码
- 不做未经要求的重构
- 不删除现有功能
- 不清理无关死代码，除非本次改动直接导致其失效
- 发现跨模块问题先记录，不要擅自扩散修改

## 9. 验证要求

功能改动后尽量做针对性验证：

- Swift 编译
- 相关单测 / UI 自动化
- 必要时截图视觉验收
- 用户要求时进行真机构建、安装、启动、实测

录像相关结论必须诚实：

- 模拟器黑屏属于相机硬件限制
- 真实摄像头效果必须以真机验证为准

## 10. 对架构负责人的额外要求

当任务是“架构梳理 / 模块治理 / 统一规则”时：

- 先报告真实现状，不按理想结构自我脑补
- 区分“已存在实现”“Reference 实现”“历史遗留实现”
- 优先解决命名漂移、职责重叠、共享边界模糊
- 不在同一轮里顺手做大规模 UI 重写

如果仓库现状与本规则冲突：

- 先按“真实现状 + 本规则目标”双轨描述
- 先修正边界和命名，再考虑结构性重构

## 11. Phase 4 长期约束

涉及设备、多机位、媒体处理、云处理或发布门禁时，必须先读取 `Architecture/Phase4Architecture.md`。

- `RecordingSession`、`RecordingAsset`（`MediaAsset` 别名）和 `MediaRendition` 是唯一会话与视频资产合同；禁止新增同义视频模型。
- 所有派生视频必须使用 `MediaVariant` 和 `MediaRendition`；Community 只消费 `communityPlayback` rendition。
- 媒体处理使用 `MediaProcessingJob`，重试必须保留 idempotency key 和输出资产身份，并由持久层保证唯一性。
- 跨摄像机事件、帧、AI observation、highlight 和导播决策统一使用 `SessionTime`；禁止直接混算 `Date`、`CMTime` 和远端毫秒。
- 设备行为根据结构化协议版本与 `DeviceCapabilities` 协商，禁止根据 firmware 字符串分支；设备只能声明真实实现的 capability。
- Auto Director 与 AI 不得控制 Capture UI，失败不得影响原始录像；AI 导致录像 dropped frame 一律按 P0 处理。
- Development、Staging、Production 的 API、数据库、存储和 Feature Flags 必须隔离；密钥只通过安全运行环境或 CI 注入。
- 生产日志使用固定类别和安全字段，禁止记录 token、password、authorization、cookie、配对码或私有媒体 URL；新增业务不得散落 `print()`。
- Operational telemetry 必须使用版本化 `TelemetryEvent`，禁止把每个 UI 点击无差别上报。
- Phase 4 高风险能力在 Release 中默认关闭；代码存在不等于已上线。
- 声称 TestFlight Beta Ready 前，必须提供文档规定的真机、性能、环境隔离、端到端处理和签名归档证据。
