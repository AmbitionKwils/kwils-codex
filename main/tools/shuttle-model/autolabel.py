#!/usr/bin/env python3
"""
Trajectory-linked shuttle auto-labeler (classical CV, license-clean).

Pipeline:
  1) 3-frame consistent motion diff -> small blob candidates (shuttle-sized).
  2) Link candidates across consecutive frames into smooth tracks.
  3) Keep only candidates on a track of length >= MIN_TRACK (real flight),
     which removes one-off blobs (feet, shadows, line judges).
  4) Emit Create ML annotations + QC contact sheets (zoom crops) for human review.

Usage:
  autolabel.py detect <frames_dir> <out_dir>
  autolabel.py finalize <frames_dir> <out_dir> [bad_ids_csv]
"""
import sys, os, glob, json
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

THRESH = 30          # motion diff threshold
TOP_IGNORE = 0.30    # ignore top fraction (crowd/scoreboard)
MIN_AREA, MAX_AREA = 5, 600
MAX_WH = 60
LINK_RADIUS = 140    # px a shuttle may travel between consecutive frames
MIN_TRACK = 4        # frames a track must span to count as a real flight
PAD = 6              # px padding around blob for the label box


def gray(p):
    return np.asarray(Image.open(p).convert("L"), dtype=np.int16)


def candidates(g0, g1, g2):
    d = np.minimum(np.abs(g1 - g0), np.abs(g1 - g2))
    H, W = d.shape
    d[: int(H * TOP_IGNORE), :] = 0
    mask = d > THRESH
    lbl, n = ndimage.label(mask)
    out = []
    if n == 0:
        return out
    objs = ndimage.find_objects(lbl)
    for i, sl in enumerate(objs, 1):
        if sl is None:
            continue
        ys, xs = sl[0], sl[1]
        h = ys.stop - ys.start
        w = xs.stop - xs.start
        if w > MAX_WH or h > MAX_WH:
            continue
        area = int((lbl[sl] == i).sum())
        if area < MIN_AREA or area > MAX_AREA:
            continue
        cx = (xs.start + xs.stop) / 2.0
        cy = (ys.start + ys.stop) / 2.0
        score = float(d[sl][lbl[sl] == i].mean()) * (area ** 0.5)
        out.append({"cx": cx, "cy": cy, "w": w, "h": h, "score": score})
    out.sort(key=lambda c: -c["score"])
    return out[:6]


def detect(frames_dir, out_dir):
    fs = sorted(glob.glob(os.path.join(frames_dir, "*.jpg")))
    print(f"frames: {len(fs)}")
    per = []  # per-frame candidate list
    g_prev = g_cur = None
    for k in range(len(fs)):
        if k == 0 or k == len(fs) - 1:
            per.append([]); continue
        g0 = gray(fs[k - 1]); g1 = gray(fs[k]); g2 = gray(fs[k + 1])
        per.append(candidates(g0, g1, g2))
        if k % 500 == 0:
            print(f"  scanned {k}")
    # Link into tracks (greedy nearest-neighbour across consecutive frames)
    tracks = []  # each: list of (frame_idx, cand)
    active = []  # ongoing tracks: (last_frame, last_cx, last_cy, points[])
    for k in range(len(fs)):
        cands = per[k]
        used = set()
        new_active = []
        for (lf, lx, ly, pts) in active:
            if k - lf > 2:  # track broken
                if len(pts) >= MIN_TRACK:
                    tracks.append(pts)
                continue
            best = None; bestd = LINK_RADIUS + 1
            for ci, c in enumerate(cands):
                if ci in used:
                    continue
                dd = ((c["cx"] - lx) ** 2 + (c["cy"] - ly) ** 2) ** 0.5
                if dd < bestd:
                    bestd = dd; best = ci
            if best is not None:
                used.add(best); c = cands[best]
                pts2 = pts + [(k, c)]
                new_active.append((k, c["cx"], c["cy"], pts2))
            else:
                new_active.append((lf, lx, ly, pts))
        for ci, c in enumerate(cands):
            if ci not in used:
                new_active.append((k, c["cx"], c["cy"], [(k, c)]))
        active = new_active
    for (lf, lx, ly, pts) in active:
        if len(pts) >= MIN_TRACK:
            tracks.append(pts)

    # Flatten kept detections
    dets = []
    did = 0
    for pts in tracks:
        for (k, c) in pts:
            x = c["cx"] - c["w"] / 2 - PAD
            y = c["cy"] - c["h"] / 2 - PAD
            w = c["w"] + 2 * PAD
            h = c["h"] + 2 * PAD
            dets.append({"id": did, "frame": k, "image": os.path.basename(fs[k]),
                         "cx": round(c["cx"], 1), "cy": round(c["cy"], 1),
                         "w": round(w, 1), "h": round(h, 1)})
            did += 1
    os.makedirs(out_dir, exist_ok=True)
    json.dump({"frames_dir": frames_dir, "dets": dets},
              open(os.path.join(out_dir, "detections.json"), "w"))
    print(f"tracks: {len(tracks)} | kept detections: {len(dets)}")
    make_qc(fs, dets, out_dir)


