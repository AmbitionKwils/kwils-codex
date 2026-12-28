"""Report formatting and persistence for Kwils M3 Badminton AI evaluation."""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any, Mapping


def render_markdown_report(report: Mapping[str, Any]) -> str:
    """Render a concise, honest Markdown evaluation report."""
    ds = report["dataset"]
    thresholds = report["thresholds"]
    rally = report["summary"]["rally_segmentation"]
    hl = report["summary"]["highlight_detection"]
    is_syn = bool(ds["is_synthetic"])
    overall_gate_passed = bool(
        report.get(
            "overall_gate_passed",
            all(item["production_gate_passed"] for item in report["directive_scorecard"]),
        )
    )

    lines: list[str] = [
        "# Kwils 羽毛球 AI 指标评测报告",
        "",
    ]
    if is_syn:
        lines.extend(
            [
                "> ⚠️ **合成样例数据声明（SYNTHETIC FIXTURE）**："
                f"{report.get('warning', '仅用于验证评测管线，非真实球场指标。')}",
                "",
            ]
        )

    lines.extend(
        [
            "## 1. 数据集与模型信息",
            "",
            "| 字段 | 值 |",
            "| --- | --- |",
            f"| 数据集 ID | `{ds['dataset_id']}` |",
            f"| 数据集名称 | {ds['dataset_name']} |",
            f"| 是否合成数据 | **{'是（SYNTHETIC，非真实球场）' if is_syn else '否（真实球场数据）'}** |",
            f"| 商用授权确权 | {'已确权' if ds['license_cleared'] else '否（不可用于正式发布判定）'} |",
            f"| 场次数 | {ds['session_count']} |",
            f"| 预测来源 | `{ds['prediction_source']}` (`{ds['prediction_version']}`) |",
            f"| 匹配阈值 | 回合 tIoU ≥ `{thresholds['rally_tiou']}`；高光 Top-`{thresholds['highlight_k']}` tIoU ≥ `{thresholds['highlight_tiou']}` |",
            f"| 总体商用门禁 | **{'PASS（已达商用门禁）' if overall_gate_passed else 'BLOCKED（未达商用门禁）'}** |",
            f"| 总体发布标注 | **{report['overall_release_badge']}** |",
            "",
            "## 2. 总指令 §3.1 指标卡",
            "",
            "| 能力指标 | 目标 | 当前值 | 数值达标 | 发布门禁 | 界面标注 | 说明 |",
            "| --- | --- | --- | --- | --- | --- | --- |",
        ]
    )

    for item in report["directive_scorecard"]:
        val_str = f"{item['value']:.4f}" if item["value"] is not None else "未评测"
        meets_str = "是" if item["metric_meets_threshold"] else "否"
        gate_str = "PASS" if item["production_gate_passed"] else "BLOCKED"
        lines.append(
            f"| {item['label']} | ≥ {item['target']:.2f} | **{val_str}** | {meets_str} | {gate_str} | `{item['ui_badge']}` | {item['gate_reason']} |"
        )

    scorecard_by_key = {item["metric"]: item for item in report["directive_scorecard"]}
    hl_card = scorecard_by_key.get("highlight_precision_at_5", {})
    hl_evaluated = hl_card.get("status") != "not_evaluated"

    def _fmt_sec(val: Any) -> str:
        return f"{val:.4f}" if isinstance(val, (int, float)) else "N/A"

    lines.extend(
        [
            "",
            "## 3. 回合切分（Rally Segmentation）汇总",
            "",
            f"- GT 回合数：`{rally['ground_truth_count']}`，预测回合数：`{rally['prediction_count']}`",
            f"- 命中 TP / 误检 FP / 漏检 FN：`{rally['tp']}` / `{rally['fp']}` / `{rally['fn']}`",
            f"- Precision：`{rally['precision']:.4f}` · Recall：`{rally['recall']:.4f}` · **F1 (micro)：`{rally['f1_micro']:.4f}`** · F1 (macro)：`{rally['f1_macro']:.4f}`",
            (
                f"- 匹配平均 tIoU：`{rally['mean_matched_tiou']:.4f}` · "
                f"平均边界误差：`{_fmt_sec(rally.get('mean_boundary_error_sec'))}` 秒"
                f"（起点误差：`{_fmt_sec(rally.get('mean_start_error_sec'))}` 秒，终点误差：`{_fmt_sec(rally.get('mean_end_error_sec'))}` 秒）"
            ),
            "",
            f"## 4. 高光推荐（Highlight Precision@{hl['k']}）汇总",
            "",
        ]
    )
    if hl_evaluated:
        lines.extend(
            [
                f"- GT 高光数：`{hl['ground_truth_count']}`，Top-{hl['k']} 返回数：`{hl['returned_count']}`，命中数：`{hl['hit_count']}`，重复候选数：`{hl['duplicate_count']}`",
                f"- **Precision@{hl['k']}：`{hl['precision_at_k']:.4f}`** · 类型一致 Precision@{hl['k']}：`{hl['type_matched_precision_at_k']:.4f}` · Recall@{hl['k']}：`{hl['recall_at_k']:.4f}` · 去重率：`{hl['dedup_rate']:.4f}`",
            ]
        )
    else:
        lines.append("- 本次运行仅评测回合切分（未输出高光预测），高光指标诚实保持 **`未评测` / `测试版`**。")

    lines.extend(
        [
            "",
            "## 5. 分场次明细",
            "",
            f"| 场次 | 类型 | 回合 TP/FP/FN | 回合 F1 | 回合平均 tIoU | 平均边界误差(s) | 高光命中/K | 高光 P@{hl['k']} | 高光去重率 |",
            "| --- | --- | --- | --- | --- | --- | --- | --- | --- |",
        ]
    )

    for sess in report["per_session"]:
        sr = sess["rally_segmentation"]
        sh = sess["highlight_detection"]
        hl_cols = (
            f"{sh['hit_count']}/{sh['k']} | {sh['precision_at_k']:.4f} | {sh['dedup_rate']:.4f}"
            if hl_evaluated
            else "未评测 | 未评测 | 未评测"
        )
        lines.append(
            f"| `{sess['session_id']}` | {sess['match_type']} | "
            f"{sr['tp']}/{sr['fp']}/{sr['fn']} | {sr['f1']:.4f} | {sr['mean_matched_tiou']:.4f} | "
            f"{_fmt_sec(sr.get('mean_boundary_error_sec'))} | {hl_cols} |"
        )

    fp_fn_rows: list[str] = []
    for sess in report["per_session"]:
        sid = sess["session_id"]
        sr = sess["rally_segmentation"]
        for fp_item in sr.get("false_positives", []):
            fp_fn_rows.append(
                f"| `{sid}` | FP（误检） | `{fp_item.get('pred_rally_id', fp_item['pred_index'])}` | "
                f"{fp_item['start_time']:.2f}–{fp_item['end_time']:.2f} | {fp_item['best_gt_tiou']:.4f} |"
            )
        for fn_item in sr.get("false_negatives", []):
            fp_fn_rows.append(
                f"| `{sid}` | FN（漏检） | `{fn_item.get('gt_rally_id', fn_item['gt_index'])}` | "
                f"{fn_item['start_time']:.2f}–{fn_item['end_time']:.2f} | {fn_item['best_pred_tiou']:.4f} |"
            )

    if fp_fn_rows:
        lines.extend(
            [
                "",
                "## 6. 回合漏检与误检明细（FP / FN 诊断）",
                "",
                "| 场次 | 类型 | 回合 ID | 时间段 (s) | 最佳重叠 tIoU |",
                "| --- | --- | --- | --- | --- |",
                *fp_fn_rows,
            ]
        )

    lines.append("")
    return "\n".join(lines)


def write_reports(
    report: Mapping[str, Any],
    *,
    output_json: str | Path | None = None,
    output_md: str | Path | None = None,
) -> dict[str, str]:
    """Write JSON and/or Markdown report files, creating parent directories as needed."""
    written: dict[str, str] = {}
    if output_json is not None:
        json_path = Path(output_json)
        json_path.parent.mkdir(parents=True, exist_ok=True)
        json_path.write_text(
            json.dumps(report, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        written["json"] = str(json_path)

    if output_md is not None:
        md_path = Path(output_md)
        md_path.parent.mkdir(parents=True, exist_ok=True)
        md_path.write_text(render_markdown_report(report), encoding="utf-8")
        written["markdown"] = str(md_path)

    return written
