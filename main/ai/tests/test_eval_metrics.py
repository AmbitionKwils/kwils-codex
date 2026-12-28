"""Unit tests for Kwils M3 Rally F1 and Highlight Precision@5 evaluation metrics.

Covers boundary conditions (empty sets, all wrong, all right, duplicates, ranking,
invalid intervals), Directive §3.1 release gate honesty rules, CLI reproducibility,
and zero-AGPL dependency verification.
"""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

AI_DIR = Path(__file__).resolve().parent.parent
if str(AI_DIR) not in sys.path:
    sys.path.insert(0, str(AI_DIR))

from eval.metrics import (  # noqa: E402
    BETA_BADGE,
    DIRECTIVE_TARGETS,
    PASS_BADGE,
    evaluate_dataset,
    evaluate_highlight_precision_at_k,
    evaluate_rally_segmentation,
    temporal_iou,
)

FIXTURES_DIR = AI_DIR / "eval" / "fixtures"
EVALUATE_ALL_SCRIPT = AI_DIR / "scripts" / "evaluate_all.py"


class TemporalIoUTests(unittest.TestCase):
    def test_exact_disjoint_and_partial_overlap(self) -> None:
        self.assertAlmostEqual(temporal_iou((0.0, 10.0), (0.0, 10.0)), 1.0)
        self.assertAlmostEqual(temporal_iou((0.0, 10.0), (10.0, 20.0)), 0.0)
        self.assertAlmostEqual(temporal_iou((0.0, 10.0), (20.0, 30.0)), 0.0)
        self.assertAlmostEqual(temporal_iou((0.0, 10.0), (5.0, 15.0)), 5.0 / 15.0)
        self.assertAlmostEqual(temporal_iou((0.0, 10.0), (2.0, 8.0)), 0.6)

    def test_invalid_interval_raises(self) -> None:
        with self.assertRaises(ValueError):
            temporal_iou((10.0, 10.0), (0.0, 5.0))
        with self.assertRaises(ValueError):
            temporal_iou((-1.0, 5.0), (0.0, 5.0))
        with self.assertRaises(ValueError):
            temporal_iou((8.0, 3.0), (0.0, 5.0))
        with self.assertRaises(ValueError):
            temporal_iou((float("nan"), 5.0), (0.0, 5.0))
        with self.assertRaises(ValueError):
            temporal_iou((0.0, float("inf")), (0.0, 5.0))
        with self.assertRaises(ValueError):
            temporal_iou((True, 5.0), (0.0, 5.0))  # type: ignore[arg-type]


