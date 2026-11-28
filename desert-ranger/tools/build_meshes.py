"""Compute the image meshes for desert-ranger from the full-canvas layers.

For each layer: crop the texture into images/, build a mesh (vertices on the
outline, rows across every joint the rig bends), weight it to its bones, and
write the <Mesh> element to work/meshes/<file>.xml. patch_meshes.py swaps those
elements into scene.rml; nothing else in the markup is generated.

usage: python tools/build_meshes.py
"""
import base64
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, os.path.dirname(__file__))
from rig_data import *  # noqa

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FULL = os.path.join(ROOT, "work", "layers_full")
OUT_IMG = os.path.join(ROOT, "images")
OUT_MESH = os.path.join(ROOT, "work", "meshes")
os.makedirs(OUT_IMG, exist_ok=True)
os.makedirs(OUT_MESH, exist_ok=True)
ALPHA_T = 26
CHAR_H = 1500.0


def cross2(a, b):
    a, b = np.asarray(a, float), np.asarray(b, float)
    return a[..., 0] * b[..., 1] - a[..., 1] * b[..., 0]


def P(name):
    return np.array(J[name], float)


def unit(v):
    return v / np.linalg.norm(v)


def smoothstep(x):
    x = np.clip(x, 0, 1)
    return x * x * (3 - 2 * x)


# --------------------------------------------------------------------------
# geometry helpers

def load(fname):
    a = np.asarray(Image.open(os.path.join(FULL, fname + ".png")))
    return a


def trace_outline(mask):
    """Moore-neighbour trace of the outer boundary of the largest blob."""
    H, W = mask.shape
    m = np.pad(mask, 1)
    ys, xs = np.nonzero(m)
    i = np.argmin(ys * (W + 2) + xs)
    start = (ys[i], xs[i])
    nb = [(-1, 0), (-1, 1), (0, 1), (1, 1), (1, 0), (1, -1), (0, -1), (-1, -1)]
    cur, back = start, 6  # came from the west
    pts = [start]
    for _ in range(200000):
        found = False
        for k in range(8):
            d = (back + 1 + k) % 8
            ny, nx = cur[0] + nb[d][0], cur[1] + nb[d][1]
            if m[ny, nx]:
                back = (d + 4) % 8
                cur = (ny, nx)
                found = True
                break
        if not found or cur == start:
            break
        pts.append(cur)
    return np.array([(x - 1, y - 1) for y, x in pts], float)


def rdp(pts, eps):
    if len(pts) < 3:
        return pts
    a, b = pts[0], pts[-1]
    ab = b - a
    L = np.linalg.norm(ab)
    if L == 0:
        d = np.linalg.norm(pts - a, axis=1)
    else:
        d = np.abs(cross2(ab, pts - a)) / L
    i = np.argmax(d)
    if d[i] > eps:
        return np.vstack([rdp(pts[:i + 1], eps)[:-1], rdp(pts[i:], eps)])
    return np.array([a, b])


def simplify_closed(pts, eps):
    # split at the farthest pair so rdp has fixed ends
    i0 = 0
    i1 = np.argmax(np.linalg.norm(pts - pts[0], axis=1))
    a = rdp(pts[i0:i1 + 1], eps)
    b = rdp(np.vstack([pts[i1:], pts[:1]]), eps)
    return np.vstack([a[:-1], b[:-1]])


def resample_long(poly, maxlen):
    out = []
    n = len(poly)
    for i in range(n):
        a, b = poly[i], poly[(i + 1) % n]
        L = np.linalg.norm(b - a)
        k = max(1, int(math.ceil(L / maxlen)))
        for j in range(k):
            out.append(a + (b - a) * j / k)
    return np.array(out)


def point_in_poly(pt, poly):
    x, y = pt
    inside = False
    n = len(poly)
    for i in range(n):
        x1, y1 = poly[i]
        x2, y2 = poly[(i + 1) % n]
        if (y1 > y) != (y2 > y):
            xi = x1 + (y - y1) * (x2 - x1) / (y2 - y1)
            if xi > x:
                inside = not inside
    return inside


