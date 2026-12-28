# Kwils 羽毛球 AI 指标评测管线（`main/ai/eval`）

> 面向 Linux 可直接复现运行、零第三方依赖（纯 Python 3 标准库）、零 AGPL 依赖。
> 指标目标与总指令 `KWILS_MASTER_DIRECTIVE.md` 第 3.1 节完全一致。

## 一键运行

在仓库根目录执行：

```bash
python3 main/ai/scripts/evaluate_all.py
```

或直接调用评测入口（支持自定义真值/预测文件与阈值）：

```bash
python3 main/ai/eval/run_eval.py \
  --ground-truth main/ai/eval/fixtures/synthetic_ground_truth_v1.json \
  --predictions main/ai/eval/fixtures/synthetic_predictions_v1.json \
  --output-json main/output/ai_eval_report.json \
  --output-md main/output/ai_eval_report.md
```

运行单元测试（边界覆盖：空集、全错、全对、重复高光、门禁诚实性）：

```bash
python3 -m unittest discover -s main/ai/tests -v
```

## 指标定义（与总指令 §3.1 对齐）

| 指标 | 总指令目标 | 本管线定义 |
| --- | --- | --- |
| 回合切分 F1 | ≥ 0.85 | 计算预测回合与标注真值回合的两两时间段 `tIoU`，按 `tIoU` 降序进行 1 对 1 贪心匹配（默认 `tIoU ≥ 0.5`），按全局 `TP / FP / FN` 计算微平均 `F1 = 2·P·R / (P+R)`；同时输出宏平均 F1、匹配平均 `tIoU` 与边界平均误差。空集返回 `0.0`（避免除零与假通过）。 |
| 高光 Precision@5 | ≥ 0.80 | 按预测 `confidence` 降序取前 `K=5` 条候选，依次与尚未匹配的真值高光做 1 对 1 `tIoU` 匹配（默认 `tIoU ≥ 0.3`），防止同一好球重复出框刷高指标；每场 `P@5 = hit_count / 5`，多场取平均；同时输出类型一致 `P@5`、`Recall@5` 与去重率 `dedup_rate`。 |
| 球场标定覆盖率 / 球员 mAP / 羽球 recall | ≥ 0.95 / ≥ 0.85 / ≥ 0.70 | 在指标卡中统一追踪，真实模型与自采评测集接入前诚实标为 `未评测` / `测试版`。 |

## 诚实原则与门禁

- 默认夹具 `fixtures/synthetic_ground_truth_v1.json` 与 `fixtures/synthetic_predictions_v1.json` 为**合成样例数据**（`is_synthetic: true`）。
- 输入时间段兼容 `ANNOTATION_SPEC.md`（`start_time`/`end_time`/`highlight_type`）、`INFERENCE_API.md`（`start`/`end`/`type`）以及 iOS `Core/AI` 的 `HighlightCandidate` / `SessionTimelineTimestamp`（`startTime`/`endTime`/`{"microseconds": ...}`/`reason`）。
- 只要 `is_synthetic == true`、`license_cleared != true`、或指标低于目标阈值，报告都会把 `production_gate_passed` 设为 `false`，界面标注保持 **`测试版`**，**绝不允许用合成数据冒充真实球场达标**。
