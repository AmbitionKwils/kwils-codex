#!/usr/bin/env python3
"""Evaluate all tasks; print precision/recall/mAP/IoU/F1/FPS/latency per ../docs/TRAINING_GUIDE.md."""
TASKS = ["court","player","pose","shuttlecock","rally","highlight"]
def main():
    for t in TASKS:
        print(f"{t}: precision=.. recall=.. mAP/IoU/F1=.. fps=.. latency_ms=..  (TODO run val)")
if __name__ == "__main__": main()