def delaunay(pts):
    """Bowyer-Watson. Returns list of (i, j, k) into pts."""
    pts = np.asarray(pts, float)
    n = len(pts)
    mn, mx = pts.min(0), pts.max(0)
    d = (mx - mn).max() * 20
    c = (mn + mx) / 2
    P_ = np.vstack([pts, [c + [-d, -d], c + [d, -d], c + [0, d]]])
    tris = [(n, n + 1, n + 2)]

    def circ(t):
        (ax, ay), (bx, by), (cx, cy) = P_[t[0]], P_[t[1]], P_[t[2]]
        D = 2 * (ax * (by - cy) + bx * (cy - ay) + cx * (ay - by))
        if abs(D) < 1e-12:
            return (0, 0, float("inf"))
        ux = ((ax * ax + ay * ay) * (by - cy) + (bx * bx + by * by) * (cy - ay) + (cx * cx + cy * cy) * (ay - by)) / D
        uy = ((ax * ax + ay * ay) * (cx - bx) + (bx * bx + by * by) * (ax - cx) + (cx * cx + cy * cy) * (bx - ax)) / D
        return (ux, uy, (ax - ux) ** 2 + (ay - uy) ** 2)

    cc = {tris[0]: circ(tris[0])}
    for i in range(n):
        p = P_[i]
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


def orient(tris, V):
    out = []
    for t in tris:
        a, b, c = V[t[0]], V[t[1]], V[t[2]]
        if cross2(b - a, c - a) < 0:
            t = (t[0], t[2], t[1])
        out.append(t)
    return out


# --------------------------------------------------------------------------
# chain weights: one function of artboard position per limb chain, so two
# layers that overlap at a joint get the same weights there


class Chain:
    def __init__(self, pts, bones, widths):
        """pts: polyline joint points p0..pn; bones[i] owns segment i;
        widths[i]: blend width at joint i+1 (between bones i and i+1)."""
        self.pts = [np.array(p, float) for p in pts]
        self.bones = bones
        self.widths = widths
        self.cum = [0.0]
        for a, b in zip(self.pts[:-1], self.pts[1:]):
            self.cum.append(self.cum[-1] + np.linalg.norm(b - a))

    def s_of(self, p):
        best = None
        for i, (a, b) in enumerate(zip(self.pts[:-1], self.pts[1:])):
            ab = b - a
            L2 = ab @ ab
            t = (p - a) @ ab / L2
            first, last = i == 0, i == len(self.pts) - 2
            tc = np.clip(t, -np.inf if first else 0, np.inf if last else 1)
            q = a + ab * tc
            d = np.linalg.norm(p - q)
            s = self.cum[i] + tc * math.sqrt(L2)
            if best is None or d < best[0]:
                best = (d, s)
        return best[1]

    def weights(self, p):
        s = self.s_of(p)
        w = {}
        carry = 1.0
        for i, bone in enumerate(self.bones):
            if i < len(self.bones) - 1:
                sj = self.cum[i + 1]
                c = smoothstep((s - sj) / self.widths[i] + 0.5)
                w[bone] = w.get(bone, 0) + carry * (1 - c)
                carry *= c
            else:
                w[bone] = w.get(bone, 0) + carry
        return w


def point_at(chain_pts, s):
    cum = 0.0
    pts = [np.array(p, float) for p in chain_pts]
    for i, (a, b) in enumerate(zip(pts[:-1], pts[1:])):
        L = np.linalg.norm(b - a)
        last = i == len(pts) - 2
        if s <= cum + L or last:
            if i == 0 and s < 0:
                return a + unit(b - a) * s, unit(b - a)
            t = (s - cum) / L
            return a + (b - a) * t, unit(b - a)
        cum += L
    return pts[-1], unit(pts[-1] - pts[-2])


def chain_len_to(chain_pts, k):
    pts = [np.array(p, float) for p in chain_pts]
    return sum(np.linalg.norm(b - a) for a, b in zip(pts[:k], pts[1:k + 1]))


