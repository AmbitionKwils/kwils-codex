#!/usr/bin/env python3
"""Fetch ONLY license-cleared public datasets into datasets/public/<name>.
Refuses sources flagged non-commercial unless --research is set. See ../docs/DATA_SOURCE_REPORT.md."""
import argparse
SOURCES = {  # name: (git_url_or_note, commercial_ok)
  "shuttleset22": ("https://github.com/wywyWang/CoachAI-Projects", False),  # 标注MIT,源转播→research
  "badminton_challenge": ("https://github.com/jean50621/Badminton_Challenge", True),  # CC0
  "shuttle_tracking_ref": ("https://github.com/astrochialinko/Badminton-Shuttlecock-Tracking", True),  # MIT 代码
}
def main():
    p = argparse.ArgumentParser(); p.add_argument("--name", required=True); p.add_argument("--research", action="store_true"); a = p.parse_args()
    url, ok = SOURCES.get(a.name, (None, False))
    if not url: raise SystemExit(f"unknown source {a.name}")
    if not ok and not a.research: raise SystemExit("source非商用,加 --research 仅作研究下载")
    print(f"git clone {url} -> datasets/public/{a.name} (手动执行,遵守 license)")
if __name__ == "__main__": main()
