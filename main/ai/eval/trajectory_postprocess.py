"""Pure-Python post-processing baseline for per-frame shuttlecock detections.

This is a test-only algorithm baseline. Its parameters are not calibrated on
real footage and its output is not a measured accuracy or court-performance claim.
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Sequence


@dataclass(frozen=True)
class TrajectoryPoint:
    frame: int
    x: float | None
    y: float | None
    confidence: float | None
    interpolated: bool = False


@dataclass(frozen=True)
class TrajectoryQuality:
    raw_detections: int
    retained_detections: int
    interpolated_frames: int
    outlier_detections: int
    low_confidence_detections: int
    frame_count: int
    coverage: float


@dataclass(frozen=True)
class TrajectoryResult:
    points: tuple[TrajectoryPoint, ...]
    quality: TrajectoryQuality


@dataclass(frozen=True)
class TrajectoryPostprocessConfig:
    min_confidence: float = 0.25
    max_gap_frames: int = 2
    max_speed_pixels_per_frame: float = 80.0
    smoothing_window: int = 3

    def __post_init__(self) -> None:
        if not math.isfinite(self.min_confidence) or not 0.0 <= self.min_confidence <= 1.0:
            raise ValueError("min_confidence must be finite and in [0, 1]")
        if isinstance(self.max_gap_frames, bool) or not isinstance(self.max_gap_frames, int) or self.max_gap_frames < 0:
            raise ValueError("max_gap_frames must be an integer >= 0")
        if not math.isfinite(self.max_speed_pixels_per_frame) or self.max_speed_pixels_per_frame <= 0:
            raise ValueError("max_speed_pixels_per_frame must be finite and > 0")
        if isinstance(self.smoothing_window, bool) or not isinstance(self.smoothing_window, int) or self.smoothing_window < 1:
            raise ValueError("smoothing_window must be an integer >= 1")


DEFAULT_CONFIG = TrajectoryPostprocessConfig()
Detection = tuple[int, float, float, float] | None


def _finite(value: object, name: str) -> float:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        raise ValueError(f"{name} must be a finite number")
    result = float(value)
    if not math.isfinite(result):
        raise ValueError(f"{name} must be finite")
    return result


def postprocess_trajectory(
    detections: Sequence[Detection],
    config: TrajectoryPostprocessConfig = DEFAULT_CONFIG,
) -> TrajectoryResult:
    """Clean detections and return a dense frame-indexed trajectory.

    A ``None`` row denotes one missed frame and is assigned the next frame
    number (starting at zero). Explicit rows are ``(frame, x, y, confidence)``.
    Explicit frame numbers must be non-negative, strictly increasing integers.
    Missing frames between explicit rows are also represented in output.
    Long gaps remain ``x=y=None``; they are never extrapolated.
    """
    parsed: dict[int, tuple[float, float, float] | None] = {}
    last_frame: int | None = None
    raw_count = 0
    low_confidence = 0
    for index, detection in enumerate(detections):
        if detection is None:
            frame = 0 if last_frame is None else last_frame + 1
            parsed[frame] = None
            last_frame = frame
            continue
        if not isinstance(detection, tuple) or len(detection) != 4:
            raise ValueError(f"detections[{index}] must be None or a (frame, x, y, confidence) tuple")
        frame_raw, x_raw, y_raw, confidence_raw = detection
        if isinstance(frame_raw, bool) or not isinstance(frame_raw, int) or frame_raw < 0:
            raise ValueError(f"detections[{index}].frame must be a non-negative integer")
        frame = frame_raw
        if last_frame is not None and frame <= last_frame:
            raise ValueError("detection frame numbers must be strictly increasing")
        x, y, confidence = (_finite(x_raw, "x"), _finite(y_raw, "y"), _finite(confidence_raw, "confidence"))
        if not 0.0 <= confidence <= 1.0:
            raise ValueError("confidence must be in [0, 1]")
        raw_count += 1
        if confidence < config.min_confidence:
            parsed[frame] = None
            low_confidence += 1
        else:
            parsed[frame] = (x, y, confidence)
        last_frame = frame

    if not parsed:
        return TrajectoryResult((), TrajectoryQuality(0, 0, 0, 0, 0, 0, 0.0))

    # Drop detections whose step from the last retained observation exceeds the
    # configured image-space speed. This is a heuristic, not a physical model.
    outliers = 0
    retained: dict[int, tuple[float, float, float] | None] = {}
    last_good: tuple[int, float, float, float] | None = None
    for frame, value in sorted(parsed.items()):
        if value is None:
            retained[frame] = None
            continue
        x, y, confidence = value
        if last_good is not None:
            prev_frame, prev_x, prev_y, _ = last_good
            speed = math.hypot(x - prev_x, y - prev_y) / (frame - prev_frame)
            if speed > config.max_speed_pixels_per_frame:
                retained[frame] = None
                outliers += 1
                continue
        retained[frame] = value
        last_good = (frame, x, y, confidence)

    start, end = min(retained), max(retained)
    dense: dict[int, tuple[float, float, float] | None] = {
        frame: retained.get(frame) for frame in range(start, end + 1)
    }
    interpolated = 0
    observed_frames = [frame for frame, value in dense.items() if value is not None]
    for left, right in zip(observed_frames, observed_frames[1:]):
        gap = right - left - 1
        if gap < 1 or gap > config.max_gap_frames:
            continue
        left_value, right_value = dense[left], dense[right]
        assert left_value is not None and right_value is not None
        for frame in range(left + 1, right):
            ratio = (frame - left) / (right - left)
            dense[frame] = (
                left_value[0] + (right_value[0] - left_value[0]) * ratio,
                left_value[1] + (right_value[1] - left_value[1]) * ratio,
                min(left_value[2], right_value[2]),
            )
            interpolated += 1

    smoothed = _smooth(dense, config.smoothing_window)
    retained_count = sum(value is not None for value in retained.values())
    frame_count = end - start + 1
    covered = retained_count + interpolated
    quality = TrajectoryQuality(
        raw_detections=raw_count,
        retained_detections=retained_count,
        interpolated_frames=interpolated,
        outlier_detections=outliers,
        low_confidence_detections=low_confidence,
        frame_count=frame_count,
        coverage=covered / frame_count if frame_count else 0.0,
    )
    points = tuple(
        TrajectoryPoint(
            frame=frame,
            x=value[0] if value is not None else None,
            y=value[1] if value is not None else None,
            confidence=value[2] if value is not None else None,
            interpolated=value is not None and retained.get(frame) is None,
        )
        for frame, value in sorted(smoothed.items())
    )
    return TrajectoryResult(points, quality)


def _smooth(
    values: dict[int, tuple[float, float, float] | None], window: int
) -> dict[int, tuple[float, float, float] | None]:
    """Centered moving mean within valid segments; gaps remain hard boundaries."""
    if window == 1:
        return dict(values)
    radius = window // 2
    output: dict[int, tuple[float, float, float] | None] = {}
    segment_start = min(values)
    segment_end = max(values)
    segment_bounds: dict[int, tuple[int, int]] = {}
    for frame in range(segment_start, segment_end + 1):
        if values[frame] is None:
            continue
        left, right = frame, frame
        while left > segment_start and values[left - 1] is not None:
            left -= 1
        while right < segment_end and values[right + 1] is not None:
            right += 1
        segment_bounds[frame] = (left, right)
    for frame, value in values.items():
        if value is None:
            output[frame] = None
            continue
        left, right = segment_bounds[frame]
        neighbors = [values[candidate] for candidate in range(max(left, frame - radius), min(right, frame + radius) + 1)]
        output[frame] = (
            sum(item[0] for item in neighbors) / len(neighbors),
            sum(item[1] for item in neighbors) / len(neighbors),
            value[2],
        )
    return output