# --------------------------------------------------------------------------
# limb ladder meshes


def ladder(mask, axis_pts, rows, joint_s, margin=4.0):
    """rows: s positions along axis polyline. Returns (V, contour_count, tris, row_index).

    Each row is a line across the limb, perpendicular to the axis (bisector at
    joints), spanning the art plus a margin. Interior vertices split the row
    into equal parts: 3 vertices on a narrow limb, 4 on a wide one.
    """
    H, W = mask.shape
    ext_cache = {}

    def extent(s, normal, origin=None):
        c, _ = point_at(axis_pts, s)
        if origin is not None:
            c = origin
        lo, hi = 0.0, 0.0
        for side, sign in ((0, -1), (1, 1)):
            far = 0.0
            for r in range(1, 170):
                q = c + normal * r * sign
                x, y = int(round(q[0])), int(round(q[1]))
                if 0 <= x < W and 0 <= y < H and mask[y, x]:
                    far = r
            if sign < 0:
                lo = far
            else:
                hi = far
        return lo, hi

    def normal_at(s):
        # bisector at joints
        for js in joint_s:
            if abs(s - js) < 1e-6:
                _, d0 = point_at(axis_pts, s - 1)
                _, d1 = point_at(axis_pts, s + 1)
                d = unit(d0 + d1)
                return np.array([-d[1], d[0]])
        _, d = point_at(axis_pts, s)
        return np.array([-d[1], d[0]])

    rows = sorted(rows)
    lefts, rights, centers, normals = [], [], [], []
    for i, s in enumerate(rows):
        n = normal_at(s)
        c, _ = point_at(axis_pts, s)
        s_prev = rows[i - 1] if i > 0 else s
        s_next = rows[i + 1] if i < len(rows) - 1 else s
        lo = hi = 0.0
        for ss in np.linspace(s_prev, s_next, max(3, int(abs(s_next - s_prev) / 2))):
            cc, _ = point_at(axis_pts, ss)
            l_, h_ = extent(ss, n)
            # measure from this row's centre line
            off = (cc - c) @ n
            lo = max(lo, l_ - off)
            hi = max(hi, h_ + off)
        lo, hi = max(lo, 8) + margin, max(hi, 8) + margin
        lefts.append(c - n * lo)
        rights.append(c + n * hi)
        centers.append(c)
        normals.append(n)

    # vertices per row
    row_pts = []
    for L_, R_ in zip(lefts, rights):
        width = np.linalg.norm(R_ - L_)
        k = 4 if width > 75 else 3
        row_pts.append([L_ + (R_ - L_) * j / (k - 1) for j in range(k)])

    # contour first: left ends down, right ends up; then interior
    V, idx = [], {}
    for i, rp in enumerate(row_pts):
        idx[(i, 0)] = len(V)
        V.append(rp[0])
    for i in reversed(range(len(row_pts))):
        idx[(i, len(row_pts[i]) - 1)] = len(V)
        V.append(row_pts[i][-1])
    contour_n = len(V)
    for i, rp in enumerate(row_pts):
        for j in range(1, len(rp) - 1):
            idx[(i, j)] = len(V)
            V.append(rp[j])
    V = np.array(V)

    tris = []
    for i in range(len(row_pts) - 1):
        a, b = row_pts[i], row_pts[i + 1]
        ta = [j / (len(a) - 1) for j in range(len(a))]
        tb = [j / (len(b) - 1) for j in range(len(b))]
        ia, ib = 0, 0
        flip = i % 2 == 1
        while ia < len(a) - 1 or ib < len(b) - 1:
            adv_a = ib == len(b) - 1 or (ia < len(a) - 1 and (ta[ia + 1] < tb[ib + 1] or (abs(ta[ia + 1] - tb[ib + 1]) < 1e-9 and not flip)))
            if adv_a:
                tris.append((idx[(i, ia)], idx[(i, ia + 1)], idx[(i + 1, ib)]))
                ia += 1
            else:
                tris.append((idx[(i, ia)], idx[(i + 1, ib + 1)], idx[(i + 1, ib)]))
                ib += 1
    return V, contour_n, tris


