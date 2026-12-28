#!/usr/bin/env python3
"""Extract frames from a video via ffmpeg (only owned/cleared footage)."""
import argparse, subprocess, os
def main():
    p = argparse.ArgumentParser(); p.add_argument("--video", required=True); p.add_argument("--out", required=True); p.add_argument("--fps", type=int, default=5); a = p.parse_args()
    os.makedirs(a.out, exist_ok=True)
    subprocess.run(["ffmpeg","-i",a.video,"-vf",f"fps={a.fps}",os.path.join(a.out,"f_%05d.jpg")], check=True)
if __name__ == "__main__": main()
