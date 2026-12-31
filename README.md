# Kwils

**让每个羽毛球爱好者都有自己的转播组和教练。**

架好手机，Kwils 负责录整场、切回合、记分、挑高光、做复盘——你只管打球。

[![iOS CI](https://github.com/AmbitionKwils/kwils-codex/actions/workflows/ios-ci.yml/badge.svg)](https://github.com/AmbitionKwils/kwils-codex/actions/workflows/ios-ci.yml)
![Platform](https://img.shields.io/badge/platform-iOS%2017%2B-black)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI-orange)
![Backend](https://img.shields.io/badge/backend-Node%20%2B%20TypeScript-339933)
![Status](https://img.shields.io/badge/status-攻坚开发中-blue)

> 状态更新于 2026-12-31。项目处于一个月集中攻坚期（2026-12-28 至 2027-01-28），尚未上架；本文如实标注已完成、测试版与未接通的部分，不把演示数据写成完成。

## 这是什么

Kwils 是一款围绕羽毛球场景的 iOS App，核心闭环是：

**架机位标定 → 录整场（单打/双打）→ 自动切回合 → 记分 → 自动高光 → 技术分析 → 成片 → 发社区 → 按水平约球**

App 固定五区：

| 区域 | 做什么 |
| --- | --- |
| 今日 Today | 预约与就绪状态、显著开录入口、刚刚这场、本周对比 |
| 社区 Community | 只属于羽毛球的社区：比赛、训练、高光、教学、装备 |
| 录像 Record | 架机位引导、整场录制、边录边记分；回放分析在录像下 |
| Arena | 找场地、按水平约球、球局赛事 |
| 我的 Profile | 球员档案、生涯数据、作品与录制偏好 |

设计原则：Capture First、AI Second、Cloud Third。手机镜头必须始终能直接录像；AI、网络或云端出问题，本地录像一帧不能受影响。

## 实时亮点（最近合并）

截至 2026-12-31，已合并 39 个 PR（[#1](https://github.com/AmbitionKwils/kwils-codex/pull/1)–[#27](https://github.com/AmbitionKwils/kwils-codex/pull/27)、[#30](https://github.com/AmbitionKwils/kwils-codex/pull/30)–[#39](https://github.com/AmbitionKwils/kwils-codex/pull/39)、[#41](https://github.com/AmbitionKwils/kwils-codex/pull/41)、[#42](https://github.com/AmbitionKwils/kwils-codex/pull/42)），最新亮点：

- **社区高光帖预填**：真实记分、局分、回合时长与标签建议自动预填，≤4 步发布（[#19](https://github.com/AmbitionKwils/kwils-codex/pull/19)）
- **回放回合筛选**：全部 / 我得分 / 对手得分 / 长回合，纯逻辑可测（[#18](https://github.com/AmbitionKwils/kwils-codex/pull/18)）
- **我的生涯数据真实聚合**：真实会话与记分事件聚合、7/30/90 天趋势，仅完赛计胜率（[#16](https://github.com/AmbitionKwils/kwils-codex/pull/16)）
- **架机位手动对齐引导**：开录前检查清单、镜头锁定参数回读（[#15](https://github.com/AmbitionKwils/kwils-codex/pull/15)）
- **Arena 诚实空状态**：正式版未接通就明说「即将开放」，模拟数据隔离到 DEBUG 开关（[#14](https://github.com/AmbitionKwils/kwils-codex/pull/14)）
- **录像可靠性**：存储/温度保护、中断与崩溃恢复（[#13](https://github.com/AmbitionKwils/kwils-codex/pull/13)）；横屏方向锁（[#4](https://github.com/AmbitionKwils/kwils-codex/pull/4)）；拒绝麦克风也能无声录像并标注、默认 1080p60（[#6](https://github.com/AmbitionKwils/kwils-codex/pull/6)）
- **BWF 记分闭环**：21 分每球得分规则引擎 + 录像页记分 UI + 会话事件落盘（[#7](https://github.com/AmbitionKwils/kwils-codex/pull/7)、[#9](https://github.com/AmbitionKwils/kwils-codex/pull/9)）
- **回放记分时间轴**：关键分标记、点击跳播（[#11](https://github.com/AmbitionKwils/kwils-codex/pull/11)）
- **今日页**：「刚刚这场」Hero 置顶、文案中文化、语义 token 迁移（[#3](https://github.com/AmbitionKwils/kwils-codex/pull/3)、[#10](https://github.com/AmbitionKwils/kwils-codex/pull/10)）
- **CI 真门禁**：GitHub Actions macOS + Xcode 26 编译并跑 300+ 条单测，合并前必须真绿（[#5](https://github.com/AmbitionKwils/kwils-codex/pull/5)、[#12](https://github.com/AmbitionKwils/kwils-codex/pull/12)）
- **录像可靠性继续补强**：新增分段完整性检查、异常录像恢复规划与堆叠机位模式；恢复规划仍未接真实文件操作，且均未做真机验收（[#31](https://github.com/AmbitionKwils/kwils-codex/pull/31)、[#38](https://github.com/AmbitionKwils/kwils-codex/pull/38)、[#39](https://github.com/AmbitionKwils/kwils-codex/pull/39)）
- **社区组件拆分**：Feed、帖子详情、发布与搜索视图已拆分，保持既有行为，未替代真实后端验收（[#24](https://github.com/AmbitionKwils/kwils-codex/pull/24)、[#26](https://github.com/AmbitionKwils/kwils-codex/pull/26)、[#41](https://github.com/AmbitionKwils/kwils-codex/pull/41)）
- **M4/M6 基础准备**：高光导出规划、隐私清单审计和只读上架预检已合并；这些不等于真实导出、TestFlight 或 App Store 提交完成（[#27](https://github.com/AmbitionKwils/kwils-codex/pull/27)、[#36](https://github.com/AmbitionKwils/kwils-codex/pull/36)、[#37](https://github.com/AmbitionKwils/kwils-codex/pull/37)）
- **AI 仍是测试版**：高光排序与羽毛球轨迹后处理基线已加入，但只用合成数据测试，未测真实比赛准确率（[#35](https://github.com/AmbitionKwils/kwils-codex/pull/35)、[#42](https://github.com/AmbitionKwils/kwils-codex/pull/42)）

## 里程碑进度

| 里程碑 | 内容 | 状态 |
| --- | --- | --- |
| M0 | 环境与 CI 门禁 | ✅ 工程门禁已合并（macOS/Xcode 26、300+ 单测工作流）；CI 结果仍以 Actions 实际运行记录为准 |
| M1 | 录得稳 | 🟡 主体与可靠性规划已合并，待真机验收（D1–D8 未验；分段恢复仍是规划） |
| M2 | 记得住（BWF 记分） | ✅ 引擎、录像页 UI、事件落盘与 Live Activity 纯逻辑投影已合并；未做真机运行验收 |
| M3 | 羽毛球 AI | 🧪 测试版：评测管线、回合切分、高光排序、轨迹后处理均以合成数据/纯逻辑为主，未有真实准确率指标（[#2](https://github.com/AmbitionKwils/kwils-codex/pull/2)、[#8](https://github.com/AmbitionKwils/kwils-codex/pull/8)、[#35](https://github.com/AmbitionKwils/kwils-codex/pull/35)、[#42](https://github.com/AmbitionKwils/kwils-codex/pull/42)） |
| M4 | 看得懂（回放分析） | 🟡 记分时间轴、回合筛选与高光导出规划已合并；真实媒体导出、球路落点和击球统计仍未完成（[#11](https://github.com/AmbitionKwils/kwils-codex/pull/11)、[#18](https://github.com/AmbitionKwils/kwils-codex/pull/18)、[#36](https://github.com/AmbitionKwils/kwils-codex/pull/36)） |
| M5 | 发得出、约得到 | 🟡 进行中：社区高光预填、组件拆分、Arena 诚实空状态、生涯数据与「我的」诚实空状态已合并；真实约球/赛事/订单等服务仍未接通（[#14](https://github.com/AmbitionKwils/kwils-codex/pull/14)、[#16](https://github.com/AmbitionKwils/kwils-codex/pull/16)、[#17](https://github.com/AmbitionKwils/kwils-codex/pull/17)、[#19](https://github.com/AmbitionKwils/kwils-codex/pull/19)、[#24](https://github.com/AmbitionKwils/kwils-codex/pull/24)、[#26](https://github.com/AmbitionKwils/kwils-codex/pull/26)、[#41](https://github.com/AmbitionKwils/kwils-codex/pull/41)） |
| M6 | 上架 | 🟡 上架准备已开始：隐私清单审计与只读 release preflight 已合并；尚未完成签名归档、TestFlight、App Review 或提交（[#27](https://github.com/AmbitionKwils/kwils-codex/pull/27)、[#37](https://github.com/AmbitionKwils/kwils-codex/pull/37)） |

## 功能现状（如实标注）

- **录像**：横屏方向锁、无声录像标注、默认 1080p60（不支持自动回退 30）、存储/温度保护、中断恢复保护/规划、架机位手动对齐引导均已合并；真实文件恢复执行仍未完成。真机 60 分钟长录、发热与相机行为尚未验收（D1–D8），现以 CI 编译+单测替代并如实标注。
- **记分**：BWF 规则引擎（21 分、每球得分、决胜分与换边等规则经网格与随机比赛测试覆盖），录像页可边录边记，比分事件落盘供回放与统计使用。
- **回放**：记分事件时间轴、关键分标记、点击跳播、回合列表筛选已可用；高光导出目前只有可测规划，尚未接真实媒体导出；球路落点、击球统计等分析未完成。
- **AI**：指标评测管线、回合标注校验器、纯 Python 回合切分、高光排序与轨迹后处理基线已就绪，但目前全部属于**测试版/合成数据验证**；真实球场指标（标定覆盖率、球员检测、羽球召回、回合 F1、高光精度）未达标前不宣称准确。轨迹后处理不代表真实落点或球速，杀球速度只能叫估算。许可证上避开 AGPL 方案，走 MIT/Apache 或 Apple Vision/Create ML 路线。
- **社区**：高光帖可由真实比赛数据预填发布；后端含资料、上传、云视频、社区 feed、关注、帖子、点赞、评论等接口（本地 MVP）。
- **Arena**：正式版真实数据未接通，当前为诚实空状态（显示即将开放），模拟数据仅在 DEBUG 开关下出现，不冒充真实场馆与约球。
- **我的**：生涯数据已接真实聚合；杀球/移动等无真实来源的指标标「测试版·暂无」；6 个 BLOCKED 入口已改为诚实空状态或真实本地能力（[#17](https://github.com/AmbitionKwils/kwils-codex/pull/17)），仍需真机与后端接入后验收。

**验证边界**：当前合并内容没有完成真实 iPhone 场地验收；录像长录、发热、相机行为、权限弹窗、动效/触感、社区真实媒体链路、Arena 真实数据和 TestFlight 流程均不能以模拟器、CI 或纯逻辑测试代替。AI 结果继续按测试版标注，不能写成生产准确率或已连接能力。

## 仓库结构

```text
.
├── main/               # 主工程（继续开发在这里）
│   ├── ios/KwilsApp/   # iOS App（SwiftUI，Kwils.xcodeproj，scheme Kwils）
│   ├── server/         # Node + Express + TypeScript 后端（SQLite，本地 MVP）
│   ├── app/ components/ lib/   # 官网/Admin（Next.js + React + TypeScript）
│   ├── miniprogram/    # 微信小程序
│   ├── edge-gateway/   # 边缘网关
│   ├── ai/             # AI 评测、标注与推理相关
│   └── Architecture/   # 架构与 Phase 4/5 交互文档
├── kwils-community/    # 社区快照：只供对比，不在此开发、不整目录覆盖
├── KWILS_MASTER_DIRECTIVE.md  # 总指令：宗旨、闭环、里程碑与调度规则
└── AGENTS.md           # 仓库级开发约定（先读）
```

官网负责品牌展示，小程序与 iOS App 负责真实使用（录像、导入、AI 剪辑、云空间、录像库、会员、社区）。

## 快速开始

### iOS App

```bash
git clone https://github.com/AmbitionKwils/kwils-codex.git
open kwils-codex/main/ios/KwilsApp/Kwils.xcodeproj
```

在 Xcode 选择 `Kwils` scheme 和 iPhone 模拟器运行。最低支持 iOS 17。注意模拟器无真实摄像头，录像相关行为需真机验证。

### 后端（本地）

```bash
cd main/server
cp .env.example .env   # 本地开发值自行填写，不要提交真实密钥
npm install
npm run typecheck
npm test
npm run dev            # 健康检查：curl http://127.0.0.1:8787/health
```

### 官网（本地）

```bash
cd main
npm install
npm run dev            # http://localhost:3000
```

生产部署不在本文范围，需单独授权；真实配置与签名凭据从安全来源恢复，绝不写入仓库。

## 开发约定

- 动手前先读根目录 `AGENTS.md`、`main/AGENTS.md` 与 `KWILS_MASTER_DIRECTIVE.md`。
- 一任务一分支一 PR，禁止直推 `main`；合并前 CI 必须真绿（编译 + 单测），审查按 DoD 从严，不合格打回。
- 开场动画与 Beta Gate 受保护，未经明确要求不要改；固定五区，不恢复已下线的旧功能。
- 不把 mock、占位或未达标 AI 写成已完成；未接通就做诚实空状态并标注。
- 新 Swift 代码用文本样式与语义 token，不新写 `.system(size:)`、`.white`、`Color(hex:)`；可点区域 ≥44pt，兼顾深色模式、动态字体与 VoiceOver。
- `kwils-community/` 只对比：合入社区功能先审差异，保留主工程的录像与「我的」改动。

## 路线图

攻坚至 2027-01-28：先把 M1 真机验收与 M5 社区/Arena/我的补齐，M4 回放分析继续深入，M3 AI 用自采真实数据把指标做实，最后推进 M6 上架准备。每个功能都要回答一句：这对打羽毛球的人有什么用？

