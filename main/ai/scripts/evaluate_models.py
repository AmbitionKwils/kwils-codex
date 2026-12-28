#!/usr/bin/env python3
"""Evaluate models: precision / recall / mAP / FPS / latency."""
import argparse

def main():
    p = argparse.ArgumentParser()
    p.add_argument("--weights", required=True)
    p.add_argument("--data", required=True)
    p.parse_args()
    # TODO: run inference over val set; compute metrics; benchmark FPS/latency on target device.
    print("metrics: precision=.. recall=.. mAP=.. fps=.. latency_ms=..")

if __name__ == "__main__":
    main()
