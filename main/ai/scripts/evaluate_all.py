#!/usr/bin/env python3
"""One-command Kwils AI evaluation entrypoint (Directive §3.1 + TRAINING_GUIDE.md).

Runs the Linux-reproducible Rally Segmentation F1 and Highlight Precision@5
evaluation harness (defaulting to clearly-labeled synthetic fixtures) and outputs
the unified 5-metric Directive §3.1 scorecard plus JSON/Markdown reports.
"""

from __future__ import annotations

import sys
from pathlib import Path

AI_DIR = Path(__file__).resolve().parent.parent
if str(AI_DIR) not in sys.path:
    sys.path.insert(0, str(AI_DIR))

from eval.run_eval import main  # noqa: E402

if __name__ == "__main__":
    raise SystemExit(main())
