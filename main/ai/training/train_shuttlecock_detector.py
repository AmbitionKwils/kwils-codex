#!/usr/bin/env python3
"""Train shuttlecock detector (TrackNet-style heatmap or YOLO small-object).

License-clean: train ONLY on owned/cleared footage (see docs/DATASET_SPEC.md).

Usage:
    python training/train_shuttlecock_detector.py --config configs/shuttlecock.yaml
"""
from _common import base_args, load_config, seed_all

def build_model(cfg):
    # TODO: implement TrackNetV3-style UNet (MIT arch) -> heatmap, or RTMDet small-object (Apache).
    # Avoid Ultralytics YOLO for commercial builds (AGPL-3.0) unless licensed.
    raise NotImplementedError("Plug in TrackNet/RTMDet backbone here.")

def main():
    args = base_args("Train shuttlecock detector").parse_args()
    cfg = load_config(args.config); seed_all()
    print(f"[shuttlecock] arch={cfg['arch']} input={cfg['input_size']} root={cfg['dataset_root']}")
    # TODO: 1) build dataset from datasets/<name> (frames + csv heatmap labels)
    #       2) build_model(cfg)  3) train loop  4) save best to args.out
    #       5) python scripts/export_mobile_model.py --weights <best> --format coreml
    print("Scaffold ready. Provide dataset + backbone to train.")

if __name__ == "__main__":
    main()
