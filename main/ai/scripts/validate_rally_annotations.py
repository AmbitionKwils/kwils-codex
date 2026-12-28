#!/usr/bin/env python3
"""One-command CLI wrapper for Kwils rally annotation format validation."""

from __future__ import annotations

import sys
from pathlib import Path

AI_DIR = Path(__file__).resolve().parent.parent
if str(AI_DIR) not in sys.path:
    sys.path.insert(0, str(AI_DIR))

from eval.annotation_validator import main  # noqa: E402

if __name__ == "__main__":
    raise SystemExit(main())
