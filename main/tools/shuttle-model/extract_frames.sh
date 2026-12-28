#!/usr/bin/env bash
# Extract frames from YOUR OWN badminton videos for shuttle-detection labeling.
# License-clean: only run this on footage you own or have rights to.
#
# Usage:
#   ./extract_frames.sh <input_video> <output_dir> [fps]
# Example:
#   ./extract_frames.sh ~/Movies/match1.mov ./dataset/match1 5
#
# Requires ffmpeg (brew install ffmpeg).

set -euo pipefail

INPUT="${1:-}"
OUTDIR="${2:-}"
FPS="${3:-5}"

if [[ -z "$INPUT" || -z "$OUTDIR" ]]; then
  echo "Usage: $0 <input_video> <output_dir> [fps]" >&2
  exit 1
fi

if ! command -v ffmpeg >/dev/null 2>&1; then
  echo "ffmpeg not found. Install with: brew install ffmpeg" >&2
  exit 1
fi

mkdir -p "$OUTDIR"
BASE="$(basename "${INPUT%.*}")"

# Extract frames at the requested fps (default 5) as JPGs for annotation.
ffmpeg -hide_banner -loglevel warning -i "$INPUT" -vf "fps=${FPS}" "${OUTDIR}/${BASE}_%05d.jpg"

COUNT=$(find "$OUTDIR" -name "${BASE}_*.jpg" | wc -l | tr -d ' ')
echo "Extracted ${COUNT} frames to ${OUTDIR} (fps=${FPS})."
echo "Next: label the shuttle in each frame (one 'shuttle' box) using Create ML or an annotation tool."