# --------------------------------------------------------------------------
# blob meshes (head, torso, cape)


def blob(mask, interior, eps=3.0, maxlen=60, dil=5):
    m = Image.fromarray((mask * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(2 * dil + 1))
    m = np.asarray(m) > 0
    outline = trace_outline(m)
    poly = simplify_closed(outline, eps)
    # outward correction: rdp chords can cut in by up to eps
    poly = resample_long(poly, maxlen)
    er = np.asarray(Image.fromarray((mask * 255).astype(np.uint8)).filter(ImageFilter.MinFilter(9))) > 0
    inner = [p for p in interior if er[int(p[1]), int(p[0])]]
    rng = np.random.default_rng(1)
    for _ in range(12):
        pts = np.vstack([poly, np.array(inner).reshape(-1, 2)]) if inner else poly
        # tiny jitter avoids co-circular degeneracy
        tris = delaunay(pts + rng.normal(0, 0.01, pts.shape))
        edges = set()
        for t in tris:
            for a, b in ((t[0], t[1]), (t[1], t[2]), (t[2], t[0])):
                edges.add((min(a, b), max(a, b)))
        n = len(poly)
        missing = [i for i in range(n) if (min(i, (i + 1) % n), max(i, (i + 1) % n)) not in edges]
        if not missing:
            break
        # conforming: split every outline edge the triangulation dropped
        new = []
        for i in range(n):
            new.append(poly[i])
            if i in missing:
                new.append((poly[i] + poly[(i + 1) % n]) / 2)
        poly = np.array(new)
    keep = []
    for t in tris:
        c = pts[list(t)].mean(0)
        if point_in_poly(c, poly):
            keep.append(t)
    return pts, len(poly), keep


def rows_inside(mask, ys, step, x_lo=0, x_hi=None):
    pts = []
    er = np.asarray(Image.fromarray((mask * 255).astype(np.uint8)).filter(ImageFilter.MinFilter(13))) > 0
    W = mask.shape[1]
    x_hi = W if x_hi is None else x_hi
    for y in ys:
        xs = np.nonzero(er[int(y), x_lo:x_hi])[0] + x_lo
        if len(xs) == 0:
            continue
        # split into runs, place evenly in each run
        runs = np.split(xs, np.nonzero(np.diff(xs) > 1)[0] + 1)
        for r in runs:
            a, b = r[0], r[-1]
            k = max(1, int(round((b - a) / step)))
            for j in range(k + 1):
                if k == 0:
                    pts.append((a, y))
                else:
                    pts.append((a + (b - a) * j / k, y))
    return pts


# --------------------------------------------------------------------------
# build each layer


def bones_for(weight_fn, V):
    Ws = [weight_fn(v) for v in V]
    return Ws


def finalize_weights(w, order):
    # drop tiny influences, keep 4 biggest, total 255
    items = [(b, x) for b, x in w.items() if x >= 0.01]
    items.sort(key=lambda t: -t[1])
    items = items[:4]
    tot = sum(x for _, x in items)
    vals = [int(round(255 * x / tot)) for _, x in items]
    vals[0] += 255 - sum(vals)
    idxs = [order.index(b) + 1 for b, _ in items]
    pi = sum(i << (8 * k) for k, i in enumerate(idxs))
    pv = sum(v << (8 * k) for k, v in enumerate(vals))
    return pv, pi, items


def varuint(n):
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        if n:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)


def tendon_xml(bone):
    ang, (sx, sy), _ = bone_world(bone)
    c, s = math.cos(ang), math.sin(ang)
    return (f'<Tendon boneId="{BONE[bone][1]}" xx="{c:.6f}" xy="{s:.6f}" '
            f'yx="{-s:.6f}" yy="{c:.6f}" tx="{sx:.3f}" ty="{sy:.3f}" name="{bone}"/>')


