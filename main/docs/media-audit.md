# Kwils 官网媒体审查表

本文件用于审查官网正式页面的人物、赛事和产品视觉。前台页面不展示授权、版权或占位说明。

## 评分标准

每项 0-2 分，总分 10 分。

| 维度 | 0 分 | 1 分 | 2 分 |
| --- | --- | --- | --- |
| 羽毛球相关度 | 非羽毛球 | 泛球场 | 明确羽毛球训练、比赛、装备或球馆 |
| 近期感/现代感 | 陈旧或低质 | 可用但普通 | 现代赛事、专业灯光、年轻运动氛围 |
| 文案匹配度 | 与标题无关 | 部分匹配 | 明确支持区块标题 |
| 画质和构图 | 模糊、拥挤 | 可裁切使用 | 清晰、有动作、有空间 |
| 球员文化/职业感 | 泛运动图 | 普通真实感 | 高水平训练、比赛或职业赛事氛围 |

正式真人照片至少 8 分；Hero 至少 9 分。

## athleteCultureLevel

- `S`：顶级职业比赛或球员大片感，可用于 Hero 或核心大图。
- `A`：高水平球员训练或比赛感，可用于场景区。
- `B`：真实球馆球友，可用于社区或人群区。
- `C`：泛运动图，只可临时预览。
- `D`：不匹配，禁止使用。
- `ProductVisual`：Kwils 代码绘制产品视觉，不伪装成真人照片。

## 当前素材策略

真人照片集中在真正需要球星文化和世界级赛事氛围的位置；所有用户可见素材位均优先使用语义匹配的真实照片。[ProductVisual.tsx](/Users/kwils/Documents/New project/components/ProductVisual.tsx) 只作为图片加载失败时的回退，不作为正常页面内容。所有线上真人照片从外部源重新下载到站内 `public/media/`，同源发布，不依赖远程图片加载。

当前真人素材方向：

- Pexels 和 Unsplash 的可追溯许可高分辨率羽毛球摄影，用于发布页首屏与沉浸式叙事。
- 2026 YONEX All England Open Badminton Championships。
- 石宇奇、冯彦哲、黄东萍等中国球员的世界级比赛画面。
- 陈雨菲、王祉怡、贾一凡等中国球员的职业动作和比赛细节画面。

页面不写球员姓名，不暗示球员、赛事方、协会或品牌代言 Kwils。

## 当前页面审查

| 页面位置 | media key | 视觉角色 | athleteCultureLevel | 评分 | 是否重复 | 代言风险 |
| --- | --- | --- | --- | --- | --- | --- |
| Hero 首屏 | `heroPoster` | 暗场球员、球场线和比赛动作 | S | 9/10 | 否 | 无 |
| 发布叙事：记录 | `launchTraining` | 球馆扣杀与训练状态 | A | 9/10 | 否 | 无 |
| 发布叙事：速度 | `launchMotion` | 夜场回合动态模糊 | A | 9/10 | 否 | 无 |
| 发布叙事：识别 | `launchPrecision` | 黑底击球与羽毛球瞬间 | A | 9/10 | 否 | 无 |
| Hero 高光卡 | `heroClip` | 网前移动和低位救球 | A | 9/10 | 否 | 无 |
| 品牌影像区 | `brandFilmPoster` | 混双对抗和场馆氛围 | S | 9/10 | 否 | 无 |
| 真实场景：训练 | `sceneTraining` | 单打球员步法和训练动作 | A | 9/10 | 否 | 无 |
| 真实场景：双打 | `sceneMatch` | 混双对抗和轮转 | A | 9/10 | 否 | 无 |
| 真实场景：复盘 | `sceneHighlight` | 球场边交流与赛后讨论 | B | 8/10 | 否 | 无 |
| 小程序场内使用 | `appInCourt` | 球馆内等待上场的年轻球员 | B | 8/10 | 否 | 无 |
| Before 原始视频 | `beforeMatchRaw` | 世界级比赛长视频 | A | 8/10 | 否 | 无 |
| After 高光短片 | `afterHighlightFrame` | 球员动作近景 | A | 9/10 | 否 | 无 |
| 功能：智能录像 | `featureSmartRecording` | 球馆动作捕捉场景 | A | 8/10 | 否 | 无 |
| 功能：AI 高光 | `featureAIHighlight` | 单打防守转换 | A | 8/10 | 否 | 无 |
| 功能：云端录像库 | `featureCloudLibrary` | 整齐归档的训练羽毛球 | B | 8/10 | 否 | 无 |
| 功能：社区 | `featureCommunity` | 球友击掌互动 | B | 8/10 | 否 | 无 |
| AI 时间轴 | `aiTimelineFrame` | 关键回合检测 | A | 8/10 | 否 | 无 |
| 硬件愿景 | `hardwareVision` | 网前球员与球场追踪视角 | B | 8/10 | 否 | 无 |
| 社区：高光 | `communityHighlight` | 进攻动作高光 | A | 9/10 | 否 | 无 |
| 社区：训练 | `communityTraining` | 室内球馆训练动作 | A | 8/10 | 否 | 无 |
| 社区：约球 | `communityMatchup` | 发接发动作细节 | A | 8/10 | 否 | 无 |
| 社区：装备 | `communityGear` | 球拍和球馆训练细节 | A | 8/10 | 否 | 无 |
| 人群：高水平球友 | `audiencePlayer` | 球员实战近景 | A | 8/10 | 否 | 无 |
| 人群：大学生社团 | `audienceCampus` | 年轻球员社团训练 | B | 8/10 | 否 | 无 |
| 人群：专业球馆 | `audienceGym` | 室内球馆训练状态 | B | 8/10 | 否 | 无 |
| 人群：俱乐部赛事 | `audienceTournament` | 混双赛事场地 | A | 8/10 | 否 | 无 |
| 合作：球馆 | `partnershipGym` | 室内球馆训练动作 | B | 8/10 | 否 | 无 |
| 合作：赛事 | `partnershipTournament` | 世界级赛事场馆 | S | 9/10 | 否 | 无 |
| 合作：社团 | `partnershipCampus` | 球拍与年轻训练团队 | B | 8/10 | 否 | 无 |
| 合作：品牌 | `partnershipBrand` | 羽毛球与球拍细节 | B | 8/10 | 否 | 无 |

