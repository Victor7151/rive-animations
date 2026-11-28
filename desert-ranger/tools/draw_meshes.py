"""Draw every mesh over its layer (uncovered art in red) and the bones.

usage: python tools/draw_meshes.py <out.png> [layer-file ...]
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(__file__))
from rig_data import *  # noqa

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
out = sys.argv[1]
only = sys.argv[2:]
W, H = 1024, 1536
base = Image.new("RGBA", (W, H), (34, 34, 42, 255))
over = Image.new("RGBA", (W, H), (0, 0, 0, 0))
d = ImageDraw.Draw(over)
cols = [(255, 90, 90), (255, 190, 60), (90, 170, 255), (60, 230, 255), (190, 110, 255), (255, 110, 230),
        (130, 255, 130), (230, 255, 100), (255, 255, 255), (255, 150, 40), (0, 230, 180)]
for i, (name, fname, *_r) in enumerate(LAYERS):
    if only and fname not in only:
        continue
    L = Image.open(os.path.join(ROOT, "work", "layers_full", fname + ".png"))
    base.alpha_composite(L)
    m = json.load(open(os.path.join(ROOT, "work", "meshes", fname + ".json")))
    V = np.array(m["V"])
    cov = Image.new("L", (W, H), 0)
    cd = ImageDraw.Draw(cov)
    for t in m["tris"]:
        cd.polygon([tuple(V[k]) for k in t], fill=255, outline=255)
    a = np.asarray(L)[..., 3] > 26
    miss = a & ~(np.asarray(cov) > 0)
    ys, xs = np.nonzero(miss)
    for x, y in zip(xs, ys):
        over.putpixel((int(x), int(y)), (255, 0, 0, 255))
    c = cols[i % len(cols)]
    for t in m["tris"]:
        p = [tuple(V[k]) for k in t]
        d.line(p + [p[0]], fill=c + (200,), width=1)
    for k, v in enumerate(V):
        r = 2.5 if k < m["contour"] else 2
        d.ellipse([v[0] - r, v[1] - r, v[0] + r, v[1] + r], fill=c + (255,) if k < m["contour"] else (255, 255, 255, 255))
# bones
for name, bid, parent, a, b in BONES:
    (x0, y0), (x1, y1) = J[a], J[b]
    d.line([(x0, y0), (x1, y1)], fill=(255, 255, 0, 255), width=3)
    d.ellipse([x0 - 4, y0 - 4, x0 + 4, y0 + 4], outline=(255, 255, 0, 255), width=2)
base.alpha_composite(over)
base.convert("RGB").save(out)
