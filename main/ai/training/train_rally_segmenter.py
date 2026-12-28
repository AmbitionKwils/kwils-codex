#!/usr/bin/env python3
"""Train rally_segmenter (template). Train on owned/cleared data only."""
from _common import base_args, load_config, seed_all

def main():
    args = base_args("Train rally_segmenter").parse_args()
    cfg = load_config(args.config); seed_all()
    print("[rally_segmenter] config:", cfg)
    # TODO: dataset -> model -> train -> save -> export
    print("Scaffold ready.")

if __name__ == "__main__":
    main()
