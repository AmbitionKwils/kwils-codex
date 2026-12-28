#!/usr/bin/env python3
"""Replay generation service: orchestrates sync→rally→highlight→timeline→cover→clip."""
STEPS = ["sync", "rally", "highlight", "timeline", "cover", "clip"]

def generate(recording_id, highlights):
    # TODO: real pipeline (ffmpeg cut/concat, multi-cam align). Returns job descriptor.
    return {"recordingId": recording_id, "steps": STEPS, "status": "queued"}
