"""Unit tests for Kwils M3 rally annotation schema v1 and validator CLI.

Covers positive cases (synthetic fixture, real multi-game BWF 21/15/11 transitions,
cap sudden-death, let re-serves, partial clips) and negative cases with exact
locatable JSON path + error code verification, plus CLI exit codes.
"""

from __future__ import annotations

import copy
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Any

AI_DIR = Path(__file__).resolve().parent.parent
if str(AI_DIR) not in sys.path:
    sys.path.insert(0, str(AI_DIR))

from eval.annotation_validator import (  # noqa: E402
    SCHEMA_PATH,
    SCHEMA_VERSION,
    format_validation_result,
    validate_rally_annotation_file,
    validate_rally_annotation_payload,
)

FIXTURE_PATH = AI_DIR / "eval" / "fixtures" / "synthetic_rally_annotations_v1.json"
VALIDATOR_SCRIPT = AI_DIR / "scripts" / "validate_rally_annotations.py"


def _make_minimal_valid_real_payload() -> dict[str, Any]:
    """Build a valid non-synthetic BWF 21-point 2-game match snippet."""
    return {
        "schema_version": SCHEMA_VERSION,
        "dataset_id": "kwils_real_unit_test_v1",
        "dataset_name": "单元测试用真实球场结构样例（非真视频）",
        "is_synthetic": False,
        "data_origin": "kwils_self_captured",
        "license_cleared": True,
        "real_court_benchmark": True,
        "license_source": "datasets/kwils_real_unit_test_v1/LICENSE_SOURCE.md",
        "sessions": [
            {
                "session_id": "match_real_01",
                "match_type": "singles",
                "duration_sec": 200.0,
                "scoring_system": {
                    "target_points": 21,
                    "cap_points": 30,
                    "win_by": 2,
                    "best_of_games": 3,
                },
                "initial_games_won": {"A": 0, "B": 0},
                "allow_score_gaps": False,
                "rallies": [
                    {
                        "rally_id": 1,
                        "start_time": 10.0,
                        "end_time": 22.0,
                        "server": "A",
                        "server_player": "A1",
                        "scorer": "A",
                        "score": {
                            "game": 1,
                            "before": {"A": 19, "B": 19},
                            "after": {"A": 20, "B": 19},
                        },
                        "is_critical_point": True,
                        "critical_point_tags": ["clutch"],
                        "strokes": 12,
                        "reason": "杀球得分",
                    },
                    {
                        "rally_id": 2,
                        "start_time": 34.0,
                        "end_time": 46.0,
                        "server": "A",
                        "server_player": "A1",
                        "scorer": "A",
                        "score": {
                            "game": 1,
                            "before": {"A": 20, "B": 19},
                            "after": {"A": 21, "B": 19},
                        },
                        "is_critical_point": True,
                        "critical_point_tags": ["game_point"],
                        "strokes": 10,
                    },
                    {
                        "rally_id": 3,
                        "start_time": 90.0,
                        "end_time": 102.0,
                        "server": "A",
                        "server_player": "A1",
                        "scorer": "B",
                        "score": {
                            "game": 2,
                            "before": {"A": 0, "B": 0},
                            "after": {"A": 0, "B": 1},
                        },
                        "is_critical_point": False,
                        "critical_point_tags": [],
                        "strokes": 8,
                    },
                ],
                "highlights": [
                    {
                        "start_time": 36.0,
                        "end_time": 46.5,
                        "highlight_type": "关键分",
                        "confidence": 1.0,
                        "user_marked": True,
                        "ai_recommended": False,
                        "rally_id": 2,
                    }
                ],
            }
        ],
    }


