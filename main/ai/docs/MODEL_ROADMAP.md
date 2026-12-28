# 模型路线图

## v0(现在):Mock + 端侧启发式
- 前端 VisionService=.mock;App 端 Apple Vision:人物框/球场矩形/球路轨迹/运动数据。

## v1:端侧 baseline(自采小数据)
- 球场分割 + 球员 RTMDet + 姿态 RTMPose → CoreML 端侧;羽球 TrackNet 自训 v1。
- 目标:球场覆盖率≥95%,球员 mAP≥0.85,羽球 recall≥0.7(清晰球)。

## v2:云端增强 + 高光/回合
- 云端 GPU 跑羽球追踪 + 回合切分 + 高光识别;`/api/vision/*`、`/api/replay/*` 接真。
- 目标:高光 precision@5≥0.8,回合 F1≥0.85。

## v3:多机位 + 实时
- 多机位融合(MonoTrack 思路)、Auto 智能切机位、实时端侧追踪。
- 依赖:多机位硬件/SDK + 更大自采数据。

## TrackNetV4 / YO-CSA-T:作为追踪结构改进参考(模糊/遮挡/小目标注意力)。