def budget(mask, joint_rows):
    s = math.sqrt(mask.sum()) / CHAR_H
    return int(round(30 * (s / 0.25) ** 0.38)) + 3 * joint_rows, s


def audit(name, V, tris, mask, Wts):
    H, W = mask.shape
    cov = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(cov)
    for t in tris:
        d.polygon([tuple(V[i]) for i in t], fill=255, outline=255)
    cov = np.asarray(cov) > 0
    outside = int((mask & ~cov).sum())
    transparent = 1 - (mask & cov).sum() / max(cov.sum(), 1)
    angs = []
    for t in tris:
        p = V[list(t)]
        a = []
        for k in range(3):
            u_, v_ = p[(k + 1) % 3] - p[k], p[(k + 2) % 3] - p[k]
            cosv = (u_ @ v_) / (np.linalg.norm(u_) * np.linalg.norm(v_) + 1e-9)
            a.append(math.degrees(math.acos(np.clip(cosv, -1, 1))))
        angs.append(min(a))
    angs = np.array(angs)
    nb = [len(w) for w in Wts]
    return dict(layer=name, vertices=len(V), triangles=len(tris), art_px_outside=outside,
                transparent_share=round(float(transparent), 3),
                min_angle_median=round(float(np.median(angs)), 1),
                under20=round(float((angs < 20).mean()), 3),
                bones_per_vertex={k: nb.count(k) for k in sorted(set(nb))})


def emit(name, fname, mesh_id, V, contour_n, tris, weight_fn, bone_order, joint_rows, rgba):
    mask = rgba[..., 3] > ALPHA_T
    tris = orient(tris, V)
    # crop: art bbox and vertices, padded
    ys, xs = np.nonzero(rgba[..., 3] > 0)
    x0 = int(math.floor(min(xs.min(), V[:, 0].min()))) - 2
    y0 = int(math.floor(min(ys.min(), V[:, 1].min()))) - 2
    x1 = int(math.ceil(max(xs.max() + 1, V[:, 0].max()))) + 2
    y1 = int(math.ceil(max(ys.max() + 1, V[:, 1].max()))) + 2
    H, W = mask.shape
    canvas = np.zeros((y1 - y0, x1 - x0, 4), np.uint8)
    sx0, sy0, sx1, sy1 = max(x0, 0), max(y0, 0), min(x1, W), min(y1, H)
    canvas[sy0 - y0:sy1 - y0, sx0 - x0:sx1 - x0] = rgba[sy0:sy1, sx0:sx1]
    Image.fromarray(canvas, "RGBA").save(os.path.join(OUT_IMG, fname + ".png"), optimize=True)
    w, h = x1 - x0, y1 - y0
    cx, cy = x0 + w / 2, y0 + h / 2

    Wts = [weight_fn(v) for v in V]
    lines = []
    idxbytes = b"".join(varuint(i) for t in tris for i in t)
    b64 = base64.b64encode(idxbytes).decode()
    lines.append(f'<Mesh triangleIndexBytes="{b64}" name="{name} Mesh" id="{mesh_id}">')
    used = []
    for i, v in enumerate(V):
        pv, pi, items = finalize_weights(Wts[i], bone_order)
        used.append(items)
        tag = "ContourMeshVertex" if i < contour_n else "MeshVertex"
        lines.append(f'    <{tag} x="{v[0] - cx:.2f}" y="{v[1] - cy:.2f}" '
                     f'u="{(v[0] - x0) / w:.5f}" v="{(v[1] - y0) / h:.5f}">'
                     f'<Weight values="{pv}" indices="{pi}"/></{tag}>')
    lines.append(f'    <Skin tx="{cx:.3f}" ty="{cy:.3f}" name="Skin">')
    for b in bone_order:
        lines.append("        " + tendon_xml(b))
    lines.append("    </Skin>")
    lines.append("</Mesh>")
    with open(os.path.join(OUT_MESH, fname + ".xml"), "w") as f:
        f.write("\n".join(lines) + "\n")

    rep = audit(name, V, tris, mask, used)
    bud, s = budget(mask, joint_rows)
    rep.update(budget=bud, s=round(s, 3), image=dict(x=round(cx, 3), y=round(cy, 3), w=w, h=h))
    data = dict(V=V.tolist(), tris=[list(t) for t in tris], weights=[{b: x for b, x in it} for it in used],
                bones=bone_order, contour=contour_n)
    with open(os.path.join(OUT_MESH, fname + ".json"), "w") as f:
        json.dump(data, f)
    return rep


