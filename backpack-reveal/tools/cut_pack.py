"""Cut the backpack photo and the gear photos into the scene's images, and
measure the zip and the front panel's mesh into game/pack_geometry.as.

The photo's zip runs in an arch around the front panel. The scene keeps the
bag still ("frame", the whole bag) and bends the front panel (everything inside
the zip) as an image mesh: as the zip opens, the panel's edge pulls in off the
zip and the cloth sags, uncovering the inside.

Pack space is the photo's own pixel space (2048 x 2048).

  source/backpack.jpeg        -> images/pack_frame.webp, images/pack_panel.webp
  source/gear/<name>.jpeg     -> images/gear_<name>.webp
  (measured)                  -> game/pack_geometry.as

usage: python tools/cut_pack.py   (writes review/zip_trace.png to check by eye)
"""
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "source")
IMG = os.path.join(ROOT, "images")
REVIEW = os.path.join(ROOT, "review")

M = 160                 # zip samples, even along its length
SAG_REACH = 900.0       # how far into the panel the sag is felt, px
SAG_HOLD = 50.0         # the zip tape moves as one piece this far in
PIN_BAND = 240.0        # the panel's bottom stays put; the pin fades over this
GRID = 64.0             # interior vertex spacing, px

# A rough hand-read of the zip, bottom left, over the top, to bottom right.
# The trace below snaps each point onto the real teeth.
GUESS = [(503, 1165), (500, 1000), (512, 850), (545, 720), (600, 610), (680, 520),
         (780, 472), (900, 455), (1000, 452), (1100, 455), (1220, 470), (1330, 520),
         (1420, 610), (1480, 720), (1520, 850), (1545, 1000), (1550, 1165)]


# ---- background -------------------------------------------------------------

def cut_background(rgb):
    """Alpha from a flood fill of the backdrop from the border. The backdrop is
    any pale, colourless pixel, so the soft grey shadows go with it; the edge
    is then softened by a pixel and the grey pulled out of it."""
    h, w, _ = rgb.shape
    f = rgb.astype(float)
    sat = f.max(-1) - f.min(-1)
    lum = f.mean(-1)
    pale = (sat < 16) & (lum > 150)
    near = Image.fromarray((pale * 255).astype(np.uint8), "L").copy()   # writable
    for x in range(0, w, 64):
        for seed in ((x, 0), (x, h - 1)):
            if near.getpixel(seed) == 255:
                ImageDraw.floodfill(near, seed, 128)
    for y in range(0, h, 64):
        for seed in ((0, y), (w - 1, y)):
            if near.getpixel(seed) == 255:
                ImageDraw.floodfill(near, seed, 128)
    backdrop = np.asarray(near) == 128
    a = Image.fromarray(((~backdrop) * 255).astype(np.uint8), "L").filter(ImageFilter.GaussianBlur(1.2))
    alpha = np.asarray(a).astype(float) / 255
    corners = np.array([f[4, 4], f[4, w - 5], f[h - 5, 4], f[h - 5, w - 5]])
    bg = np.median(corners, axis=0)
    aa = np.clip(alpha, 1e-3, 1)[..., None]
    col = np.clip((f - bg * (1 - aa)) / aa, 0, 255)
    col = np.where(alpha[..., None] > 0.99, f, col)
    return col.astype(np.uint8), (alpha * 255).astype(np.uint8)


def bbox(alpha, margin):
    """The object's box: rows and columns with a real run of opaque pixels, so
    a few specks in a vignetted corner do not stretch it."""
    solid = alpha > 128
    cols = np.nonzero(solid.sum(0) > 6)[0]
    rows = np.nonzero(solid.sum(1) > 6)[0]
    h, w = alpha.shape
    return (int(max(0, cols.min() - margin)), int(max(0, rows.min() - margin)),
            int(min(w, cols.max() + 1 + margin)), int(min(h, rows.max() + 1 + margin)))


# ---- the zip ----------------------------------------------------------------

def resample(pts, n):
    pts = np.asarray(pts, float)
    seg = np.linalg.norm(np.diff(pts, axis=0), axis=1)
    cum = np.concatenate([[0], np.cumsum(seg)])
    want = np.linspace(0, cum[-1], n)
    return np.stack([np.interp(want, cum, pts[:, 0]), np.interp(want, cum, pts[:, 1])], 1)