class RallySegmentationBoundaryTests(unittest.TestCase):
    def test_empty_gt_and_empty_predictions(self) -> None:
        res = evaluate_rally_segmentation([], [])
        self.assertTrue(res["is_empty"])
        self.assertEqual(res["tp"], 0)
        self.assertEqual(res["fp"], 0)
        self.assertEqual(res["fn"], 0)
        self.assertEqual(res["precision"], 0.0)
        self.assertEqual(res["recall"], 0.0)
        self.assertEqual(res["f1"], 0.0)
        self.assertEqual(res["mean_matched_tiou"], 0.0)
        self.assertIsNone(res["mean_boundary_error_sec"])

    def test_empty_predictions_with_non_empty_gt(self) -> None:
        gt = [{"start_time": 10.0, "end_time": 20.0}, {"start_time": 30.0, "end_time": 42.0}]
        res = evaluate_rally_segmentation(gt, [])
        self.assertFalse(res["is_empty"])
        self.assertEqual((res["tp"], res["fp"], res["fn"]), (0, 0, 2))
        self.assertEqual((res["precision"], res["recall"], res["f1"]), (0.0, 0.0, 0.0))

    def test_empty_gt_with_non_empty_predictions(self) -> None:
        preds = [{"start_time": 10.0, "end_time": 20.0}]
        res = evaluate_rally_segmentation([], preds)
        self.assertEqual((res["tp"], res["fp"], res["fn"]), (0, 1, 0))
        self.assertEqual((res["precision"], res["recall"], res["f1"]), (0.0, 0.0, 0.0))

    def test_all_wrong_disjoint_and_low_overlap(self) -> None:
        gt = [{"start_time": 10.0, "end_time": 20.0}, {"start_time": 40.0, "end_time": 50.0}]
        # First pred overlaps by 2s (tIoU = 2/18 = 0.111 < 0.5); second is completely disjoint.
        preds = [{"start_time": 18.0, "end_time": 28.0}, {"start_time": 80.0, "end_time": 90.0}]
        res = evaluate_rally_segmentation(gt, preds, tiou_threshold=0.5)
        self.assertEqual((res["tp"], res["fp"], res["fn"]), (0, 2, 2))
        self.assertEqual((res["precision"], res["recall"], res["f1"]), (0.0, 0.0, 0.0))

    def test_all_right_exact_and_jitter(self) -> None:
        gt = [
            {"rally_id": 1, "start_time": 10.0, "end_time": 20.0},
            {"rally_id": 2, "start_time": 35.0, "end_time": 55.0},
        ]
        exact = evaluate_rally_segmentation(gt, gt, tiou_threshold=0.5)
        self.assertEqual((exact["tp"], exact["fp"], exact["fn"]), (2, 0, 0))
        self.assertEqual((exact["precision"], exact["recall"], exact["f1"]), (1.0, 1.0, 1.0))
        self.assertEqual(exact["mean_matched_tiou"], 1.0)
        self.assertEqual(exact["mean_boundary_error_sec"], 0.0)

        jittered = [
            {"start": 10.5, "end": 19.5},
            {"start": 35.0, "end": 54.0},
        ]
        res = evaluate_rally_segmentation(gt, jittered, tiou_threshold=0.5)
        self.assertEqual((res["precision"], res["recall"], res["f1"]), (1.0, 1.0, 1.0))
        self.assertGreater(res["mean_matched_tiou"], 0.9)

    def test_one_to_one_matching_prevents_double_counting(self) -> None:
        gt = [{"start_time": 10.0, "end_time": 20.0}]
        preds = [
            {"start_time": 10.0, "end_time": 20.0},
            {"start_time": 10.5, "end_time": 19.5},
        ]
        res = evaluate_rally_segmentation(gt, preds, tiou_threshold=0.5)
        self.assertEqual((res["tp"], res["fp"], res["fn"]), (1, 1, 0))
        self.assertAlmostEqual(res["precision"], 0.5, places=6)
        self.assertAlmostEqual(res["recall"], 1.0, places=6)
        self.assertAlmostEqual(res["f1"], 2.0 / 3.0, places=6)

    def test_exact_threshold_boundary(self) -> None:
        gt = [{"start_time": 0.0, "end_time": 10.0}]
        # Intersection [0, 5] = 5, union [0, 10] = 10 -> tIoU == 0.5 exactly
        exact_hit = evaluate_rally_segmentation(gt, [{"start_time": 0.0, "end_time": 5.0}], tiou_threshold=0.5)
        self.assertEqual(exact_hit["tp"], 1)
        self.assertEqual(exact_hit["f1"], 1.0)
        # Intersection [0, 4.99] = 4.99, union = 10 -> tIoU = 0.499 < 0.5
        just_miss = evaluate_rally_segmentation(gt, [{"start_time": 0.0, "end_time": 4.99}], tiou_threshold=0.5)
        self.assertEqual(just_miss["tp"], 0)
        self.assertEqual(just_miss["f1"], 0.0)

    def test_invalid_rally_segment_raises(self) -> None:
        with self.assertRaises(ValueError):
            evaluate_rally_segmentation([{"start_time": 20.0, "end_time": 10.0}], [])


