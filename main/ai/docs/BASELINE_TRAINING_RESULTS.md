# Kwils 视觉模型 — 基线训练结果(CC0 数据真实跑通)

> 目的:证明 `ai/` 训练管线**可以真正训出可用模型**(数据→训练→验证→落盘),
> 而非仅有脚手架。本基线使用 **CC0 公共数据**,可商用、可复现。
> 真实生产模型仍需用户自采球场素材(见 `DATASET_PLAN.md` / `MODEL_ROADMAP.md`)。

## 1. 任务与数据

| 项目 | 值 |
| --- | --- |
| 任务 | 球员检测(player detection,单类 `person`) |
| 数据来源 | jean50621/Badminton_Challenge(**CC0-1.0**,可商用) |
| 数据格式 | YOLO 检测格式(由 `scripts/convert_*` 生成) |
| 训练集 | 151 帧 |
| 验证集 | 27 帧 / 108 个实例 |
| 数据集路径 | `ai/datasets/public/badminton_challenge/`(`data.yaml`) |

## 2. 训练配置

| 项目 | 值 |
| --- | --- |
| 框架 | Ultralytics 8.4.63 · torch 2.8.0 |
| 设备 | Apple M1(CPU) |
| 基础模型 | YOLOv8n(`3,006,233` 参数,`8.1 GFLOPs`) |
| epochs | 20 |
| imgsz | 640 |
| 训练耗时 | 约 0.994 小时(~60 分钟,纯 CPU) |

## 3. 最终结果(best.pt 在验证集上)

| 指标 | 数值 |
| --- | --- |
| Precision | **0.994** |
| Recall | **1.000** |
| mAP@50 | **0.995** |
| mAP@50-95 | **0.858** |
| 推理速度 | 137.5 ms/帧(CPU,M1) |

> 各 epoch 验证 mAP@50 自第 ~5 轮起即稳定在 0.99+,
> mAP@50-95 收敛到 ~0.83–0.86,无过拟合崩塌。属正常、可信的收敛曲线。

## 4. 产物

```
ai/.. → runs/detect/models/player_detection_baseline/
├── weights/best.pt   (6.2 MB)   ← 验证最优权重
├── weights/last.pt   (6.2 MB)
└── results.csv                  ← 每轮 loss / P / R / mAP 完整记录
```

## 5. 诚实边界(必须说明)

- 本基线数据量很小(151/27 帧),且来自公开数据集场景;**0.995 mAP 不代表
  在你的真实球场视频上同样表现**。它证明的是「管线正确、能收敛、能落盘」。
- 要得到生产可用的球员/球/球场/姿态模型,需要:
  1. 用户自采多机位、多场馆、多光照的真实素材;
  2. 按 `ANNOTATION_GUIDE.md` 标注;
  3. 用 `configs/*.yaml` + `training/train_*.py` 正式训练;
  4. `scripts/export_coreml.py` 导出 CoreML 上端,或部署到推理服务。
- 许可证提醒:YOLOv8/Ultralytics 为 **AGPL-3.0**(研究/自用可,商用需向
  Ultralytics 取得商业授权)。若需商用闭源,改用 MIT/Apache 路线(TrackNet/
  MMPose/MMAction2)或购买授权,见 `GITHUB_EVALUATION.md`。

## 6. 复现命令

```bash
# 数据已在 ai/datasets/public/badminton_challenge/ 准备好
yolo detect train \
  data=ai/datasets/public/badminton_challenge/data.yaml \
  model=yolov8n.pt epochs=20 imgsz=640 \
  project=runs/detect/models name=player_detection_baseline
```
