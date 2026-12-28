# Kwils AI 视觉工程 (Capture 智能分析)

为 Kwils 录像区提供:羽球检测/追踪、球场识别、球员检测、姿态、精彩识别、回合切分。

## 目录
- `datasets/`    数据集(不入库,见 DATASET_SPEC)
- `annotations/` 标注文件(格式见 ANNOTATION_SPEC)
- `models/`      训练产物 / 导出的 CoreML·ONNX·TFLite
- `training/`    训练脚本模板
- `inference/`   推理服务(本地/云端)
- `scripts/`     导出 / 评估
- `configs/`     训练配置
- `docs/`        规范与评估

## 落地三阶段(与前端 visionService 对齐)
1. **Mock 推理**:前端用模拟结果驱动 HUD(球场线/人物框/球路/高光)。已接。
2. **本地模型**:导出 CoreML(`ShuttleDetector.mlpackage` 等)放进 App 插槽,设备端推理。
3. **云端推理**:上传关键帧/低码视频 → 后端 `/api/vision/*` → 返回结果。

## 模型清单
| 模块 | 任务 | 首选方案 |
|---|---|---|
| shuttlecock_detection | 羽球检测/轨迹 | TrackNet 结构(MIT)自训 / YOLO 小目标 |
| court_detection | 球场边线 | 分割(U-Net/DeepLab)或关键点回归 |
| player_detection | 球员框 | YOLO-pose / RTMDet |
| pose_estimation | 动作姿态 | MMPose RTMPose (Apache-2.0) |
| highlight_detection | 精彩识别 | 动作+球速+回合特征分类 |
| rally_segmentation | 回合切分 | 时序分割(球出现/消失 + 静止检测) |

> 当前 App 端已用 Apple Vision 做到:实时人物框(智能跟随)、球场矩形(识别中→锁定)、
> 球路轨迹(VNDetectTrajectoriesRequest)、运动数据(跑动/热区/球速)。本工程用于训练
> 更准的专用模型替换 Vision 启发式。
