#!/usr/bin/env python3
"""Export trained model to mobile formats (CoreML / ONNX / TFLite).
    python scripts/export_mobile_model.py --weights models/best.pt --format coreml --name ShuttleDetector
Output CoreML is named to drop into the iOS slot (Kwils/Features/CaptureService.swift loadShuttleModel()).
"""
import argparse

def main():
    p = argparse.ArgumentParser()
    p.add_argument("--weights", required=True)
    p.add_argument("--format", choices=["coreml", "onnx", "tflite"], default="coreml")
    p.add_argument("--name", default="ShuttleDetector")
    a = p.parse_args()
    print(f"Export {a.weights} -> {a.format} as {a.name}")
    # TODO: torch->onnx (torch.onnx.export); onnx->coreml (coremltools.convert);
    #       place {name}.mlpackage into ios bundle (see ShuttleModel.md).
    print("Scaffold ready (needs torch + coremltools).")

if __name__ == "__main__":
    main()