def normals(pts):
    t = np.gradient(pts, axis=0)
    t /= np.linalg.norm(t, axis=1, keepdims=True)
    # outward (away from the panel): the tangent turned a quarter to the left
    return np.stack([t[:, 1], -t[:, 0]], 1)


def trace_zip(rgb):
    """Snap the guess onto the brass teeth, searching along each normal."""
    pts = resample(GUESS, 120)
    n = normals(pts)
    r = rgb[..., 0].astype(float)
    b = rgb[..., 2].astype(float)
    brass = (r - b > 22) & (r > 55)
    found = []
    for p, nn in zip(pts, n):
        hits = []
        for d in range(-40, 41):
            x, y = int(round(p[0] + nn[0] * d)), int(round(p[1] + nn[1] * d))
            if brass[y, x]:
                hits.append(d)
        found.append(p + nn * (np.median(hits) if len(hits) >= 3 else 0.0))
    found = np.array(found)
    # smooth, keeping the two ends where they are
    for _ in range(6):
        found[1:-1] = (found[:-2] + 2 * found[1:-1] + found[2:]) / 4
    return resample(found, M + 1)


# ---- the panel mesh ------------------------------------------------------------

def point_in_poly(pt, poly):
    x, y = pt
    inside = False
    k = len(poly)
    for i in range(k):
        x1, y1 = poly[i]
        x2, y2 = poly[(i + 1) % k]
        if (y1 > y) != (y2 > y):
            xi = x1 + (y - y1) * (x2 - x1) / (y2 - y1)
            if xi > x:
                inside = not inside
    return inside


def delaunay(pts):
    """Bowyer-Watson. Returns (i, j, k) triples into pts."""
    pts = np.asarray(pts, float)
    n = len(pts)
    mn, mx = pts.min(0), pts.max(0)
    d = (mx - mn).max() * 20
    c = (mn + mx) / 2
    P = np.vstack([pts, [c + [-d, -d], c + [d, -d], c + [0, d]]])
    tris = [(n, n + 1, n + 2)]

    def circ(t):
        (ax, ay), (bx, by), (cx, cy) = P[t[0]], P[t[1]], P[t[2]]
        D = 2 * (ax * (by - cy) + bx * (cy - ay) + cx * (ay - by))
        if abs(D) < 1e-12:
            return (0, 0, float("inf"))
        ux = ((ax * ax + ay * ay) * (by - cy) + (bx * bx + by * by) * (cy - ay) + (cx * cx + cy * cy) * (ay - by)) / D
        uy = ((ax * ax + ay * ay) * (cx - bx) + (bx * bx + by * by) * (ax - cx) + (cx * cx + cy * cy) * (bx - ax)) / D
        return (ux, uy, (ax - ux) ** 2 + (ay - uy) ** 2)

    cc = {tris[0]: circ(tris[0])}
    for i in range(n):
        p = P[i]
        bad = [t for t in tris if (p[0] - cc[t][0]) ** 2 + (p[1] - cc[t][1]) ** 2 < cc[t][2] - 1e-9]
        edges = {}
        for t in bad:
            for e in ((t[0], t[1]), (t[1], t[2]), (t[2], t[0])):
                k = tuple(sorted(e))
                edges[k] = edges.get(k, 0) + 1
        for t in bad:
            tris.remove(t)
            del cc[t]
        for (a, b), cnt in edges.items():
            if cnt == 1:
                t = (a, b, i)
                tris.append(t)
                cc[t] = circ(t)
    return [t for t in tris if max(t) < n]


