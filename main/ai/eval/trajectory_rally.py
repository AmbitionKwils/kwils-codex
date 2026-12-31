"""Trajectory-only rally candidates (测试版). No player or speed signals required."""

from __future__ import annotations

import math
from typing import Iterable

from .metrics import BETA_BADGE, RallySegment
from .trajectory_postprocess import TrajectoryPoint


def segment_rallies_from_trajectory(
    points: Iterable[TrajectoryPoint],
    *,
    fps: float,
    min_displacement_px: float = 2.0,
    max_gap_sec: float = 0.45,
    min_duration_sec: float = 2.0,
) -> list[RallySegment]:
    """Return half-open session intervals using zero-based constant-rate frames.

    Count only observed point pairs with sufficient image displacement. Short
    gaps may bridge activity but never extend the first or last moving pair.
    """
    for name, value in (
        ("fps", fps),
        ("min_displacement_px", min_displacement_px),
        ("max_gap_sec", max_gap_sec),
        ("min_duration_sec", min_duration_sec),
    ):
        if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
            raise ValueError(f"{name} must be finite")
        if value < 0 or (value == 0 and name != "max_gap_sec"):
            raise ValueError(f"invalid {name}")

    rallies: list[RallySegment] = []
    start: int | None = None
    end = -1
    moving_pairs = 0
    previous: tuple[int, float, float] | None = None
    last_frame = -1

    def finish() -> None:
        if start is not None and moving_pairs >= 2 and (end + 1 - start) / fps >= min_duration_sec:
            rallies.append(RallySegment(
                start_time=start / fps,
                end_time=(end + 1) / fps,
                rally_id=f"trajectory_{len(rallies) + 1}",
                reason=f"轨迹候选（{BETA_BADGE}）",
            ))

    for point in points:
        frame = point.frame
        if isinstance(frame, bool) or not isinstance(frame, int) or frame <= last_frame:
            raise ValueError("frames must be non-negative, strictly increasing integers")
        last_frame = frame
        if point.interpolated or point.x is None or point.y is None:
            continue
        if not math.isfinite(point.x) or not math.isfinite(point.y):
            raise ValueError("coordinates must be finite")

        if previous is not None:
            prior, x, y = previous
            # Never infer movement across a long disappearance.
            if (frame - prior - 1) / fps <= max_gap_sec and (
                math.hypot(point.x - x, point.y - y) >= min_displacement_px
            ):
                if start is not None and (prior - end - 1) / fps > max_gap_sec:
                    finish()
                    start = None
                if start is None:
                    start = prior
                    moving_pairs = 0
                moving_pairs += 1
                end = frame
        previous = frame, point.x, point.y

    finish()
    return rallies
