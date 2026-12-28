#!/usr/bin/env python3
"""Train court_detector (template). Train on owned/cleared data only."""
from _common import base_args, load_config, seed_all

def main():
    args = base_args("Train court_detector").parse_args()
    cfg = load_config(args.config); seed_all()
    print("[court_detector] config:", cfg)
    # TODO: dataset -> model -> train -> save -> export
    print("Scaffold ready.")

if __name__ == "__main__":
    main()