reports = []

# ---- arms ----
for side, sgn in (("R", -1), ("L", 1)):
    sh, el, wr, hd = P("sh" + side), P("el" + side), P("wr" + side), P("hd" + side)
    ua_dir, fa_dir, hd_dir = unit(el - sh), unit(wr - el), unit(hd - wr)
    chain = Chain([sh - ua_dir * 60, sh, el, wr, hd + hd_dir * 40],
                  [f"Upper Arm {side}", f"Upper Arm {side}", f"Forearm {side}", f"Hand {side}"],
                  [1.0, 100.0, 32.0])
    # upper arm mesh: axis from above the shoulder to past the elbow
    rgba = load(f"upper_arm_{side.lower()}")
    mask = rgba[..., 3] > ALPHA_T
    ax = [sh - ua_dir * 50, sh, el, el + fa_dir * 62]
    s_sh = 50.0
    s_el = s_sh + np.linalg.norm(el - sh)
    rows = [0.0, s_sh, s_sh + 70, s_el - 18, s_el, s_el + 18, s_el + 62]
    V, cn, tris = ladder(mask, ax, rows, [s_sh, s_el])
    reports.append(emit(f"Upper Arm {side}", f"upper_arm_{side.lower()}", LAYERS[[l[0] for l in LAYERS].index(f"Upper Arm {side}")][3],
                        V, cn, tris, lambda p, c=chain: c.weights(p), [f"Upper Arm {side}", f"Forearm {side}"], 3, rgba))
    # forearm + hand mesh
    rgba = load(f"forearm_{side.lower()}")
    mask = rgba[..., 3] > ALPHA_T
    ax = [el - ua_dir * 45, el, wr, hd + hd_dir * 20]
    s_el = 45.0
    s_wr = s_el + np.linalg.norm(wr - el)
    s_hd = s_wr + np.linalg.norm(hd - wr)
    rows = [s_el - 40, s_el - 18, s_el, s_el + 18, (s_el + s_wr) / 2, s_wr - 14, s_wr, s_wr + 14,
            (s_wr + s_hd) / 2 + 10, s_hd + 20]
    V, cn, tris = ladder(mask, ax, rows, [s_el, s_wr])
    reports.append(emit(f"Forearm {side}", f"forearm_{side.lower()}", LAYERS[[l[0] for l in LAYERS].index(f"Forearm {side}")][3],
                        V, cn, tris, lambda p, c=chain: c.weights(p),
                        [f"Upper Arm {side}", f"Forearm {side}", f"Hand {side}"], 6, rgba))

