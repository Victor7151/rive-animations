"""Composite rendered item layers the way the room does, into a contact sheet.

Each layer is multiplied by its part's color (the defaults, or --night to
check the night tint) and drawn over the previous ones, on a floor-colored
background. One row per item, one column per view.

usage: python tools/preview_render.py out.png [item ...] [--night]
"""
import json
import os
import sys

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
NIGHT = np.array([0x8C, 0x96, 0xC8]) / 255.0


def hex_rgb(h):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)]) / 255.0


def composite(info, r, night=False, bg=(0.93, 0.89, 0.82)):
    ident = info["id"]
    w, h = info["image"]
    out = np.ones((h, w, 3)) * np.array(bg)
    for layer in info["layers"]:
        path = os.path.join(ROOT, "art", "render", ident, f"r{r}_{layer}.webp")
        im = np.asarray(Image.open(path).convert("RGBA")).astype(float) / 255.0
        tint = hex_rgb(info["defaults"][layer])
        if night and layer != "glow":
            tint = tint * NIGHT
        rgb = im[..., :3] * tint
        a = im[..., 3:4]
        out = rgb * a + out * (1 - a)
    return Image.fromarray((out.clip(0, 1) * 255).astype(np.uint8))


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    night = "--night" in sys.argv
    out_path, only = args[0], args[1:]
    manifest = json.load(open(os.path.join(ROOT, "art", "manifest.json")))
    rows = []
    for ident, info in manifest.items():
        if only and ident not in only:
            continue
        if "layers" not in info:
            continue
        rows.append([composite(info, r, night) for r in range(info["frames"])])
    cols = max(len(r) for r in rows)
    cw = max(im.width for r in rows for im in r)
    ch = [max(im.height for im in r) for r in rows]
    sheet = Image.new("RGB", (cw * cols, sum(ch)), (237, 227, 209))
    y = 0
    for row, hgt in zip(rows, ch):
        for c, im in enumerate(row):
            sheet.paste(im, (c * cw, y))
        y += hgt
    sheet.save(out_path)
    print("wrote", out_path, sheet.size)


main()
