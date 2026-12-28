"""Pure-Python rule-based rally segmentation baseline for Kwils M3 Badminton AI.

Implements a reproducible, zero-AGPL (Python 3 stdlib only) signal-based rally
segmentation baseline operating on frame-level shuttle velocity index + player
motion telemetry (matching future Apple Vision + TrackNet MIT outputs).

Key design points:
  - Hysteresis 3-state machine (IDLE -> CANDIDATE -> ACTIVE -> IDLE):
      * Enter requires sustained active signal (`start_sustain_sec`) to reject
        stray ball-return tosses between points.
      * Start boundary is backdated to `candidate_start_t` (no lag bias).
      * Mid-rally shuttle occlusion (e.g. high clears leaving top of frame) is
        bridged by sustained player motion up to `max_shuttle_occlusion_sec`.
      * End boundary is trimmed back to `last_active_t + end_padding_sec` after
        `end_grace_sec` of inactivity (no overshoot bias).
  - Post-processing merges ultra-short fragmented gaps (`merge_gap_sec`) and
    filters transient blips shorter than `min_rally_duration_sec`.
  - All speed values are explicitly normalized estimated speed indices (NOT
    radar-measured km/h), obeying KWILS_MASTER_DIRECTIVE.md §3.1 honesty rules.

Also includes a deterministic seeded synthetic signal simulator strictly labeled
`is_synthetic=True` so the baseline and evaluation harness can be reproduced on
Linux before the 20 self-captured real-court matches arrive.
"""

from __future__ import annotations

import math
import random
from dataclasses import asdict, dataclass
from typing import Any, Mapping, Sequence

BASELINE_MODEL_NAME = "rally_signal_rule_baseline_v1"
BASELINE_MODEL_VERSION = "0.1.0-beta"
SIGNALS_SCHEMA_VERSION = "kwils-rally-signals-v1"
PREDICTIONS_SCHEMA_VERSION = "kwils-ai-eval-pred-v1"


@dataclass(frozen=True)
class SignalSample:
    """Single frame-level shuttle & player telemetry sample."""

    t: float
    shuttle_visible: bool
    shuttle_confidence: float
    shuttle_speed: float  # Estimated normalized court-units/sec index (NOT km/h)
    player_count: int
    player_motion: float  # Normalized aggregate player movement energy >= 0

    def __post_init__(self) -> None:
        if isinstance(self.t, bool) or not isinstance(self.t, (int, float)) or not math.isfinite(self.t) or self.t < 0.0:
            raise ValueError(f"sample.t must be finite and >= 0, got {self.t!r}")
        if not isinstance(self.shuttle_visible, bool):
            raise ValueError(f"shuttle_visible must be bool, got {self.shuttle_visible!r}")
        for name, val in (
            ("shuttle_confidence", self.shuttle_confidence),
            ("shuttle_speed", self.shuttle_speed),
            ("player_motion", self.player_motion),
        ):
            if isinstance(val, bool) or not isinstance(val, (int, float)) or not math.isfinite(val) or val < 0.0:
                raise ValueError(f"{name} must be finite and >= 0, got {val!r}")
        if self.shuttle_confidence > 1.0:
            raise ValueError(f"shuttle_confidence must be <= 1.0, got {self.shuttle_confidence!r}")
        if isinstance(self.player_count, bool) or not isinstance(self.player_count, int) or self.player_count < 0:
            raise ValueError(f"player_count must be non-negative int, got {self.player_count!r}")