class HighlightPrecisionAt5BoundaryTests(unittest.TestCase):
    def _sample_five_gt(self) -> list[dict]:
        return [
            {"start_time": 10.0, "end_time": 20.0, "highlight_type": "杀球"},
            {"start_time": 40.0, "end_time": 55.0, "highlight_type": "长回合"},
            {"start_time": 80.0, "end_time": 90.0, "highlight_type": "网前"},
            {"start_time": 120.0, "end_time": 130.0, "highlight_type": "救球"},
            {"start_time": 160.0, "end_time": 170.0, "highlight_type": "关键分"},
        ]

    def test_empty_sets(self) -> None:
        both_empty = evaluate_highlight_precision_at_k([], [], k=5)
        self.assertTrue(both_empty["is_empty"])
        self.assertEqual(both_empty["precision_at_k"], 0.0)
        self.assertEqual(both_empty["hit_count"], 0)
        self.assertEqual(both_empty["returned_count"], 0)

        no_preds = evaluate_highlight_precision_at_k(self._sample_five_gt(), [], k=5)
        self.assertEqual(no_preds["precision_at_k"], 0.0)
        self.assertEqual(no_preds["hit_count"], 0)

        no_gt = evaluate_highlight_precision_at_k(
            [],
            [{"start_time": i * 20.0, "end_time": i * 20.0 + 8.0, "confidence": 0.9} for i in range(5)],
            k=5,
        )
        self.assertEqual(no_gt["precision_at_k"], 0.0)
        self.assertEqual(no_gt["returned_count"], 5)

    def test_all_wrong(self) -> None:
        gt = self._sample_five_gt()
        wrong_preds = [
            {"start_time": 200.0 + i * 20.0, "end_time": 210.0 + i * 20.0, "confidence": 0.95 - i * 0.05}
            for i in range(5)
        ]
        res = evaluate_highlight_precision_at_k(gt, wrong_preds, k=5, tiou_threshold=0.3)
        self.assertEqual(res["hit_count"], 0)
        self.assertEqual(res["miss_count"], 5)
        self.assertEqual(res["precision_at_k"], 0.0)
        self.assertEqual(res["recall_at_k"], 0.0)

    def test_all_right_ignores_rank_6_noise(self) -> None:
        gt = self._sample_five_gt()
        preds = [
            {**item, "confidence": 0.95 - i * 0.02} for i, item in enumerate(gt)
        ] + [
            {"start_time": 500.0, "end_time": 510.0, "confidence": 0.10, "highlight_type": "杀球"}
        ]
        res = evaluate_highlight_precision_at_k(gt, preds, k=5, tiou_threshold=0.3)
        self.assertEqual(res["hit_count"], 5)
        self.assertEqual(res["returned_count"], 5)
        self.assertEqual(res["precision_at_k"], 1.0)
        self.assertEqual(res["type_matched_precision_at_k"], 1.0)
        self.assertEqual(res["recall_at_k"], 1.0)
        self.assertEqual(res["dedup_rate"], 1.0)

    def test_ranking_order_pushes_lower_confidence_hits_outside_top_k(self) -> None:
        gt = self._sample_five_gt()
        preds = [
            # 5 high-confidence misses
            {"start_time": 300.0 + i * 20.0, "end_time": 310.0 + i * 20.0, "confidence": 0.99 - i * 0.01}
            for i in range(5)
        ] + [
            # 5 lower-confidence exact matches (ranks 6..10)
            {**item, "confidence": 0.50 - i * 0.01} for i, item in enumerate(gt)
        ]
        res = evaluate_highlight_precision_at_k(gt, preds, k=5, tiou_threshold=0.3)
        self.assertEqual(res["hit_count"], 0)
        self.assertEqual(res["precision_at_k"], 0.0)

    def test_duplicate_prediction_penalty(self) -> None:
        gt = self._sample_five_gt()
        # 5 near-identical duplicates around GT #0 cannot score 1.0; strict 1-to-1 gives 1/5 = 0.2.
        dups = [
            {"start_time": 10.0 + i * 0.2, "end_time": 20.0 + i * 0.2, "confidence": 0.99 - i * 0.01}
            for i in range(5)
        ]
        res = evaluate_highlight_precision_at_k(gt, dups, k=5, tiou_threshold=0.3)
        self.assertEqual(res["hit_count"], 1)
        self.assertAlmostEqual(res["precision_at_k"], 0.2, places=6)
        self.assertEqual(res["duplicate_count"], 4)
        self.assertAlmostEqual(res["dedup_rate"], 0.2, places=6)

    def test_fewer_than_k_predictions_uses_fixed_k_denominator(self) -> None:
        gt = self._sample_five_gt()
        preds = [
            {"start_time": 10.0, "end_time": 20.0, "confidence": 0.95},
            {"start_time": 40.0, "end_time": 55.0, "confidence": 0.90},
        ]
        res = evaluate_highlight_precision_at_k(gt, preds, k=5)
        self.assertEqual(res["hit_count"], 2)
        self.assertEqual(res["returned_count"], 2)
        self.assertAlmostEqual(res["precision_at_k"], 0.4, places=6)
        self.assertAlmostEqual(res["matched_ratio_of_returned"], 1.0, places=6)

    def test_ios_core_ai_timestamp_and_reason_compatibility(self) -> None:
        gt = [
            {
                "startTime": {"microseconds": 10_000_000},
                "endTime": {"microseconds": 20_000_000},
                "reason": "smash_candidate",
            }
        ]
        preds = [
            {
                "startTime": {"microseconds": 11_000_000},
                "endTime": {"microseconds": 20_000_000},
                "reason": "smash_candidate",
                "confidence": 0.91,
            }
        ]
        res = evaluate_highlight_precision_at_k(gt, preds, k=1, require_type_match=True)
        self.assertEqual(res["hit_count"], 1)
        self.assertEqual(res["type_matched_hit_count"], 1)
        self.assertEqual(res["precision_at_k"], 1.0)

    def test_require_type_match_and_invalid_k(self) -> None:
        gt = [{"start_time": 10.0, "end_time": 20.0, "highlight_type": "杀球"}]
        pred = [{"start_time": 10.0, "end_time": 20.0, "highlight_type": "网前", "confidence": 0.9}]
        agnostic = evaluate_highlight_precision_at_k(gt, pred, k=1, require_type_match=False)
        strict = evaluate_highlight_precision_at_k(gt, pred, k=1, require_type_match=True)
        self.assertEqual(agnostic["precision_at_k"], 1.0)
        self.assertEqual(strict["precision_at_k"], 0.0)

        with self.assertRaises(ValueError):
            evaluate_highlight_precision_at_k(gt, pred, k=0)


