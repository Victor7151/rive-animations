"""Cut the matted character into aligned full-canvas RGBA layers and paint in
the areas each layer hides behind the layers in front of it.

usage: python tools/cut_layers.py work/character_rgba.png work/layers_full
"""
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(__file__))
from rig_data import *  # noqa

src, outdir = sys.argv[1], sys.argv[2]
os.makedirs(outdir, exist_ok=True)
im = np.asarray(Image.open(src).convert("RGBA")).astype(np.float32)
H, W = im.shape[:2]
alpha = im[..., 3] / 255.0
art = alpha > 0.02
yy, xx = np.mgrid[0:H, 0:W]


def poly_mask(pts):
    m = Image.new("L", (W, H), 0)
    ImageDraw.Draw(m).polygon(pts, fill=255)
    return np.asarray(m) > 0


def box_mask(b):
    x0, y0, x1, y1 = b
    return (xx >= x0) & (xx < x1) & (yy >= y0) & (yy < y1)


def capsule(a, b, ra, rb, ext_a=0, ext_b=0):
    """Tapered capsule from a to b with radii ra, rb, extended past each end."""
    a, b = np.array(a, float), np.array(b, float)
    d = b - a
    L = np.hypot(*d)
    u = d / L
    px, py = xx - a[0], yy - a[1]
    t = px * u[0] + py * u[1]
    n = np.abs(-px * u[1] + py * u[0])
    tc = np.clip(t, -ext_a, L + ext_b)
    r = ra + (rb - ra) * np.clip(tc / L, 0, 1)
    return (t >= -ext_a - r) & (t <= L + ext_b + r) & (n <= r) & \
        (np.hypot(t - tc, n) <= r + 0.01)


label = np.full((H, W), "", dtype=object)
free = art.copy()


def take(name, m):
    global free
    m = m & free
    label[m] = name
    free = free & ~m
    return m


take("Head", (yy < 205) | ((yy < 214) & (xx >= 468) & (xx <= 556)))
take("Cape", poly_mask(CAPE_POLY) & ~poly_mask(COLLAR_POLY))
take("Forearm R", poly_mask(FOREARM_R_POLY))
take("Forearm L", poly_mask(FOREARM_L_POLY))
take("Upper Arm R", poly_mask(UPPERARM_R_POLY))
take("Upper Arm L", poly_mask(UPPERARM_L_POLY))
take("Torso", (yy < TORSO_MAX_Y) | poly_mask(PANEL_R_POLY) | poly_mask(PANEL_L_POLY)
     | poly_mask(TABARD_POLY) | box_mask(POUCH_R_BOX) | box_mask(POUCH_L_BOX))
take("Thigh R", (xx < 512) & (yy < KNEE_CUT_Y))
take("Thigh L", (xx >= 512) & (yy < KNEE_CUT_Y))
take("Lower Leg R", (xx < 512))
take("Lower Leg L", (xx >= 512))
assert not free.any(), "unassigned pixels"

masks = {n: (label == n) for n, *_ in LAYERS}

# paint-in silhouettes and the layers that cover them at rest
order = [n for n, *_ in LAYERS]


def front_of(name):
    i = order.index(name)
    m = np.zeros((H, W), bool)
    for n in order[i + 1:]:
        m |= masks[n] & (alpha > 0.98)
    return m


fill_regions = {
    "Head": poly_mask(NECK_FILL_POLY),
    "Torso": poly_mask(TORSO_FILL_POLY),
    "Upper Arm R": capsule(J["shR"], J["elR"], 36, 29, ext_a=8, ext_b=30),
    "Upper Arm L": capsule(J["shL"], J["elL"], 36, 29, ext_a=8, ext_b=30),
    "Thigh R": poly_mask(THIGH_R_FILL_POLY),
    "Thigh L": poly_mask(THIGH_L_FILL_POLY),
}


def _jacobi(est, fixed, iters):
    for _ in range(iters):
        p = np.pad(est, ((1, 1), (1, 1), (0, 0)), mode="edge")
        avg = (p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]) * 0.25
        est = np.where(fixed[..., None], est, avg)
    return est


