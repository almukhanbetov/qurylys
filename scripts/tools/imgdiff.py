#!/usr/bin/env python3
"""Pixel comparison of reference snapshots with fresh ones (scripts/visual.sh compare).

    imgdiff.py <reference dir> <fresh dir> <output dir>

A pixel differs when a channel differs by more than 25; a snapshot differs
when more than 0.2 % of its pixels do (the maxDiffPixelRatio of
playwright.config.ts) or its size changed. For every differing snapshot the
output gets <name>-1-before.png, -2-after.png, -3-diff.png (changed pixels in
red over a pale «after») and -compare.png (the three side by side).
summary.json lists every snapshot with its ratio. Needs Pillow.
"""
import json
import os
import sys

from PIL import Image, ImageChops, ImageDraw

THRESHOLD = 0.002


def pad(img, w, h):
    out = Image.new("RGB", (w, h), "white")
    out.paste(img)
    return out


def main(ref_dir, new_dir, out_dir):
    os.makedirs(out_dir, exist_ok=True)
    summary = []
    for name in sorted(os.listdir(ref_dir)):
        if not name.endswith(".png"):
            continue
        fresh = os.path.join(new_dir, name)
        if not os.path.exists(fresh):
            summary.append({"name": name, "status": "missing"})
            continue
        a = Image.open(os.path.join(ref_dir, name)).convert("RGB")
        b = Image.open(fresh).convert("RGB")
        w, h = max(a.width, b.width), max(a.height, b.height)
        pa, pb = pad(a, w, h), pad(b, w, h)
        mask = ImageChops.difference(pa, pb).convert("L").point(lambda v: 255 if v > 25 else 0)
        ratio = mask.histogram()[255] / (w * h)
        resized = a.size != b.size
        status = "differs" if resized or ratio > THRESHOLD else ("antialiasing" if ratio else "same")
        summary.append({"name": name, "status": status, "ratio": round(ratio, 5), "before": a.size, "after": b.size})
        if status != "differs":
            continue
        base = os.path.join(out_dir, name[:-4])
        diff = Image.blend(pb, Image.new("RGB", (w, h), "white"), 0.75)
        diff.paste(Image.new("RGB", (w, h), (230, 0, 60)), mask=mask)
        a.save(base + "-1-before.png")
        b.save(base + "-2-after.png")
        diff.save(base + "-3-diff.png")
        gap = 24
        sheet = Image.new("RGB", (3 * w + 2 * gap, h + 40), (200, 200, 200))
        draw = ImageDraw.Draw(sheet)
        for i, (img, title) in enumerate([(pa, "BEFORE / ДО"), (pb, "AFTER / ПОСЛЕ"), (diff, "DIFF / РАЗНИЦА")]):
            sheet.paste(img, (i * (w + gap), 40))
            draw.text((i * (w + gap) + 8, 12), title, fill="black")
        sheet.save(base + "-compare.png")
    with open(os.path.join(out_dir, "summary.json"), "w") as f:
        json.dump(summary, f, ensure_ascii=False, indent=1)
    differs = [s for s in summary if s["status"] in ("differs", "missing")]
    for s in differs:
        print(f"{s['status']}: {s['name']} {s.get('before', '')} -> {s.get('after', '')} {s.get('ratio', '')}")
    print(f"{len(summary)} snapshots, {len(differs)} differ; output: {out_dir}")
    return 1 if differs else 0


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    sys.exit(main(*sys.argv[1:]))
