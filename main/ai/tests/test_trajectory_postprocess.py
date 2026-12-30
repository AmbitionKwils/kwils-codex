"""Synthetic, test-only coverage for shuttlecock trajectory cleanup."""

from __future__ import annotations

import sys
import unittest
from pathlib import Path

AI_DIR = Path(__file__).resolve().parent.parent
if str(AI_DIR) not in sys.path:
    sys.path.insert(0, str(AI_DIR))

from eval.trajectory_postprocess import (  # noqa: E402
    TrajectoryPostprocessConfig,
    postprocess_trajectory,
)


class TrajectoryPostprocessTests(unittest.TestCase):
    def test_short_missing_frame_is_linearly_interpolated(self) -> None:
        result = postprocess_trajectory(
            [(0, 0.0, 0.0, 0.9), None, (2, 20.0, 10.0, 0.8)],
            TrajectoryPostprocessConfig(max_speed_pixels_per_frame=100, smoothing_window=1),
        )
        self.assertEqual(len(result.points), 3)
        self.assertEqual((result.points[1].x, result.points[1].y), (10.0, 5.0))
        self.assertTrue(result.points[1].interpolated)
        self.assertEqual(result.quality.interpolated_frames, 1)
        self.assertEqual(result.quality.coverage, 1.0)

    def test_long_gap_stays_disconnected(self) -> None:
        result = postprocess_trajectory(
            [(0, 0.0, 0.0, 0.9), None, None, None, (4, 8.0, 0.0, 0.9)],
            TrajectoryPostprocessConfig(max_gap_frames=2, max_speed_pixels_per_frame=10, smoothing_window=1),
        )
        self.assertTrue(all(point.x is None and point.y is None for point in result.points[1:4]))
        self.assertEqual(result.quality.interpolated_frames, 0)
        self.assertEqual(result.quality.coverage, 0.4)

    def test_speed_outlier_is_removed(self) -> None:
        result = postprocess_trajectory(
            [(0, 0.0, 0.0, 0.9), (1, 100.0, 0.0, 0.9), (2, 2.0, 0.0, 0.9)],
            TrajectoryPostprocessConfig(max_gap_frames=0, max_speed_pixels_per_frame=10, smoothing_window=1),
        )
        self.assertIsNone(result.points[1].x)
        self.assertEqual(result.quality.outlier_detections, 1)
        self.assertEqual(result.quality.retained_detections, 2)

    def test_low_confidence_detection_is_filtered(self) -> None:
        result = postprocess_trajectory(
            [(0, 1.0, 2.0, 0.9), (1, 3.0, 4.0, 0.1), (2, 5.0, 6.0, 0.9)],
            TrajectoryPostprocessConfig(min_confidence=0.5, max_gap_frames=1, max_speed_pixels_per_frame=10, smoothing_window=1),
        )
        self.assertTrue(result.points[1].interpolated)
        self.assertEqual(result.quality.low_confidence_detections, 1)
        self.assertEqual(result.quality.retained_detections, 2)

    def test_empty_input_has_zero_coverage(self) -> None:
        result = postprocess_trajectory([])
        self.assertEqual(result.points, ())
        self.assertEqual(result.quality.frame_count, 0)
        self.assertEqual(result.quality.coverage, 0.0)

    def test_all_missing_has_no_fabricated_trajectory(self) -> None:
        result = postprocess_trajectory([None, None, None])
        self.assertEqual(len(result.points), 3)
        self.assertTrue(all(point.x is None and point.y is None for point in result.points))
        self.assertEqual(result.quality.coverage, 0.0)
        self.assertEqual(result.quality.raw_detections, 0)

    def test_invalid_order_is_rejected(self) -> None:
        with self.assertRaises(ValueError):
            postprocess_trajectory([(2, 0.0, 0.0, 0.9), (1, 0.0, 0.0, 0.9)])


if __name__ == "__main__":
    unittest.main()
