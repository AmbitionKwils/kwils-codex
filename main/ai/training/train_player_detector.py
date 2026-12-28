#!/usr/bin/env python3
"""球员检测 (YOLO/RTMDet, Apache 优先). Train on owned/cleared data only (see docs/DATA_SOURCE_REPORT.md)."""
from _common import base_args, load_config, seed_all

def main():
    args = base_args("球员检测 (YOLO/RTMDet, Apache 优先)").parse_args()
    cfg = load_config(args.config); seed_all()
    print("[train_player_detector] config:", cfg)
    # TODO: dataset -> model -> train loop -> metrics -> save best -> export(scripts/export_*.py)
    print("Scaffold ready.")

if __name__ == "__main__":
    main()
