"""Unit tests for Kwils M3 rally segmentation rule baseline and eval integration.

Covers:
  - Signal-level segmentation behavior (empty, dead time, stray toss rejection,
    boundary backdating/trimming, mid-rally occlusion bridging, severe dropout split,
    position-derived speed, player-count gating, invalid timestamp rejection)
  - Sample frame-level signal fixture (`synthetic_rally_signals_sample_v1.json`)
  - Deterministic end-to-end baseline -> existing evaluation harness metrics
    (F1, tIoU, start/end boundary error, TP/FP/FN diagnostics)
  - Honesty & release gate enforcement (synthetic stays BLOCKED / 测试版;
    real annotations cannot run without real --signals)
  - Zero-AGPL dependency verification across all eval/scripts/tests Python files
"""

from __future__ import annotations

import ast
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

from eval.metrics import BETA_BADGE, evaluate_dataset  # noqa: E402
from eval.rally_baseline import (  # noqa: E402
    BASELINE_MODEL_NAME,
    RallyBaselineConfig,
    SignalSample,
    generate_synthetic_signals_for_dataset,
    segment_dataset_from_signals,
    segment_rallies_from_signals,
)

ANNOTATIONS_FIXTURE = AI_DIR / "eval" / "fixtures" / "synthetic_rally_annotations_v1.json"
SIGNALS_SAMPLE_FIXTURE = AI_DIR / "eval" / "fixtures" / "synthetic_rally_signals_sample_v1.json"
BASELINE_SCRIPT = AI_DIR / "scripts" / "run_rally_baseline.py"


def _make_uniform_timeline(
    duration_sec: float,
    *,
    dt: float = 0.2,
    active_intervals: list[tuple[float, float]] | None = None,
    occlusion_intervals: list[tuple[float, float]] | None = None,
    player_count: int = 2,
) -> list[SignalSample]:
    active_intervals = active_intervals or []
    occlusion_intervals = occlusion_intervals or []
    samples: list[SignalSample] = []
    steps = int(round(duration_sec / dt)) + 1
    for i in range(steps):
        t = round(i * dt, 4)
        in_active = any(s <= t <= e for s, e in active_intervals)
        in_occ = any(s <= t <= e for s, e in occlusion_intervals)
        if in_active:
            samples.append(
                SignalSample(
                    t=t,
                    shuttle_visible=not in_occ,
                    shuttle_confidence=0.0 if in_occ else 0.90,
                    shuttle_speed=0.0 if in_occ else 1.25,
                    player_count=player_count,
                    player_motion=0.62,
                )
            )
        else:
            samples.append(
                SignalSample(
                    t=t,
                    shuttle_visible=False,
                    shuttle_confidence=0.0,
                    shuttle_speed=0.0,
                    player_count=player_count,
                    player_motion=0.12,
                )
            )
    return samples