@dataclass(frozen=True)
class RallyBaselineConfig:
    """Hyperparameters for the rule-based hysteresis rally segmenter."""

    min_players: int = 2
    min_shuttle_confidence: float = 0.45
    smoothing_window: int = 3
    shuttle_speed_enter: float = 0.55
    shuttle_speed_sustain: float = 0.30
    player_motion_enter: float = 0.38
    player_motion_sustain: float = 0.22
    start_sustain_sec: float = 0.8
    candidate_max_gap_sec: float = 0.45
    max_shuttle_occlusion_sec: float = 1.1
    end_grace_sec: float = 1.4
    merge_gap_sec: float = 2.0
    min_rally_duration_sec: float = 2.0
    start_padding_sec: float = 0.0
    end_padding_sec: float = 0.1

    def __post_init__(self) -> None:
        if self.min_players < 1:
            raise ValueError("min_players must be >= 1")
        if not (0.0 <= self.min_shuttle_confidence <= 1.0):
            raise ValueError("min_shuttle_confidence must be in [0, 1]")
        if self.smoothing_window < 1:
            raise ValueError("smoothing_window must be >= 1")
        if self.shuttle_speed_sustain > self.shuttle_speed_enter:
            raise ValueError("shuttle_speed_sustain must be <= shuttle_speed_enter")
        if self.player_motion_sustain > self.player_motion_enter:
            raise ValueError("player_motion_sustain must be <= player_motion_enter")
        if self.min_rally_duration_sec <= 0.0:
            raise ValueError("min_rally_duration_sec must be > 0")
        if self.end_grace_sec < 0.0 or self.merge_gap_sec < 0.0:
            raise ValueError("end_grace_sec and merge_gap_sec must be >= 0")


def _require_finite_float(value: Any, field_name: str) -> float:
    if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(float(value)):
        raise ValueError(f"{field_name} must be a finite number, got {value!r}")
    return float(value)


def _require_int(value: Any, field_name: str) -> int:
    if isinstance(value, bool) or not isinstance(value, int):
        raise ValueError(f"{field_name} must be an integer, got {value!r}")
    return value


def _require_bool(value: Any, field_name: str) -> bool:
    if not isinstance(value, bool):
        raise ValueError(f"{field_name} must be a boolean, got {value!r}")
    return value


def coerce_signal_samples(
    raw_samples: Sequence[SignalSample | Mapping[str, Any]],
) -> list[SignalSample]:
    """Convert raw signal dicts (supporting explicit speed or x/y positions) into SignalSamples."""
    samples: list[SignalSample] = []
    prev_xy: tuple[float, float, float] | None = None  # (t, x, y)

    for idx, item in enumerate(raw_samples):
        if isinstance(item, SignalSample):
            sample = item
        elif isinstance(item, Mapping):
            if "t" not in item:
                raise ValueError(f"Signal sample at index {idx} missing required field 't'")
            t_val = _require_finite_float(item["t"], f"frames[{idx}].t")
            visible_raw = item.get("shuttle_visible", item.get("visible", False))
            visible = _require_bool(visible_raw, f"frames[{idx}].shuttle_visible")
            conf_raw = item.get("shuttle_confidence", item.get("shuttle_conf", 1.0 if visible else 0.0))
            conf = _require_finite_float(conf_raw, f"frames[{idx}].shuttle_confidence")
            player_count = _require_int(item.get("player_count", 0), f"frames[{idx}].player_count")
            player_motion = _require_finite_float(item.get("player_motion", 0.0), f"frames[{idx}].player_motion")

            has_xy = (
                "shuttle_x" in item
                and "shuttle_y" in item
                and item["shuttle_x"] is not None
                and item["shuttle_y"] is not None
            )
            if "shuttle_speed" in item and item["shuttle_speed"] is not None:
                speed = _require_finite_float(item["shuttle_speed"], f"frames[{idx}].shuttle_speed")
                if visible and has_xy:
                    sx = _require_finite_float(item["shuttle_x"], f"frames[{idx}].shuttle_x")
                    sy = _require_finite_float(item["shuttle_y"], f"frames[{idx}].shuttle_y")
                    prev_xy = (t_val, sx, sy)
                elif not visible:
                    prev_xy = None
            elif visible and has_xy:
                sx = _require_finite_float(item["shuttle_x"], f"frames[{idx}].shuttle_x")
                sy = _require_finite_float(item["shuttle_y"], f"frames[{idx}].shuttle_y")
                if prev_xy is not None and t_val > prev_xy[0]:
                    dt = t_val - prev_xy[0]
                    speed = math.hypot(sx - prev_xy[1], sy - prev_xy[2]) / dt
                else:
                    speed = 0.0
                prev_xy = (t_val, sx, sy)
            else:
                speed = 0.0
                if not visible:
                    prev_xy = None

            sample = SignalSample(
                t=t_val,
                shuttle_visible=visible,
                shuttle_confidence=conf,
                shuttle_speed=speed,
                player_count=player_count,
                player_motion=player_motion,
            )
        else:
            raise ValueError(f"Unsupported signal sample at index {idx}: {type(item).__name__}")

        if samples and sample.t < samples[-1].t:
            raise ValueError(
                f"Signal timestamps must be monotonically non-decreasing: "
                f"index {idx} t={sample.t} < prev t={samples[-1].t}"
            )
        samples.append(sample)

    return samples


