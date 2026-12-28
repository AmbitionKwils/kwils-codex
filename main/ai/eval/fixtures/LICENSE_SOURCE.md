# LICENSE_SOURCE — `synthetic_badminton_eval_v1`

- **来源**：Kwils 工程团队人工构造的纯 JSON 合成时间段样例（`synthetic_ground_truth_v1.json`、`synthetic_predictions_v1.json`），不含任何视频、图片、音频或第三方数据集片段。
- **许可证**：Kwils 项目内部自创测试夹具（无第三方版权与 AGPL 依赖）。
- **是否可用于商用模型训练**：**否**（不含真实媒体样本，仅作评测管线单元测试与冒烟验证）。
- **是否代表真实球场指标**：**否**（`is_synthetic = true`、`real_court_benchmark = false`）。任何基于本夹具生成的评测结果均强制保持「测试版」状态，严禁对外宣称为真实球场效果。
- **是否包含可识别人脸**：否（无图像/视频）。
- **创建日期**：2026-12-28