class SchemaAndPositiveValidationTests(unittest.TestCase):
    def test_json_schema_file_exists_and_declares_required_fields(self) -> None:
        self.assertTrue(SCHEMA_PATH.exists())
        schema = json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))
        self.assertEqual(schema["properties"]["schema_version"]["const"], SCHEMA_VERSION)
        rally_required = set(schema["$defs"]["rally"]["required"])
        self.assertEqual(
            rally_required,
            {
                "rally_id",
                "start_time",
                "end_time",
                "server",
                "scorer",
                "score",
                "is_critical_point",
                "critical_point_tags",
            },
        )

    def test_bundled_synthetic_rally_fixture_passes_cleanly(self) -> None:
        res = validate_rally_annotation_file(FIXTURE_PATH)
        self.assertTrue(res.valid, msg=format_validation_result(res))
        self.assertEqual(res.error_count if hasattr(res, "error_count") else len(res.errors), 0)
        self.assertEqual(len(res.warnings), 0)
        self.assertTrue(res.is_synthetic)
        self.assertEqual(res.session_count, 2)
        self.assertEqual(res.rally_count, 24)

    def test_real_multi_game_transition_and_cap_sudden_death_pass(self) -> None:
        payload = _make_minimal_valid_real_payload()
        res = validate_rally_annotation_payload(payload)
        self.assertTrue(res.valid, msg=format_validation_result(res))

        # Test BWF 21-point 29-29 sudden-death cap -> 30-29
        cap_payload = copy.deepcopy(payload)
        cap_payload["sessions"][0]["highlights"] = []
        cap_payload["sessions"][0]["rallies"] = [
            {
                "rally_id": 1,
                "start_time": 10.0,
                "end_time": 28.0,
                "server": "B",
                "server_player": "B1",
                "scorer": "A",
                "score": {
                    "game": 1,
                    "before": {"A": 29, "B": 29},
                    "after": {"A": 30, "B": 29},
                },
                "is_critical_point": True,
                "critical_point_tags": ["deuce", "game_point"],
            }
        ]
        cap_res = validate_rally_annotation_payload(cap_payload)
        self.assertTrue(cap_res.valid, msg=format_validation_result(cap_res))

    def test_bwf15_and_allow_score_gaps_partial_clip_pass(self) -> None:
        payload = _make_minimal_valid_real_payload()
        sess = payload["sessions"][0]
        sess["scoring_system"] = {"target_points": 15, "cap_points": 21, "win_by": 2, "best_of_games": 3}
        sess["allow_score_gaps"] = True
        sess["highlights"] = []
        sess["rallies"] = [
            {
                "rally_id": 1,
                "start_time": 5.0,
                "end_time": 15.0,
                "server": "A",
                "scorer": "B",
                "score": {"game": 1, "before": {"A": 7, "B": 5}, "after": {"A": 7, "B": 6}},
                "is_critical_point": True,
                "critical_point_tags": ["interval_point"],
            },
            {
                "rally_id": 2,
                "start_time": 50.0,
                "end_time": 66.0,
                "server": "A",
                "scorer": "A",
                "score": {"game": 1, "before": {"A": 14, "B": 14}, "after": {"A": 15, "B": 14}},
                "is_critical_point": True,
                "critical_point_tags": ["deuce"],
            },
        ]
        res = validate_rally_annotation_payload(payload)
        self.assertTrue(res.valid, msg=format_validation_result(res))

    def test_best_of_1_match_point_in_game_1_passes(self) -> None:
        payload = _make_minimal_valid_real_payload()
        sess = payload["sessions"][0]
        sess["scoring_system"] = {"target_points": 21, "cap_points": 30, "win_by": 2, "best_of_games": 1}
        sess["highlights"] = []
        sess["rallies"] = [
            {
                "rally_id": 1,
                "start_time": 10.0,
                "end_time": 24.0,
                "server": "A",
                "server_player": "A1",
                "scorer": "A",
                "score": {"game": 1, "before": {"A": 20, "B": 18}, "after": {"A": 21, "B": 18}},
                "is_critical_point": True,
                "critical_point_tags": ["match_point"],
            }
        ]
        res = validate_rally_annotation_payload(payload)
        self.assertTrue(res.valid, msg=format_validation_result(res))

    def test_json_schema_draft202012_cross_check_if_installed(self) -> None:
        try:
            from jsonschema import Draft202012Validator  # type: ignore[import-not-found]
        except ImportError:
            self.skipTest("jsonschema package not installed; runtime validator is stdlib-only")
        schema = json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))
        Draft202012Validator.check_schema(schema)
        validator = Draft202012Validator(schema)

        syn_payload = json.loads(FIXTURE_PATH.read_text(encoding="utf-8"))
        self.assertEqual(list(validator.iter_errors(syn_payload)), [])
        self.assertEqual(list(validator.iter_errors(_make_minimal_valid_real_payload())), [])

        bad_syn = copy.deepcopy(syn_payload)
        bad_syn["license_cleared"] = True
        self.assertGreater(len(list(validator.iter_errors(bad_syn))), 0)

        bad_cp = _make_minimal_valid_real_payload()
        bad_cp["sessions"][0]["rallies"][0]["critical_point_tags"] = []
        self.assertGreater(len(list(validator.iter_errors(bad_cp))), 0)