def panel_mesh(zip_pts):
    """Vertices on the zip (weight 1), along the pinned bottom (weight 0), and a
    grid inside; each carries the zip position it hangs from and how much of
    the sag it takes."""
    y_bottom = max(zip_pts[0][1], zip_pts[-1][1])
    poly = [tuple(p) for p in zip_pts]          # closed by the bottom edge
    verts, along, weight = [], [], []

    def nearest(p):
        d = np.linalg.norm(zip_pts - p, axis=1)
        i = int(np.argmin(d))
        return i / M, d[i]

    def sag(p, a, d):
        # flat at the zip (the tape and teeth keep their size), then a raised
        # cosine: no sudden squash anywhere for the cloth to crumple on
        t = min(1.0, max(0.0, d - SAG_HOLD) / (SAG_REACH - SAG_HOLD))
        w = 0.5 * (1 + np.cos(np.pi * t))
        pin = np.clip((y_bottom - p[1]) / PIN_BAND, 0, 1)
        pin = pin * pin * (3 - 2 * pin)
        return w * pin

    for i in range(0, M + 1, 2):                # the edge, on the zip
        p = zip_pts[i]
        verts.append(p)
        along.append(i / M)
        weight.append(sag(p, i / M, 0.0))
    x0, x1 = zip_pts[0][0], zip_pts[-1][0]
    for k in range(1, 12):                       # the pinned bottom edge
        p = np.array([x0 + (x1 - x0) * k / 12, y_bottom])
        a, d = nearest(p)
        verts.append(p)
        along.append(a)
        weight.append(0.0)
    ys = np.arange(zip_pts[:, 1].min() + GRID * 0.5, y_bottom - GRID * 0.4, GRID)
    for row, y in enumerate(ys):
        off = GRID * 0.5 if row % 2 else 0.0
        for x in np.arange(x0 + off, x1, GRID):
            p = np.array([x, y])
            if not point_in_poly(p, poly):
                continue
            a, d = nearest(p)
            if d < GRID * 0.45:
                continue
            verts.append(p)
            along.append(a)
            weight.append(sag(p, a, d))
    verts = np.array(verts)
    tris = []
    for t in delaunay(verts):
        c = verts[list(t)].mean(0)
        if point_in_poly(c, poly) or c[1] >= y_bottom - 1:
            a, b, cc = verts[t[0]], verts[t[1]], verts[t[2]]
            cr = (b[0] - a[0]) * (cc[1] - a[1]) - (b[1] - a[1]) * (cc[0] - a[0])
            if abs(cr) < 1e-6:
                continue
            tris.append(t)
    return verts, np.array(along), np.array(weight), tris, y_bottom


def panel_alpha(shape, zip_pts, y_bottom):
    """The panel: inside the zip, out to the zip's centre line plus a hair."""
    h, w = shape
    mask = Image.new("L", (w, h), 0)
    pts = [tuple(p) for p in zip_pts]
    nn = normals(zip_pts)
    grown = [tuple(p + q * 3) for p, q in zip(zip_pts, nn)]
    ImageDraw.Draw(mask).polygon(grown + [(pts[-1][0], y_bottom + 2), (pts[0][0], y_bottom + 2)], fill=255)
    return np.asarray(mask)


# ---- writing ---------------------------------------------------------------------

def save_webp(rgb, alpha, box, path, quality=88):
    x0, y0, x1, y1 = box
    rgba = np.dstack([rgb[y0:y1, x0:x1], alpha[y0:y1, x0:x1]])
    Image.fromarray(rgba, "RGBA").save(path, "WEBP", quality=quality, method=6)


def fmt(arr, per=10):
    vals = [f"{v:.2f}" for v in arr]
    lines = [", ".join(vals[i:i + per]) for i in range(0, len(vals), per)]
    return "[\n        " + ",\n        ".join(lines) + ",\n    ]"


