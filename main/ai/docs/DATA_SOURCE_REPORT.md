# 数据源评估报告(实查 license/活跃度,2026-06)

> 规则:license 不明确或非商用的,仅作研究/验证(research-only),不进商业训练集。
> 商业模型必须迁移到 Kwils 自采 + 用户授权数据。比赛转播视频仅供学习参考,不可直接商用。

| # | 数据/项目 | 地址 | 类型 | 标注 | License | 可商用 | 适合任务 | 风险/结论 |
|---|---|---|---|---|---|---|---|---|
| 1 | ShuttleSet | arxiv 2306.04948 | 击球/回合/战术 | 有 | 代码 MIT | ⚠️ | 回合/战术/复盘/报告 | 源自 BWF 转播 → **research only** |
| 2 | ShuttleSet22 / CoachAI IJCAI2023 | github wywyWang/CoachAI-Projects | 击球预测/回合 | 有 | MIT(247★) | ⚠️ | 回合建模/stroke forecast | 同上,标注可学,数据 research only |
| 3 | CoachAI Projects 总仓库 | 同上 | 分析/ShuttleNet | 有 | MIT | ⚠️(代码可) | 战术/分析参考 | 代码参考用,不混入产品 |
| 4 | TrackNetV3 | github qaz812345/TrackNetV3 | 羽球追踪 | 引用 | MIT(226★,2025-04) | 代码可 | shuttlecock_tracking | **结构可用**,权重训练自转播→自训 |
| 5 | TrackNetV4 | arxiv 2409.14543 | 小球追踪/模糊/遮挡 | - | 论文 | - | 追踪路线参考 | 无确认公开数据 → 记入 MODEL_ROADMAP |
| 6 | MonoTrack | arxiv 2204.01899 | 单目轨迹重建 | - | 论文 | - | court+pose+shuttle 融合 | 算法参考,学习其多模融合 |
| 7 | Badminton-Shuttlecock-Tracking | github astrochialinko/... | 追踪 baseline | 看仓库 | MIT(4★,2025-03) | 代码可 | 追踪 baseline/格式参考 | 小项目,参考实现 |
| 8 | Badminton Challenge 2023 Track1 | github jean50621/Badminton_Challenge | 事件检测/hit | 有 | **CC0(6★)** | ✅ | 击球事件/时刻/位置 | CC0 最干净,可用于验证 |
| 9 | Ultralytics YOLO | github ultralytics | 检测/导出 | - | **AGPL-3.0(58k★)** | ❌(需商业授权) | 检测 baseline | ⚠️ 闭源商用须买授权;否则用 Apache 系(RTMDet) |
| 10 | YO-CSA-T | arxiv 2501.06472 | YOLO 羽球追踪 | - | 论文 | - | 小目标/注意力参考 | 无确认代码 → 结构参考 |
| 11 | MMPose / RTMPose | github open-mmlab/mmpose | 姿态 | 有 | **Apache-2.0(7.6k★)** | ✅ | pose_estimation | **姿态首选**,可商用 |
| 12 | MMAction2 | github open-mmlab/mmaction2 | 动作识别 | 有 | **Apache-2.0(5k★)** | ✅ | 高光/动作分类 | 后期高光分类参考 |
| 13 | COCO Keypoints | cocodataset.org | 人体关键点 | 有 | CC BY 4.0(部分) | 预训用 | 姿态预训 | 仅人体预训,不当羽球数据 |
| 14 | CVAT | github cvat-ai/cvat | 标注工具 | - | MIT | ✅ | 视觉标注 | **首选视觉标注**(球/框/线/姿态) |
| 15 | Label Studio | github HumanSignal/label-studio | 标注工具 | - | Apache-2.0 | ✅ | 时间段/语义标注 | 高光/回合时间段标注 |
| 16 | Roboflow | roboflow.com | 数据平台 | - | 服务条款 | 谨慎 | YOLO 数据管理 | ⚠️ 勿上传用户隐私视频 |

## 商用安全清单(可直接用)
- 工具:CVAT(MIT)、Label Studio(Apache)。
- 姿态:MMPose/RTMPose(Apache)+ COCO 预训。
- 检测:避开 Ultralytics AGPL → 用 Apache 系 RTMDet,或购买 YOLO 商业授权。
- 追踪:TrackNet 结构(MIT)+ 自采数据自训。
- 验证集:Badminton Challenge(CC0)。
- **商业训练数据:Kwils 自采 + 用户授权(见 DATASET_PLAN)。**