class NegativeValidationAndLocatableErrorTests(unittest.TestCase):
    def _error_codes_and_paths(self, payload: Any) -> list[tuple[str, str]]:
        res = validate_rally_annotation_payload(payload)
        self.assertFalse(res.valid)
        return [(issue.code, issue.path) for issue in res.errors]

    def test_honesty_and_license_violations_rejected(self) -> None:
        syn_cleared = json.loads(FIXTURE_PATH.read_text(encoding="utf-8"))
        syn_cleared["license_cleared"] = True
        errs = self._error_codes_and_paths(syn_cleared)
        self.assertIn(("SYNTHETIC_CANNOT_BE_LICENSE_CLEARED", "$.license_cleared"), errs)

        research_cleared = _make_minimal_valid_real_payload()
        research_cleared["data_origin"] = "public_research_only"
        research_cleared["license_cleared"] = True
        errs = self._error_codes_and_paths(research_cleared)
        self.assertIn(("RESEARCH_ONLY_CANNOT_BE_COMMERCIAL_CLEARED", "$.license_cleared"), errs)

        missing_lic = _make_minimal_valid_real_payload()
        del missing_lic["license_source"]
        errs = self._error_codes_and_paths(missing_lic)
        self.assertIn(("MISSING_LICENSE_SOURCE", "$.license_source"), errs)

        origin_mismatch = json.loads(FIXTURE_PATH.read_text(encoding="utf-8"))
        origin_mismatch["data_origin"] = "kwils_self_captured"
        errs = self._error_codes_and_paths(origin_mismatch)
        self.assertIn(("SYNTHETIC_ORIGIN_MISMATCH", "$.data_origin"), errs)

    def test_temporal_bounds_overlap_and_out_of_order(self) -> None:
        # end_time <= start_time
        bad_range = _make_minimal_valid_real_payload()
        bad_range["sessions"][0]["rallies"][0]["end_time"] = 10.0
        errs = self._error_codes_and_paths(bad_range)
        self.assertIn(("INVALID_TIME_RANGE", "$.sessions[0].rallies[0].end_time"), errs)

        # end_time > duration_sec
        exceeds = _make_minimal_valid_real_payload()
        exceeds["sessions"][0]["rallies"][2]["end_time"] = 250.0
        errs = self._error_codes_and_paths(exceeds)
        self.assertIn(("TIME_EXCEEDS_DURATION", "$.sessions[0].rallies[2].end_time"), errs)

        # overlap between rally 0 (10..22) and rally 1 (20..46)
        overlap = _make_minimal_valid_real_payload()
        overlap["sessions"][0]["rallies"][1]["start_time"] = 20.0
        errs = self._error_codes_and_paths(overlap)
        self.assertIn(("RALLY_OVERLAP", "$.sessions[0].rallies[1].start_time"), errs)

        # out of order
        ooo = _make_minimal_valid_real_payload()
        ooo["sessions"][0]["rallies"][1]["start_time"] = 5.0
        errs = self._error_codes_and_paths(ooo)
        self.assertIn(("RALLIES_OUT_OF_ORDER", "$.sessions[0].rallies[1].start_time"), errs)

    def test_server_scorer_and_bwf_score_progression_errors(self) -> None:
        # Wrong score delta for scorer
        bad_delta = _make_minimal_valid_real_payload()
        bad_delta["sessions"][0]["rallies"][0]["score"]["after"] = {"A": 19, "B": 20}
        errs = self._error_codes_and_paths(bad_delta)
        self.assertIn(("SCORE_DELTA_MISMATCH", "$.sessions[0].rallies[0].score.after"), errs)

        # Wrong BWF service transfer in same game
        bad_serve = _make_minimal_valid_real_payload()
        bad_serve["sessions"][0]["rallies"][1]["server"] = "B"
        bad_serve["sessions"][0]["rallies"][1]["server_player"] = "B1"
        errs = self._error_codes_and_paths(bad_serve)
        self.assertIn(("SERVER_ROTATION_MISMATCH", "$.sessions[0].rallies[1].server"), errs)

        # Server player mismatch with server side and singles slot
        bad_sp = _make_minimal_valid_real_payload()
        bad_sp["sessions"][0]["rallies"][0]["server_player"] = "A2"
        errs = self._error_codes_and_paths(bad_sp)
        self.assertIn(("INVALID_SERVER_PLAYER", "$.sessions[0].rallies[0].server_player"), errs)

        bad_sp2 = _make_minimal_valid_real_payload()
        bad_sp2["sessions"][0]["rallies"][0]["server_player"] = "B1"
        errs = self._error_codes_and_paths(bad_sp2)
        self.assertIn(("SERVER_PLAYER_MISMATCH", "$.sessions[0].rallies[0].server_player"), errs)

        # Score discontinuity within same game
        discont = _make_minimal_valid_real_payload()
        discont["sessions"][0]["rallies"][1]["score"]["before"] = {"A": 20, "B": 18}
        discont["sessions"][0]["rallies"][1]["score"]["after"] = {"A": 21, "B": 18}
        errs = self._error_codes_and_paths(discont)
        self.assertIn(("SCORE_DISCONTINUITY", "$.sessions[0].rallies[1].score.before"), errs)

        # New game score not reset + wrong server
        bad_new_game = _make_minimal_valid_real_payload()
        bad_new_game["sessions"][0]["rallies"][2]["server"] = "B"
        bad_new_game["sessions"][0]["rallies"][2]["server_player"] = "B1"
        bad_new_game["sessions"][0]["rallies"][2]["score"]["before"] = {"A": 1, "B": 0}
        bad_new_game["sessions"][0]["rallies"][2]["score"]["after"] = {"A": 1, "B": 1}
        errs = self._error_codes_and_paths(bad_new_game)
        self.assertIn(("NEW_GAME_SCORE_NOT_RESET", "$.sessions[0].rallies[2].score.before"), errs)
        self.assertIn(("NEW_GAME_SERVER_MISMATCH", "$.sessions[0].rallies[2].server"), errs)

        # Rally starting after game already won
        already_won = _make_minimal_valid_real_payload()
        already_won["sessions"][0]["highlights"] = []
        already_won["sessions"][0]["rallies"] = [
            {
                "rally_id": 1,
                "start_time": 10.0,
                "end_time": 20.0,
                "server": "A",
                "scorer": "A",
                "score": {"game": 1, "before": {"A": 21, "B": 15}, "after": {"A": 22, "B": 15}},
                "is_critical_point": False,
                "critical_point_tags": [],
            }
        ]
        errs = self._error_codes_and_paths(already_won)
        self.assertIn(("GAME_ALREADY_FINISHED_BEFORE_RALLY", "$.sessions[0].rallies[0].score.before"), errs)

        # Starting in game 2 without initial_games_won when allow_score_gaps=false
        missing_init = _make_minimal_valid_real_payload()
        del missing_init["sessions"][0]["initial_games_won"]
        missing_init["sessions"][0]["highlights"] = []
        missing_init["sessions"][0]["rallies"] = [
            {
                "rally_id": 1,
                "start_time": 10.0,
                "end_time": 20.0,
                "server": "A",
                "scorer": "A",
                "score": {"game": 2, "before": {"A": 0, "B": 0}, "after": {"A": 1, "B": 0}},
                "is_critical_point": False,
                "critical_point_tags": [],
            }
        ]
        errs = self._error_codes_and_paths(missing_init)
        self.assertIn(("MISSING_INITIAL_GAMES_WON", "$.sessions[0].initial_games_won"), errs)

        # Match point claimed by side that has 0 games won (A leads 1-0 games, B has 20-18 game point)
        wrong_mp_side = _make_minimal_valid_real_payload()
        wrong_mp_side["sessions"][0]["initial_games_won"] = {"A": 1, "B": 0}
        wrong_mp_side["sessions"][0]["highlights"] = []
        wrong_mp_side["sessions"][0]["rallies"] = [
            {
                "rally_id": 1,
                "start_time": 10.0,
                "end_time": 22.0,
                "server": "B",
                "scorer": "B",
                "score": {"game": 2, "before": {"A": 18, "B": 20}, "after": {"A": 18, "B": 21}},
                "is_critical_point": True,
                "critical_point_tags": ["match_point"],
            }
        ]
        errs = self._error_codes_and_paths(wrong_mp_side)
        self.assertIn(("INVALID_MATCH_POINT_FOR_SCORE", "$.sessions[0].rallies[0].critical_point_tags"), errs)

        # Score regression even when allow_score_gaps=True
        regress = _make_minimal_valid_real_payload()
        regress["sessions"][0]["allow_score_gaps"] = True
        regress["sessions"][0]["highlights"] = []
        regress["sessions"][0]["rallies"] = [
            {
                "rally_id": 1,
                "start_time": 10.0,
                "end_time": 20.0,
                "server": "A",
                "scorer": "A",
                "score": {"game": 1, "before": {"A": 10, "B": 8}, "after": {"A": 11, "B": 8}},
                "is_critical_point": True,
                "critical_point_tags": ["interval_point"],
            },
            {
                "rally_id": 2,
                "start_time": 30.0,
                "end_time": 40.0,
                "server": "A",
                "scorer": "A",
                "score": {"game": 1, "before": {"A": 9, "B": 8}, "after": {"A": 10, "B": 8}},
                "is_critical_point": False,
                "critical_point_tags": [],
            },
        ]
        errs = self._error_codes_and_paths(regress)
        self.assertIn(("SCORE_REGRESSION", "$.sessions[0].rallies[1].score.before"), errs)

        # Rally appearing after match already decided (A already won 1 game, wins game 2, then game 3 appears)
        decided = _make_minimal_valid_real_payload()
        decided["sessions"][0]["initial_games_won"] = {"A": 1, "B": 0}
        decided["sessions"][0]["highlights"] = []
        decided["sessions"][0]["rallies"] = [
            {
                "rally_id": 1,
                "start_time": 10.0,
                "end_time": 22.0,
                "server": "A",
                "scorer": "A",
                "score": {"game": 2, "before": {"A": 20, "B": 18}, "after": {"A": 21, "B": 18}},
                "is_critical_point": True,
                "critical_point_tags": ["match_point"],
            },
            {
                "rally_id": 2,
                "start_time": 50.0,
                "end_time": 62.0,
                "server": "A",
                "scorer": "A",
                "score": {"game": 3, "before": {"A": 0, "B": 0}, "after": {"A": 1, "B": 0}},
                "is_critical_point": False,
                "critical_point_tags": [],
            },
        ]
        errs = self._error_codes_and_paths(decided)
        self.assertIn(("MATCH_ALREADY_DECIDED", "$.sessions[0].rallies[1].score.game"), errs)

        # Initial games won mismatch caught even when allow_score_gaps=True in game 2
        bad_init_gap = _make_minimal_valid_real_payload()
        bad_init_gap["sessions"][0]["allow_score_gaps"] = True
        bad_init_gap["sessions"][0]["initial_games_won"] = {"A": 0, "B": 0}
        bad_init_gap["sessions"][0]["highlights"] = []
        bad_init_gap["sessions"][0]["rallies"] = [
            {
                "rally_id": 1,
                "start_time": 10.0,
                "end_time": 22.0,
                "server": "A",
                "scorer": "A",
                "score": {"game": 2, "before": {"A": 5, "B": 4}, "after": {"A": 6, "B": 4}},
                "is_critical_point": False,
                "critical_point_tags": [],
            }
        ]
        errs = self._error_codes_and_paths(bad_init_gap)
        self.assertIn(("INITIAL_GAMES_WON_MISMATCH", "$.sessions[0].initial_games_won"), errs)

        # Invalid video_meta fields aligned with JSON Schema
        bad_vm = _make_minimal_valid_real_payload()
        bad_vm["sessions"][0]["video_meta"] = {"video_file": "", "resolution": 1080, "venue": 123}
        errs = self._error_codes_and_paths(bad_vm)
        self.assertIn(("INVALID_VALUE", "$.sessions[0].video_meta.video_file"), errs)
        self.assertIn(("INVALID_VALUE", "$.sessions[0].video_meta.resolution"), errs)
        self.assertIn(("INVALID_TYPE", "$.sessions[0].video_meta.venue"), errs)

    def test_critical_point_invariants(self) -> None:
        # Conflict: is_critical_point=False with non-empty tags
        conflict = _make_minimal_valid_real_payload()
        conflict["sessions"][0]["rallies"][2]["critical_point_tags"] = ["clutch"]
        errs = self._error_codes_and_paths(conflict)
        self.assertIn(("CRITICAL_POINT_FLAG_CONFLICT", "$.sessions[0].rallies[2].critical_point_tags"), errs)

        # Empty tags when is_critical_point=True
        empty_tags = _make_minimal_valid_real_payload()
        empty_tags["sessions"][0]["rallies"][0]["critical_point_tags"] = []
        errs = self._error_codes_and_paths(empty_tags)
        self.assertIn(("CRITICAL_POINT_TAGS_EMPTY", "$.sessions[0].rallies[0].critical_point_tags"), errs)

        # Missing mark on objective game point (20-19)
        missed_gp = _make_minimal_valid_real_payload()
        missed_gp["sessions"][0]["rallies"][1]["is_critical_point"] = False
        missed_gp["sessions"][0]["rallies"][1]["critical_point_tags"] = []
        errs = self._error_codes_and_paths(missed_gp)
        self.assertIn(("MISSING_CRITICAL_POINT_MARK", "$.sessions[0].rallies[1].is_critical_point"), errs)

        # False match_point in game 1 of best-of-3
        early_mp = _make_minimal_valid_real_payload()
        early_mp["sessions"][0]["rallies"][1]["critical_point_tags"] = ["match_point"]
        errs = self._error_codes_and_paths(early_mp)
        self.assertIn(("INVALID_MATCH_POINT_IN_EARLY_GAME", "$.sessions[0].rallies[1].critical_point_tags"), errs)

        # False deuce & game_point at 0-0
        false_tags = _make_minimal_valid_real_payload()
        false_tags["sessions"][0]["rallies"][2]["is_critical_point"] = True
        false_tags["sessions"][0]["rallies"][2]["critical_point_tags"] = ["deuce", "game_point", "interval_point"]
        errs = self._error_codes_and_paths(false_tags)
        self.assertIn(("INVALID_DEUCE_TAG", "$.sessions[0].rallies[2].critical_point_tags"), errs)
        self.assertIn(("INVALID_GAME_POINT_TAG", "$.sessions[0].rallies[2].critical_point_tags"), errs)
        self.assertIn(("INVALID_INTERVAL_POINT_TAG", "$.sessions[0].rallies[2].critical_point_tags"), errs)

        # Both game_point and deuce missing on 21-20
        both_missing = _make_minimal_valid_real_payload()
        both_missing["sessions"][0]["highlights"] = []
        both_missing["sessions"][0]["rallies"] = [
            {
                "rally_id": 1,
                "start_time": 10.0,
                "end_time": 24.0,
                "server": "A",
                "scorer": "A",
                "score": {"game": 1, "before": {"A": 21, "B": 20}, "after": {"A": 22, "B": 20}},
                "is_critical_point": True,
                "critical_point_tags": ["clutch"],
            }
        ]
        errs = self._error_codes_and_paths(both_missing)
        self.assertIn(("MISSING_GAME_OR_MATCH_POINT_TAG", "$.sessions[0].rallies[0].critical_point_tags"), errs)
        self.assertIn(("MISSING_DEUCE_TAG", "$.sessions[0].rallies[0].critical_point_tags"), errs)

    def test_unknown_field_duplicate_ids_and_strict_warnings(self) -> None:
        typo = _make_minimal_valid_real_payload()
        typo["sessions"][0]["rallies"][0]["critcal_point"] = True
        errs = self._error_codes_and_paths(typo)
        self.assertIn(("UNKNOWN_FIELD", "$.sessions[0].rallies[0].critcal_point"), errs)

        dup_rid = _make_minimal_valid_real_payload()
        dup_rid["sessions"][0]["rallies"][1]["rally_id"] = 1
        errs = self._error_codes_and_paths(dup_rid)
        self.assertIn(("DUPLICATE_RALLY_ID", "$.sessions[0].rallies[1].rally_id"), errs)

        bad_hl_ref = _make_minimal_valid_real_payload()
        bad_hl_ref["sessions"][0]["highlights"][0]["rally_id"] = 999
        errs = self._error_codes_and_paths(bad_hl_ref)
        self.assertIn(("UNKNOWN_RALLY_REFERENCE", "$.sessions[0].highlights[0].rally_id"), errs)

        # Short rally warning (< 0.5s): passes default, fails strict_warnings
        short_rally = _make_minimal_valid_real_payload()
        short_rally["sessions"][0]["rallies"][2]["end_time"] = 90.3
        res_normal = validate_rally_annotation_payload(short_rally, strict_warnings=False)
        res_strict = validate_rally_annotation_payload(short_rally, strict_warnings=True)
        self.assertTrue(res_normal.valid)
        self.assertEqual(len(res_normal.warnings), 1)
        self.assertEqual(res_normal.warnings[0].code, "SHORT_RALLY_DURATION")
        self.assertFalse(res_strict.valid)

    def test_cli_exit_codes_json_and_locatable_text_output(self) -> None:
        # Valid file -> exit 0
        ok_proc = subprocess.run(
            [sys.executable, str(VALIDATOR_SCRIPT), str(FIXTURE_PATH), "--json"],
            check=False,
            capture_output=True,
            text=True,
        )
        self.assertEqual(ok_proc.returncode, 0, msg=ok_proc.stderr)
        parsed = json.loads(ok_proc.stdout)
        self.assertTrue(parsed["all_valid"])
        self.assertEqual(parsed["results"][0]["rally_count"], 24)

        # Invalid file -> exit 1 + locatable path in stdout
        with tempfile.TemporaryDirectory() as tmpdir:
            bad_path = Path(tmpdir) / "bad.json"
            bad_payload = _make_minimal_valid_real_payload()
            bad_payload["sessions"][0]["rallies"][0]["score"]["after"] = {"A": 99, "B": 19}
            bad_path.write_text(json.dumps(bad_payload), encoding="utf-8")

            bad_proc = subprocess.run(
                [sys.executable, str(VALIDATOR_SCRIPT), str(bad_path)],
                check=False,
                capture_output=True,
                text=True,
            )
            self.assertEqual(bad_proc.returncode, 1)
            self.assertIn("[FAIL]", bad_proc.stdout)
            self.assertIn("$.sessions[0].rallies[0].score.after", bad_proc.stdout)
            self.assertIn("SCORE_DELTA_MISMATCH", bad_proc.stdout)

            # Corrupt JSON syntax -> exit 1 with line/col locator
            corrupt_path = Path(tmpdir) / "corrupt.json"
            corrupt_path.write_text("{not valid json", encoding="utf-8")
            corrupt_proc = subprocess.run(
                [sys.executable, str(VALIDATOR_SCRIPT), str(corrupt_path)],
                check=False,
                capture_output=True,
                text=True,
            )
            self.assertEqual(corrupt_proc.returncode, 1)
            self.assertIn("INVALID_JSON", corrupt_proc.stdout)


if __name__ == "__main__":
    unittest.main()