def write_geometry(path, frame_box, panel_box, zip_pts, verts, along, weight, tris, y_bottom, gear_sizes):
    out = []
    out.append("// GENERATED by tools/cut_pack.py from source/backpack.jpeg -- do not edit by hand.")
    out.append("// Pack space is the photo's pixel space. The zip runs from the bottom left,")
    out.append("// over the top, to the bottom right; the front panel is everything inside it.")
    out.append("")
    out.append(f"export const ZIP_N: i32 = {M};")
    out.append(f"export const FRAME_X: f64 = {frame_box[0]};")
    out.append(f"export const FRAME_Y: f64 = {frame_box[1]};")
    out.append(f"export const FRAME_W: f64 = {frame_box[2] - frame_box[0]};")
    out.append(f"export const FRAME_H: f64 = {frame_box[3] - frame_box[1]};")
    out.append(f"export const PANEL_X: f64 = {panel_box[0]};")
    out.append(f"export const PANEL_Y: f64 = {panel_box[1]};")
    out.append(f"export const PANEL_W: f64 = {panel_box[2] - panel_box[0]};")
    out.append(f"export const PANEL_H: f64 = {panel_box[3] - panel_box[1]};")
    out.append(f"export const PANEL_BOTTOM: f64 = {y_bottom:.1f};")
    out.append("")
    out.append("export function zipX(): Array<f64> {")
    out.append("    return " + fmt(zip_pts[:, 0]) + ";")
    out.append("}")
    out.append("")
    out.append("export function zipY(): Array<f64> {")
    out.append("    return " + fmt(zip_pts[:, 1]) + ";")
    out.append("}")
    out.append("")
    out.append("// the front panel's mesh: rest position, the zip fraction each vertex hangs")
    out.append("// from, and how much of the gap there it follows")
    out.append("export function meshX(): Array<f64> {")
    out.append("    return " + fmt(verts[:, 0]) + ";")
    out.append("}")
    out.append("")
    out.append("export function meshY(): Array<f64> {")
    out.append("    return " + fmt(verts[:, 1]) + ";")
    out.append("}")
    out.append("")
    out.append("export function meshAlong(): Array<f64> {")
    out.append("    return " + fmt(along) + ";")
    out.append("}")
    out.append("")
    out.append("export function meshWeight(): Array<f64> {")
    out.append("    return " + fmt(weight) + ";")
    out.append("}")
    out.append("")
    flat = [int(i) for t in tris for i in t]
    out.append("export function meshTriangles(): Array<i32> {")
    out.append("    return [\n        " + ",\n        ".join(
        ", ".join(str(v) for v in flat[i:i + 24]) for i in range(0, len(flat), 24)) + ",\n    ];")
    out.append("}")
    out.append("")
    out.append("// each piece of gear's image size, px")
    for name, (w, h) in gear_sizes.items():
        out.append(f"export const GEAR_{name.upper()}_W: f64 = {w};")
        out.append(f"export const GEAR_{name.upper()}_H: f64 = {h};")
    open(path, "w", encoding="utf-8", newline="\n").write("\n".join(out) + "\n")


def main():
    os.makedirs(IMG, exist_ok=True)
    os.makedirs(REVIEW, exist_ok=True)

    src = np.asarray(Image.open(os.path.join(SRC, "backpack.jpeg")).convert("RGB"))
    rgb, alpha = cut_background(src)
    zip_pts = trace_zip(src)
    verts, along, weight, tris, y_bottom = panel_mesh(zip_pts)

    frame_box = bbox(alpha, 4)
    keep = np.zeros_like(alpha)
    keep[frame_box[1]:frame_box[3], frame_box[0]:frame_box[2]] = 1
    alpha = alpha * keep
    save_webp(rgb, alpha, frame_box, os.path.join(IMG, "pack_frame.webp"))
    pa = np.minimum(alpha, panel_alpha(alpha.shape, zip_pts, y_bottom))
    panel_box = bbox(pa, 2)
    save_webp(rgb, pa, panel_box, os.path.join(IMG, "pack_panel.webp"))

    gear_sizes = {}
    for name in ("compass", "canteen", "map", "flashlight", "binoculars", "journal"):
        g = np.asarray(Image.open(os.path.join(SRC, "gear", name + ".jpeg")).convert("RGB"))
        grgb, galpha = cut_background(g)
        x0, y0, x1, y1 = bbox(galpha, 6)
        im = Image.fromarray(np.dstack([grgb, galpha])[y0:y1, x0:x1], "RGBA")
        s = 560 / max(im.size)
        im = im.resize((max(1, round(im.size[0] * s)), max(1, round(im.size[1] * s))), Image.LANCZOS)
        im.save(os.path.join(IMG, f"gear_{name}.webp"), "WEBP", quality=88, method=6)
        gear_sizes[name] = im.size

    write_geometry(os.path.join(ROOT, "game", "pack_geometry.as"), frame_box, panel_box, zip_pts,
                   verts, along, weight, tris, y_bottom, gear_sizes)

    # a check for the eye: the traced zip and the mesh over the photo
    view = Image.fromarray(src).convert("RGB")
    d = ImageDraw.Draw(view)
    for t in tris:
        p = [tuple(verts[i]) for i in t] + [tuple(verts[t[0]])]
        d.line(p, fill=(255, 255, 255), width=1)
    d.line([tuple(p) for p in zip_pts], fill=(255, 40, 40), width=4)
    view.crop(frame_box).save(os.path.join(REVIEW, "zip_trace.png"))
    print("frame", frame_box, "panel", panel_box, "verts", len(verts), "tris", len(tris),
          "zip ends", zip_pts[0].round(1), zip_pts[-1].round(1), "gear", gear_sizes)


if __name__ == "__main__":
    main()
