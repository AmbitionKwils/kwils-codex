# Kwils 官网真实影像素材规范

Kwils 官网正式页面使用“球星赛事图 + Kwils 产品视觉”的双轨策略。真实照片必须服务标题；没有合适图片时，使用代码绘制的产品视觉，不把无关比赛照片硬塞进卡片。

前台页面不展示版权提醒、授权提醒或素材占位说明。授权路径、素材来源和审查结果只在本文档、[athlete-media-policy.md](/Users/kwils/Documents/New project/docs/athlete-media-policy.md)、[media-audit.md](/Users/kwils/Documents/New project/docs/media-audit.md) 和 [launch-media-checklist.md](/Users/kwils/Documents/New project/docs/launch-media-checklist.md) 中维护。

## 当前策略

- Hero、沉浸式发布叙事、品牌影像、训练、双打、AI 回合封面、赛事合作：优先使用已授权或可追溯许可的高分辨率羽毛球摄影、顶级球员和世界级比赛照片。
- 赛后复盘、场内小程序、智能录像、云空间、社区、装备、校园社团、球馆和硬件愿景：没有语义完全匹配的真人照片时，使用 Kwils 产品视觉。
- 同一张真人照片只能出现一次。
- 不写球星姓名，不写推荐、同款、都在用或官方合作，不暗示球员、赛事方、协会或品牌代言 Kwils。

## 合法来源

正式上线图片和视频必须来自以下来源之一：

- Kwils 自己拍摄并取得许可的羽毛球馆、球友、训练、比赛素材。
- 购买授权的商业图库或视频素材。
- 已取得球员本人、经纪方、赛事方、摄影师或官方媒体包明确授权的素材。
- 可商用授权的公开图片或视频，并保留授权证明。

禁止使用：

- 未授权赛事转播截图、赛事 logo 特写或品牌广告截图。
- 未授权球星社媒照片、粉丝搬运视频、带水印素材。
- 版权不清晰的图片。
- 其他运动项目的泛运动图。
- AI 生成图冒充真实比赛照片。

## 素材分级

所有真人素材必须在 [media-audit.md](/Users/kwils/Documents/New project/docs/media-audit.md) 中记录 `athleteCultureLevel`：

- `S`：顶级职业比赛或球员大片感，可用于 Hero 或核心大图。
- `A`：高水平球员训练或比赛感，可用于场景区。
- `B`：真实球馆球友，可用于社区或人群区。
- `C`：泛运动图，只可临时预览。
- `D`：不匹配，禁止使用。

评分维度为羽毛球相关度、近期感/现代感、文案匹配度、画质和构图、球员文化/职业感，每项 0-2 分，总分 10。正式真人照片至少 8 分，Hero 至少 9 分。

## 正式目录

```text
public/media/
  launch/
  star-culture/
```

组件统一从 [lib/media.ts](/Users/kwils/Documents/New project/lib/media.ts) 读取路径。产品视觉由 [ProductVisual.tsx](/Users/kwils/Documents/New project/components/ProductVisual.tsx) 绘制，不需要伪装成真实图片。

`public/media/launch/` 用于发布页级高分辨率图片，重点服务 Hero 和沉浸式叙事。`public/media/star-culture/` 保留赛事和职业球员语境图，避免用普通看台视角照片撑满首屏。

## Hero 首屏

当前代码：

```text
lib/media.ts -> media.heroPoster
```

要求：

- 优先使用已授权职业球员训练或比赛视频。
- 图片使用世界级球馆、清晰球场线、强对抗和高速动作。
- 横屏 16:9 或可安全裁切为 16:9，建议 1920x1080 或更高。
- Hero 只允许 `S` 或 `A` 级素材，评分至少 9 分。

## 标题与图片匹配

真人图只在以下情况使用：

- “高水平训练”：步法、起跳、后场突击、防守转换。
- “双打对抗”：双打轮转、网前封压、后场突击。
- “AI 高光”：适合作为视频封面的关键回合。
- “高水平球友”：人物近景、动作状态、职业感。
- “俱乐部赛事”或“赛事合作”：完整场地、比赛灯光和观众氛围。

以下标题如果没有合适照片，优先使用产品视觉：

- 赛后复盘。
- 小程序场内使用。
- 智能录像和自动构图。
- 云端录像库。
- 社区发布、技术讨论和装备交流。
- 大学生社团、球馆服务、硬件愿景和品牌合作。

## 产品视觉

[ProductVisual.tsx](/Users/kwils/Documents/New project/components/ProductVisual.tsx) 提供以下场景：

- `recording`：录像状态、REC、自动构图框。
- `replay`：回放时间轴、高光片段。
- `cloud`：云端录像卡片。
- `community`：帖子和讨论。
- `campus`：年轻社团和训练夜。
- `gear`：球拍、手胶和球鞋交流。
- `hardware`：球场识别和设备愿景。
- `app`：小程序场内入口。
- `partner`：合作场景。

## 小程序界面

官网不再展示 `public/media/app/` 中的测试截图。手机界面使用 [PhoneMockup.tsx](/Users/kwils/Documents/New project/components/PhoneMockup.tsx) 内置的代码绘制 UI，确保品牌一致、状态真实，不把简陋测试页放到品牌首屏。

正式小程序视觉完成后，可以重新提供真实截图，但必须检查：

- 不包含手机号、微信号、订单、定位或未授权头像。
- AI 高光仍在内测时，不暗示全面开放。
- 截图内容与标题一致。

## 图库搜索关键词

中文优先：

- 羽毛球球员训练
- 羽毛球杀球
- 羽毛球双打比赛
- 羽毛球职业训练
- 羽毛球馆比赛
- 羽毛球运动员
- 羽毛球社团
- 羽毛球装备
- 羽毛球赛后复盘
- 球员看手机回放

英文优先：

- professional badminton player training
- badminton player smash
- badminton doubles match indoor
- badminton athlete training
- badminton tournament indoor court
- badminton player slow motion
- badminton racket close up
- badminton shoes court
- badminton club young players
- athlete watching match replay
- sports video highlights editing
- badminton community

避免泛关键词：`athlete`、`sport`、`fitness`、`gym`、`tennis`、`running`、`basketball`。

## 上线要求

- 每张真人照片保留授权证明和来源记录。
- 所有人物、球馆、赛事和品牌露出完成授权检查。
- 前台没有版权、占位、替换提醒。
- 没有重复真人照片。
- 没有任何代言暗示。