class RallyBaselineSignalTests(unittest.TestCase):
    def test_empty_and_dead_time_only_produce_no_rallies(self) -> None:
        self.assertEqual(segment_rallies_from_signals([]), [])
        dead_only = _make_uniform_timeline(30.0, active_intervals=[])
        self.assertEqual(segment_rallies_from_signals(dead_only), [])

    def test_rejects_short_stray_shuttle_toss_and_insufficient_players(self) -> None:
        # 0.6s stray toss at 10.0..10.6 must be rejected by start_sustain_sec & min_rally_duration
        stray = _make_uniform_timeline(25.0, active_intervals=[(10.0, 10.6)])
        self.assertEqual(segment_rallies_from_signals(stray), [])

        # Even a long active shuttle sequence with player_count=1 (< min_players=2) is ignored
        solo = _make_uniform_timeline(25.0, active_intervals=[(5.0, 15.0)], player_count=1)
        self.assertEqual(segment_rallies_from_signals(solo), [])

    def test_clean_rally_boundary_backdating_and_trimming(self) -> None:
        samples = _make_uniform_timeline(30.0, active_intervals=[(8.0, 18.0)])
        preds = segment_rallies_from_signals(samples, duration_sec=30.0)
        self.assertEqual(len(preds), 1)
        pred = preds[0]
        self.assertLessEqual(abs(pred["start_time"] - 8.0), 0.25)
        self.assertLessEqual(abs(pred["end_time"] - 18.0), 0.35)
        self.assertEqual(pred["rule_version"], BASELINE_MODEL_NAME)
        self.assertGreater(pred["confidence"], 0.7)

    def test_mid_rally_occlusion_is_bridged_without_fragmentation(self) -> None:
        # 0.8s shuttle occlusion in the middle of a 14s rally while players stay active
        samples = _make_uniform_timeline(
            35.0,
            active_intervals=[(6.0, 20.0)],
            occlusion_intervals=[(12.0, 12.8)],
        )
        preds = segment_rallies_from_signals(samples, duration_sec=35.0)
        self.assertEqual(len(preds), 1)
        self.assertLessEqual(abs(preds[0]["start_time"] - 6.0), 0.25)
        self.assertLessEqual(abs(preds[0]["end_time"] - 20.0), 0.35)

    def test_long_dead_gap_separates_distinct_rallies(self) -> None:
        # 5.0s quiet gap between two rallies -> must stay 2 distinct rallies
        samples = _make_uniform_timeline(
            40.0,
            active_intervals=[(4.0, 14.0), (19.0, 29.0)],
        )
        preds = segment_rallies_from_signals(samples, duration_sec=40.0)
        self.assertEqual(len(preds), 2)
        self.assertLess(preds[0]["end_time"], preds[1]["start_time"])

    def test_short_dual_dropout_between_end_grace_and_merge_gap_is_merged(self) -> None:
        # 1.6s complete dual-dropout (> end_grace_sec=1.4s, <= merge_gap_sec=2.0s)
        # splits raw segments then merges them back into a single rally.
        samples = _make_uniform_timeline(
            35.0,
            active_intervals=[(5.0, 12.0), (13.6, 21.0)],
        )
        preds = segment_rallies_from_signals(samples, duration_sec=35.0)
        self.assertEqual(len(preds), 1)
        self.assertLessEqual(abs(preds[0]["start_time"] - 5.0), 0.25)
        self.assertLessEqual(abs(preds[0]["end_time"] - 21.0), 0.35)

    def test_moderate_confidence_mid_rally_sustains_via_hysteresis(self) -> None:
        # Start with high confidence (0.90), then sustain mid-rally with moderate
        # shuttle confidence (0.40, between 0.36 sustain floor and 0.45 enter floor)
        # and low player motion so sustain relies on the shuttle_sustain branch.
        samples: list[SignalSample] = []
        for i in range(100):
            t = round(i * 0.2, 4)
            if 4.0 <= t < 6.0:
                samples.append(SignalSample(t, True, 0.90, 1.2, 2, 0.55))
            elif 6.0 <= t <= 12.0:
                samples.append(SignalSample(t, True, 0.40, 0.8, 2, 0.25))
            else:
                samples.append(SignalSample(t, False, 0.0, 0.0, 2, 0.10))
        preds = segment_rallies_from_signals(samples, duration_sec=20.0)
        self.assertEqual(len(preds), 1)
        self.assertLessEqual(abs(preds[0]["start_time"] - 4.0), 0.25)
        self.assertLessEqual(abs(preds[0]["end_time"] - 12.0), 0.35)

    def test_position_xy_auto_derives_speed(self) -> None:
        raw_frames: list[dict[str, Any]] = []
        for i in range(60):
            t = round(i * 0.2, 3)
            if 2.0 <= t <= 8.0:
                # Shuttle moves back and forth across court at speed ~1.5 normalized units/sec
                pos = 0.2 + 0.6 * ((i % 2) == 0)
                raw_frames.append(
                    {
                        "t": t,
                        "shuttle_visible": True,
                        "shuttle_confidence": 0.9,
                        "shuttle_x": pos,
                        "shuttle_y": 0.5,
                        "player_count": 2,
                        "player_motion": 0.55,
                    }
                )
            else:
                raw_frames.append(
                    {
                        "t": t,
                        "shuttle_visible": False,
                        "shuttle_confidence": 0.0,
                        "player_count": 2,
                        "player_motion": 0.10,
                    }
                )
        preds = segment_rallies_from_signals(raw_frames, duration_sec=12.0)
        self.assertEqual(len(preds), 1)
        self.assertLessEqual(abs(preds[0]["start_time"] - 2.0), 0.45)
        self.assertLessEqual(abs(preds[0]["end_time"] - 8.0), 0.45)

    def test_sample_signals_fixture_detects_two_rallies_and_ignores_blip(self) -> None:
        payload = json.loads(SIGNALS_SAMPLE_FIXTURE.read_text(encoding="utf-8"))
        self.assertTrue(payload["is_synthetic"])
        pred_payload = segment_dataset_from_signals(payload)
        self.assertTrue(pred_payload["is_synthetic"])
        self.assertEqual(pred_payload["evaluated_tasks"], ["rally_segmentation"])
        rallies = pred_payload["sessions"][0]["rallies"]
        self.assertEqual(len(rallies), 2)
        self.assertAlmostEqual(rallies[0]["start_time"], 3.0, delta=0.55)
        self.assertAlmostEqual(rallies[0]["end_time"], 6.6, delta=0.55)
        self.assertAlmostEqual(rallies[1]["start_time"], 12.0, delta=0.55)
        self.assertAlmostEqual(rallies[1]["end_time"], 15.1, delta=0.55)

    def test_invalid_timestamps_types_and_config_raise(self) -> None:
        with self.assertRaises(ValueError):
            segment_rallies_from_signals(
                [
                    SignalSample(1.0, True, 0.9, 1.0, 2, 0.5),
                    SignalSample(0.5, True, 0.9, 1.0, 2, 0.5),
                ]
            )
        with self.assertRaises(ValueError):
            segment_rallies_from_signals(
                [{"t": True, "shuttle_visible": True, "player_count": 2, "player_motion": 0.5}]
            )
        with self.assertRaises(ValueError):
            segment_rallies_from_signals(
                [{"t": 0.0, "shuttle_visible": "false", "player_count": 2, "player_motion": 0.5}]
            )
        with self.assertRaises(ValueError):
            segment_dataset_from_signals({"sessions": [{"frames": []}]})
        with self.assertRaises(ValueError):
            RallyBaselineConfig(shuttle_speed_enter=0.3, shuttle_speed_sustain=0.8)


