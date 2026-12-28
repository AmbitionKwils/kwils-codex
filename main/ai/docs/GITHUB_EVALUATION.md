# 开源项目评估(实查 license/star/活跃度,2026-06)

| 项目 | License | Star | 最近更新 | 数据集 | 训练码 | 权重 | 移动端 | 结论 |
|---|---|---|---|---|---|---|---|---|
| qaz812345/TrackNetV3 | MIT(代码) | 226 | 2025-04 | 引用 | 有 | 有 | 需转换 | **结构可用**,权重训练自转播,商用需自训 |
| alenzenx/TrackNetV3 | MIT(代码) | 144 | 2025-06 | 引用 | 有 | 有 | 需转换 | 同上,可参考实现 |
| wywyWang/CoachAI-Projects(ShuttleSet) | MIT(代码/标注) | 247 | 2024-08 | **有** | 部分 | 否 | - | 标注 MIT,但**底层是 BWF 转播视频**,商用风险 |
| open-mmlab/mmpose | Apache-2.0 | 7.6k | 2025-08 | 多 | 有 | 有(RTMPose) | RTMPose 适配 | **姿态首选**,Apache 可商用 |
| open-mmlab/mmaction2 | Apache-2.0 | 5.0k | 2026-03 | 多 | 有 | 有 | 较重 | 动作识别/高光可参考 |
| ultralytics/ultralytics | **AGPL-3.0** | 58k | 2026-06 | - | 有 | 有 | 好(YOLO→CoreML) | ⚠️ **AGPL 传染**,闭源商用须买商业授权 |

## 关键结论
1. **羽球检测**:用 **TrackNet 结构(MIT)** 自训,或 YOLO 小目标——但 **YOLO=Ultralytics=AGPL**,商用要么买授权,要么用 Apache 系实现(如 mmdetection/RTMDet,Apache-2.0)。
2. **姿态**:**MMPose RTMPose(Apache-2.0)** 直接可商用,导出 ONNX→CoreML。
3. **球场识别**:无现成强项目,自训分割模型(架构开源,数据自采)。
4. **数据**:ShuttleSet 标注 MIT 但源自转播视频 → **仅供研究/验证**,商用必须自采或确权。
5. **移动端**:TrackNet/RTMPose 都可经 ONNX→CoreML 跑设备端;先 mock→再 CoreML→再云端。

## 不盲目复制原则
只借**架构与训练方法**(MIT/Apache),**不打包**来源不清的权重/数据;商用模型用自采数据训练(见 DATASET_SPEC)。
