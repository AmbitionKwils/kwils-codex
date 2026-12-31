"""Synthetic trajectories only (测试版). No measured court accuracy."""

import sys
import unittest
from pathlib import Path
from uuid import UUID

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from eval.trajectory_hits import detect_hits_from_trajectory
from eval.trajectory_postprocess import TrajectoryPoint, postprocess_trajectory
from eval.trajectory_rally import segment_rallies_from_trajectory


def track(xs, start=0):
    return [TrajectoryPoint(i, x, 5, 0.9) for i, x in enumerate(xs, start)]


class TrajectoryHitTests(unittest.TestCase):
    def test_replay_event_preserves_session_time_and_identity(self):
        hit, = detect_hits_from_trajectory(track([0, 5, 0], start=30), fps=30)
        session = UUID(int=1)
        event = hit.replay_event(session)
        self.assertEqual(event["sessionId"], str(session))
        self.assertEqual(event["timestamp"], {"microseconds": 1_033_333})
        self.assertEqual(event["eventId"], hit.replay_event(session)["eventId"])
        self.assertNotEqual(event["eventId"], hit.replay_event(UUID(int=2))["eventId"])
        self.assertEqual(event["metadata"]["hit_candidate"], "trajectory_v1")
        self.assertEqual(event["confidence"], 0.9)

    def test_default_postprocessing_and_rally_share_session_time(self):
        raw = [(i, 6 * abs(i - 30), 5, 0.8) for i in range(20, 41)]
        points = postprocess_trajectory(raw).points
        rally, = segment_rallies_from_trajectory(points, fps=10)
        hit, = detect_hits_from_trajectory(iter(points), fps=10)
        self.assertEqual((hit.frame, hit.timestamp_sec), (30, 3.0))
        self.assertTrue(rally.start_time <= hit.timestamp_sec < rally.end_time)
        self.assertEqual(hit.reason, "direction_change")
        self.assertEqual(hit.badge, "测试版")

    def test_right_angle_with_unknown_confidence(self):
        points = track([0, 4]) + [TrajectoryPoint(2, 4, 10, None)]
        hit, = detect_hits_from_trajectory(points, fps=25)
        self.assertIsNone(hit.confidence)
        self.assertEqual(hit.timestamp_sec, 0.04)

    def test_peak_needs_both_neighbors_and_uses_weakest_score(self):
        points = [TrajectoryPoint(0, 0, 5, 0.4)] + track([3, 11, 15], start=1)
        self.assertEqual(detect_hits_from_trajectory(points[:-1], fps=30), [])
        hit, = detect_hits_from_trajectory(points, fps=30)
        self.assertEqual((hit.frame, hit.confidence, hit.reason), (2, 0.4, "displacement_peak"))

    def test_insufficient_static_jitter_constant_and_plateau(self):
        for xs in ([], [2], [2, 4], [3] * 8, [0, 1, 0], [0, 4, 8, 12], [0, 4, 14, 24, 28]):
            self.assertEqual(detect_hits_from_trajectory(track(xs), fps=60), [])

    def test_unreliable_points_break_motion(self):
        for middle in (TrajectoryPoint(1, None, None, None), TrajectoryPoint(1, 8, 5, 0.9, True),
                       TrajectoryPoint(1, 8, 5, 0.1)):
            points = track([0]) + [middle] + track([4, 0], start=2)
            self.assertEqual(detect_hits_from_trajectory(points, fps=30), [])
        self.assertEqual(detect_hits_from_trajectory(track([0, 8]) + track([0], start=3), fps=30), [])

    def test_nearby_events_keep_stronger_then_earliest_tie(self):
        points = [TrajectoryPoint(0, 0, 5, 0.5)] + track([5, 0, 5, 0], start=1)
        hits = detect_hits_from_trajectory(points, fps=30)
        self.assertEqual([(h.frame, h.confidence) for h in hits], [(2, 0.9)])
        hits = detect_hits_from_trajectory(points, fps=5)
        self.assertEqual([h.frame for h in hits], [1, 2, 3])

    def test_invalid_inputs(self):
        for kwargs in ({"fps": 0}, {"fps": True}, {"fps": float("nan")},
                       {"fps": 30, "min_interval_sec": -1}, {"fps": 30, "min_displacement_px": 0}):
            with self.assertRaises(ValueError):
                detect_hits_from_trajectory([], **kwargs)
        for points in (track([0], -1), track([0, 1]) + track([2], 1), track([float("inf")]),
                       [TrajectoryPoint(0, 1, 2, float("nan"))]):
            with self.assertRaises(ValueError):
                detect_hits_from_trajectory(points, fps=30)