def inpaint(rgb, known, region):
    """Multi-scale membrane fill: unknown pixels in `region` relax to a smooth
    blend of the known pixels around them (Laplace equation)."""
    ys, xs = np.nonzero(region | known)
    y0, y1 = max(ys.min() - 8, 0), min(ys.max() + 9, rgb.shape[0])
    x0, x1 = max(xs.min() - 8, 0), min(xs.max() + 9, rgb.shape[1])
    c = rgb[y0:y1, x0:x1].astype(np.float32)
    k = known[y0:y1, x0:x1]
    # pyramid of (sum colour, sum weight)
    pyr = [(c * k[..., None], k.astype(np.float32))]
    while min(pyr[-1][1].shape) > 8:
        cc, ww = pyr[-1]
        h2, w2 = cc.shape[0] // 2 * 2, cc.shape[1] // 2 * 2
        pyr.append((cc[:h2, :w2].reshape(h2 // 2, 2, w2 // 2, 2, 3).sum((1, 3)),
                    ww[:h2, :w2].reshape(h2 // 2, 2, w2 // 2, 2).sum((1, 3))))
    cc, ww = pyr[-1]
    mean = (pyr[0][0].sum((0, 1)) / max(pyr[0][1].sum(), 1))
    est = np.where((ww > 0)[..., None], cc / np.maximum(ww, 1e-6)[..., None], mean)
    est = _jacobi(est, ww > 0, 50)
    for cc, ww in reversed(pyr[:-1]):
        up = np.asarray(Image.fromarray(est.astype(np.float32)[..., 0]).resize((ww.shape[1], ww.shape[0]), Image.BILINEAR))
        up = np.dstack([np.asarray(Image.fromarray(est[..., i].astype(np.float32)).resize(
            (ww.shape[1], ww.shape[0]), Image.BILINEAR)) for i in range(3)])
        fixed = ww >= 1 if ww is pyr[0][1] else ww > 0.5 * ww.max()
        here = cc / np.maximum(ww, 1e-6)[..., None]
        est = np.where(fixed[..., None], here, up)
        est = _jacobi(est, fixed, 40)
    out = rgb.astype(np.float32).copy()
    out[y0:y1, x0:x1] = est
    return out


report = []
for name, fname, *_ in LAYERS:
    m = masks[name]
    a = alpha * m
    rgb = im[..., :3].copy()
    out_a = a.copy()
    painted = 0
    if name in fill_regions:
        hidden = fill_regions[name] & front_of(name) & ~(m & (alpha > 0.9))
        known = m & (alpha > 0.9)
        est = inpaint(rgb, known, hidden)
        rgb = np.where(hidden[..., None], est, rgb)
        out_a = np.where(hidden, 1.0, out_a)
        painted = int(hidden.sum())
    out = np.dstack([np.clip(rgb, 0, 255), np.clip(out_a * 255, 0, 255)]).astype(np.uint8)
    out[out[..., 3] == 0, :3] = 0
    Image.fromarray(out, "RGBA").save(os.path.join(outdir, fname + ".png"))
    report.append((name, int(m.sum()), painted))

for r in report:
    print(f"{r[0]:<12} visible px {r[1]:>7}  painted px {r[2]:>6}")

# rest composite back-to-front must equal the source
comp = np.zeros((H, W, 4), np.float32)
for name, fname, *_ in LAYERS:
    L = np.asarray(Image.open(os.path.join(outdir, fname + ".png"))).astype(np.float32) / 255
    la = L[..., 3:4]
    comp[..., :3] = L[..., :3] * la + comp[..., :3] * (1 - la)
    comp[..., 3:4] = la + comp[..., 3:4] * (1 - la)
src_a = alpha[..., None]
diff = np.abs(comp[..., :3] - im[..., :3] / 255 * src_a).max(-1)
print("rest composite max diff", float(diff.max()), "px >2/255:", int((diff > 2 / 255).sum()))
