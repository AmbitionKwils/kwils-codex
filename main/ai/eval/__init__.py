"""Kwils M3 Badminton AI evaluation harness, rally annotation validator, and rule baseline (stdlib-only, zero AGPL)."""

from .annotation_validator import (
    SCHEMA_PATH,
    SCHEMA_VERSION,
    ValidationIssue,
    ValidationResult,
    format_validation_result,
    validate_rally_annotation_file,
    validate_rally_annotation_payload,
)
from .metrics import (
    DIRECTIVE_TARGETS,
    HighlightSegment,
    RallySegment,
    evaluate_dataset,
    evaluate_highlight_precision_at_k,
    evaluate_rally_segmentation,
    temporal_iou,
)
from .rally_baseline import (
    BASELINE_MODEL_NAME,
    BASELINE_MODEL_VERSION,
    RallyBaselineConfig,
    SignalSample,
    coerce_signal_samples,
    generate_synthetic_signals_for_dataset,
    segment_dataset_from_signals,
    segment_rallies_from_signals,
)
from .report import render_markdown_report, write_reports

__all__ = [
    "BASELINE_MODEL_NAME",
    "BASELINE_MODEL_VERSION",
    "DIRECTIVE_TARGETS",
    "HighlightSegment",
    "RallyBaselineConfig",
    "RallySegment",
    "SCHEMA_PATH",
    "SCHEMA_VERSION",
    "SignalSample",
    "ValidationIssue",
    "ValidationResult",
    "coerce_signal_samples",
    "evaluate_dataset",
    "evaluate_highlight_precision_at_k",
    "evaluate_rally_segmentation",
    "format_validation_result",
    "generate_synthetic_signals_for_dataset",
    "render_markdown_report",
    "segment_dataset_from_signals",
    "segment_rallies_from_signals",
    "temporal_iou",
    "validate_rally_annotation_file",
    "validate_rally_annotation_payload",
    "write_reports",
]
