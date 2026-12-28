"""Core metric evaluators for Kwils M3 Badminton AI.

Implements reproducible, dependency-free (Python 3 stdlib) metrics aligned with
KWILS_MASTER_DIRECTIVE.md Section 3.1:
  - Rally segmentation F1 (target >= 0.85, 1-to-1 temporal IoU matching)
  - Highlight precision@5 (target >= 0.80, top-k 1-to-1 temporal IoU matching)
And tracks the full 5-metric Directive 3.1 scorecard, enforcing the honesty rule:
any metric that is synthetic, unverified, unlicensed, or below target MUST remain
labeled "测试版" (Beta).
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Any, Mapping, Sequence

BETA_BADGE = "测试版"
PASS_BADGE = "达标"

DIRECTIVE_TARGETS: dict[str, dict[str, Any]] = {
    "court_calibration_coverage": {
        "label": "球场标定覆盖率",
        "target": 0.95,
        "unit": "ratio",
        "implemented_in_harness": False,
        "current_note": "端侧有手动 4 点标定与 Vision 辅助，待自采球场评测集接入自动覆盖率评测",
    },
    "player_detection_map": {
        "label": "球员检测 mAP",
        "target": 0.85,
        "unit": "mAP",
        "implemented_in_harness": False,
        "current_note": "历史 151 帧 YOLOv8n 基线属 AGPL 且非真实球场数据，商用禁用；待 Apache-2.0/Create ML 模型与真实标注接入",
    },
    "shuttlecock_detection_recall": {
        "label": "羽球检测 recall（清晰球）",
        "target": 0.70,
        "unit": "recall",
        "implemented_in_harness": False,
        "current_note": "端侧 Core ML 模型尚未打包，待 TrackNet(MIT)/Create ML 自训模型接入",
    },
    "rally_segmentation_f1": {
        "label": "回合切分 F1",
        "target": 0.85,
        "unit": "F1",
        "implemented_in_harness": True,
        "current_note": "基于 1 对 1 时间段 tIoU 匹配计算微平均 F1",
    },
    "highlight_precision_at_5": {
        "label": "高光 precision@5",
        "target": 0.80,
        "unit": "precision@5",
        "implemented_in_harness": True,
        "current_note": "按置信度降序取 Top-5，经 1 对 1 tIoU 匹配计算 tp_in_top_5 / 5（防重复刷分）",
    },
}


@dataclass(frozen=True)
class RallySegment:
    """Single rally temporal segment in seconds."""

    start_time: float
    end_time: float
    rally_id: int | str | None = None
    confidence: float | None = None
    strokes: int | None = None
    winner: str | None = None
    reason: str | None = None

    def __post_init__(self) -> None:
        _validate_interval(self.start_time, self.end_time)
        if self.confidence is not None:
            _validate_finite_number(self.confidence, "confidence")

    @property
    def duration(self) -> float:
        return self.end_time - self.start_time


@dataclass(frozen=True)
class HighlightSegment:
    """Single highlight clip temporal segment in seconds."""

    start_time: float
    end_time: float
    confidence: float = 1.0
    highlight_type: str | None = None
    user_marked: bool | None = None
    ai_recommended: bool | None = None

    def __post_init__(self) -> None:
        _validate_interval(self.start_time, self.end_time)
        _validate_finite_number(self.confidence, "confidence")

    @property
    def duration(self) -> float:
        return self.end_time - self.start_time


def _validate_finite_number(value: Any, field_name: str) -> float:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise ValueError(f"{field_name} must be a finite number, got {value!r}")
    result = float(value)
    if not math.isfinite(result):
        raise ValueError(f"{field_name} must be finite, got {value!r}")
    return result


def _validate_interval(start_time: float, end_time: float) -> None:
    s = _validate_finite_number(start_time, "start_time")
    e = _validate_finite_number(end_time, "end_time")
    if s < 0.0:
        raise ValueError(f"start_time must be >= 0, got {s}")
    if e <= s:
        raise ValueError(f"end_time ({e}) must be strictly greater than start_time ({s})")


def _validate_threshold(value: float, name: str) -> float:
    v = _validate_finite_number(value, name)
    if not (0.0 < v <= 1.0):
        raise ValueError(f"{name} must be in (0, 1], got {v}")
    return v


def _parse_timestamp_seconds(raw: Any, field_name: str) -> float:
    """Parse numeric seconds or iOS Core/AI SessionTimelineTimestamp objects."""
    if isinstance(raw, Mapping):
        if "seconds" in raw:
            return _validate_finite_number(raw["seconds"], f"{field_name}.seconds")
        if "microseconds" in raw:
            us = _validate_finite_number(raw["microseconds"], f"{field_name}.microseconds")
            return us / 1_000_000.0
    return _validate_finite_number(raw, field_name)


def _extract_start_end(raw: Mapping[str, Any]) -> tuple[float, float]:
    start_raw = raw.get("start_time", raw.get("start", raw.get("startTime")))
    end_raw = raw.get("end_time", raw.get("end", raw.get("endTime")))
    if start_raw is None or end_raw is None:
        raise ValueError(
            f"Segment must include start_time/end_time (or start/end or startTime/endTime): {raw!r}"
        )
    return (
        _parse_timestamp_seconds(start_raw, "start_time"),
        _parse_timestamp_seconds(end_raw, "end_time"),
    )


def coerce_rally(item: RallySegment | Mapping[str, Any]) -> RallySegment:
    if isinstance(item, RallySegment):
        return item
    if not isinstance(item, Mapping):
        raise ValueError(f"Unsupported rally item type: {type(item).__name__}")
    start, end = _extract_start_end(item)
    conf_raw = item.get("confidence")
    if conf_raw is None:
        score_raw = item.get("score")
        if score_raw is not None and not isinstance(score_raw, Mapping):
            conf_raw = score_raw
    conf = _validate_finite_number(conf_raw, "confidence") if conf_raw is not None else None
    return RallySegment(
        start_time=start,
        end_time=end,
        rally_id=item.get("rally_id", item.get("id")),
        confidence=conf,
        strokes=item.get("strokes"),
        winner=item.get("winner", item.get("scorer")),
        reason=item.get("reason"),
    )


def coerce_highlight(
    item: HighlightSegment | Mapping[str, Any],
    *,
    default_confidence: float = 1.0,
) -> HighlightSegment:
    if isinstance(item, HighlightSegment):
        return item
    if not isinstance(item, Mapping):
        raise ValueError(f"Unsupported highlight item type: {type(item).__name__}")
    start, end = _extract_start_end(item)
    conf_raw = item.get("confidence", item.get("score"))
    conf = (
        _validate_finite_number(conf_raw, "confidence")
        if conf_raw is not None
        else default_confidence
    )
    hl_type = item.get(
        "highlight_type",
        item.get("type", item.get("reason", item.get("title"))),
    )
    return HighlightSegment(
        start_time=start,
        end_time=end,
        confidence=conf,
        highlight_type=str(hl_type) if hl_type is not None else None,
        user_marked=item.get("user_marked"),
        ai_recommended=item.get("ai_recommended"),
    )


def temporal_iou(
    seg_a: RallySegment | HighlightSegment | tuple[float, float],
    seg_b: RallySegment | HighlightSegment | tuple[float, float],
) -> float:
    """Compute 1D temporal Intersection-over-Union (tIoU) for two intervals."""
    if isinstance(seg_a, tuple):
        a_start, a_end = seg_a
        _validate_interval(a_start, a_end)
    else:
        a_start, a_end = seg_a.start_time, seg_a.end_time

    if isinstance(seg_b, tuple):
        b_start, b_end = seg_b
        _validate_interval(b_start, b_end)
    else:
        b_start, b_end = seg_b.start_time, seg_b.end_time

    inter = max(0.0, min(a_end, b_end) - max(a_start, b_start))
    if inter <= 0.0:
        return 0.0
    union = (a_end - a_start) + (b_end - b_start) - inter
    return inter / union if union > 0.0 else 0.0


def evaluate_rally_segmentation(
    ground_truth: Sequence[RallySegment | Mapping[str, Any]],
    predictions: Sequence[RallySegment | Mapping[str, Any]],
    *,
    tiou_threshold: float = 0.5,
) -> dict[str, Any]:
    """Evaluate rally segmentation precision, recall, and F1 via 1-to-1 tIoU matching.

    Matching rule:
      - Compute pairwise tIoU between every predicted rally and ground-truth rally.
      - Keep candidate pairs with tIoU >= tiou_threshold.
      - Sort deterministically by (-tIoU, pred_idx, gt_idx) and greedily assign 1-to-1.
      - Empty sets safely return precision=0.0, recall=0.0, f1=0.0 (never 1.0, so an
        empty dataset can never falsely pass a release gate).
    """
    threshold = _validate_threshold(tiou_threshold, "tiou_threshold")
    gts = [coerce_rally(g) for g in ground_truth]
    preds = [coerce_rally(p) for p in predictions]

    candidate_pairs: list[tuple[float, int, int]] = []
    for p_idx, pred in enumerate(preds):
        for g_idx, gt in enumerate(gts):
            score = temporal_iou(pred, gt)
            if score >= threshold:
                candidate_pairs.append((score, p_idx, g_idx))

    candidate_pairs.sort(key=lambda pair: (-pair[0], pair[1], pair[2]))

    matched_preds: set[int] = set()
    matched_gts: set[int] = set()
    matches: list[dict[str, Any]] = []

    for score, p_idx, g_idx in candidate_pairs:
        if p_idx in matched_preds or g_idx in matched_gts:
            continue
        matched_preds.add(p_idx)
        matched_gts.add(g_idx)
        pred = preds[p_idx]
        gt = gts[g_idx]
        start_err = abs(pred.start_time - gt.start_time)
        end_err = abs(pred.end_time - gt.end_time)
        boundary_err = (start_err + end_err) / 2.0
        matches.append(
            {
                "pred_index": p_idx,
                "gt_index": g_idx,
                "gt_rally_id": gt.rally_id,
                "pred_rally_id": pred.rally_id,
                "pred_start_time": pred.start_time,
                "pred_end_time": pred.end_time,
                "gt_start_time": gt.start_time,
                "gt_end_time": gt.end_time,
                "tiou": round(score, 6),
                "start_error_sec": round(start_err, 6),
                "end_error_sec": round(end_err, 6),
                "boundary_error_sec": round(boundary_err, 6),
            }
        )

    false_positives: list[dict[str, Any]] = []
    for p_idx, pred in enumerate(preds):
        if p_idx in matched_preds:
            continue
        best_gt_tiou = max((temporal_iou(pred, gt) for gt in gts), default=0.0)
        false_positives.append(
            {
                "pred_index": p_idx,
                "pred_rally_id": pred.rally_id,
                "start_time": pred.start_time,
                "end_time": pred.end_time,
                "best_gt_tiou": round(best_gt_tiou, 6),
            }
        )

    false_negatives: list[dict[str, Any]] = []
    for g_idx, gt in enumerate(gts):
        if g_idx in matched_gts:
            continue
        best_pred_tiou = max((temporal_iou(pred, gt) for pred in preds), default=0.0)
        false_negatives.append(
            {
                "gt_index": g_idx,
                "gt_rally_id": gt.rally_id,
                "start_time": gt.start_time,
                "end_time": gt.end_time,
                "best_pred_tiou": round(best_pred_tiou, 6),
            }
        )

    tp = len(matches)
    fp = len(preds) - tp
    fn = len(gts) - tp

    precision = tp / (tp + fp) if (tp + fp) > 0 else 0.0
    recall = tp / (tp + fn) if (tp + fn) > 0 else 0.0
    f1 = (2.0 * precision * recall / (precision + recall)) if (precision + recall) > 0 else 0.0
    mean_tiou = (sum(m["tiou"] for m in matches) / tp) if tp > 0 else 0.0
    mean_start_err = (
        round(sum(m["start_error_sec"] for m in matches) / tp, 6) if tp > 0 else None
    )
    mean_end_err = (
        round(sum(m["end_error_sec"] for m in matches) / tp, 6) if tp > 0 else None
    )
    mean_boundary_err = (
        round(sum(m["boundary_error_sec"] for m in matches) / tp, 6) if tp > 0 else None
    )

    return {
        "tiou_threshold": threshold,
        "ground_truth_count": len(gts),
        "prediction_count": len(preds),
        "tp": tp,
        "fp": fp,
        "fn": fn,
        "precision": round(precision, 6),
        "recall": round(recall, 6),
        "f1": round(f1, 6),
        "mean_matched_tiou": round(mean_tiou, 6),
        "mean_start_error_sec": mean_start_err,
        "mean_end_error_sec": mean_end_err,
        "mean_boundary_error_sec": mean_boundary_err,
        "is_empty": len(gts) == 0 and len(preds) == 0,
        "matches": matches,
        "false_positives": false_positives,
        "false_negatives": false_negatives,
    }


def evaluate_highlight_precision_at_k(
    ground_truth: Sequence[HighlightSegment | Mapping[str, Any]],
    predictions: Sequence[HighlightSegment | Mapping[str, Any]],
    *,
    k: int = 5,
    tiou_threshold: float = 0.3,
    duplicate_tiou_threshold: float = 0.5,
    require_type_match: bool = False,
) -> dict[str, Any]:
    """Evaluate highlight Precision@K using ranked 1-to-1 temporal IoU matching.

    Matching rule:
      - Sort predictions by (-confidence, start_time, end_time, original_index).
      - Inspect only top-K predictions.
      - Match each top-K prediction greedily to the highest-tIoU UNMATCHED ground-truth
        highlight with tIoU >= tiou_threshold (and matching highlight_type if enabled).
      - Strict 1-to-1 matching prevents duplicate predictions of the same highlight from
        inflating Precision@K.
      - Precision@K = hit_count / k (standard IR fixed-K denominator, preventing gaming
        by emitting only 1 easy highlight).
    """
    if isinstance(k, bool) or not isinstance(k, int) or k <= 0:
        raise ValueError(f"k must be a positive integer, got {k!r}")
    threshold = _validate_threshold(tiou_threshold, "tiou_threshold")
    dup_threshold = _validate_threshold(duplicate_tiou_threshold, "duplicate_tiou_threshold")

    gts = [coerce_highlight(g, default_confidence=1.0) for g in ground_truth]
    preds = [coerce_highlight(p, default_confidence=0.0) for p in predictions]

    ranked = sorted(
        enumerate(preds),
        key=lambda item: (-item[1].confidence, item[1].start_time, item[1].end_time, item[0]),
    )
    top_k = ranked[:k]

    matched_gts: set[int] = set()
    prior_preds: list[HighlightSegment] = []
    hits = 0
    type_matched_hits = 0
    duplicates = 0
    matched_tious: list[float] = []
    details: list[dict[str, Any]] = []

    for rank_pos, (orig_idx, pred) in enumerate(top_k, start=1):
        best_gt_idx: int | None = None
        best_gt_tiou = 0.0
        best_overall_tiou = 0.0
        overlaps_already_matched_gt = False

        for g_idx, gt in enumerate(gts):
            score = temporal_iou(pred, gt)
            if score > best_overall_tiou:
                best_overall_tiou = score
            if score < threshold:
                continue
            type_ok = (
                not require_type_match
                or (pred.highlight_type is not None and pred.highlight_type == gt.highlight_type)
            )
            if g_idx in matched_gts:
                if type_ok:
                    overlaps_already_matched_gt = True
                continue
            if type_ok and score > best_gt_tiou:
                best_gt_tiou = score
                best_gt_idx = g_idx

        overlaps_prior_pred = any(
            temporal_iou(pred, prev) >= dup_threshold for prev in prior_preds
        )

        if best_gt_idx is not None:
            matched_gts.add(best_gt_idx)
            hits += 1
            matched_tious.append(best_gt_tiou)
            gt_matched = gts[best_gt_idx]
            type_match = (
                pred.highlight_type is not None
                and gt_matched.highlight_type is not None
                and pred.highlight_type == gt_matched.highlight_type
            )
            if type_match:
                type_matched_hits += 1
            is_dup = overlaps_prior_pred
            if is_dup:
                duplicates += 1
            details.append(
                {
                    "rank": rank_pos,
                    "pred_index": orig_idx,
                    "start_time": pred.start_time,
                    "end_time": pred.end_time,
                    "confidence": pred.confidence,
                    "highlight_type": pred.highlight_type,
                    "hit": True,
                    "matched_gt_index": best_gt_idx,
                    "matched_gt_type": gt_matched.highlight_type,
                    "type_matched": type_match,
                    "tiou": round(best_gt_tiou, 6),
                    "is_duplicate": is_dup,
                }
            )
        else:
            is_dup = overlaps_prior_pred or overlaps_already_matched_gt
            if is_dup:
                duplicates += 1
            details.append(
                {
                    "rank": rank_pos,
                    "pred_index": orig_idx,
                    "start_time": pred.start_time,
                    "end_time": pred.end_time,
                    "confidence": pred.confidence,
                    "highlight_type": pred.highlight_type,
                    "hit": False,
                    "matched_gt_index": None,
                    "matched_gt_type": None,
                    "type_matched": False,
                    "tiou": round(best_overall_tiou, 6),
                    "is_duplicate": is_dup,
                }
            )
        prior_preds.append(pred)

    returned_count = len(top_k)
    precision_at_k = hits / k
    type_matched_precision_at_k = type_matched_hits / k
    matched_ratio_of_returned = (hits / returned_count) if returned_count > 0 else 0.0
    recall_at_k = (hits / len(gts)) if len(gts) > 0 else 0.0
    dedup_rate = (1.0 - (duplicates / returned_count)) if returned_count > 0 else 0.0
    mean_tiou = (sum(matched_tious) / hits) if hits > 0 else 0.0

    return {
        "k": k,
        "tiou_threshold": threshold,
        "duplicate_tiou_threshold": dup_threshold,
        "require_type_match": require_type_match,
        "ground_truth_count": len(gts),
        "total_prediction_count": len(preds),
        "returned_count": returned_count,
        "hit_count": hits,
        "type_matched_hit_count": type_matched_hits,
        "miss_count": returned_count - hits,
        "precision_at_k": round(precision_at_k, 6),
        "type_matched_precision_at_k": round(type_matched_precision_at_k, 6),
        "matched_ratio_of_returned": round(matched_ratio_of_returned, 6),
        "recall_at_k": round(recall_at_k, 6),
        "duplicate_count": duplicates,
        "dedup_rate": round(dedup_rate, 6),
        "mean_matched_tiou": round(mean_tiou, 6),
        "is_empty": len(gts) == 0 and len(preds) == 0,
        "top_k_details": details,
    }


def _evaluate_gate(
    *,
    metric_key: str,
    value: float | None,
    is_synthetic: bool,
    license_cleared: bool,
    session_count: int,
) -> dict[str, Any]:
    spec = DIRECTIVE_TARGETS[metric_key]
    target = float(spec["target"])

    if value is None:
        return {
            "metric": metric_key,
            "label": spec["label"],
            "unit": spec["unit"],
            "target": target,
            "value": None,
            "status": "not_evaluated",
            "metric_meets_threshold": False,
            "production_gate_passed": False,
            "ui_badge": BETA_BADGE,
            "gate_reason": spec["current_note"],
        }

    meets_threshold = value >= target
    if is_synthetic:
        gate_passed = False
        reason = "合成样例数据仅验证评测管线，非真实球场指标，保持「测试版」"
    elif not license_cleared:
        gate_passed = False
        reason = "数据集未完成商用授权确权（license_cleared != true），保持「测试版」"
    elif session_count <= 0:
        gate_passed = False
        reason = "评测集无有效场次，保持「测试版」"
    elif not meets_threshold:
        gate_passed = False
        reason = f"当前值 {value:.4f} 低于总指令 3.1 目标 {target:.2f}，保持「测试版」"
    else:
        gate_passed = True
        reason = f"真实确权球场数据达标（{value:.4f} >= {target:.2f}）"

    return {
        "metric": metric_key,
        "label": spec["label"],
        "unit": spec["unit"],
        "target": target,
        "value": round(value, 6),
        "status": "evaluated_synthetic" if is_synthetic else "evaluated_real",
        "metric_meets_threshold": meets_threshold,
        "production_gate_passed": gate_passed,
        "ui_badge": PASS_BADGE if gate_passed else BETA_BADGE,
        "gate_reason": reason,
    }


def evaluate_dataset(
    ground_truth_payload: Mapping[str, Any],
    predictions_payload: Mapping[str, Any],
    *,
    rally_tiou: float = 0.5,
    highlight_k: int = 5,
    highlight_tiou: float = 0.3,
    duplicate_tiou: float = 0.5,
    require_highlight_type: bool = False,
) -> dict[str, Any]:
    """Evaluate a multi-session dataset for Rally F1 & Highlight Precision@K.

    Propagates synthetic/license flags strictly so synthetic fixtures are always
    explicitly flagged and can never clear the Directive 3.1 production gate.
    """
    is_synthetic = bool(
        ground_truth_payload.get("is_synthetic", False)
        or predictions_payload.get("is_synthetic", False)
    )
    license_cleared = bool(ground_truth_payload.get("license_cleared", False)) and not is_synthetic

    gt_sessions_raw = ground_truth_payload.get("sessions", [])
    pred_sessions_raw = predictions_payload.get("sessions", [])

    gt_by_id = {str(s["session_id"]): s for s in gt_sessions_raw}
    pred_by_id = {str(s["session_id"]): s for s in pred_sessions_raw}
    all_session_ids = sorted(set(gt_by_id.keys()) | set(pred_by_id.keys()))

    evaluated_tasks_raw = predictions_payload.get("evaluated_tasks")
    if evaluated_tasks_raw is None:
        evaluated_tasks = {"rally_segmentation", "highlight_detection"}
    else:
        evaluated_tasks = {str(t) for t in evaluated_tasks_raw}

    per_session: list[dict[str, Any]] = []
    total_tp = total_fp = total_fn = 0
    total_gt_rallies = total_pred_rallies = 0
    rally_f1_list: list[float] = []
    matched_rally_tious: list[float] = []
    matched_start_errors: list[float] = []
    matched_end_errors: list[float] = []
    matched_boundary_errors: list[float] = []

    total_hl_hits = 0
    total_hl_returned = 0
    total_hl_gt = 0
    total_hl_dups = 0
    total_hl_type_hits = 0
    hl_p_at_k_list: list[float] = []

    for sid in all_session_ids:
        gt_s = gt_by_id.get(sid, {})
        pred_s = pred_by_id.get(sid, {})

        rally_res = evaluate_rally_segmentation(
            gt_s.get("rallies", []),
            pred_s.get("rallies", []),
            tiou_threshold=rally_tiou,
        )
        hl_res = evaluate_highlight_precision_at_k(
            gt_s.get("highlights", []),
            pred_s.get("highlights", []),
            k=highlight_k,
            tiou_threshold=highlight_tiou,
            duplicate_tiou_threshold=duplicate_tiou,
            require_type_match=require_highlight_type,
        )

        total_tp += rally_res["tp"]
        total_fp += rally_res["fp"]
        total_fn += rally_res["fn"]
        total_gt_rallies += rally_res["ground_truth_count"]
        total_pred_rallies += rally_res["prediction_count"]
        rally_f1_list.append(rally_res["f1"])
        for match in rally_res["matches"]:
            matched_rally_tious.append(match["tiou"])
            matched_start_errors.append(match["start_error_sec"])
            matched_end_errors.append(match["end_error_sec"])
            matched_boundary_errors.append(match["boundary_error_sec"])

        total_hl_hits += hl_res["hit_count"]
        total_hl_returned += hl_res["returned_count"]
        total_hl_gt += hl_res["ground_truth_count"]
        total_hl_dups += hl_res["duplicate_count"]
        total_hl_type_hits += hl_res["type_matched_hit_count"]
        hl_p_at_k_list.append(hl_res["precision_at_k"])

        per_session.append(
            {
                "session_id": sid,
                "match_type": gt_s.get("match_type", pred_s.get("match_type", "unknown")),
                "duration_sec": gt_s.get("duration_sec", pred_s.get("duration_sec")),
                "rally_segmentation": rally_res,
                "highlight_detection": hl_res,
            }
        )

    session_count = len(all_session_ids)
    micro_precision = total_tp / (total_tp + total_fp) if (total_tp + total_fp) > 0 else 0.0
    micro_recall = total_tp / (total_tp + total_fn) if (total_tp + total_fn) > 0 else 0.0
    micro_f1 = (
        2.0 * micro_precision * micro_recall / (micro_precision + micro_recall)
        if (micro_precision + micro_recall) > 0
        else 0.0
    )
    macro_f1 = (sum(rally_f1_list) / session_count) if session_count > 0 else 0.0
    mean_rally_tiou = (
        sum(matched_rally_tious) / len(matched_rally_tious) if matched_rally_tious else 0.0
    )
    mean_start_err = (
        round(sum(matched_start_errors) / len(matched_start_errors), 6)
        if matched_start_errors
        else None
    )
    mean_end_err = (
        round(sum(matched_end_errors) / len(matched_end_errors), 6)
        if matched_end_errors
        else None
    )
    mean_boundary_err = (
        round(sum(matched_boundary_errors) / len(matched_boundary_errors), 6)
        if matched_boundary_errors
        else None
    )

    mean_hl_p_at_k = (sum(hl_p_at_k_list) / session_count) if session_count > 0 else 0.0
    mean_hl_type_p_at_k = (
        total_hl_type_hits / (session_count * highlight_k) if session_count > 0 else 0.0
    )
    overall_hl_recall_at_k = (total_hl_hits / total_hl_gt) if total_hl_gt > 0 else 0.0
    overall_hl_dedup_rate = (
        1.0 - (total_hl_dups / total_hl_returned) if total_hl_returned > 0 else 0.0
    )

    scorecard = [
        _evaluate_gate(
            metric_key="court_calibration_coverage",
            value=None,
            is_synthetic=is_synthetic,
            license_cleared=license_cleared,
            session_count=session_count,
        ),
        _evaluate_gate(
            metric_key="player_detection_map",
            value=None,
            is_synthetic=is_synthetic,
            license_cleared=license_cleared,
            session_count=session_count,
        ),
        _evaluate_gate(
            metric_key="shuttlecock_detection_recall",
            value=None,
            is_synthetic=is_synthetic,
            license_cleared=license_cleared,
            session_count=session_count,
        ),
        _evaluate_gate(
            metric_key="rally_segmentation_f1",
            value=micro_f1 if "rally_segmentation" in evaluated_tasks else None,
            is_synthetic=is_synthetic,
            license_cleared=license_cleared,
            session_count=session_count,
        ),
        _evaluate_gate(
            metric_key="highlight_precision_at_5",
            value=(
                mean_hl_p_at_k
                if (highlight_k == 5 and "highlight_detection" in evaluated_tasks)
                else None
            ),
            is_synthetic=is_synthetic,
            license_cleared=license_cleared,
            session_count=session_count,
        ),
    ]

    synthetic_warning = (
        "本报告所有数值均来自人工构造的合成标注与模拟预测，仅用于验证评测管线计算逻辑与可复现性，严禁冒充真实球场 AI 指标。"
        if is_synthetic
        else None
    )

    return {
        "schema_version": "kwils-ai-eval-report-v1",
        "dataset": {
            "dataset_id": ground_truth_payload.get("dataset_id", "unknown"),
            "dataset_name": ground_truth_payload.get("dataset_name", "unnamed"),
            "is_synthetic": is_synthetic,
            "data_origin": (
                "synthetic_fixture"
                if is_synthetic
                else ground_truth_payload.get("data_origin", "real_court")
            ),
            "license_cleared": license_cleared,
            "real_court_benchmark": not is_synthetic,
            "session_count": session_count,
            "prediction_source": predictions_payload.get("model_name", "unknown"),
            "prediction_version": predictions_payload.get("model_version", "unknown"),
        },
        "warning": synthetic_warning,
        "thresholds": {
            "rally_tiou": rally_tiou,
            "highlight_k": highlight_k,
            "highlight_tiou": highlight_tiou,
            "duplicate_tiou": duplicate_tiou,
            "require_highlight_type": require_highlight_type,
        },
        "formulas": {
            "rally_segmentation_f1": "1-to-1 greedy matching by descending tIoU (tIoU >= rally_tiou); micro-F1 = 2*TP / (2*TP + FP + FN)",
            "highlight_precision_at_5": "top-K ranked by descending confidence, 1-to-1 tIoU >= highlight_tiou; P@K = hit_count / K averaged across sessions",
        },
        "summary": {
            "rally_segmentation": {
                "ground_truth_count": total_gt_rallies,
                "prediction_count": total_pred_rallies,
                "tp": total_tp,
                "fp": total_fp,
                "fn": total_fn,
                "precision": round(micro_precision, 6),
                "recall": round(micro_recall, 6),
                "f1_micro": round(micro_f1, 6),
                "f1_macro": round(macro_f1, 6),
                "mean_matched_tiou": round(mean_rally_tiou, 6),
                "mean_start_error_sec": mean_start_err,
                "mean_end_error_sec": mean_end_err,
                "mean_boundary_error_sec": mean_boundary_err,
            },
            "highlight_detection": {
                "k": highlight_k,
                "ground_truth_count": total_hl_gt,
                "returned_count": total_hl_returned,
                "hit_count": total_hl_hits,
                "duplicate_count": total_hl_dups,
                "precision_at_k": round(mean_hl_p_at_k, 6),
                "type_matched_precision_at_k": round(mean_hl_type_p_at_k, 6),
                "recall_at_k": round(overall_hl_recall_at_k, 6),
                "dedup_rate": round(overall_hl_dedup_rate, 6),
            },
        },
        "directive_scorecard": scorecard,
        "overall_gate_passed": all(item["production_gate_passed"] for item in scorecard),
        "overall_release_badge": (
            PASS_BADGE if all(item["production_gate_passed"] for item in scorecard) else BETA_BADGE
        ),
        "per_session": per_session,
    }
