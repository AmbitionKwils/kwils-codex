#!/usr/bin/env python3
"""Model registry: track versions/metrics/format, resolve best model per task."""
import json, os
REGISTRY = os.path.join(os.path.dirname(__file__), "..", "models", "registry.json")

def register(task, version, fmt, uri, metrics):
    data = _load(); data.setdefault(task, []).append(
        {"version": version, "format": fmt, "uri": uri, "metrics": metrics})
    json.dump(data, open(REGISTRY, "w"), ensure_ascii=False, indent=2)

def best(task, metric="mAP"):
    items = _load().get(task, [])
    return max(items, key=lambda m: m["metrics"].get(metric, 0), default=None)

def _load():
    return json.load(open(REGISTRY)) if os.path.exists(REGISTRY) else {}
