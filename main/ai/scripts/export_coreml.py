#!/usr/bin/env python3
"""Export trained model to coreml. CoreML output drops into iOS slot (ShuttleDetector.mlpackage)."""
import argparse
def main():
    p = argparse.ArgumentParser(); p.add_argument("--weights", required=True); p.add_argument("--name", default="ShuttleDetector"); p.parse_args()
    print("[export coreml] TODO: torch->coreml; (coreml via coremltools)")
if __name__ == "__main__": main()
