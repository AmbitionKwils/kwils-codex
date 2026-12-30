"""Explainable, pure-Python ranking baseline for badminton rally highlights.

This is a configurable rule baseline, not a trained model or measured quality
claim. Reasons are emitted only when their supporting input fields exist.
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Any, Mapping, Sequence


@dataclass(frozen=True)
class HighlightRankingConfig:
    """Tunable v1 weights and thresholds; see docs/HIGHLIGHT_RANKING_BASELINE.md."""

    critical_point_weight: float = 100.0
    comeback_weight: float = 70.0
    long_rally_weight: float = 20.0
    long_strokes_weight: float = 10.0
    duration_weight: float = 30.0
    long_rally_duration_sec: float = 12.0
    long_rally_strokes: int = 12
    duration_score_cap_sec: float = 30.0

    def __post_init__(self) -> None:
        weights = (
            self.critical_point_weight,
            self.comeback_weight,
            self.long_rally_weight,
            self.long_strokes_weight,
            self.duration_weight,
        )
        if any(not math.isfinite(weight) or weight < 0 for weight in weights):
            raise ValueError("ranking weights must be finite and >= 0")
        if not math.isfinite(self.long_rally_duration_sec) or self.long_rally_duration_sec <= 0:
            raise ValueError("long_rally_duration_sec must be finite and > 0")
        if isinstance(self.long_rally_strokes, bool) or self.long_rally_strokes < 1:
            raise ValueError("long_rally_strokes must be >= 1")
        if not math.isfinite(self.duration_score_cap_sec) or self.duration_score_cap_sec <= 0:
            raise ValueError("duration_score_cap_sec must be finite and > 0")


DEFAULT_CONFIG = HighlightRankingConfig()
_CRITICAL_TAGS = frozenset({"game_point", "match_point", "deuce", "interval_point", "clutch"})


def _number(value: Any) -> float | None:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    number = float(value)
    return number if math.isfinite(number) and number >= 0 else None


def _duration(rally: Mapping[str, Any]) -> float | None:
    explicit = _number(rally.get("duration_sec"))
    if explicit is not None:
        return explicit
    start = _number(rally.get("start_time"))
    end = _number(rally.get("end_time"))
    if start is not None and end is not None and end >= start:
        return end - start
    return None


def _stroke_count(rally: Mapping[str, Any]) -> int | None:
    count = rally.get("stroke_count")
    if isinstance(count, int) and not isinstance(count, bool) and count >= 0:
        return count
    strokes = rally.get("strokes")
    return len(strokes) if isinstance(strokes, (list, tuple)) else None


def _is_critical(rally: Mapping[str, Any]) -> bool:
    if rally.get("is_critical_point") is True:
        return True
    tags = rally.get("critical_point_tags")
    if isinstance(tags, (list, tuple, set, frozenset)):
        return any(tag in _CRITICAL_TAGS for tag in tags if isinstance(tag, str))
    context = rally.get("context")
    return isinstance(context, Mapping) and any(
        context.get(key) is True for key in ("is_game_point", "is_match_point")
    )


def _is_comeback(rally: Mapping[str, Any]) -> bool:
    scorer = rally.get("scorer")
    score = rally.get("score")
    if scorer not in {"A", "B"} or not isinstance(score, Mapping):
        return False
    before, after = score.get("before"), score.get("after")
    if not isinstance(before, Mapping) or not isinstance(after, Mapping):
        return False
    scorer_before = _number(before.get(scorer))
    opponent_before = _number(before.get("B" if scorer == "A" else "A"))
    scorer_after = _number(after.get(scorer))
    opponent_after = _number(after.get("B" if scorer == "A" else "A"))
    return (
        scorer_before is not None
        and opponent_before is not None
        and scorer_after is not None
        and opponent_after is not None
        and scorer_before < opponent_before
        and scorer_after >= opponent_after
    )


def rank_highlight_candidates(
    rallies: Sequence[Mapping[str, Any]],
    config: HighlightRankingConfig = DEFAULT_CONFIG,
) -> list[dict[str, Any]]:
    """Return rallies sorted by explainable priority, preserving source fields.

    The output includes only `rally_id` when supplied, the computed score, and
    evidence-backed reason tags. Original input order breaks score ties.
    """
    ranked: list[tuple[float, int, dict[str, Any]]] = []
    for source_order, rally in enumerate(rallies):
        if not isinstance(rally, Mapping):
            raise ValueError(f"rallies[{source_order}] must be a mapping")
        score = 0.0
        reasons: list[str] = []
        duration = _duration(rally)
        strokes = _stroke_count(rally)

        if _is_critical(rally):
            score += config.critical_point_weight
            reasons.append("critical_point")
        if _is_comeback(rally):
            score += config.comeback_weight
            reasons.append("comeback")
        if duration is not None:
            score += config.duration_weight * min(duration / config.duration_score_cap_sec, 1.0)
            if duration >= config.long_rally_duration_sec:
                score += config.long_rally_weight
                reasons.append("long_rally")
        if strokes is not None and strokes >= config.long_rally_strokes:
            score += config.long_strokes_weight
            reasons.append("many_strokes")

        candidate: dict[str, Any] = {
            "rally": dict(rally),
            "score": round(score, 6),
            "reasons": reasons,
        }
        if "rally_id" in rally:
            candidate["rally_id"] = rally["rally_id"]
        ranked.append((score, source_order, candidate))

    ranked.sort(key=lambda item: (-item[0], item[1]))
    return [
        {**candidate, "rank": rank}
        for rank, (_, _, candidate) in enumerate(ranked, start=1)
    ]
