#!/usr/bin/env python3
"""End-to-end CLI for the Kwils M3 rally segmentation rule baseline + eval harness.

Workflow:
  1. Validate the ground-truth rally annotations (`kwils-rally-annotation-v1` schema
     & BWF semantic checks), failing fast with locatable errors if invalid.
  2. Load frame-level shuttle/player signals (`--signals`), OR deterministically
     simulate clearly-labeled synthetic signals when using the bundled synthetic
     fixture (zero AGPL, pure Python stdlib).
  3. Run the signal-based rule baseline (`rally_signal_rule_baseline_v1`) to emit
     predicted rally intervals (blind to ground truth).
  4. Evaluate predictions through the existing PR #2 evaluation harness
     (`evaluate_dataset` + `render_markdown_report`) to measure F1, tIoU,
     start/end boundary error, TP/FP/FN, and the Directive §3.1 gate (BLOCKED / 测试版).
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Sequence

if __package__ in (None, ""):
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
    from eval.annotation_validator import (  # type: ignore[import-not-found]
        format_validation_result,
        validate_rally_annotation_file,
    )
    from eval.metrics import evaluate_dataset  # type: ignore[import-not-found]
    from eval.rally_baseline import (  # type: ignore[import-not-found]
        RallyBaselineConfig,
        generate_synthetic_signals_for_dataset,
        segment_dataset_from_signals,
    )
    from eval.report import render_markdown_report, write_reports  # type: ignore[import-not-found]
else:
    from .annotation_validator import format_validation_result, validate_rally_annotation_file
    from .metrics import evaluate_dataset
    from .rally_baseline import (
        RallyBaselineConfig,
        generate_synthetic_signals_for_dataset,
        segment_dataset_from_signals,
    )
    from .report import render_markdown_report, write_reports

EVAL_DIR = Path(__file__).resolve().parent
MAIN_DIR = EVAL_DIR.parent.parent
DEFAULT_ANNOTATIONS_PATH = EVAL_DIR / "fixtures" / "synthetic_rally_annotations_v1.json"
DEFAULT_OUTPUT_DIR = MAIN_DIR / "output"
DEFAULT_PREDICTIONS_JSON = DEFAULT_OUTPUT_DIR / "rally_baseline_predictions.json"
DEFAULT_REPORT_JSON = DEFAULT_OUTPUT_DIR / "rally_baseline_eval_report.json"
DEFAULT_REPORT_MD = DEFAULT_OUTPUT_DIR / "rally_baseline_eval_report.md"


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description=(
            "Kwils M3 回合切分基线评测 CLI（纯 Python 标准库，零 AGPL）。"
            "先校验回合标注格式，再运行基于球速/运动信号的规则基线，并用既有评测管线输出 tIoU / 边界误差 / 漏检误检与门禁报告。"
        )
    )
    parser.add_argument(
        "--ground-truth",
        type=Path,
        default=DEFAULT_ANNOTATIONS_PATH,
        help=f"回合标注真值 JSON 路径（默认：{DEFAULT_ANNOTATIONS_PATH}，合成样例）",
    )
    parser.add_argument(
        "--signals",
        type=Path,
        default=None,
        help="可选：逐帧球速/运动信号 JSON 路径（kwils-rally-signals-v1）。留空时仅允许对合成样例标注生成确定性合成信号。",
    )
    parser.add_argument(
        "--skip-validation",
        action="store_true",
        help="跳过 kwils-rally-annotation-v1 校验（仅兼容旧版简化夹具时使用；默认开启强校验）",
    )
    parser.add_argument(
        "--sample-rate-hz",
        type=float,
        default=5.0,
        help="合成信号模拟采样率 Hz（默认 5.0；仅在未传 --signals 时生效）",
    )
    parser.add_argument(
        "--seed",
        type=int,
        default=20261229,
        help="合成信号模拟随机种子（默认 20261229，保证可复现）",
    )
    parser.add_argument(
        "--rally-tiou",
        type=float,
        default=0.5,
        help="回合切分 1 对 1 匹配 tIoU 阈值（默认 0.5）",
    )
    parser.add_argument(
        "--min-rally-duration",
        type=float,
        default=2.0,
        help="基线最短回合时长过滤阈值（秒，默认 2.0）",
    )
    parser.add_argument(
        "--end-grace-sec",
        type=float,
        default=1.4,
        help="基线回合结束静默确认时长（秒，默认 1.4）",
    )
    parser.add_argument(
        "--merge-gap-sec",
        type=float,
        default=2.0,
        help="基线相邻片段合并最大间隔（秒，默认 2.0，大于 end_grace_sec 以桥接短时双信号丢失）",
    )
    parser.add_argument(
        "--output-predictions",
        type=Path,
        default=DEFAULT_PREDICTIONS_JSON,
        help=f"基线预测输出 JSON 路径（默认：{DEFAULT_PREDICTIONS_JSON}）",
    )
    parser.add_argument(
        "--output-json",
        type=Path,
        default=DEFAULT_REPORT_JSON,
        help=f"评测 JSON 报告路径（默认：{DEFAULT_REPORT_JSON}）",
    )
    parser.add_argument(
        "--output-md",
        type=Path,
        default=DEFAULT_REPORT_MD,
        help=f"评测 Markdown 报告路径（默认：{DEFAULT_REPORT_MD}）",
    )
    parser.add_argument(
        "--no-write",
        action="store_true",
        help="仅输出到标准输出，不落盘文件",
    )
    parser.add_argument(
        "--json-stdout",
        action="store_true",
        help="标准输出打印完整评测 JSON（默认打印 Markdown 报告）",
    )
    parser.add_argument(
        "--fail-on-gate",
        action="store_true",
        help="若已评测指标未通过总指令 §3.1 正式发布门禁（含合成数据）则返回退出码 2",
    )
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    args = build_parser().parse_args(argv)

    if not args.skip_validation:
        val_result = validate_rally_annotation_file(args.ground_truth)
        if not val_result.valid:
            print(format_validation_result(val_result), file=sys.stderr)
            return 1

    try:
        gt_payload = json.loads(args.ground_truth.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        print(f"错误：读取标注文件失败（{args.ground_truth}）：{exc}", file=sys.stderr)
        return 1

    if args.signals is not None:
        try:
            signals_payload = json.loads(args.signals.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError) as exc:
            print(f"错误：读取信号文件失败（{args.signals}）：{exc}", file=sys.stderr)
            return 1
    else:
        if not bool(gt_payload.get("is_synthetic", False)):
            print(
                "错误：真实球场标注集（is_synthetic=false）必须通过 --signals 提供真实抽帧/推理信号文件，"
                "禁止对真实标注使用合成信号模拟冒充评测结果。",
                file=sys.stderr,
            )
            return 1
        signals_payload = generate_synthetic_signals_for_dataset(
            gt_payload,
            sample_rate_hz=args.sample_rate_hz,
            seed=args.seed,
        )

    try:
        config = RallyBaselineConfig(
            min_rally_duration_sec=args.min_rally_duration,
            end_grace_sec=args.end_grace_sec,
            merge_gap_sec=args.merge_gap_sec,
        )
        predictions_payload = segment_dataset_from_signals(signals_payload, config=config)
    except ValueError as exc:
        print(f"错误：信号数据或基线参数非法：{exc}", file=sys.stderr)
        return 1

    report = evaluate_dataset(
        gt_payload,
        predictions_payload,
        rally_tiou=args.rally_tiou,
    )

    written: dict[str, str] = {}
    if not args.no_write:
        args.output_predictions.parent.mkdir(parents=True, exist_ok=True)
        args.output_predictions.write_text(
            json.dumps(predictions_payload, ensure_ascii=False, indent=2) + "\n",
            encoding="utf-8",
        )
        written["predictions"] = str(args.output_predictions)
        written.update(
            write_reports(
                report,
                output_json=args.output_json,
                output_md=args.output_md,
            )
        )

    if args.json_stdout:
        print(json.dumps(report, ensure_ascii=False, indent=2))
    else:
        print(render_markdown_report(report))
        if written:
            print("已写出文件：")
            for kind, path in written.items():
                print(f"  - {kind}: {path}")

    if args.fail_on_gate:
        evaluated_items = [
            item for item in report["directive_scorecard"] if item["status"] != "not_evaluated"
        ]
        if not evaluated_items or not all(item["production_gate_passed"] for item in evaluated_items):
            return 2

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
