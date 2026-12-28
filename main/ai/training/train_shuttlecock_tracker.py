#!/usr/bin/env python3
"""羽球追踪 (TrackNet 结构 MIT, 自训). Train on owned/cleared data only (see docs/DATA_SOURCE_REPORT.md)."""
from _common import base_args, load_config, seed_all

def main():
    args = base_args("羽球追踪 (TrackNet 结构 MIT, 自训)").parse_args()
    cfg = load_config(args.config); seed_all()
    print("[train_shuttlecock_tracker] config:", cfg)
    # TODO: dataset -> model -> train loop -> metrics -> save best -> export(scripts/export_*.py)
    print("Scaffold ready.")

if __name__ == "__main__":
    main()