def _centered_moving_average(values: Sequence[float], window: int) -> list[float]:
    n = len(values)
    if n == 0 or window <= 1:
        return list(values)
    half = window // 2
    out: list[float] = []
    for i in range(n):
        lo = max(0, i - half)
        hi = min(n, i + half + 1)
        out.append(sum(values[lo:hi]) / (hi - lo))
    return out


def segment_rallies_from_signals(
    raw_samples: Sequence[SignalSample | Mapping[str, Any]],
    *,
    config: RallyBaselineConfig = RallyBaselineConfig(),
    duration_sec: float | None = None,
) -> list[dict[str, Any]]:
    """Segment badminton rallies purely from shuttle-velocity & player-motion signals.

    Never inspects any ground-truth annotations. Returns a list of predicted rally
    dicts directly compatible with `main/ai/eval/metrics.py`.
    """
    samples = coerce_signal_samples(raw_samples)
    if not samples:
        return []

    max_t = duration_sec if duration_sec is not None else samples[-1].t

    sustain_conf = config.min_shuttle_confidence * 0.8
    effective_speeds = [
        s.shuttle_speed if (s.shuttle_visible and s.shuttle_confidence >= sustain_conf) else 0.0
        for s in samples
    ]
    raw_motions = [s.player_motion for s in samples]

    smooth_speeds = _centered_moving_average(effective_speeds, config.smoothing_window)
    smooth_motions = _centered_moving_average(raw_motions, config.smoothing_window)

    # Per-frame state classification
    is_enter_flags: list[bool] = []
    is_active_flags: list[bool] = []
    last_reliable_shuttle_t: float | None = None

    for idx, sample in enumerate(samples):
        s_speed = smooth_speeds[idx]
        p_motion = smooth_motions[idx]
        players_ok = sample.player_count >= config.min_players

        shuttle_reliable = (
            sample.shuttle_visible
            and sample.shuttle_confidence >= config.min_shuttle_confidence
        )
        shuttle_active = shuttle_reliable and s_speed >= config.shuttle_speed_enter
        shuttle_sustain = (
            sample.shuttle_visible
            and sample.shuttle_confidence >= config.min_shuttle_confidence * 0.8
            and s_speed >= config.shuttle_speed_sustain
        )
        if shuttle_sustain:
            last_reliable_shuttle_t = sample.t

        recent_shuttle_bridge = (
            last_reliable_shuttle_t is not None
            and (sample.t - last_reliable_shuttle_t) <= config.max_shuttle_occlusion_sec
        )

        # Enter condition requires players present + strong shuttle or shuttle+player motion
        enter = players_ok and (
            (shuttle_active and p_motion >= config.player_motion_sustain)
            or (shuttle_sustain and p_motion >= config.player_motion_enter)
        )
        # Active sustain allows bridging brief mid-rally shuttle occlusion via high player motion
        active = players_ok and (
            shuttle_sustain
            or (p_motion >= config.player_motion_enter and recent_shuttle_bridge)
        )

        is_enter_flags.append(enter)
        is_active_flags.append(active)

    # 3-state hysteresis machine: IDLE -> CANDIDATE -> ACTIVE -> IDLE
    state = "IDLE"
    candidate_start_idx = 0
    candidate_last_active_idx = 0
    rally_start_idx = 0
    rally_last_active_idx = 0

    raw_segments: list[tuple[int, int]] = []  # (start_idx, end_idx inclusive)

    for idx, sample in enumerate(samples):
        t = sample.t
        enter = is_enter_flags[idx]
        active = is_active_flags[idx]

        if state == "IDLE":
            if enter:
                state = "CANDIDATE"
                candidate_start_idx = idx
                candidate_last_active_idx = idx
        elif state == "CANDIDATE":
            if active or enter:
                candidate_last_active_idx = idx
                if (t - samples[candidate_start_idx].t) >= config.start_sustain_sec:
                    state = "ACTIVE"
                    rally_start_idx = candidate_start_idx
                    rally_last_active_idx = idx
            else:
                if (t - samples[candidate_last_active_idx].t) > config.candidate_max_gap_sec:
                    state = "IDLE"
        else:  # ACTIVE
            if active or enter:
                rally_last_active_idx = idx
            else:
                if (t - samples[rally_last_active_idx].t) >= config.end_grace_sec:
                    raw_segments.append((rally_start_idx, rally_last_active_idx))
                    state = "IDLE"

    if state == "ACTIVE":
        raw_segments.append((rally_start_idx, rally_last_active_idx))

    if not raw_segments:
        return []

    # Merge adjacent segments separated by a short gap (reduces fragmentation on long clears)
    merged: list[tuple[int, int]] = [raw_segments[0]]
    for start_idx, end_idx in raw_segments[1:]:
        prev_start, prev_end = merged[-1]
        gap = samples[start_idx].t - samples[prev_end].t
        if gap <= config.merge_gap_sec:
            merged[-1] = (prev_start, end_idx)
        else:
            merged.append((start_idx, end_idx))

    # Filter short blips, compute boundary-trimmed intervals & heuristic confidence
    predictions: list[dict[str, Any]] = []
    rally_counter = 0

    for start_idx, end_idx in merged:
        seg_start = max(0.0, samples[start_idx].t - config.start_padding_sec)
        seg_end = min(max_t, samples[end_idx].t + config.end_padding_sec)
        if seg_end <= seg_start:
            continue
        duration = seg_end - seg_start
        if duration < config.min_rally_duration_sec:
            continue

        seg_slice = samples[start_idx : end_idx + 1]
        active_count = sum(1 for i in range(start_idx, end_idx + 1) if is_active_flags[i])
        active_ratio = active_count / len(seg_slice)
        visible_confs = [s.shuttle_confidence for s in seg_slice if s.shuttle_visible]
        mean_shuttle_conf = (sum(visible_confs) / len(visible_confs)) if visible_confs else 0.0
        peak_speed_idx = max((s.shuttle_speed for s in seg_slice), default=0.0)
        mean_motion = sum(s.player_motion for s in seg_slice) / len(seg_slice)
        dur_factor = min(1.0, duration / 6.0)

        confidence = round(
            max(0.0, min(1.0, 0.45 * mean_shuttle_conf + 0.35 * active_ratio + 0.20 * dur_factor)),
            4,
        )

        rally_counter += 1
        predictions.append(
            {
                "rally_id": f"pred_{rally_counter}",
                "start_time": round(seg_start, 3),
                "end_time": round(seg_end, 3),
                "confidence": confidence,
                "estimated_peak_speed_index": round(peak_speed_idx, 3),
                "mean_player_motion_index": round(mean_motion, 3),
                "active_frame_ratio": round(active_ratio, 4),
                "rule_version": BASELINE_MODEL_NAME,
            }
        )

    return predictions


