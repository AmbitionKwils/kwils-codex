#!/usr/bin/env python3
"""Rally annotation format validator & CLI for Kwils M3 Badminton AI.

Validates JSON datasets conforming to `schemas/rally_annotation_v1.schema.json`
using pure Python 3 stdlib (zero AGPL / zero third-party dependencies).
Checks both structural schema rules and badminton-domain semantic invariants:
  - Rally start/end bounds, chronological order, and non-overlap
  - Serving side (`server` / optional `server_player`) & BWF service transfer
  - Scoring side (`scorer`: A / B / let) & BWF single-rally/cross-rally score progression
  - Critical point flags (`is_critical_point`, `critical_point_tags`) vs BWF score state
  - Honesty / licensing invariants (`is_synthetic`, `data_origin`, `license_cleared`, `license_source`)

Every invalid item yields a locatable error containing JSON path, error code,
session_id/rally_id context, and a clear explanation.
"""

from __future__ import annotations

import argparse
import json
import math
import sys
from dataclasses import asdict, dataclass
from pathlib import Path
from typing import Any, Mapping, Sequence

SCHEMA_VERSION = "kwils-rally-annotation-v1"
SCHEMA_PATH = Path(__file__).resolve().parent / "schemas" / "rally_annotation_v1.schema.json"

VALID_DATA_ORIGINS = frozenset(
    {
        "synthetic_fixture",
        "kwils_self_captured",
        "user_authorized",
        "public_commercial_cleared",
        "public_research_only",
    }
)
VALID_MATCH_TYPES = frozenset({"singles", "doubles"})
VALID_SIDES = frozenset({"A", "B"})
VALID_SCORERS = frozenset({"A", "B", "let"})
VALID_TARGET_POINTS = frozenset({11, 15, 21})
DEFAULT_CAP_POINTS = {21: 30, 15: 21, 11: 15}
VALID_BEST_OF_GAMES = frozenset({1, 3})
VALID_CRITICAL_POINT_TAGS = frozenset(
    {"game_point", "match_point", "deuce", "interval_point", "clutch"}
)
VALID_CAMERA_ANGLES = frozenset(
    {"baseline_center", "baseline_elevated", "sideline", "corner", "other"}
)
VALID_LIGHTING = frozenset(
    {"daylight", "indoor_even", "indoor_dim", "backlight", "mixed"}
)

ALLOWED_ROOT_KEYS = frozenset(
    {
        "schema_version",
        "dataset_id",
        "dataset_name",
        "is_synthetic",
        "data_origin",
        "license_cleared",
        "real_court_benchmark",
        "license_source",
        "warning",
        "notes",
        "created_at",
        "annotator",
        "sessions",
    }
)
ALLOWED_SESSION_KEYS = frozenset(
    {
        "session_id",
        "match_type",
        "duration_sec",
        "scoring_system",
        "initial_games_won",
        "allow_score_gaps",
        "side_mapping",
        "video_meta",
        "notes",
        "rallies",
        "highlights",
    }
)
ALLOWED_SCORING_SYSTEM_KEYS = frozenset(
    {"target_points", "cap_points", "win_by", "best_of_games"}
)
ALLOWED_RALLY_KEYS = frozenset(
    {
        "rally_id",
        "start_time",
        "end_time",
        "server",
        "server_player",
        "scorer",
        "score",
        "is_critical_point",
        "critical_point_tags",
        "strokes",
        "reason",
        "rally_tags",
        "notes",
    }
)
ALLOWED_RALLY_SCORE_KEYS = frozenset({"game", "before", "after"})
ALLOWED_HIGHLIGHT_KEYS = frozenset(
    {
        "start_time",
        "end_time",
        "highlight_type",
        "confidence",
        "user_marked",
        "ai_recommended",
        "rally_id",
    }
)

MIN_WARN_RALLY_DURATION_SEC = 0.5
MAX_WARN_RALLY_DURATION_SEC = 180.0


@dataclass(frozen=True)
class ValidationIssue:
    """Single locatable validation error or warning."""

    severity: str
    code: str
    path: str
    message: str
    session_id: str | None = None
    rally_id: int | None = None

    def to_dict(self) -> dict[str, Any]:
        return asdict(self)


@dataclass(frozen=True)
class ValidationResult:
    """Structured validation outcome for one rally annotation payload/file."""

    valid: bool
    source: str
    schema_version: str | None
    is_synthetic: bool | None
    session_count: int
    rally_count: int
    issues: tuple[ValidationIssue, ...]

    @property
    def errors(self) -> list[ValidationIssue]:
        return [i for i in self.issues if i.severity == "error"]

    @property
    def warnings(self) -> list[ValidationIssue]:
        return [i for i in self.issues if i.severity == "warning"]

    def to_dict(self) -> dict[str, Any]:
        return {
            "valid": self.valid,
            "source": self.source,
            "schema_version": self.schema_version,
            "is_synthetic": self.is_synthetic,
            "session_count": self.session_count,
            "rally_count": self.rally_count,
            "error_count": len(self.errors),
            "warning_count": len(self.warnings),
            "issues": [i.to_dict() for i in self.issues],
        }


