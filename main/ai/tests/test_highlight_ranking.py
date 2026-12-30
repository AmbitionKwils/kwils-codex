"""Tests for the synthetic-only highlight ranking baseline (测试版)."""

from __future__ import annotations

import json
import sys
import unittest
from pathlib import Path

AI_DIR = Path(__file__).resolve().parent.parent
if str(AI_DIR) not in sys.path:
    sys.path.insert(0, str(AI_DIR))

from eval.highlight_ranking import rank_highlight_candidates  # noqa: E402

FIXTURE = AI_DIR / "eval" / "fixtures" / "synthetic_highlight_ranking_v1.json"


class HighlightRankingTests(unittest.TestCase):
    def test_synthetic_fixture_keeps_critical_point_ahead_of_ordinary_long_rally(self) -> None:
        payload = json.loads(FIXTURE.read_text(encoding="utf-8"))
        self.assertTrue(payload["is_synthetic"])
        self.assertEqual(payload["data_origin"], "synthetic_fixture")
        self.assertFalse(payload["license_cleared"])

        ranked = rank_highlight_candidates(payload["rallies"])
        self.assertEqual(ranked[0]["rally_id"], "synthetic-match-point")
        self.assertEqual(ranked[0]["reasons"], ["critical_point"])
        long_rally = next(item for item in ranked if item["rally_id"] == "synthetic-long-rally")
        self.assertIn("long_rally", long_rally["reasons"])
        self.assertIn("many_strokes", long_rally["reasons"])

    def test_missing_fields_do_not_create_reasons(self) -> None:
        ranked = rank_highlight_candidates([{"rally_id": "unknown"}])
        self.assertEqual(ranked[0]["score"], 0.0)
        self.assertEqual(ranked[0]["reasons"], [])

    def test_comeback_requires_before_and_after_scores(self) -> None:
        rallied = {
            "rally_id": "turning-point",
            "scorer": "A",
            "score": {"before": {"A": 10, "B": 11}, "after": {"A": 11, "B": 11}},
        }
        incomplete = {"rally_id": "unknown-context", "scorer": "A", "score": {"before": {"A": 10, "B": 11}}}
        results = {item["rally_id"]: item for item in rank_highlight_candidates([incomplete, rallied])}
        self.assertIn("comeback", results["turning-point"]["reasons"])
        self.assertNotIn("comeback", results["unknown-context"]["reasons"])

    def test_ordering_is_deterministic_and_stable_for_ties(self) -> None:
        input_rallies = [{"rally_id": "first"}, {"rally_id": "second"}]
        first = rank_highlight_candidates(input_rallies)
        second = rank_highlight_candidates(input_rallies)
        self.assertEqual(first, second)
        self.assertEqual([item["rally_id"] for item in first], ["first", "second"])

    def test_empty_input(self) -> None:
        self.assertEqual(rank_highlight_candidates([]), [])


if __name__ == "__main__":
    unittest.main()
