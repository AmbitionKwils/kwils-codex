"""Shared training utilities (config load, seed, device)."""
import argparse, json, os, random
try:
    import yaml
except ImportError:
    yaml = None

def load_config(path):
    with open(path) as f:
        return yaml.safe_load(f) if yaml and path.endswith((".yaml", ".yml")) else json.load(f)

def base_args(desc):
    p = argparse.ArgumentParser(description=desc)
    p.add_argument("--config", required=True)
    p.add_argument("--resume", default=None)
    p.add_argument("--out", default="models")
    return p

def seed_all(s=42):
    random.seed(s)
    try:
        import numpy as np; np.random.seed(s)
        import torch; torch.manual_seed(s)
    except ImportError:
        pass
