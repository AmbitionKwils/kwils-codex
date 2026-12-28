# 训练指南

## 通用
- 配置在 `configs/*.yaml`;脚本在 `training/`;`python training/train_xxx.py --config configs/xxx.yaml`。
- 产物存 `models/<task>/`,用 `services/model_registry.py` 登记版本+指标。

## 各模型
| 模型 | 脚本 | 方案 | 关键指标 |
|---|---|---|---|
| 球场 | train_court_detector | 分割/角点回归 | corner error, line IoU, 覆盖率 |
| 球员 | train_player_detector | RTMDet(Apache) | mAP, 漏检/误检 |
| 姿态 | train_pose_model | RTMPose(Apache),COCO 预训→羽球微调 | AP, PCK, FPS |
| 羽球 | train_shuttlecock_tracker | TrackNet(MIT) 自训 | precision/recall, 轨迹连续性, 遮挡恢复, FPS |
| 回合 | train_rally_segmenter | 时序(球出现/静止) | F1, temporal IoU |
| 高光 | train_highlight_detector | 用户高光为正样本 + 片段特征 | precision@k, recall, 去重率 |

## 评估:`python scripts/evaluate_all.py`
## 导出:`python scripts/export_coreml.py --weights models/<task>/best.pt --name ShuttleDetector`
