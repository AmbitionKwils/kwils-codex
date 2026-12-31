"""Single-camera shuttle hit candidates (测试版), using observed image motion only."""

from __future__ import annotations

import math
from collections import deque
from dataclasses import dataclass
from typing import Iterable
from uuid import UUID, uuid5

from .metrics import BETA_BADGE
from .trajectory_postprocess import DEFAULT_CONFIG, TrajectoryPoint


@dataclass(frozen=True)
class HitCandidate:
    frame: int
    timestamp_sec: float
    confidence: float | None
    reason: str
    badge: str = BETA_BADGE

    def replay_event(self, session_id: UUID) -> dict:
        """Export a detection from a single track aligned to master session zero."""
        return {
            "sessionId": str(session_id),
            "eventId": str(uuid5(session_id, f"trajectory-hit:{self.frame}")),
            "timestamp": {"microseconds": math.floor(self.timestamp_sec * 1_000_000)},
            "type": "shuttle_detected",
            "source": "shuttle_provider",
            "confidence": self.confidence,
            "metadata": {"hit_candidate": "trajectory_v1", "reason": self.reason},
        }


def detect_hits_from_trajectory(
    points: Iterable[TrajectoryPoint],
    *,
    fps: float,
    min_displacement_px: float = 2.0,
    min_interval_sec: float = 0.12,
) -> list[HitCandidate]:
    """Find abrupt turns and isolated displacement peaks on a constant-rate timeline.

    Confidence is the weakest supporting detection, unknown if any score is
    missing. It is not a calibrated probability of racket contact.
    """
    for name, value in (
        ("fps", fps),
        ("min_displacement_px", min_displacement_px),
        ("min_interval_sec", min_interval_sec),
    ):
        if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
            raise ValueError(f"{name} must be finite")
        if value < 0 or (value == 0 and name != "min_interval_sec"):
            raise ValueError(f"invalid {name}")

    hits: list[HitCandidate] = []
    window: deque[TrajectoryPoint] = deque(maxlen=4)
    last_frame = -1
    for point in points:
        frame = point.frame
        if isinstance(frame, bool) or not isinstance(frame, int) or frame <= last_frame:
            raise ValueError("frames must be non-negative, strictly increasing integers")
        if frame != last_frame + 1:
            window.clear()
        last_frame = frame
        if point.interpolated or point.x is None or point.y is None:
            window.clear()
            continue
        if not math.isfinite(point.x) or not math.isfinite(point.y):
            raise ValueError("coordinates must be finite")
        score = point.confidence
        if score is not None:
            if isinstance(score, bool) or not 0 <= score <= 1:
                raise ValueError("confidence must be in [0, 1]")
            if score < DEFAULT_CONFIG.min_confidence:
                window.clear()
                continue

        window.append(point)
        if len(window) < 3:
            continue
        a, b, c = window[-3], window[-2], window[-1]
        incoming = (b.x - a.x, b.y - a.y)
        outgoing = (c.x - b.x, c.y - b.y)
        before, after = math.hypot(*incoming), math.hypot(*outgoing)
        if min(before, after) < min_displacement_px:
            continue

        # A nonpositive dot product means a turn of at least 90 degrees.
        turn = incoming[0] * outgoing[0] + incoming[1] * outgoing[1] <= 0
        peak = False
        if len(window) == 4:
            prior = math.hypot(a.x - window[0].x, a.y - window[0].y)
            peak = prior >= min_displacement_px and before >= 2 * max(prior, after)
        if not (turn or peak):
            continue

        # Timestamp the turn vertex or the end of the peak displacement.
        support = window if peak and not turn else (a, b, c)
        scores = [p.confidence for p in support]
        confidence = None if None in scores else min(scores)
        reason = "direction_change" if turn else "displacement_peak"
        candidate = HitCandidate(b.frame, b.frame / fps, confidence, reason)
        if hits and (b.frame - hits[-1].frame) / fps < min_interval_sec:
            if (confidence or 0) > (hits[-1].confidence or 0):
                hits[-1] = candidate
        else:
            hits.append(candidate)
    return hits
