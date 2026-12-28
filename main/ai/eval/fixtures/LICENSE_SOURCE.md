# LICENSE_SOURCE — `main/ai/eval/fixtures/` 合成测试夹具

本目录包含两组人工构造的纯 JSON 合成样例夹具，均不含任何真实视频、图片、音频或第三方数据集片段：

1. **`synthetic_badminton_eval_v1`**（`synthetic_ground_truth_v1.json`、`synthetic_predictions_v1.json`，创建于 2026-12-28）
   - 用于 M3 第一批通用评测管线（回合切分 F1 + 高光 precision@5）单元测试与冒烟验证。
2. **`synthetic_badminton_rally_v1` & `synthetic_badminton_signals_sample_v1`**（`synthetic_rally_annotations_v1.json`、`synthetic_rally_signals_sample_v1.json`，创建于 2026-12-29）
   - 用于 M3 第二批 `kwils-rally-annotation-v1` 标注校验器与纯 Python 回合切分规则基线（`rally_signal_rule_baseline_v1`）可复现验证。

## 统一合规与诚实声明

- **来源**：Kwils 工程团队人工构造的纯 JSON 合成样例与模拟信号波形，无第三方版权与 AGPL 依赖。
- **许可证**：Kwils 项目内部自创测试夹具（零第三方依赖、零 AGPL）。
- **是否可用于商用模型训练**：**否**（不含真实媒体样本，仅作校验器、基线逻辑与评测管线验证）。
- **是否代表真实球场指标**：**否**（`is_synthetic = true`、`license_cleared = false`、`real_court_benchmark = false`）。任何基于本目录夹具生成的评测结果均强制保持 **`测试版` / 门禁 `BLOCKED`**，严禁对外宣称为真实球场实测精度。
- **是否包含可识别人脸**：否（无图像/视频）。