# ---- legs ----
for side in ("R", "L"):
    hp, kn, an, to = P("hip" + side), P("kn" + side), P("an" + side), P("to" + side)
    th_dir, sh_dir, ft_dir = unit(kn - hp), unit(an - kn), unit(to - an)
    chain = Chain([hp - th_dir * 80, hp, kn, an, to + ft_dir * 40],
                  ["Hips", f"Thigh {side}", f"Shin {side}", f"Foot {side}"],
                  [100.0, 75.0, 50.0])
    rgba = load(f"thigh_{side.lower()}")
    mask = rgba[..., 3] > ALPHA_T
    ax = [hp - th_dir * 60, hp, kn, kn + sh_dir * 20]
    s_hp = 60.0
    s_kn = s_hp + np.linalg.norm(kn - hp)
    rows = [0.0, s_hp, s_hp + 45, (s_hp + s_kn) / 2 + 20, s_kn - 33, s_kn, s_kn + 14]
    V, cn, tris = ladder(mask, ax, rows, [s_hp, s_kn])
    reports.append(emit(f"Thigh {side}", f"thigh_{side.lower()}", LAYERS[[l[0] for l in LAYERS].index(f"Thigh {side}")][3],
                        V, cn, tris, lambda p, c=chain: c.weights(p), ["Hips", f"Thigh {side}", f"Shin {side}"], 6, rgba))
    rgba = load(f"lower_leg_{side.lower()}")
    mask = rgba[..., 3] > ALPHA_T
    ax = [kn - th_dir * 60, kn, an, to + ft_dir * 20]
    s_kn = 60.0
    s_an = s_kn + np.linalg.norm(an - kn)
    s_to = s_an + np.linalg.norm(to - an)
    rows = [s_kn - 55, s_kn - 33, s_kn, s_kn + 33, s_kn + 130, s_kn + 250,
            s_an - 21, s_an, s_an + 21, s_to + 32]
    V, cn, tris = ladder(mask, ax, rows, [s_kn, s_an])
    reports.append(emit(f"Lower Leg {side}", f"lower_leg_{side.lower()}", LAYERS[[l[0] for l in LAYERS].index(f"Lower Leg {side}")][3],
                        V, cn, tris, lambda p, c=chain: c.weights(p), [f"Thigh {side}", f"Shin {side}", f"Foot {side}"], 6, rgba))

# ---- head ----
rgba = load("head")
mask = rgba[..., 3] > ALPHA_T
interior = [(x, y) for y in (194, 212, 230) for x in (490, 512, 534)] + [(512, 120)]
V, cn, tris = blob(mask, interior, eps=6, maxlen=110)
reports.append(emit("Head", "head", "0:300", V, cn, tris,
                    lambda p: {"Head": 1 - smoothstep((p[1] - 194) / 36), "Neck": smoothstep((p[1] - 194) / 36)},
                    ["Neck", "Head"], 3, rgba))

# ---- torso ----
rgba = load("torso")
mask = rgba[..., 3] > ALPHA_T
interior = rows_inside(mask, [350, 420, 450, 480, 570, 600, 630], 80)


def torso_w(p):
    x, y = p
    chest_spine = smoothstep((y - 450) / 70 + 0.5)
    spine_hips = smoothstep((y - 600) / 70 + 0.5)
    w = {"Chest": 1 - chest_spine, "Spine": chest_spine * (1 - spine_hips), "Hips": chest_spine * spine_hips}
    # tunic side panels follow the thighs a little toward the hem
    in_tabard = 463 <= x <= 562
    if y > 660 and not in_tabard:
        k = 0.5 * smoothstep((y - 640) / 100)
        leg = "Thigh R" if x < 512 else "Thigh L"
        w = {b: v * (1 - k) for b, v in w.items()}
        w[leg] = k
    return w


V, cn, tris = blob(mask, interior, eps=8, maxlen=140)
reports.append(emit("Torso", "torso", "0:301", V, cn, tris, torso_w,
                    ["Chest", "Spine", "Hips", "Thigh R", "Thigh L"], 6, rgba))

# ---- cape ----
rgba = load("cape")
mask = rgba[..., 3] > ALPHA_T
interior = rows_inside(mask, [265, 335], 75)


def cape_w(p):
    x, y = p
    d = abs(x - 512)
    k = 0.85 * smoothstep((d - 110) / 120)
    return {"Chest": 1 - k, ("Cape R" if x < 512 else "Cape L"): k}


V, cn, tris = blob(mask, interior, eps=7, maxlen=130)
reports.append(emit("Cape", "cape", "0:302", V, cn, tris, cape_w, ["Chest", "Cape R", "Cape L"], 0, rgba))

with open(os.path.join(OUT_MESH, "report.json"), "w") as f:
    json.dump(reports, f, indent=1)
for r in reports:
    print(json.dumps(r))
