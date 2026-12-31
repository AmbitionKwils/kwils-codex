"""Synthetic coordinates only, 测试版. These checks measure no court accuracy."""

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from eval.trajectory_postprocess import TrajectoryPoint, postprocess_trajectory
from eval.trajectory_rally import segment_rallies_from_trajectory


def synthetic_run(first, count):
    return [(i, 20.0, i * 6.0, 0.9) for i in range(first, first + count)]


class TrajectoryRallyTests(unittest.TestCase):
    def test_postprocess_to_two_candidates_with_offset_and_eof(self):
        raw = synthetic_run(10, 20) + synthetic_run(40, 20)
        raw[6] = None
        raw[7] = (17, 20.0, 102.0, 0.01)
        result = postprocess_trajectory(raw)
        self.assertEqual(result.quality.interpolated_frames, 2)
        rallies = segment_rallies_from_trajectory(result.points, fps=10)
        self.assertEqual([(r.start_time, r.end_time) for r in rallies], [(1, 3), (4, 6)])
        self.assertEqual([r.rally_id for r in rallies], ["trajectory_1", "trajectory_2"])
        for rally in rallies:
            self.assertIn("测试版", rally.reason)
            self.assertIsNone(rally.confidence)

    def test_empty_missing_static_and_short_toss(self):
        for raw in ([], [None] * 30, [(i, 10, 10, 0.9) for i in range(30)], synthetic_run(0, 19)):
            self.assertEqual(segment_rallies_from_trajectory(postprocess_trajectory(raw).points, fps=10), [])

    def test_sparse_gap_boundary_and_single_jump(self):
        points = [TrajectoryPoint(i, i * 5, 20, 0.9) for i in (0, 1, 4, 5)]
        self.assertEqual(len(segment_rallies_from_trajectory(points, fps=2, max_gap_sec=1)), 1)
        self.assertEqual(segment_rallies_from_trajectory(points, fps=2, max_gap_sec=0.99), [])
        self.assertEqual(segment_rallies_from_trajectory(points[:2], fps=1), [])

    def test_interpolation_cannot_create_activity_or_pad_boundaries(self):
        points = [TrajectoryPoint(i, i * 5, 10, 0.9, i < 3 or i > 12) for i in range(20)]
        rally, = segment_rallies_from_trajectory(points, fps=5)
        self.assertEqual((rally.start_time, rally.end_time), (0.6, 2.6))

    def test_stationary_break_and_trailing_rest(self):
        xs = [0, 3, 6, 9, 9, 9, 9, 12, 15, 18, 18, 18]
        points = [TrajectoryPoint(i, x, 0, 0.9) for i, x in enumerate(xs)]
        rallies = segment_rallies_from_trajectory(points, fps=2)
        self.assertEqual([(r.start_time, r.end_time) for r in rallies], [(0, 2), (3, 5)])

    def test_invalid_inputs(self):
        for fps in (0, -1, True, float("nan"), float("inf")):
            with self.assertRaises(ValueError):
                segment_rallies_from_trajectory([], fps=fps)
        for frames in ((-1,), (1, 1), (2, 1)):
            with self.assertRaises(ValueError):
                segment_rallies_from_trajectory([TrajectoryPoint(i, None, None, None) for i in frames], fps=10)
        with self.assertRaises(ValueError):
            segment_rallies_from_trajectory([TrajectoryPoint(0, float("nan"), 1, 1)], fps=10)