def segment_dataset_from_signals(
    signals_payload: Mapping[str, Any],
    *,
    config: RallyBaselineConfig = RallyBaselineConfig(),
) -> dict[str, Any]:
    """Run the rally segmentation baseline across all sessions in a signals payload."""
    if not isinstance(signals_payload, Mapping):
        raise ValueError(f"signals payload must be a JSON object, got {type(signals_payload).__name__}")
    raw_sessions = signals_payload.get("sessions")
    if not isinstance(raw_sessions, list):
        raise ValueError("signals payload must include a 'sessions' list")

    is_synthetic = bool(signals_payload.get("is_synthetic", False))
    sessions_out: list[dict[str, Any]] = []

    for idx, sess in enumerate(raw_sessions):
        if not isinstance(sess, Mapping):
            raise ValueError(f"signals.sessions[{idx}] must be an object, got {type(sess).__name__}")
        if "session_id" not in sess or not isinstance(sess["session_id"], str) or not sess["session_id"].strip():
            raise ValueError(f"signals.sessions[{idx}].session_id must be a non-empty string")
        frames = sess.get("frames")
        if not isinstance(frames, list):
            raise ValueError(f"signals.sessions[{idx}].frames must be a list")
        duration_sec = sess.get("duration_sec")
        if duration_sec is not None:
            duration_sec = _require_finite_float(duration_sec, f"signals.sessions[{idx}].duration_sec")
            if duration_sec <= 0.0:
                raise ValueError(f"signals.sessions[{idx}].duration_sec must be > 0, got {duration_sec}")
        predicted_rallies = segment_rallies_from_signals(
            frames,
            config=config,
            duration_sec=duration_sec,
        )
        sessions_out.append(
            {
                "session_id": str(sess["session_id"]),
                "match_type": sess.get("match_type", "unknown"),
                "duration_sec": duration_sec,
                "rallies": predicted_rallies,
            }
        )

    warning = (
        "本预测结果基于合成球速/运动信号由纯规则基线生成，仅用于验证回合切分评测闭环，严禁冒充真实球场实测精度；发布门禁保持「测试版 / BLOCKED」。"
        if is_synthetic
        else "本预测结果由纯规则基线（rally_signal_rule_baseline_v1）生成，速度字段为归一化估算指数（非测速仪实测值）；需以真实确权评测集门禁结果为准。"
    )

    return {
        "schema_version": PREDICTIONS_SCHEMA_VERSION,
        "dataset_id": signals_payload.get("dataset_id", "unknown"),
        "is_synthetic": is_synthetic,
        "evaluated_tasks": ["rally_segmentation"],
        "model_name": BASELINE_MODEL_NAME,
        "model_version": (
            f"{BASELINE_MODEL_VERSION}-synthetic" if is_synthetic else BASELINE_MODEL_VERSION
        ),
        "baseline_config": asdict(config),
        "warning": warning,
        "sessions": sessions_out,
    }


