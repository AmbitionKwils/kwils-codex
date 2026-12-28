#!/usr/bin/env python3
"""姿态 (MMPose RTMPose, Apache; COCO 预训→羽球微调). Train on owned/cleared data only (see docs/DATA_SOURCE_REPORT.md)."""
from _common import base_args, load_config, seed_all

def main():
    args = base_args("姿态 (MMPose RTMPose, Apache; COCO 预训→羽球微调)").parse_args()
    cfg = load_config(args.config); seed_all()
    print("[train_pose_model] config:", cfg)
    # TODO: dataset -> model -> train loop -> metrics -> save best -> export(scripts/export_*.py)
    print("Scaffold ready.")

if __name__ == "__main__":
    main()