## 禁止上线项

- `C` 级泛运动图只可临时预览。
- `D` 级不匹配图禁止进入正式页面和 `public/media/`。
- 同一张照片不能在多个页面位置重复出现。
- 页面不得出现版权提醒、授权提醒、素材占位说明或替换提醒。
- 页面不得出现任何代言暗示。

## 本次检查结果

- 相同真人照片重复出现：否。
- 标题与真人照片明显不匹配：否。
- 没有合适真人图却硬放比赛图：否。
- 页面内容暗示球星代言：否。
- 前台版权或素材占位说明：否。
- Hero 首屏：`S` 级，9/10。

## 发布页素材来源记录

| 本地文件 | 来源页 | 许可说明 |
| --- | --- | --- |
| `public/media/launch/dark-court-athlete.jpg` | [Pexels 8796050](https://www.pexels.com/photo/badminton-player-on-a-court-8796050/) | Pexels 页面标注 Free to use |
| `public/media/launch/court-rally-player.jpg` | [Pexels 8713604](https://www.pexels.com/photo/8713604/) | Pexels 页面标注 Free to use |
| `public/media/launch/training-woman-wide.jpg` | [Pexels 8007093](https://www.pexels.com/photo/a-woman-playing-badminton-8007093/) | Pexels 页面标注 Free to use |
| `public/media/launch/club-racket-detail.jpg` | [Pexels 2202685](https://www.pexels.com/photo/people-playing-badminton-2202685/) | Pexels 页面标注 Free to use |
| `public/media/launch/night-rally-motion.jpg` | [Unsplash xAUuSl7oiY4](https://unsplash.com/photos/man-playing-badminton-on-a-court-at-night-xAUuSl7oiY4) | Unsplash 页面标注 Free to use under the Unsplash License |
| `public/media/launch/ready-shuttle-black.jpg` | [Unsplash Nby5shGfk0U](https://unsplash.com/photos/a-badminton-player-prepares-to-hit-the-shuttlecock-Nby5shGfk0U) | Unsplash 页面标注 Free to use under the Unsplash License |
| `public/media/launch/training-smash-dark.jpg` | [Unsplash i6T0b-l8uD4](https://unsplash.com/photos/a-woman-playing-badminton-indoors-i6T0b-l8uD4) | Unsplash 页面标注 Free to use under the Unsplash License |
| `public/media/web-search/replay-review.jpg` | [Pexels 8007488](https://www.pexels.com/photo/women-talking-at-a-badminton-court-8007488/) | Pexels 页面标注 Free to use |
| `public/media/web-search/court-app-entry.jpg` | [Pexels 31791127](https://www.pexels.com/photo/young-man-playing-badminton-indoors-31791127/) | Pexels 页面标注 Free to use |
| `public/media/web-search/smart-capture-action.jpg` | [Pexels 26238653](https://www.pexels.com/photo/a-woman-playing-badminton-26238653/) | Pexels 页面标注 Free to use |
| `public/media/web-search/cloud-library-training.jpg` | [Pexels 8007122](https://www.pexels.com/photo/shuttlecock-on-the-ground-8007122/) | Pexels 页面标注 Free to use |
| `public/media/web-search/community-high-five.jpg` | [Pexels 8007499](https://www.pexels.com/photo/high-five-between-badminton-players-8007499/) | Pexels 页面标注 Free to use |
| `public/media/web-search/court-vision-focus.jpg` | [Pexels 31791134](https://www.pexels.com/photo/young-man-playing-badminton-indoors-31791134/) | Pexels 页面标注 Free to use |
| `public/media/web-search/campus-club-team.jpg` | [Pexels 10544231](https://www.pexels.com/photo/a-boy-playing-badminton-10544231/) | Pexels 页面标注 Free to use |
| `public/media/web-search/gym-training-session.jpg` | [Pexels 35647222](https://www.pexels.com/photo/young-athlete-playing-badminton-indoors-35647222/) | Pexels 页面标注 Free to use |
| `public/media/web-search/gym-court-training.jpg` | [Pexels 8007078](https://www.pexels.com/photo/woman-playing-badminton-8007078/) | Pexels 页面标注 Free to use |
| `public/media/web-search/campus-team-rackets.jpg` | [Pexels 8007171](https://www.pexels.com/photo/women-at-a-badminton-court-8007171/) | Pexels 页面标注 Free to use |
| `public/media/web-search/gear-racket-detail.jpg` | [Pexels 8007408](https://www.pexels.com/photo/a-shuttlecock-on-a-badminton-racket-8007408/) | Pexels 页面标注 Free to use |