def generate_synthetic_signals_for_dataset(
    annotations_payload: Mapping[str, Any],
    *,
    sample_rate_hz: float = 5.0,
    seed: int = 20261229,
    inject_hard_cases: bool = True,
) -> dict[str, Any]:
    """Deterministically simulate noisy shuttle-speed & player-motion signals (SYNTHETIC ONLY).

    Produces a frame-level `kwils-rally-signals-v1` payload stamped `is_synthetic=True`.
    Includes realistic badminton challenges:
      - Serve ramp-up and landing tail boundary jitter
      - Mid-rally high-clear shuttle occlusions (0.5s..0.8s dropout with sustained motion)
      - Between-rally pickup noise and (when `inject_hard_cases=True`) one sustained
        stray warm-up volley distractor in a long dead interval to exercise FP detection
    """
    if sample_rate_hz <= 0.0:
        raise ValueError(f"sample_rate_hz must be > 0, got {sample_rate_hz!r}")

    rng = random.Random(seed)
    dt = 1.0 / sample_rate_hz
    sessions_out: list[dict[str, Any]] = []

    for sess_idx, sess in enumerate(annotations_payload.get("sessions", [])):
        session_id = str(sess["session_id"])
        match_type = str(sess.get("match_type", "singles"))
        duration_sec = float(sess["duration_sec"])
        base_players = 4 if match_type == "doubles" else 2
        rallies = list(sess.get("rallies", []))

        # Pre-plan realistic per-rally jitter and mid-rally occlusion windows
        rally_profiles: list[dict[str, Any]] = []
        for r in rallies:
            rs = float(r["start_time"])
            re = float(r["end_time"])
            dur = re - rs
            start_jitter = rng.uniform(-0.25, 0.35)
            end_jitter = rng.uniform(-0.35, 0.25)
            eff_start = max(0.0, rs + start_jitter)
            eff_end = min(duration_sec, max(eff_start + 0.4, re + end_jitter))

            occlusions: list[tuple[float, float]] = []
            if dur >= 12.0:
                occ_center = rs + dur * rng.uniform(0.35, 0.65)
                occ_half = rng.uniform(0.25, 0.40)
                occlusions.append((occ_center - occ_half, occ_center + occ_half))

            rally_profiles.append(
                {
                    "eff_start": eff_start,
                    "eff_end": eff_end,
                    "base_speed": rng.uniform(0.95, 1.45),
                    "base_motion": rng.uniform(0.50, 0.72),
                    "occlusions": occlusions,
                }
            )

        # Optionally inject one realistic sustained stray volley distractor in a long dead gap
        # on the second session (or any session with a >= 18s dead gap) to exercise FP measurement.
        distractors: list[tuple[float, float]] = []
        if inject_hard_cases and len(rallies) >= 2:
            for prev_r, next_r in zip(rallies, rallies[1:]):
                gap_start = float(prev_r["end_time"])
                gap_end = float(next_r["start_time"])
                if gap_end - gap_start >= 18.0:
                    mid = (gap_start + gap_end) / 2.0
                    distractors.append((mid - 1.5, mid + 1.5))
                    break

        num_steps = int(math.floor(duration_sec / dt)) + 1
        frames: list[dict[str, Any]] = []

        for step in range(num_steps):
            t = round(step * dt, 4)
            if t > duration_sec:
                break

            active_profile = None
            for prof in rally_profiles:
                if prof["eff_start"] <= t <= prof["eff_end"]:
                    active_profile = prof
                    break

            in_distractor = any(ds <= t <= de for ds, de in distractors)

            if active_profile is not None:
                in_occ = any(os <= t <= oe for os, oe in active_profile["occlusions"])
                phase = (t - active_profile["eff_start"]) * 2.4
                wave = 0.25 * math.sin(phase)
                if in_occ:
                    shuttle_visible = False
                    shuttle_conf = 0.0
                    shuttle_speed = 0.0
                else:
                    shuttle_visible = True
                    shuttle_conf = round(max(0.55, min(0.98, rng.uniform(0.74, 0.95))), 3)
                    shuttle_speed = round(
                        max(0.45, active_profile["base_speed"] + wave + rng.uniform(-0.18, 0.28)),
                        3,
                    )
                player_count = base_players
                player_motion = round(
                    max(0.32, active_profile["base_motion"] + 0.10 * math.cos(phase) + rng.uniform(-0.08, 0.12)),
                    3,
                )
            elif in_distractor:
                # Sustained stray ball-return volley in dead time (realistic FP challenge)
                shuttle_visible = True
                shuttle_conf = round(rng.uniform(0.68, 0.85), 3)
                shuttle_speed = round(rng.uniform(0.70, 1.05), 3)
                player_count = base_players
                player_motion = round(rng.uniform(0.40, 0.54), 3)
            else:
                # Dead time: walking / picking up shuttle / brief 1-frame tracker false alarms
                false_blip = rng.random() < 0.06
                if false_blip:
                    shuttle_visible = True
                    shuttle_conf = round(rng.uniform(0.25, 0.58), 3)
                    shuttle_speed = round(rng.uniform(0.10, 0.65), 3)
                else:
                    shuttle_visible = False
                    shuttle_conf = 0.0
                    shuttle_speed = 0.0
                player_count = base_players if rng.random() > 0.05 else max(1, base_players - 1)
                player_motion = round(rng.uniform(0.06, 0.22), 3)

            frames.append(
                {
                    "t": t,
                    "shuttle_visible": shuttle_visible,
                    "shuttle_confidence": shuttle_conf,
                    "shuttle_speed": shuttle_speed,
                    "player_count": player_count,
                    "player_motion": player_motion,
                }
            )

        sessions_out.append(
            {
                "session_id": session_id,
                "match_type": match_type,
                "duration_sec": duration_sec,
                "sample_rate_hz": sample_rate_hz,
                "synthetic_distractor_intervals": [
                    {"start_time": round(ds, 3), "end_time": round(de, 3)}
                    for ds, de in distractors
                ],
                "frames": frames,
            }
        )

    return {
        "schema_version": SIGNALS_SCHEMA_VERSION,
        "dataset_id": annotations_payload.get("dataset_id", "synthetic_dataset"),
        "is_synthetic": True,
        "data_origin": "synthetic_signal_simulation",
        "license_cleared": False,
        "real_court_benchmark": False,
        "signal_source": f"synthetic_simulator_seed_{seed}",
        "generator_seed": seed,
        "sample_rate_hz": sample_rate_hz,
        "warning": (
            "本信号数据为确定性合成球速/运动模拟波形（非真实球场视频或 TrackNet/Vision 推理输出），"
            "仅用于验证回合切分规则基线与评测闭环，严禁冒充真实球场精度。"
        ),
        "sessions": sessions_out,
    }
