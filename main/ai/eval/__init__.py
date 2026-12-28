"""Kwils M3 Badminton AI evaluation harness (Linux-runnable, stdlib-only, zero AGPL)."""

from .metrics import (
    DIRECTIVE_TARGETS,
    HighlightSegment,
    RallySegment,
    evaluate_dataset,
    evaluate_highlight_precision_at_k,
    evaluate_rally_segmentation,
    temporal_iou,
)
from .report import render_markdown_report, write_reports

__all__ = [
    "DIRECTIVE_TARGETS",
    "HighlightSegment",
    "RallySegment",
    "evaluate_dataset",
    "evaluate_highlight_precision_at_k",
    "evaluate_rally_segmentation",
    "render_markdown_report",
    "temporal_iou",
    "write_reports",
]