class DatasetGateAndCLITests(unittest.TestCase):
    def test_synthetic_fixture_enforces_beta_badge_even_when_numeric_target_met(self) -> None:
        gt = json.loads((FIXTURES_DIR / "synthetic_ground_truth_v1.json").read_text(encoding="utf-8"))
        pred = json.loads((FIXTURES_DIR / "synthetic_predictions_v1.json").read_text(encoding="utf-8"))
        report = evaluate_dataset(gt, pred)

        self.assertTrue(report["dataset"]["is_synthetic"])
        self.assertFalse(report["dataset"]["real_court_benchmark"])
        self.assertIsNotNone(report["warning"])

        rally = report["summary"]["rally_segmentation"]
        self.assertEqual((rally["tp"], rally["fp"], rally["fn"]), (16, 3, 4))
        self.assertAlmostEqual(rally["f1_micro"], 32.0 / 39.0, places=6)

        hl = report["summary"]["highlight_detection"]
        self.assertEqual(hl["hit_count"], 8)
        self.assertAlmostEqual(hl["precision_at_k"], 0.8, places=6)
        self.assertEqual(hl["duplicate_count"], 1)

        scorecard = {item["metric"]: item for item in report["directive_scorecard"]}
        self.assertEqual(set(scorecard.keys()), set(DIRECTIVE_TARGETS.keys()))
        self.assertFalse(scorecard["rally_segmentation_f1"]["metric_meets_threshold"])
        self.assertFalse(scorecard["rally_segmentation_f1"]["production_gate_passed"])
        self.assertEqual(scorecard["rally_segmentation_f1"]["ui_badge"], BETA_BADGE)

        # Highlight P@5 is numerically 0.80 >= 0.80, yet synthetic data MUST stay "测试版".
        self.assertTrue(scorecard["highlight_precision_at_5"]["metric_meets_threshold"])
        self.assertFalse(scorecard["highlight_precision_at_5"]["production_gate_passed"])
        self.assertEqual(scorecard["highlight_precision_at_5"]["ui_badge"], BETA_BADGE)
        self.assertEqual(report["overall_release_badge"], BETA_BADGE)

    def test_real_license_cleared_dataset_can_pass_gate(self) -> None:
        rallies = [{"start_time": i * 25.0, "end_time": i * 25.0 + 12.0} for i in range(5)]
        highlights = [
            {"start_time": i * 25.0 + 2.0, "end_time": i * 25.0 + 12.0, "confidence": 0.95 - i * 0.02}
            for i in range(5)
        ]
        gt = {
            "dataset_id": "kwils_real_court_test",
            "is_synthetic": False,
            "license_cleared": True,
            "sessions": [{"session_id": "m1", "rallies": rallies, "highlights": highlights}],
        }
        pred = {
            "is_synthetic": False,
            "model_name": "kwils_rally_v1",
            "sessions": [{"session_id": "m1", "rallies": rallies, "highlights": highlights}],
        }
        report = evaluate_dataset(gt, pred)
        scorecard = {item["metric"]: item for item in report["directive_scorecard"]}
        self.assertTrue(scorecard["rally_segmentation_f1"]["production_gate_passed"])
        self.assertEqual(scorecard["rally_segmentation_f1"]["ui_badge"], PASS_BADGE)
        self.assertTrue(scorecard["highlight_precision_at_5"]["production_gate_passed"])
        self.assertEqual(scorecard["highlight_precision_at_5"]["ui_badge"], PASS_BADGE)

        # Unlicensed real dataset MUST remain Beta even with 1.0 scores.
        gt_unlicensed = {**gt, "license_cleared": False}
        unlicensed_report = evaluate_dataset(gt_unlicensed, pred)
        unlicensed_card = {item["metric"]: item for item in unlicensed_report["directive_scorecard"]}
        self.assertFalse(unlicensed_card["rally_segmentation_f1"]["production_gate_passed"])
        self.assertEqual(unlicensed_card["rally_segmentation_f1"]["ui_badge"], BETA_BADGE)

    def test_empty_dataset_never_passes_gate(self) -> None:
        gt = {"dataset_id": "empty_real", "is_synthetic": False, "license_cleared": True, "sessions": []}
        pred = {"is_synthetic": False, "model_name": "empty_model", "sessions": []}
        report = evaluate_dataset(gt, pred)
        self.assertEqual(report["dataset"]["session_count"], 0)
        self.assertEqual(report["summary"]["rally_segmentation"]["f1_micro"], 0.0)
        self.assertEqual(report["summary"]["highlight_detection"]["precision_at_k"], 0.0)
        self.assertEqual(report["overall_release_badge"], BETA_BADGE)
        for item in report["directive_scorecard"]:
            self.assertFalse(item["production_gate_passed"])
            self.assertEqual(item["ui_badge"], BETA_BADGE)

    def test_cli_one_command_reproducible_and_zero_agpl(self) -> None:
        self.assertNotIn("ultralytics", sys.modules)
        # Verify no AGPL import exists in the evaluation harness or tests.
        for py_file in (AI_DIR / "eval").glob("*.py"):
            src = py_file.read_text(encoding="utf-8")
            self.assertNotIn("import ultralytics", src)
            self.assertNotIn("from ultralytics", src)
        with tempfile.TemporaryDirectory() as tmpdir:
            out_json = Path(tmpdir) / "report.json"
            out_md = Path(tmpdir) / "report.md"
            proc = subprocess.run(
                [
                    sys.executable,
                    str(EVALUATE_ALL_SCRIPT),
                    "--output-json",
                    str(out_json),
                    "--output-md",
                    str(out_md),
                ],
                check=False,
                capture_output=True,
                text=True,
            )
            self.assertEqual(proc.returncode, 0, msg=proc.stderr)
            self.assertTrue(out_json.exists())
            self.assertTrue(out_md.exists())
            parsed = json.loads(out_json.read_text(encoding="utf-8"))
            self.assertTrue(parsed["dataset"]["is_synthetic"])
            md_text = out_md.read_text(encoding="utf-8")
            self.assertIn("SYNTHETIC", md_text)
            self.assertIn("测试版", md_text)

            # With --fail-on-gate, synthetic fixtures must return exit code 2.
            gated = subprocess.run(
                [sys.executable, str(EVALUATE_ALL_SCRIPT), "--no-write", "--fail-on-gate"],
                check=False,
                capture_output=True,
                text=True,
            )
            self.assertEqual(gated.returncode, 2)


if __name__ == "__main__":
    unittest.main()
