#!/usr/bin/env python3
"""Server-side vision service facade — mirrors iOS VisionService + REST協議.
Stage1 mock → Stage2 load ONNX/Torch models via model_registry → Stage3 batch/GPU."""
from inference import court_inference, player_inference, pose_inference, shuttlecock_inference, rally_inference, highlight_inference

class VisionService:
    def __init__(self, backend="mock"):
        self.backend = backend
    def detect_court(self, frame): return court_inference.run(frame)
    def detect_players(self, frame): return player_inference.run(frame)
    def estimate_pose(self, frame): return pose_inference.run(frame)
    def detect_shuttlecock(self, frames): return shuttlecock_inference.run(frames)
    def segment_rallies(self, video): return rally_inference.run(video)
    def detect_highlights(self, video): return highlight_inference.run(video)
