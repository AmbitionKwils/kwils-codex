#!/usr/bin/env python3
"""One-command CLI for the Kwils M3 Badminton AI evaluation harness.

Defaults to the bundled synthetic sample fixtures (clearly marked synthetic) so
anyone on Linux can verify the pipeline immediately without downloading weights.
"""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path
from typing import Sequence

if __package__ in (None, ""):
    sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
    from eval.metrics import evaluate_dataset  # type: ignore[import-not-found]
    from eval.report import render_markdown_report, write_reports  # type: ignore[import-not-found]
else:
    from .metrics import evaluate_dataset
    from .report import render_markdown_report, write_reports

EVAL_DIR = Path(__file__).resolve().parent
MAIN_DIR = EVAL_DIR.parent.parent
DEFAULT_GT_PATH = EVAL_DIR / "fixtures" / "synthetic_ground_truth_v1.json"
DEFAULT_PRED_PATH = EVAL_DIR / "fixtures" / "synthetic_predictions_v1.json"
DEFAULT_OUTPUT_JSON = MAIN_DIR / "output" / "ai_eval_report.json"
DEFAULT_OUTPUT_MD = MAIN_DIR / "output" / "ai_eval_report.md"


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description=(
            "Kwils 羽毛球 AI 指标评测管线（回合切分 F1 + 高光 precision@5）。"
            "默认加载合成样例数据（明确标为 SYNTHETIC，仅验证评测管线，不冒充真实球场指标）。"
        )
    )
    parser.add_argument(
        "--ground-truth",
        type=Path,
        default=DEFAULT_GT_PATH,
        help=f"标注真值 JSON 路径（默认：{DEFAULT_GT_PATH}）",
    )
    parser.add_argument(
        "--predictions",
        type=Path,
        default=DEFAULT_PRED_PATH,
        help=f"模型/基线预测 JSON 路径（默认：{DEFAULT_PRED_PATH}）",
    )
    parser.add_argument(
        "--rally-tiou",
        type=float,
        default=0.5,
        help="回合切分 1 对 1 匹配 tIoU 阈值（默认 0.5）",
    )
    parser.add_argument(
        "--highlight-k",
        type=int,
        default=5,
        help="高光 Precision@K 的 K 值（总指令 §3.1 默认 5）",
    )
    parser.add_argument(
        "--highlight-tiou",
        type=float,
        default=0.3,
        help="高光片段 1 对 1 匹配 tIoU 阈值（默认 0.3）",
    )
    parser.add_argument(
        "--duplicate-tiou",
        type=float,
        default=0.5,
        help="高光重复预测判定 tIoU 阈值（默认 0.5）",
    )
    parser.add_argument(
        "--require-highlight-type",
        action="store_true",
        help="开启后，高光命中还必须满足 highlight_type 完全一致",
    )
    parser.add_argument(
        "--output-json",
        type=Path,
        default=DEFAULT_OUTPUT_JSON,
        help=f"输出 JSON 报告路径（默认：{DEFAULT_OUTPUT_JSON}）",
    )
    parser.add_argument(
        "--output-md",
        type=Path,
        default=DEFAULT_OUTPUT_MD,
        help=f"输出 Markdown 报告路径（默认：{DEFAULT_OUTPUT_MD}）",
    )
    parser.add_argument(
        "--no-write",
        action="store_true",
        help="仅打印到标准输出，不落盘 JSON/Markdown 文件",
    )
    parser.add_argument(
        "--json-stdout",
        action="store_true",
        help="在标准输出打印完整 JSON（默认打印 Markdown 报告）",
    )
    parser.add_argument(
        "--fail-on-gate",
        action="store_true",
        help="当任一已评测指标未通过总指令 §3.1 正式发布门禁（含合成数据）时返回非零退出码",
    )
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    args = build_parser().parse_args(argv)

    gt_payload = json.loads(args.ground_truth.read_text(encoding="utf-8"))
    pred_payload = json.loads(args.predictions.read_text(encoding="utf-8"))

    report = evaluate_dataset(
        gt_payload,
        pred_payload,
        rally_tiou=args.rally_tiou,
        highlight_k=args.highlight_k,
        highlight_tiou=args.highlight_tiou,
        duplicate_tiou=args.duplicate_tiou,
        require_highlight_type=args.require_highlight_type,
    )

    written: dict[str, str] = {}
    if not args.no_write:
        written = write_reports(
            report,
            output_json=args.output_json,
            output_md=args.output_md,
        )

    if args.json_stdout:
        print(json.dumps(report, ensure_ascii=False, indent=2))
    else:
        print(render_markdown_report(report))
        if written:
            print("已写出报告文件：")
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