class BaselineEvalIntegrationAndCLITests(unittest.TestCase):
    def test_reproducible_metrics_fp_fn_boundary_error_and_beta_gate(self) -> None:
        gt = json.loads(ANNOTATIONS_FIXTURE.read_text(encoding="utf-8"))

        sig_a = generate_synthetic_signals_for_dataset(gt, sample_rate_hz=5.0, seed=20261229)
        sig_b = generate_synthetic_signals_for_dataset(gt, sample_rate_hz=5.0, seed=20261229)
        self.assertEqual(sig_a, sig_b)
        self.assertTrue(sig_a["is_synthetic"])

        preds = segment_dataset_from_signals(sig_a)
        report = evaluate_dataset(gt, preds, rally_tiou=0.5)

        self.assertTrue(report["dataset"]["is_synthetic"])
        self.assertFalse(report["dataset"]["real_court_benchmark"])
        self.assertFalse(report["dataset"]["license_cleared"])
        self.assertEqual(report["overall_release_badge"], BETA_BADGE)

        rally_sum = report["summary"]["rally_segmentation"]
        self.assertEqual(rally_sum["ground_truth_count"], 24)
        self.assertEqual(rally_sum["tp"], 23)
        self.assertEqual(rally_sum["fp"], 1)
        self.assertEqual(rally_sum["fn"], 1)
        self.assertAlmostEqual(rally_sum["f1_micro"], 23.0 / 24.0, places=4)
        self.assertGreater(rally_sum["mean_matched_tiou"], 0.9)
        self.assertIsNotNone(rally_sum["mean_boundary_error_sec"])
        self.assertIsNotNone(rally_sum["mean_start_error_sec"])
        self.assertIsNotNone(rally_sum["mean_end_error_sec"])

        # Inspect FP & FN diagnostic entries per session
        by_sid = {s["session_id"]: s["rally_segmentation"] for s in report["per_session"]}
        # Singles session has 1 FN (the intentional 1.6s service-fault rally #3)
        self.assertEqual(len(by_sid["synthetic_singles_bwf11_01"]["false_negatives"]), 1)
        self.assertEqual(by_sid["synthetic_singles_bwf11_01"]["false_negatives"][0]["gt_rally_id"], 3)
        # Doubles session has 1 FP (the injected stray ball-return volley in the 22s gap)
        self.assertEqual(len(by_sid["synthetic_doubles_bwf21_01"]["false_positives"]), 1)

        # Honesty gate: even though synthetic F1 > 0.85, production gate MUST stay BLOCKED / 测试版
        scorecard = {item["metric"]: item for item in report["directive_scorecard"]}
        self.assertTrue(scorecard["rally_segmentation_f1"]["metric_meets_threshold"])
        self.assertFalse(scorecard["rally_segmentation_f1"]["production_gate_passed"])
        self.assertEqual(scorecard["rally_segmentation_f1"]["ui_badge"], BETA_BADGE)
        # Highlight wasn't run by this rally-only baseline -> honestly marked not_evaluated
        self.assertEqual(scorecard["highlight_precision_at_5"]["status"], "not_evaluated")
        self.assertEqual(scorecard["highlight_precision_at_5"]["ui_badge"], BETA_BADGE)

    def test_cli_end_to_end_outputs_report_and_enforces_safeguards(self) -> None:
        with tempfile.TemporaryDirectory() as tmpdir:
            tmp = Path(tmpdir)
            pred_out = tmp / "preds.json"
            json_out = tmp / "report.json"
            md_out = tmp / "report.md"

            proc = subprocess.run(
                [
                    sys.executable,
                    str(BASELINE_SCRIPT),
                    "--output-predictions",
                    str(pred_out),
                    "--output-json",
                    str(json_out),
                    "--output-md",
                    str(md_out),
                ],
                check=False,
                capture_output=True,
                text=True,
            )
            self.assertEqual(proc.returncode, 0, msg=proc.stderr)
            self.assertTrue(pred_out.exists())
            self.assertTrue(json_out.exists())
            self.assertTrue(md_out.exists())

            md_text = md_out.read_text(encoding="utf-8")
            self.assertIn("SYNTHETIC", md_text)
            self.assertIn("测试版", md_text)
            self.assertIn("BLOCKED", md_text)
            self.assertIn("未达商用门禁", md_text)
            self.assertIn("平均边界误差", md_text)
            self.assertIn("FP（误检）", md_text)
            self.assertIn("FN（漏检）", md_text)

            # --fail-on-gate MUST exit 2 for synthetic data
            gated = subprocess.run(
                [sys.executable, str(BASELINE_SCRIPT), "--no-write", "--fail-on-gate"],
                check=False,
                capture_output=True,
                text=True,
            )
            self.assertEqual(gated.returncode, 2)

            # Safeguard: real (is_synthetic=false) annotation without --signals MUST fail (exit 1)
            real_gt = json.loads(ANNOTATIONS_FIXTURE.read_text(encoding="utf-8"))
            real_gt["is_synthetic"] = False
            real_gt["data_origin"] = "kwils_self_captured"
            real_gt["license_cleared"] = True
            real_gt["real_court_benchmark"] = True
            real_gt["license_source"] = "datasets/real/LICENSE_SOURCE.md"
            real_gt_path = tmp / "real_gt.json"
            real_gt_path.write_text(json.dumps(real_gt), encoding="utf-8")

            blocked_sim = subprocess.run(
                [sys.executable, str(BASELINE_SCRIPT), "--ground-truth", str(real_gt_path), "--no-write"],
                check=False,
                capture_output=True,
                text=True,
            )
            self.assertEqual(blocked_sim.returncode, 1)
            self.assertIn("--signals", blocked_sim.stderr)

            # Safeguard: invalid annotation file fails fast via validator before baseline runs
            bad_gt = json.loads(ANNOTATIONS_FIXTURE.read_text(encoding="utf-8"))
            bad_gt["sessions"][0]["rallies"][0]["end_time"] = 1.0  # < start_time 8.0
            bad_gt_path = tmp / "bad_gt.json"
            bad_gt_path.write_text(json.dumps(bad_gt), encoding="utf-8")

            bad_run = subprocess.run(
                [sys.executable, str(BASELINE_SCRIPT), "--ground-truth", str(bad_gt_path), "--no-write"],
                check=False,
                capture_output=True,
                text=True,
            )
            self.assertEqual(bad_run.returncode, 1)
            self.assertIn("INVALID_TIME_RANGE", bad_run.stderr)

            # Malformed signals JSON returns exit 1 cleanly (no traceback)
            bad_sig_path = tmp / "bad_signals.json"
            bad_sig_path.write_text(json.dumps({"sessions": "not_a_list"}), encoding="utf-8")
            bad_sig_run = subprocess.run(
                [
                    sys.executable,
                    str(BASELINE_SCRIPT),
                    "--ground-truth",
                    str(ANNOTATIONS_FIXTURE),
                    "--signals",
                    str(bad_sig_path),
                    "--no-write",
                ],
                check=False,
                capture_output=True,
                text=True,
            )
            self.assertEqual(bad_sig_run.returncode, 1)
            self.assertIn("信号数据或基线参数非法", bad_sig_run.stderr)

            # Real license-cleared annotations + matching real signals can pass --fail-on-gate (exit 0)
            real_pass_gt = {
                "schema_version": "kwils-rally-annotation-v1",
                "dataset_id": "unit_test_real_gate_pass",
                "dataset_name": "单元测试用真实门禁结构验证（非真实视频）",
                "is_synthetic": False,
                "data_origin": "kwils_self_captured",
                "license_cleared": True,
                "real_court_benchmark": True,
                "license_source": "datasets/unit_test_real/LICENSE_SOURCE.md",
                "sessions": [
                    {
                        "session_id": "real_s1",
                        "match_type": "singles",
                        "duration_sec": 40.0,
                        "rallies": [
                            {
                                "rally_id": 1,
                                "start_time": 4.0,
                                "end_time": 14.0,
                                "server": "A",
                                "scorer": "A",
                                "score": {"game": 1, "before": {"A": 0, "B": 0}, "after": {"A": 1, "B": 0}},
                                "is_critical_point": False,
                                "critical_point_tags": [],
                            },
                            {
                                "rally_id": 2,
                                "start_time": 20.0,
                                "end_time": 30.0,
                                "server": "A",
                                "scorer": "B",
                                "score": {"game": 1, "before": {"A": 1, "B": 0}, "after": {"A": 1, "B": 1}},
                                "is_critical_point": False,
                                "critical_point_tags": [],
                            },
                        ],
                    }
                ],
            }
            real_frames = [
                {
                    "t": s.t,
                    "shuttle_visible": s.shuttle_visible,
                    "shuttle_confidence": s.shuttle_confidence,
                    "shuttle_speed": s.shuttle_speed,
                    "player_count": s.player_count,
                    "player_motion": s.player_motion,
                }
                for s in _make_uniform_timeline(40.0, active_intervals=[(4.0, 14.0), (20.0, 30.0)])
            ]
            real_pass_signals = {
                "schema_version": "kwils-rally-signals-v1",
                "dataset_id": "unit_test_real_gate_pass",
                "is_synthetic": False,
                "sessions": [
                    {
                        "session_id": "real_s1",
                        "match_type": "singles",
                        "duration_sec": 40.0,
                        "frames": real_frames,
                    }
                ],
            }
            real_pass_gt_path = tmp / "real_pass_gt.json"
            real_pass_sig_path = tmp / "real_pass_sig.json"
            real_pass_gt_path.write_text(json.dumps(real_pass_gt), encoding="utf-8")
            real_pass_sig_path.write_text(json.dumps(real_pass_signals), encoding="utf-8")

            pass_run = subprocess.run(
                [
                    sys.executable,
                    str(BASELINE_SCRIPT),
                    "--ground-truth",
                    str(real_pass_gt_path),
                    "--signals",
                    str(real_pass_sig_path),
                    "--no-write",
                    "--fail-on-gate",
                ],
                check=False,
                capture_output=True,
                text=True,
            )
            self.assertEqual(pass_run.returncode, 0, msg=pass_run.stderr)

            # Real annotations with empty/dead signals -> F1=0.0 < 0.85 -> --fail-on-gate exits 2
            real_dead_signals = {
                **real_pass_signals,
                "sessions": [
                    {
                        "session_id": "real_s1",
                        "match_type": "singles",
                        "duration_sec": 40.0,
                        "frames": [
                            {
                                "t": s.t,
                                "shuttle_visible": s.shuttle_visible,
                                "shuttle_confidence": s.shuttle_confidence,
                                "shuttle_speed": s.shuttle_speed,
                                "player_count": s.player_count,
                                "player_motion": s.player_motion,
                            }
                            for s in _make_uniform_timeline(40.0, active_intervals=[])
                        ],
                    }
                ],
            }
            real_dead_sig_path = tmp / "real_dead_sig.json"
            real_dead_sig_path.write_text(json.dumps(real_dead_signals), encoding="utf-8")
            fail_gate_run = subprocess.run(
                [
                    sys.executable,
                    str(BASELINE_SCRIPT),
                    "--ground-truth",
                    str(real_pass_gt_path),
                    "--signals",
                    str(real_dead_sig_path),
                    "--no-write",
                    "--fail-on-gate",
                ],
                check=False,
                capture_output=True,
                text=True,
            )
            self.assertEqual(fail_gate_run.returncode, 2)

    def test_zero_agpl_dependencies_in_eval_and_baseline(self) -> None:
        self.assertNotIn("ultralytics", sys.modules)
        for directory in (AI_DIR / "eval", AI_DIR / "scripts", AI_DIR / "tests"):
            for py_file in directory.glob("*.py"):
                tree = ast.parse(py_file.read_text(encoding="utf-8"), filename=str(py_file))
                for node in ast.walk(tree):
                    if isinstance(node, ast.Import):
                        for alias in node.names:
                            self.assertFalse(
                                alias.name == "ultralytics" or alias.name.startswith("ultralytics."),
                                msg=f"AGPL import found in {py_file}: {alias.name}",
                            )
                    elif isinstance(node, ast.ImportFrom) and node.module:
                        self.assertFalse(
                            node.module == "ultralytics" or node.module.startswith("ultralytics."),
                            msg=f"AGPL from-import found in {py_file}: {node.module}",
                        )


if __name__ == "__main__":
    unittest.main()