def make_qc(fs, dets, out_dir, per_sheet=36, crop=150):
    """Contact sheets of zoom crops with the box drawn + id label."""
    qc = os.path.join(out_dir, "qc"); os.makedirs(qc, exist_ok=True)
    cols = 6
    cell = crop
    import math
    sheets = math.ceil(len(dets) / per_sheet)
    fcache = {}
    for s in range(sheets):
        chunk = dets[s * per_sheet:(s + 1) * per_sheet]
        rows = math.ceil(len(chunk) / cols)
        sheet = Image.new("RGB", (cols * cell, rows * cell), (20, 20, 20))
        dr = ImageDraw.Draw(sheet)
        for j, d in enumerate(chunk):
            fp = fs[d["frame"]]
            img = fcache.get(fp)
            if img is None:
                img = Image.open(fp).convert("RGB"); fcache = {fp: img}
            cx, cy = d["cx"], d["cy"]
            left = int(cx - crop / 2); top = int(cy - crop / 2)
            left = max(0, min(left, img.width - crop))
            top = max(0, min(top, img.height - crop))
            cp = img.crop((left, top, left + crop, top + crop)).copy()
            cd = ImageDraw.Draw(cp)
            bx = d["cx"] - d["w"] / 2 - left; by = d["cy"] - d["h"] / 2 - top
            cd.rectangle([bx, by, bx + d["w"], by + d["h"]], outline=(255, 60, 60), width=2)
            cd.text((3, 3), f"#{d['id']}", fill=(255, 255, 0))
            r = j // cols; c = j % cols
            sheet.paste(cp, (c * cell, r * cell))
        sheet.save(os.path.join(qc, f"sheet_{s:02d}.jpg"))
    print(f"QC sheets: {sheets} -> {qc}")


def finalize(frames_dir, out_dir, bad_csv=""):
    data = json.load(open(os.path.join(out_dir, "detections.json")))
    bad = set()
    if bad_csv:
        for t in bad_csv.replace(" ", "").split(","):
            if t != "":
                bad.add(int(t))
    labeled = os.path.join(out_dir, "labeled"); os.makedirs(labeled, exist_ok=True)
    by_img = {}
    for d in data["dets"]:
        if d["id"] in bad:
            continue
        by_img.setdefault(d["image"], []).append(d)
    ann = []
    import shutil
    for img, ds in by_img.items():
        shutil.copy(os.path.join(frames_dir, img), os.path.join(labeled, img))
        ann.append({"image": img, "annotations": [
            {"label": "shuttle", "coordinates": {
                "x": d["cx"], "y": d["cy"], "width": d["w"], "height": d["h"]}}
            for d in ds]})
    json.dump(ann, open(os.path.join(labeled, "annotations.json"), "w"))
    print(f"final labeled images: {len(ann)} (dropped {len(bad)} bad) -> {labeled}")


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "detect":
        detect(sys.argv[2], sys.argv[3])
    elif cmd == "finalize":
        finalize(sys.argv[2], sys.argv[3], sys.argv[4] if len(sys.argv) > 4 else "")