@dataclass(frozen=True)
class _ScoringRules:
    target_points: int = 21
    cap_points: int = 30
    win_by: int = 2
    best_of_games: int = 3

    @property
    def deuce_points(self) -> int:
        return self.target_points - 1

    @property
    def interval_points(self) -> int:
        return (self.target_points + 1) // 2

    @property
    def games_to_win(self) -> int:
        return (self.best_of_games // 2) + 1

    def has_won_game(self, side_score: int, opponent_score: int) -> bool:
        if side_score <= opponent_score:
            return False
        if side_score >= self.cap_points:
            return True
        return side_score >= self.target_points and (side_score - opponent_score) >= self.win_by

    def game_winner(self, score_a: int, score_b: int) -> str | None:
        if self.has_won_game(score_a, score_b):
            return "A"
        if self.has_won_game(score_b, score_a):
            return "B"
        return None

    def game_point_sides(self, score_a: int, score_b: int) -> list[str]:
        sides: list[str] = []
        if self.has_won_game(score_a + 1, score_b):
            sides.append("A")
        if self.has_won_game(score_b + 1, score_a):
            sides.append("B")
        return sides

    def is_deuce_stage(self, score_a: int, score_b: int) -> bool:
        return (
            self.win_by > 1
            and self.cap_points > self.target_points
            and score_a >= self.deuce_points
            and score_b >= self.deuce_points
        )

    def is_interval_point(self, score_a: int, score_b: int) -> bool:
        target = self.interval_points
        return max(score_a, score_b) == target - 1


def _is_int(value: Any) -> bool:
    return isinstance(value, int) and not isinstance(value, bool)


def _is_finite_number(value: Any) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(float(value))


def _is_non_empty_str(value: Any) -> bool:
    return isinstance(value, str) and len(value.strip()) > 0


class _ValidatorContext:
    def __init__(self) -> None:
        self.issues: list[ValidationIssue] = []

    def error(
        self,
        code: str,
        path: str,
        message: str,
        *,
        session_id: str | None = None,
        rally_id: int | None = None,
    ) -> None:
        self.issues.append(
            ValidationIssue(
                severity="error",
                code=code,
                path=path,
                message=message,
                session_id=session_id,
                rally_id=rally_id,
            )
        )

    def warn(
        self,
        code: str,
        path: str,
        message: str,
        *,
        session_id: str | None = None,
        rally_id: int | None = None,
    ) -> None:
        self.issues.append(
            ValidationIssue(
                severity="warning",
                code=code,
                path=path,
                message=message,
                session_id=session_id,
                rally_id=rally_id,
            )
        )


def _check_unknown_keys(
    ctx: _ValidatorContext,
    obj: Mapping[str, Any],
    allowed: frozenset[str],
    path: str,
    *,
    session_id: str | None = None,
    rally_id: int | None = None,
) -> None:
    for key in sorted(obj.keys()):
        if key not in allowed:
            ctx.error(
                "UNKNOWN_FIELD",
                f"{path}.{key}",
                f"未定义字段 '{key}'（允许字段：{', '.join(sorted(allowed))}）",
                session_id=session_id,
                rally_id=rally_id,
            )


def _parse_score_pair(
    ctx: _ValidatorContext,
    raw: Any,
    path: str,
    *,
    session_id: str | None = None,
    rally_id: int | None = None,
) -> tuple[int, int] | None:
    if not isinstance(raw, Mapping):
        ctx.error(
            "INVALID_TYPE",
            path,
            f"比分对象必须为 JSON object（含 A、B），实际为 {type(raw).__name__}",
            session_id=session_id,
            rally_id=rally_id,
        )
        return None
    _check_unknown_keys(ctx, raw, VALID_SIDES, path, session_id=session_id, rally_id=rally_id)
    values: dict[str, int] = {}
    ok = True
    for side in ("A", "B"):
        if side not in raw:
            ctx.error(
                "MISSING_REQUIRED_FIELD",
                f"{path}.{side}",
                f"缺少必填比分字段 '{side}'",
                session_id=session_id,
                rally_id=rally_id,
            )
            ok = False
            continue
        val = raw[side]
        if not _is_int(val) or val < 0:
            ctx.error(
                "INVALID_SCORE_VALUE",
                f"{path}.{side}",
                f"比分 '{side}' 必须为非负整数，实际为 {val!r}",
                session_id=session_id,
                rally_id=rally_id,
            )
            ok = False
            continue
        values[side] = int(val)
    return (values["A"], values["B"]) if ok else None


def _parse_scoring_system(
    ctx: _ValidatorContext,
    raw: Any,
    path: str,
    *,
    session_id: str | None = None,
) -> _ScoringRules:
    if raw is None:
        return _ScoringRules()
    if not isinstance(raw, Mapping):
        ctx.error(
            "INVALID_TYPE",
            path,
            f"scoring_system 必须为对象，实际为 {type(raw).__name__}",
            session_id=session_id,
        )
        return _ScoringRules()

    _check_unknown_keys(ctx, raw, ALLOWED_SCORING_SYSTEM_KEYS, path, session_id=session_id)

    target = raw.get("target_points", 21)
    if not _is_int(target) or target not in VALID_TARGET_POINTS:
        ctx.error(
            "INVALID_SCORING_SYSTEM",
            f"{path}.target_points",
            f"target_points 必须为 11 / 15 / 21（对齐 BWFScoreEngine 预设），实际为 {target!r}",
            session_id=session_id,
        )
        target = 21

    default_cap = DEFAULT_CAP_POINTS[int(target)]
    cap = raw.get("cap_points", default_cap)
    if not _is_int(cap) or cap < int(target) or cap > 50:
        ctx.error(
            "INVALID_SCORING_SYSTEM",
            f"{path}.cap_points",
            f"cap_points 必须为 [{target}, 50] 之间的整数（BWF 默认 {default_cap}），实际为 {cap!r}",
            session_id=session_id,
        )
        cap = default_cap

    win_by = raw.get("win_by", 2)
    if not _is_int(win_by) or win_by not in (1, 2):
        ctx.error(
            "INVALID_SCORING_SYSTEM",
            f"{path}.win_by",
            f"win_by 必须为 1 或 2（BWF 为 2），实际为 {win_by!r}",
            session_id=session_id,
        )
        win_by = 2

    best_of = raw.get("best_of_games", 3)
    if not _is_int(best_of) or best_of not in VALID_BEST_OF_GAMES:
        ctx.error(
            "INVALID_SCORING_SYSTEM",
            f"{path}.best_of_games",
            f"best_of_games 必须为 1 或 3，实际为 {best_of!r}",
            session_id=session_id,
        )
        best_of = 3

    return _ScoringRules(
        target_points=int(target),
        cap_points=int(cap),
        win_by=int(win_by),
        best_of_games=int(best_of),
    )


def _validate_highlights(
    ctx: _ValidatorContext,
    raw_highlights: Any,
    path: str,
    *,
    duration_sec: float | None,
    session_id: str | None,
    known_rally_ids: set[int],
) -> None:
    if not isinstance(raw_highlights, list):
        ctx.error(
            "INVALID_TYPE",
            path,
            f"highlights 必须为数组，实际为 {type(raw_highlights).__name__}",
            session_id=session_id,
        )
        return

    for idx, item in enumerate(raw_highlights):
        h_path = f"{path}[{idx}]"
        if not isinstance(item, Mapping):
            ctx.error(
                "INVALID_TYPE",
                h_path,
                f"高光条目必须为对象，实际为 {type(item).__name__}",
                session_id=session_id,
            )
            continue
        _check_unknown_keys(ctx, item, ALLOWED_HIGHLIGHT_KEYS, h_path, session_id=session_id)
        for req in ("start_time", "end_time", "highlight_type"):
            if req not in item:
                ctx.error(
                    "MISSING_REQUIRED_FIELD",
                    f"{h_path}.{req}",
                    f"高光条目缺少必填字段 '{req}'",
                    session_id=session_id,
                )
        s = item.get("start_time")
        e = item.get("end_time")
        if s is not None and (not _is_finite_number(s) or float(s) < 0.0):
            ctx.error(
                "INVALID_TIME_RANGE",
                f"{h_path}.start_time",
                f"高光 start_time 必须为 >= 0 的有限数值，实际为 {s!r}",
                session_id=session_id,
            )
        if e is not None and (not _is_finite_number(e) or float(e) <= 0.0):
            ctx.error(
                "INVALID_TIME_RANGE",
                f"{h_path}.end_time",
                f"高光 end_time 必须为 > 0 的有限数值，实际为 {e!r}",
                session_id=session_id,
            )
        if _is_finite_number(s) and _is_finite_number(e):
            sf, ef = float(s), float(e)
            if ef <= sf:
                ctx.error(
                    "INVALID_TIME_RANGE",
                    f"{h_path}.end_time",
                    f"高光 end_time ({ef:.3f}) 必须严格大于 start_time ({sf:.3f})",
                    session_id=session_id,
                )
            if duration_sec is not None and ef > duration_sec:
                ctx.error(
                    "TIME_EXCEEDS_DURATION",
                    f"{h_path}.end_time",
                    f"高光 end_time ({ef:.3f}) 超出场次时长 duration_sec ({duration_sec:.3f})",
                    session_id=session_id,
                )
        ht = item.get("highlight_type")
        if ht is not None and not _is_non_empty_str(ht):
            ctx.error(
                "INVALID_VALUE",
                f"{h_path}.highlight_type",
                f"highlight_type 必须为非空字符串，实际为 {ht!r}",
                session_id=session_id,
            )
        if "confidence" in item:
            conf = item["confidence"]
            if not _is_finite_number(conf) or not (0.0 <= float(conf) <= 1.0):
                ctx.error(
                    "INVALID_VALUE",
                    f"{h_path}.confidence",
                    f"高光 confidence 必须在 [0, 1] 范围内，实际为 {conf!r}",
                    session_id=session_id,
                )
        for bool_field in ("user_marked", "ai_recommended"):
            if bool_field in item and not isinstance(item[bool_field], bool):
                ctx.error(
                    "INVALID_TYPE",
                    f"{h_path}.{bool_field}",
                    f"{bool_field} 必须为布尔值，实际为 {item[bool_field]!r}",
                    session_id=session_id,
                )
        if "rally_id" in item:
            rid = item["rally_id"]
            if not _is_int(rid) or rid < 1:
                ctx.error(
                    "INVALID_VALUE",
                    f"{h_path}.rally_id",
                    f"高光关联 rally_id 必须为正整数，实际为 {rid!r}",
                    session_id=session_id,
                )
            elif known_rally_ids and int(rid) not in known_rally_ids:
                ctx.error(
                    "UNKNOWN_RALLY_REFERENCE",
                    f"{h_path}.rally_id",
                    f"高光引用了本场次不存在的 rally_id={rid}",
                    session_id=session_id,
                )


def _validate_session(
    ctx: _ValidatorContext,
    raw_session: Any,
    session_index: int,
    seen_session_ids: set[str],
) -> int:
    s_path = f"$.sessions[{session_index}]"
    if not isinstance(raw_session, Mapping):
        ctx.error(
            "INVALID_TYPE",
            s_path,
            f"session 必须为 JSON object，实际为 {type(raw_session).__name__}",
        )
        return 0

    _check_unknown_keys(ctx, raw_session, ALLOWED_SESSION_KEYS, s_path)

    session_id: str | None = None
    if "session_id" not in raw_session:
        ctx.error("MISSING_REQUIRED_FIELD", f"{s_path}.session_id", "缺少必填字段 'session_id'")
    elif not _is_non_empty_str(raw_session["session_id"]):
        ctx.error(
            "INVALID_VALUE",
            f"{s_path}.session_id",
            f"session_id 必须为非空字符串，实际为 {raw_session['session_id']!r}",
        )
    else:
        session_id = str(raw_session["session_id"])
        if session_id in seen_session_ids:
            ctx.error(
                "DUPLICATE_SESSION_ID",
                f"{s_path}.session_id",
                f"重复的 session_id '{session_id}'",
                session_id=session_id,
            )
        seen_session_ids.add(session_id)

    match_type: str | None = None
    if "match_type" not in raw_session:
        ctx.error(
            "MISSING_REQUIRED_FIELD",
            f"{s_path}.match_type",
            "缺少必填字段 'match_type'",
            session_id=session_id,
        )
    elif raw_session["match_type"] not in VALID_MATCH_TYPES:
        ctx.error(
            "INVALID_ENUM",
            f"{s_path}.match_type",
            f"match_type 必须为 singles 或 doubles，实际为 {raw_session['match_type']!r}",
            session_id=session_id,
        )
    else:
        match_type = str(raw_session["match_type"])

    duration_sec: float | None = None
    if "duration_sec" not in raw_session:
        ctx.error(
            "MISSING_REQUIRED_FIELD",
            f"{s_path}.duration_sec",
            "缺少必填字段 'duration_sec'",
            session_id=session_id,
        )
    elif not _is_finite_number(raw_session["duration_sec"]) or float(raw_session["duration_sec"]) <= 0.0:
        ctx.error(
            "INVALID_VALUE",
            f"{s_path}.duration_sec",
            f"duration_sec 必须为 > 0 的有限数值，实际为 {raw_session['duration_sec']!r}",
            session_id=session_id,
        )
    else:
        duration_sec = float(raw_session["duration_sec"])

    rules = _parse_scoring_system(
        ctx, raw_session.get("scoring_system"), f"{s_path}.scoring_system", session_id=session_id
    )

    allow_score_gaps = False
    if "allow_score_gaps" in raw_session:
        if not isinstance(raw_session["allow_score_gaps"], bool):
            ctx.error(
                "INVALID_TYPE",
                f"{s_path}.allow_score_gaps",
                f"allow_score_gaps 必须为布尔值，实际为 {raw_session['allow_score_gaps']!r}",
                session_id=session_id,
            )
        else:
            allow_score_gaps = raw_session["allow_score_gaps"]

    games_won = {"A": 0, "B": 0}
    has_initial_games_won = False
    if "initial_games_won" in raw_session:
        pair = _parse_score_pair(
            ctx,
            raw_session["initial_games_won"],
            f"{s_path}.initial_games_won",
            session_id=session_id,
        )
        if pair is not None:
            has_initial_games_won = True
            games_won = {"A": pair[0], "B": pair[1]}
            if games_won["A"] >= rules.games_to_win or games_won["B"] >= rules.games_to_win:
                ctx.error(
                    "MATCH_ALREADY_DECIDED",
                    f"{s_path}.initial_games_won",
                    f"initial_games_won={games_won} 已达获胜局数 {rules.games_to_win}，比赛在片段开始前已结束",
                    session_id=session_id,
                )

    if "side_mapping" in raw_session:
        sm = raw_session["side_mapping"]
        if not isinstance(sm, Mapping):
            ctx.error(
                "INVALID_TYPE",
                f"{s_path}.side_mapping",
                f"side_mapping 必须为对象，实际为 {type(sm).__name__}",
                session_id=session_id,
            )
        else:
            _check_unknown_keys(ctx, sm, VALID_SIDES, f"{s_path}.side_mapping", session_id=session_id)
            for side in ("A", "B"):
                if side not in sm or not _is_non_empty_str(sm.get(side)):
                    ctx.error(
                        "INVALID_VALUE",
                        f"{s_path}.side_mapping.{side}",
                        f"side_mapping.{side} 必须为非空字符串",
                        session_id=session_id,
                    )

    if "video_meta" in raw_session:
        vm = raw_session["video_meta"]
        if not isinstance(vm, Mapping):
            ctx.error(
                "INVALID_TYPE",
                f"{s_path}.video_meta",
                f"video_meta 必须为对象，实际为 {type(vm).__name__}",
                session_id=session_id,
            )
        else:
            if "video_file" in vm and not _is_non_empty_str(vm["video_file"]):
                ctx.error(
                    "INVALID_VALUE",
                    f"{s_path}.video_meta.video_file",
                    f"video_meta.video_file 必须为非空字符串，实际为 {vm['video_file']!r}",
                    session_id=session_id,
                )
            if "fps" in vm and (not _is_finite_number(vm["fps"]) or float(vm["fps"]) <= 0.0):
                ctx.error(
                    "INVALID_VALUE",
                    f"{s_path}.video_meta.fps",
                    f"video_meta.fps 必须为 > 0 的有限数值，实际为 {vm['fps']!r}",
                    session_id=session_id,
                )
            if "resolution" in vm and not _is_non_empty_str(vm["resolution"]):
                ctx.error(
                    "INVALID_VALUE",
                    f"{s_path}.video_meta.resolution",
                    f"video_meta.resolution 必须为非空字符串，实际为 {vm['resolution']!r}",
                    session_id=session_id,
                )
            if "camera_angle" in vm and vm["camera_angle"] not in VALID_CAMERA_ANGLES:
                ctx.error(
                    "INVALID_ENUM",
                    f"{s_path}.video_meta.camera_angle",
                    f"video_meta.camera_angle 非法：{vm['camera_angle']!r}",
                    session_id=session_id,
                )
            if "venue" in vm and not isinstance(vm["venue"], str):
                ctx.error(
                    "INVALID_TYPE",
                    f"{s_path}.video_meta.venue",
                    f"video_meta.venue 必须为字符串，实际为 {type(vm['venue']).__name__}",
                    session_id=session_id,
                )
            if "lighting" in vm and vm["lighting"] not in VALID_LIGHTING:
                ctx.error(
                    "INVALID_ENUM",
                    f"{s_path}.video_meta.lighting",
                    f"video_meta.lighting 非法：{vm['lighting']!r}",
                    session_id=session_id,
                )

    if "notes" in raw_session and not isinstance(raw_session["notes"], str):
        ctx.error(
            "INVALID_TYPE",
            f"{s_path}.notes",
            f"notes 必须为字符串，实际为 {type(raw_session['notes']).__name__}",
            session_id=session_id,
        )

    if "rallies" not in raw_session:
        ctx.error(
            "MISSING_REQUIRED_FIELD",
            f"{s_path}.rallies",
            "缺少必填字段 'rallies'",
            session_id=session_id,
        )
        return 0

    raw_rallies = raw_session["rallies"]
    if not isinstance(raw_rallies, list) or len(raw_rallies) == 0:
        ctx.error(
            "EMPTY_RALLIES",
            f"{s_path}.rallies",
            "rallies 必须为非空数组（至少包含 1 个回合标注）",
            session_id=session_id,
        )
        return 0

    seen_rally_ids: set[int] = set()
    prev_start: float | None = None
    prev_end: float | None = None
    prev_game: int | None = None
    prev_after: tuple[int, int] | None = None
    prev_scorer: str | None = None
    prev_server: str | None = None
    match_decided = False
    games_won_known = False

    for r_idx, raw_rally in enumerate(raw_rallies):
        r_path = f"{s_path}.rallies[{r_idx}]"
        if not isinstance(raw_rally, Mapping):
            ctx.error(
                "INVALID_TYPE",
                r_path,
                f"回合标注必须为 JSON object，实际为 {type(raw_rally).__name__}",
                session_id=session_id,
            )
            continue

        rally_id: int | None = None
        if "rally_id" not in raw_rally:
            ctx.error(
                "MISSING_REQUIRED_FIELD",
                f"{r_path}.rally_id",
                "缺少必填字段 'rally_id'",
                session_id=session_id,
            )
        elif not _is_int(raw_rally["rally_id"]) or int(raw_rally["rally_id"]) < 1:
            ctx.error(
                "INVALID_VALUE",
                f"{r_path}.rally_id",
                f"rally_id 必须为正整数（>= 1），实际为 {raw_rally['rally_id']!r}",
                session_id=session_id,
            )
        else:
            rally_id = int(raw_rally["rally_id"])
            if rally_id in seen_rally_ids:
                ctx.error(
                    "DUPLICATE_RALLY_ID",
                    f"{r_path}.rally_id",
                    f"场次内重复的 rally_id={rally_id}",
                    session_id=session_id,
                    rally_id=rally_id,
                )
            seen_rally_ids.add(rally_id)

        _check_unknown_keys(
            ctx, raw_rally, ALLOWED_RALLY_KEYS, r_path, session_id=session_id, rally_id=rally_id
        )

        # 1. Rally start/end timestamps
        start_val = raw_rally.get("start_time")
        end_val = raw_rally.get("end_time")
        start_sec: float | None = None
        end_sec: float | None = None

        if "start_time" not in raw_rally:
            ctx.error(
                "MISSING_REQUIRED_FIELD",
                f"{r_path}.start_time",
                "缺少必填字段 'start_time'",
                session_id=session_id,
                rally_id=rally_id,
            )
        elif not _is_finite_number(start_val) or float(start_val) < 0.0:
            ctx.error(
                "INVALID_TIME_RANGE",
                f"{r_path}.start_time",
                f"start_time 必须为 >= 0 的有限数值，实际为 {start_val!r}",
                session_id=session_id,
                rally_id=rally_id,
            )
        else:
            start_sec = float(start_val)

        if "end_time" not in raw_rally:
            ctx.error(
                "MISSING_REQUIRED_FIELD",
                f"{r_path}.end_time",
                "缺少必填字段 'end_time'",
                session_id=session_id,
                rally_id=rally_id,
            )
        elif not _is_finite_number(end_val) or float(end_val) <= 0.0:
            ctx.error(
                "INVALID_TIME_RANGE",
                f"{r_path}.end_time",
                f"end_time 必须为 > 0 的有限数值，实际为 {end_val!r}",
                session_id=session_id,
                rally_id=rally_id,
            )
        else:
            end_sec = float(end_val)

        if start_sec is not None and end_sec is not None:
            if end_sec <= start_sec:
                ctx.error(
                    "INVALID_TIME_RANGE",
                    f"{r_path}.end_time",
                    f"end_time ({end_sec:.3f}) 必须严格大于 start_time ({start_sec:.3f})",
                    session_id=session_id,
                    rally_id=rally_id,
                )
            else:
                dur = end_sec - start_sec
                if dur < MIN_WARN_RALLY_DURATION_SEC:
                    ctx.warn(
                        "SHORT_RALLY_DURATION",
                        r_path,
                        f"回合时长仅 {dur:.3f}s（< {MIN_WARN_RALLY_DURATION_SEC}s），请复核起止时间",
                        session_id=session_id,
                        rally_id=rally_id,
                    )
                elif dur > MAX_WARN_RALLY_DURATION_SEC:
                    ctx.warn(
                        "LONG_RALLY_DURATION",
                        r_path,
                        f"回合时长达 {dur:.1f}s（> {MAX_WARN_RALLY_DURATION_SEC}s），请复核是否漏切死球间隔",
                        session_id=session_id,
                        rally_id=rally_id,
                    )

            if duration_sec is not None and end_sec > duration_sec:
                ctx.error(
                    "TIME_EXCEEDS_DURATION",
                    f"{r_path}.end_time",
                    f"end_time ({end_sec:.3f}) 超出场次时长 duration_sec ({duration_sec:.3f})",
                    session_id=session_id,
                    rally_id=rally_id,
                )

            if prev_start is not None and start_sec < prev_start:
                ctx.error(
                    "RALLIES_OUT_OF_ORDER",
                    f"{r_path}.start_time",
                    f"回合未按时间递增排序：当前 start_time={start_sec:.3f} < 上一回合 start_time={prev_start:.3f}",
                    session_id=session_id,
                    rally_id=rally_id,
                )
            elif prev_end is not None and start_sec < prev_end:
                ctx.error(
                    "RALLY_OVERLAP",
                    f"{r_path}.start_time",
                    f"回合时间与上一回合重叠：当前 start_time={start_sec:.3f} < 上一回合 end_time={prev_end:.3f}",
                    session_id=session_id,
                    rally_id=rally_id,
                )

            prev_start = start_sec
            prev_end = end_sec

        # 2. Server & optional server_player
        server: str | None = None
        if "server" not in raw_rally:
            ctx.error(
                "MISSING_REQUIRED_FIELD",
                f"{r_path}.server",
                "缺少必填字段 'server'（发球方）",
                session_id=session_id,
                rally_id=rally_id,
            )
        elif raw_rally["server"] not in VALID_SIDES:
            ctx.error(
                "INVALID_ENUM",
                f"{r_path}.server",
                f"发球方 server 必须为 'A' 或 'B'，实际为 {raw_rally['server']!r}",
                session_id=session_id,
                rally_id=rally_id,
            )
        else:
            server = str(raw_rally["server"])

        if "server_player" in raw_rally:
            sp = raw_rally["server_player"]
            valid_players = (
                {"A1", "B1"} if match_type == "singles" else {"A1", "A2", "B1", "B2"}
            )
            if not isinstance(sp, str) or sp not in valid_players:
                ctx.error(
                    "INVALID_SERVER_PLAYER",
                    f"{r_path}.server_player",
                    f"match_type={match_type!r} 下 server_player 必须属于 {sorted(valid_players)}，实际为 {sp!r}",
                    session_id=session_id,
                    rally_id=rally_id,
                )
            elif server is not None and not sp.startswith(server):
                ctx.error(
                    "SERVER_PLAYER_MISMATCH",
                    f"{r_path}.server_player",
                    f"server_player={sp!r} 与发球方 server={server!r} 阵营不一致",
                    session_id=session_id,
                    rally_id=rally_id,
                )

        # 3. Scorer
        scorer: str | None = None
        if "scorer" not in raw_rally:
            ctx.error(
                "MISSING_REQUIRED_FIELD",
                f"{r_path}.scorer",
                "缺少必填字段 'scorer'（得分方）",
                session_id=session_id,
                rally_id=rally_id,
            )
        elif raw_rally["scorer"] not in VALID_SCORERS:
            ctx.error(
                "INVALID_ENUM",
                f"{r_path}.scorer",
                f"得分方 scorer 必须为 'A'、'B' 或 'let'，实际为 {raw_rally['scorer']!r}",
                session_id=session_id,
                rally_id=rally_id,
            )
        else:
            scorer = str(raw_rally["scorer"])

        # 4. Score (game, before, after) + BWF progression
        game_num: int | None = None
        before_pair: tuple[int, int] | None = None
        after_pair: tuple[int, int] | None = None

        if "score" not in raw_rally:
            ctx.error(
                "MISSING_REQUIRED_FIELD",
                f"{r_path}.score",
                "缺少必填字段 'score'（比分对象）",
                session_id=session_id,
                rally_id=rally_id,
            )
        elif not isinstance(raw_rally["score"], Mapping):
            ctx.error(
                "INVALID_TYPE",
                f"{r_path}.score",
                f"score 必须为对象（含 game/before/after），实际为 {type(raw_rally['score']).__name__}",
                session_id=session_id,
                rally_id=rally_id,
            )
        else:
            score_obj = raw_rally["score"]
            _check_unknown_keys(
                ctx,
                score_obj,
                ALLOWED_RALLY_SCORE_KEYS,
                f"{r_path}.score",
                session_id=session_id,
                rally_id=rally_id,
            )

            if "game" not in score_obj:
                ctx.error(
                    "MISSING_REQUIRED_FIELD",
                    f"{r_path}.score.game",
                    "缺少必填字段 'score.game'",
                    session_id=session_id,
                    rally_id=rally_id,
                )
            elif not _is_int(score_obj["game"]) or not (1 <= int(score_obj["game"]) <= rules.best_of_games):
                ctx.error(
                    "INVALID_GAME_NUMBER",
                    f"{r_path}.score.game",
                    f"score.game 必须在 [1, {rules.best_of_games}] 之间，实际为 {score_obj['game']!r}",
                    session_id=session_id,
                    rally_id=rally_id,
                )
            else:
                game_num = int(score_obj["game"])

            if "before" not in score_obj:
                ctx.error(
                    "MISSING_REQUIRED_FIELD",
                    f"{r_path}.score.before",
                    "缺少必填字段 'score.before'",
                    session_id=session_id,
                    rally_id=rally_id,
                )
            else:
                before_pair = _parse_score_pair(
                    ctx,
                    score_obj["before"],
                    f"{r_path}.score.before",
                    session_id=session_id,
                    rally_id=rally_id,
                )

            if "after" not in score_obj:
                ctx.error(
                    "MISSING_REQUIRED_FIELD",
                    f"{r_path}.score.after",
                    "缺少必填字段 'score.after'",
                    session_id=session_id,
                    rally_id=rally_id,
                )
            else:
                after_pair = _parse_score_pair(
                    ctx,
                    score_obj["after"],
                    f"{r_path}.score.after",
                    session_id=session_id,
                    rally_id=rally_id,
                )

            # Check initial_games_won alignment on the first rally with a valid game number
            if prev_game is None and game_num is not None:
                if game_num == 1:
                    if games_won["A"] != 0 or games_won["B"] != 0:
                        ctx.error(
                            "INITIAL_GAMES_WON_MISMATCH",
                            f"{s_path}.initial_games_won",
                            f"首回合位于第 1 局时，initial_games_won 必须为 {{A: 0, B: 0}}，实际为 {games_won}",
                            session_id=session_id,
                            rally_id=rally_id,
                        )
                    else:
                        games_won_known = not allow_score_gaps
                elif game_num > 1:
                    if not has_initial_games_won and not allow_score_gaps:
                        ctx.error(
                            "MISSING_INITIAL_GAMES_WON",
                            f"{s_path}.initial_games_won",
                            f"首回合从第 {game_num} 局开始且 allow_score_gaps=false 时，必须填写 initial_games_won（两方之和应为 {game_num - 1}），以准确校验赛点",
                            session_id=session_id,
                            rally_id=rally_id,
                        )
                    elif has_initial_games_won:
                        if games_won["A"] + games_won["B"] != game_num - 1:
                            ctx.error(
                                "INITIAL_GAMES_WON_MISMATCH",
                                f"{s_path}.initial_games_won",
                                f"首回合位于第 {game_num} 局，initial_games_won 总和应为 {game_num - 1}，实际为 {games_won}",
                                session_id=session_id,
                                rally_id=rally_id,
                            )
                        elif not allow_score_gaps:
                            games_won_known = True

            if before_pair is not None:
                ba, bb = before_pair
                if ba >= rules.cap_points or bb >= rules.cap_points or rules.game_winner(ba, bb) is not None:
                    ctx.error(
                        "GAME_ALREADY_FINISHED_BEFORE_RALLY",
                        f"{r_path}.score.before",
                        f"回合开始前比分 ({ba}-{bb}) 已满足 BWF 局胜条件（target={rules.target_points}, cap={rules.cap_points}），不应再有新回合",
                        session_id=session_id,
                        rally_id=rally_id,
                    )

            if after_pair is not None:
                aa, ab = after_pair
                if aa > rules.cap_points or ab > rules.cap_points:
                    ctx.error(
                        "SCORE_EXCEEDS_CAP",
                        f"{r_path}.score.after",
                        f"回合后比分 ({aa}-{ab}) 超过单局封顶分 cap_points={rules.cap_points}",
                        session_id=session_id,
                        rally_id=rally_id,
                    )

            if before_pair is not None and after_pair is not None and scorer is not None:
                ba, bb = before_pair
                aa, ab = after_pair
                if scorer == "A":
                    expected = (ba + 1, bb)
                elif scorer == "B":
                    expected = (ba, bb + 1)
                else:
                    expected = (ba, bb)
                if (aa, ab) != expected:
                    ctx.error(
                        "SCORE_DELTA_MISMATCH",
                        f"{r_path}.score.after",
                        f"scorer={scorer!r} 要求回合后比分为 {expected[0]}-{expected[1]}（回合前 {ba}-{bb}），实际为 {aa}-{ab}",
                        session_id=session_id,
                        rally_id=rally_id,
                    )

            # Cross-rally progression & BWF service transfer
            if prev_game is not None and game_num is not None:
                if match_decided and not allow_score_gaps:
                    ctx.error(
                        "MATCH_ALREADY_DECIDED",
                        f"{r_path}.score.game",
                        f"整场比赛已按 {rules.best_of_games} 局 {rules.games_to_win} 胜分出胜负（已胜局 {games_won}），不应继续出现新回合",
                        session_id=session_id,
                        rally_id=rally_id,
                    )
                if game_num < prev_game:
                    ctx.error(
                        "GAME_NUMBER_REGRESSION",
                        f"{r_path}.score.game",
                        f"局号倒退：当前 game={game_num} < 上一回合 game={prev_game}",
                        session_id=session_id,
                        rally_id=rally_id,
                    )
                elif game_num == prev_game:
                    if prev_after is not None and before_pair is not None:
                        if not allow_score_gaps:
                            if before_pair != prev_after:
                                ctx.error(
                                    "SCORE_DISCONTINUITY",
                                    f"{r_path}.score.before",
                                    f"同局比分不连续：预期 before={prev_after[0]}-{prev_after[1]}（上一回合 after），实际为 {before_pair[0]}-{before_pair[1]}",
                                    session_id=session_id,
                                    rally_id=rally_id,
                                )
                        else:
                            if before_pair[0] < prev_after[0] or before_pair[1] < prev_after[1]:
                                ctx.error(
                                    "SCORE_REGRESSION",
                                    f"{r_path}.score.before",
                                    f"同局比分倒退：上一回合 after={prev_after[0]}-{prev_after[1]}，当前 before={before_pair[0]}-{before_pair[1]}",
                                    session_id=session_id,
                                    rally_id=rally_id,
                                )
                    if not allow_score_gaps and server is not None and prev_scorer is not None:
                        expected_server = prev_server if prev_scorer == "let" else prev_scorer
                        if expected_server is not None and server != expected_server:
                            ctx.error(
                                "SERVER_ROTATION_MISMATCH",
                                f"{r_path}.server",
                                f"违背 BWF 每球得分发球权规则：上一回合 scorer={prev_scorer!r}，本回合应由 {expected_server!r} 发球，实际标注为 {server!r}",
                                session_id=session_id,
                                rally_id=rally_id,
                            )
                else:
                    # Game advanced
                    if not allow_score_gaps:
                        if game_num != prev_game + 1:
                            ctx.error(
                                "GAME_NUMBER_SKIPPED",
                                f"{r_path}.score.game",
                                f"局号跳跃：上一回合 game={prev_game}，当前 game={game_num}",
                                session_id=session_id,
                                rally_id=rally_id,
                            )
                        prev_winner = (
                            rules.game_winner(prev_after[0], prev_after[1])
                            if prev_after is not None
                            else None
                        )
                        if prev_winner is None:
                            ctx.error(
                                "PREVIOUS_GAME_NOT_FINISHED",
                                f"{r_path}.score.game",
                                f"第 {prev_game} 局在上一回合比分 {prev_after} 时尚未结束，不能进入第 {game_num} 局",
                                session_id=session_id,
                                rally_id=rally_id,
                            )
                        else:
                            if before_pair is not None and before_pair != (0, 0):
                                ctx.error(
                                    "NEW_GAME_SCORE_NOT_RESET",
                                    f"{r_path}.score.before",
                                    f"新局第 {game_num} 局首回合 before 应重置为 0-0，实际为 {before_pair[0]}-{before_pair[1]}",
                                    session_id=session_id,
                                    rally_id=rally_id,
                                )
                            if server is not None and server != prev_winner:
                                ctx.error(
                                    "NEW_GAME_SERVER_MISMATCH",
                                    f"{r_path}.server",
                                    f"按 BWF §7.4，第 {prev_game} 局胜方 {prev_winner!r} 应在新局先发球，实际标注为 {server!r}",
                                    session_id=session_id,
                                    rally_id=rally_id,
                                )

        # 5. Critical point flags & tags (cross-checked with BWF score state)
        is_cp: bool | None = None
        if "is_critical_point" not in raw_rally:
            ctx.error(
                "MISSING_REQUIRED_FIELD",
                f"{r_path}.is_critical_point",
                "缺少必填字段 'is_critical_point'（关键分布尔标记）",
                session_id=session_id,
                rally_id=rally_id,
            )
        elif not isinstance(raw_rally["is_critical_point"], bool):
            ctx.error(
                "INVALID_TYPE",
                f"{r_path}.is_critical_point",
                f"is_critical_point 必须为布尔值，实际为 {raw_rally['is_critical_point']!r}",
                session_id=session_id,
                rally_id=rally_id,
            )
        else:
            is_cp = raw_rally["is_critical_point"]

        cp_tags: list[str] | None = None
        if "critical_point_tags" not in raw_rally:
            ctx.error(
                "MISSING_REQUIRED_FIELD",
                f"{r_path}.critical_point_tags",
                "缺少必填字段 'critical_point_tags'（关键分标签数组，非关键分请填 []）",
                session_id=session_id,
                rally_id=rally_id,
            )
        elif not isinstance(raw_rally["critical_point_tags"], list):
            ctx.error(
                "INVALID_TYPE",
                f"{r_path}.critical_point_tags",
                f"critical_point_tags 必须为字符串数组，实际为 {type(raw_rally['critical_point_tags']).__name__}",
                session_id=session_id,
                rally_id=rally_id,
            )
        else:
            parsed_tags: list[str] = []
            seen_tags: set[str] = set()
            tags_valid = True
            for t_idx, tag in enumerate(raw_rally["critical_point_tags"]):
                t_path = f"{r_path}.critical_point_tags[{t_idx}]"
                if not isinstance(tag, str) or tag not in VALID_CRITICAL_POINT_TAGS:
                    ctx.error(
                        "INVALID_CRITICAL_POINT_TAG",
                        t_path,
                        f"非法关键分标签 {tag!r}（允许：{sorted(VALID_CRITICAL_POINT_TAGS)}）",
                        session_id=session_id,
                        rally_id=rally_id,
                    )
                    tags_valid = False
                    continue
                if tag in seen_tags:
                    ctx.error(
                        "DUPLICATE_CRITICAL_POINT_TAG",
                        t_path,
                        f"重复的关键分标签 {tag!r}",
                        session_id=session_id,
                        rally_id=rally_id,
                    )
                    tags_valid = False
                    continue
                seen_tags.add(tag)
                parsed_tags.append(tag)
            if tags_valid:
                cp_tags = parsed_tags

        if is_cp is not None and cp_tags is not None:
            if not is_cp and len(cp_tags) > 0:
                ctx.error(
                    "CRITICAL_POINT_FLAG_CONFLICT",
                    f"{r_path}.critical_point_tags",
                    f"is_critical_point=false 时 critical_point_tags 必须为空数组，实际为 {cp_tags}",
                    session_id=session_id,
                    rally_id=rally_id,
                )
            elif is_cp and len(cp_tags) == 0:
                ctx.error(
                    "CRITICAL_POINT_TAGS_EMPTY",
                    f"{r_path}.critical_point_tags",
                    "is_critical_point=true 时 critical_point_tags 至少需要 1 个标签",
                    session_id=session_id,
                    rally_id=rally_id,
                )

            if before_pair is not None and game_num is not None:
                ba, bb = before_pair
                gp_sides = rules.game_point_sides(ba, bb)
                deuce_stage = rules.is_deuce_stage(ba, bb)
                interval_pt = rules.is_interval_point(ba, bb)

                if "deuce" in cp_tags and not deuce_stage:
                    ctx.error(
                        "INVALID_DEUCE_TAG",
                        f"{r_path}.critical_point_tags",
                        f"回合前比分 {ba}-{bb} 未达到平分延分线（{rules.deuce_points} 分），不能标注 'deuce'",
                        session_id=session_id,
                        rally_id=rally_id,
                    )
                if "game_point" in cp_tags and not gp_sides:
                    ctx.error(
                        "INVALID_GAME_POINT_TAG",
                        f"{r_path}.critical_point_tags",
                        f"回合前比分 {ba}-{bb} 双方均未到局点（target={rules.target_points}, cap={rules.cap_points}），不能标注 'game_point'",
                        session_id=session_id,
                        rally_id=rally_id,
                    )
                if "match_point" in cp_tags:
                    if not gp_sides:
                        ctx.error(
                            "INVALID_MATCH_POINT_TAG",
                            f"{r_path}.critical_point_tags",
                            f"回合前比分 {ba}-{bb} 双方均未到局点，不能标注 'match_point'",
                            session_id=session_id,
                            rally_id=rally_id,
                        )
                    elif game_num < rules.games_to_win:
                        ctx.error(
                            "INVALID_MATCH_POINT_IN_EARLY_GAME",
                            f"{r_path}.critical_point_tags",
                            f"{rules.best_of_games} 局 {rules.games_to_win} 胜赛制下，第 {game_num} 局不可能出现 'match_point'",
                            session_id=session_id,
                            rally_id=rally_id,
                        )
                    elif games_won_known:
                        if not any(games_won[s] == rules.games_to_win - 1 for s in gp_sides):
                            ctx.error(
                                "INVALID_MATCH_POINT_FOR_SCORE",
                                f"{r_path}.critical_point_tags",
                                f"当前已胜局 {games_won}，局点方 {gp_sides} 尚未拿到赛点（需要已胜 {rules.games_to_win - 1} 局），不能标注 'match_point'",
                                session_id=session_id,
                                rally_id=rally_id,
                            )

                if "interval_point" in cp_tags and not interval_pt:
                    ctx.error(
                        "INVALID_INTERVAL_POINT_TAG",
                        f"{r_path}.critical_point_tags",
                        f"回合前比分 {ba}-{bb} 并非局中技术暂停前关键分（领先方须处于 {rules.interval_points - 1} 分），不能标注 'interval_point'",
                        session_id=session_id,
                        rally_id=rally_id,
                    )

                # Catch missed objective BWF critical points (game/match point or deuce)
                if (gp_sides or deuce_stage) and not is_cp:
                    ctx.error(
                        "MISSING_CRITICAL_POINT_MARK",
                        f"{r_path}.is_critical_point",
                        f"回合前比分 {ba}-{bb} 属于客观 BWF 关键分（局点方={gp_sides or '无'}，延分={deuce_stage}），is_critical_point 必须标为 true",
                        session_id=session_id,
                        rally_id=rally_id,
                    )
                else:
                    if gp_sides and not ({"game_point", "match_point"} & set(cp_tags)):
                        ctx.error(
                            "MISSING_GAME_OR_MATCH_POINT_TAG",
                            f"{r_path}.critical_point_tags",
                            f"回合前比分 {ba}-{bb} 已到局点（{gp_sides}），critical_point_tags 必须包含 'game_point' 或 'match_point'",
                            session_id=session_id,
                            rally_id=rally_id,
                        )
                    if deuce_stage and "deuce" not in cp_tags:
                        ctx.error(
                            "MISSING_DEUCE_TAG",
                            f"{r_path}.critical_point_tags",
                            f"回合前比分 {ba}-{bb} 已进入延分阶段（>={rules.deuce_points}），critical_point_tags 必须包含 'deuce'",
                            session_id=session_id,
                            rally_id=rally_id,
                        )

        # 6. Optional rally enrichment fields
        if "strokes" in raw_rally:
            st = raw_rally["strokes"]
            if not _is_int(st) or int(st) < 0:
                ctx.error(
                    "INVALID_VALUE",
                    f"{r_path}.strokes",
                    f"strokes 必须为非负整数，实际为 {st!r}",
                    session_id=session_id,
                    rally_id=rally_id,
                )
        for str_field in ("reason", "notes"):
            if str_field in raw_rally and not isinstance(raw_rally[str_field], str):
                ctx.error(
                    "INVALID_TYPE",
                    f"{r_path}.{str_field}",
                    f"{str_field} 必须为字符串，实际为 {type(raw_rally[str_field]).__name__}",
                    session_id=session_id,
                    rally_id=rally_id,
                )
        if "rally_tags" in raw_rally:
            rtags = raw_rally["rally_tags"]
            if not isinstance(rtags, list):
                ctx.error(
                    "INVALID_TYPE",
                    f"{r_path}.rally_tags",
                    f"rally_tags 必须为字符串数组，实际为 {type(rtags).__name__}",
                    session_id=session_id,
                    rally_id=rally_id,
                )
            else:
                seen_rtags: set[str] = set()
                for rt_idx, rt in enumerate(rtags):
                    if not _is_non_empty_str(rt):
                        ctx.error(
                            "INVALID_VALUE",
                            f"{r_path}.rally_tags[{rt_idx}]",
                            f"rally_tags 元素必须为非空字符串，实际为 {rt!r}",
                            session_id=session_id,
                            rally_id=rally_id,
                        )
                    elif rt in seen_rtags:
                        ctx.error(
                            "DUPLICATE_VALUE",
                            f"{r_path}.rally_tags[{rt_idx}]",
                            f"rally_tags 中存在重复标签 {rt!r}",
                            session_id=session_id,
                            rally_id=rally_id,
                        )
                    else:
                        seen_rtags.add(rt)

        # Update game/match ledger after rally completes
        if game_num is not None and after_pair is not None:
            winner_after = rules.game_winner(after_pair[0], after_pair[1])
            if winner_after is not None:
                games_won[winner_after] += 1
                if games_won[winner_after] >= rules.games_to_win:
                    match_decided = True
            prev_game = game_num
            prev_after = after_pair
            prev_scorer = scorer
            prev_server = server

    if "highlights" in raw_session:
        _validate_highlights(
            ctx,
            raw_session["highlights"],
            f"{s_path}.highlights",
            duration_sec=duration_sec,
            session_id=session_id,
            known_rally_ids=seen_rally_ids,
        )

    return len(raw_rallies)


def validate_rally_annotation_payload(
    payload: Any,
    *,
    source: str = "<memory>",
    strict_warnings: bool = False,
) -> ValidationResult:
    """Validate an in-memory rally annotation JSON payload against v1 schema & BWF rules."""
    ctx = _ValidatorContext()

    if not isinstance(payload, Mapping):
        ctx.error(
            "INVALID_TYPE",
            "$",
            f"标注文件根节点必须为 JSON object，实际为 {type(payload).__name__}",
        )
        return ValidationResult(
            valid=False,
            source=source,
            schema_version=None,
            is_synthetic=None,
            session_count=0,
            rally_count=0,
            issues=tuple(ctx.issues),
        )

    _check_unknown_keys(ctx, payload, ALLOWED_ROOT_KEYS, "$")

    schema_version = payload.get("schema_version")
    if "schema_version" not in payload:
        ctx.error("MISSING_REQUIRED_FIELD", "$.schema_version", "缺少必填字段 'schema_version'")
    elif schema_version != SCHEMA_VERSION:
        ctx.error(
            "INVALID_SCHEMA_VERSION",
            "$.schema_version",
            f"schema_version 必须为 {SCHEMA_VERSION!r}，实际为 {schema_version!r}",
        )

    for str_req in ("dataset_id", "dataset_name"):
        if str_req not in payload:
            ctx.error("MISSING_REQUIRED_FIELD", f"$.{str_req}", f"缺少必填字段 '{str_req}'")
        elif not _is_non_empty_str(payload[str_req]):
            ctx.error(
                "INVALID_VALUE",
                f"$.{str_req}",
                f"{str_req} 必须为非空字符串，实际为 {payload[str_req]!r}",
            )

    is_synthetic: bool | None = None
    if "is_synthetic" not in payload:
        ctx.error("MISSING_REQUIRED_FIELD", "$.is_synthetic", "缺少必填字段 'is_synthetic'")
    elif not isinstance(payload["is_synthetic"], bool):
        ctx.error(
            "INVALID_TYPE",
            "$.is_synthetic",
            f"is_synthetic 必须为布尔值，实际为 {payload['is_synthetic']!r}",
        )
    else:
        is_synthetic = payload["is_synthetic"]

    data_origin: str | None = None
    if "data_origin" not in payload:
        ctx.error("MISSING_REQUIRED_FIELD", "$.data_origin", "缺少必填字段 'data_origin'")
    elif payload["data_origin"] not in VALID_DATA_ORIGINS:
        ctx.error(
            "INVALID_ENUM",
            "$.data_origin",
            f"data_origin 非法：{payload['data_origin']!r}（允许：{sorted(VALID_DATA_ORIGINS)}）",
        )
    else:
        data_origin = str(payload["data_origin"])

    license_cleared: bool | None = None
    if "license_cleared" not in payload:
        ctx.error("MISSING_REQUIRED_FIELD", "$.license_cleared", "缺少必填字段 'license_cleared'")
    elif not isinstance(payload["license_cleared"], bool):
        ctx.error(
            "INVALID_TYPE",
            "$.license_cleared",
            f"license_cleared 必须为布尔值，实际为 {payload['license_cleared']!r}",
        )
    else:
        license_cleared = payload["license_cleared"]

    # Honesty & licensing cross-checks
    if is_synthetic is not None and data_origin is not None:
        if is_synthetic and data_origin != "synthetic_fixture":
            ctx.error(
                "SYNTHETIC_ORIGIN_MISMATCH",
                "$.data_origin",
                f"is_synthetic=true 时 data_origin 必须为 'synthetic_fixture'，实际为 {data_origin!r}",
            )
        elif not is_synthetic and data_origin == "synthetic_fixture":
            ctx.error(
                "SYNTHETIC_ORIGIN_MISMATCH",
                "$.data_origin",
                "data_origin='synthetic_fixture' 时 is_synthetic 必须为 true",
            )

    if is_synthetic is True and license_cleared is True:
        ctx.error(
            "SYNTHETIC_CANNOT_BE_LICENSE_CLEARED",
            "$.license_cleared",
            "合成数据禁止标记 license_cleared=true（防止绕过总指令 §3.1 正式发布门禁）",
        )
    if data_origin == "public_research_only" and license_cleared is True:
        ctx.error(
            "RESEARCH_ONLY_CANNOT_BE_COMMERCIAL_CLEARED",
            "$.license_cleared",
            "public_research_only 数据禁止标记 license_cleared=true",
        )

    if "real_court_benchmark" in payload:
        rcb = payload["real_court_benchmark"]
        if not isinstance(rcb, bool):
            ctx.error(
                "INVALID_TYPE",
                "$.real_court_benchmark",
                f"real_court_benchmark 必须为布尔值，实际为 {rcb!r}",
            )
        elif is_synthetic is not None and rcb != (not is_synthetic):
            ctx.error(
                "BENCHMARK_FLAG_MISMATCH",
                "$.real_court_benchmark",
                f"real_court_benchmark={rcb} 与 is_synthetic={is_synthetic} 冲突（两者必须互反）",
            )

    if is_synthetic is False:
        if "license_source" not in payload or not _is_non_empty_str(payload.get("license_source")):
            ctx.error(
                "MISSING_LICENSE_SOURCE",
                "$.license_source",
                "非合成数据（is_synthetic=false）必须填写 license_source（指向对应数据集的 LICENSE_SOURCE.md）",
            )
    elif "license_source" in payload and not _is_non_empty_str(payload["license_source"]):
        ctx.error(
            "INVALID_VALUE",
            "$.license_source",
            f"license_source 必须为非空字符串，实际为 {payload['license_source']!r}",
        )

    for opt_str in ("warning", "notes", "created_at", "annotator"):
        if opt_str in payload and not isinstance(payload[opt_str], str):
            ctx.error(
                "INVALID_TYPE",
                f"$.{opt_str}",
                f"{opt_str} 必须为字符串，实际为 {type(payload[opt_str]).__name__}",
            )

    if is_synthetic is True and not _is_non_empty_str(payload.get("warning")):
        ctx.warn(
            "MISSING_SYNTHETIC_WARNING",
            "$.warning",
            "合成数据建议填写 warning 字段，明确声明非真实球场数据",
        )

    session_count = 0
    rally_count = 0
    if "sessions" not in payload:
        ctx.error("MISSING_REQUIRED_FIELD", "$.sessions", "缺少必填字段 'sessions'")
    elif not isinstance(payload["sessions"], list) or len(payload["sessions"]) == 0:
        ctx.error("EMPTY_SESSIONS", "$.sessions", "sessions 必须为非空数组（至少包含 1 个场次）")
    else:
        seen_session_ids: set[str] = set()
        session_count = len(payload["sessions"])
        for idx, sess in enumerate(payload["sessions"]):
            rally_count += _validate_session(ctx, sess, idx, seen_session_ids)

    has_error = any(i.severity == "error" for i in ctx.issues)
    has_warning = any(i.severity == "warning" for i in ctx.issues)
    valid = not has_error and (not strict_warnings or not has_warning)

    return ValidationResult(
        valid=valid,
        source=source,
        schema_version=str(schema_version) if isinstance(schema_version, str) else None,
        is_synthetic=is_synthetic,
        session_count=session_count,
        rally_count=rally_count,
        issues=tuple(ctx.issues),
    )


def validate_rally_annotation_file(
    path: str | Path,
    *,
    strict_warnings: bool = False,
) -> ValidationResult:
    """Read and validate a rally annotation JSON file from disk."""
    file_path = Path(path)
    source = str(file_path)
    try:
        raw_text = file_path.read_text(encoding="utf-8")
    except OSError as exc:
        return ValidationResult(
            valid=False,
            source=source,
            schema_version=None,
            is_synthetic=None,
            session_count=0,
            rally_count=0,
            issues=(
                ValidationIssue(
                    severity="error",
                    code="FILE_READ_ERROR",
                    path="$",
                    message=f"无法读取文件：{exc}",
                ),
            ),
        )

    try:
        payload = json.loads(raw_text)
    except json.JSONDecodeError as exc:
        return ValidationResult(
            valid=False,
            source=source,
            schema_version=None,
            is_synthetic=None,
            session_count=0,
            rally_count=0,
            issues=(
                ValidationIssue(
                    severity="error",
                    code="INVALID_JSON",
                    path=f"$ (line {exc.lineno}, col {exc.colno})",
                    message=f"JSON 解析失败：{exc.msg}",
                ),
            ),
        )

    return validate_rally_annotation_payload(
        payload, source=source, strict_warnings=strict_warnings
    )


def format_validation_result(result: ValidationResult) -> str:
    """Render a human-readable locatable validation summary."""
    status = "PASS" if result.valid else "FAIL"
    syn_tag = " [SYNTHETIC]" if result.is_synthetic else ""
    lines = [
        f"[{status}] {result.source}{syn_tag} — "
        f"{result.session_count} session(s), {result.rally_count} rally(ies), "
        f"{len(result.errors)} error(s), {len(result.warnings)} warning(s)"
    ]
    for issue in result.issues:
        ctx_parts: list[str] = []
        if issue.session_id is not None:
            ctx_parts.append(f"session={issue.session_id}")
        if issue.rally_id is not None:
            ctx_parts.append(f"rally_id={issue.rally_id}")
        ctx_str = f" ({', '.join(ctx_parts)})" if ctx_parts else ""
        lines.append(
            f"  - {issue.severity.upper()} [{issue.code}] {issue.path}{ctx_str}: {issue.message}"
        )
    return "\n".join(lines)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description=(
            "Kwils 羽毛球回合标注格式校验器 CLI（纯 Python 标准库，零 AGPL）。"
            "校验回合起止、发球方、得分方、BWF 比分连续性、关键分标记与数据授权诚实性，并输出可定位错误路径。"
        )
    )
    parser.add_argument(
        "files",
        nargs="+",
        type=Path,
        help="一个或多个待校验的回合标注 JSON 文件路径",
    )
    parser.add_argument(
        "--strict-warnings",
        action="store_true",
        help="将 warning 也视为校验失败（返回非零退出码）",
    )
    parser.add_argument(
        "--json",
        action="store_true",
        dest="json_output",
        help="以结构化 JSON 格式输出校验结果",
    )
    return parser


def main(argv: Sequence[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    results = [
        validate_rally_annotation_file(path, strict_warnings=args.strict_warnings)
        for path in args.files
    ]
    all_valid = all(r.valid for r in results)

    if args.json_output:
        summary = {
            "schema_version": SCHEMA_VERSION,
            "schema_path": str(SCHEMA_PATH),
            "all_valid": all_valid,
            "file_count": len(results),
            "results": [r.to_dict() for r in results],
        }
        print(json.dumps(summary, ensure_ascii=False, indent=2))
    else:
        for res in results:
            print(format_validation_result(res))

    return 0 if all_valid else 1


if __name__ == "__main__":
    raise SystemExit(main())
