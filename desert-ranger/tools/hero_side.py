"""Cut, paint in and mesh the side-view hero for the run-and-gun game.

Works at half the source resolution (source/hero/hero_side_aim.jpg is
1792x2400, so hero space is 896x1200). Writes:
  images/hero_*.png            textures
  work/hero_full/*.png         full-canvas layers (for checking)
  work/meshes/hero_*.xml/json  <Mesh> elements (patched in by patch_meshes)
and prints the bone table to write into the markup by hand.

usage: python tools/hero_side.py
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, os.path.dirname(__file__))
import meshlib as M  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "source", "hero", "hero_side_aim.jpg")
PRONE_SRC = os.path.join(ROOT, "source", "hero", "hero_prone.jpg")
FULL = os.path.join(ROOT, "work", "hero_full")
os.makedirs(FULL, exist_ok=True)
M.FULL = FULL

# ---- rig (hero space = half-size source pixels) ---------------------------
J = {
    "root": (437, 575), "hip": (437, 590),
    "shoulder": (445, 345), "muzzle": (860, 253),
    "hipFar": (395, 590), "kneeFar": (322, 810), "ankleFar": (222, 1045), "toeFar": (195, 1165),
    "hipNear": (480, 590), "kneeNear": (595, 790), "ankleNear": (605, 1045), "toeNear": (700, 1140),
}
BONES = [
    ("Hero Root", "0:1000", None, "root", "hip"),
    ("Hero Torso", "0:1001", "Hero Root", "hip", "shoulder"),
    ("Hero Aim", "0:1002", "Hero Torso", "shoulder", "muzzle"),
    ("Pelvis Far", "0:1003", "Hero Root", "hip", "hipFar"),
    ("Thigh Far", "0:1004", "Pelvis Far", "hipFar", "kneeFar"),
    ("Shin Far", "0:1005", "Thigh Far", "kneeFar", "ankleFar"),
    ("Foot Far", "0:1006", "Shin Far", "ankleFar", "toeFar"),
    ("Pelvis Near", "0:1007", "Hero Root", "hip", "hipNear"),
    ("Thigh Near", "0:1008", "Pelvis Near", "hipNear", "kneeNear"),
    ("Shin Near", "0:1009", "Thigh Near", "kneeNear", "ankleNear"),
    ("Foot Near", "0:1010", "Shin Near", "ankleNear", "toeNear"),
]
BONE = {b[0]: b for b in BONES}


def bone_world(name):
    _, _, _, a, b = BONE[name]
    (x0, y0), (x1, y1) = J[a], J[b]
    return math.atan2(y1 - y0, x1 - x0), (x0, y0), math.hypot(x1 - x0, y1 - y0)


M.J, M.BONE, M.bone_world = J, BONE, bone_world

# layers back to front: name, file, image id, mesh id, asset id
LAYERS = [
    ("Hero Leg Far", "hero_leg_far", "0:1103", "0:1203", "0:1303"),
    ("Hero Leg Near", "hero_leg_near", "0:1102", "0:1202", "0:1302"),
    ("Hero Body", "hero_body", "0:1101", "0:1201", "0:1301"),
    ("Hero Aim", "hero_aim", "0:1100", "0:1200", "0:1300"),
]

AIM_POLY = [(392, 205), (875, 205), (875, 300), (760, 300), (735, 330), (690, 372), (640, 418),
            (600, 434), (520, 434), (505, 402), (480, 397), (430, 422), (400, 434), (370, 434),
            (370, 350), (392, 315)]
BODY_TOP_Y = 545
LEFT_FLAP = [(260, 545), (432, 545), (287, 618), (260, 618)]
TABARD = [(427, 545), (498, 545), (498, 722), (465, 752), (428, 722)]
RIGHT_FLAP = [(497, 545), (545, 545), (552, 648), (530, 652), (500, 580)]
LEG_SPLIT_X = 462
TORSO_FILL = [(372, 250), (545, 250), (548, 545), (372, 545)]

# ---- matte ----------------------------------------------------------------


def matte(path, scale):
    im = Image.open(path).convert("RGB")
    im = im.resize((round(im.width * scale), round(im.height * scale)), Image.LANCZOS)
    a = np.asarray(im).astype(np.int32)
    H, W, _ = a.shape
    border = np.concatenate([a[0], a[-1], a[:, 0], a[:, -1]])
    bg = np.median(border, axis=0)
    d = np.sqrt(((a - bg) ** 2).sum(-1))
    sat = a.max(-1) - a.min(-1)
    cand = (d < 30) & (sat < 18)
    bgm = np.zeros((H, W), bool)
    bgm[0], bgm[-1], bgm[:, 0], bgm[:, -1] = cand[0], cand[-1], cand[:, 0], cand[:, -1]
    while True:
        g = bgm.copy()
        g[1:] |= bgm[:-1]
        g[:-1] |= bgm[1:]
        g[:, 1:] |= bgm[:, :-1]
        g[:, :-1] |= bgm[:, 1:]
        g &= cand
        if (g == bgm).all():
            break
        bgm = g
    # enclosed background: gaps the border flood can't reach (between the
    # rifle and an arm, between braids). Keep only cand regions wide enough
    # to survive an erosion, so thin grey details in the art are kept.
    cm = Image.fromarray((cand * 255).astype(np.uint8))
    core = np.asarray(cm.filter(ImageFilter.MinFilter(9))) > 0
    grown = np.asarray(Image.fromarray((core * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(11))) > 0
    bgm |= cand & grown
    fg = ~bgm
    # soft 1px edge, colour decontaminated against the grey
    m = Image.fromarray((fg * 255).astype(np.uint8))
    inner = np.asarray(m.filter(ImageFilter.MinFilter(3))) > 0
    alpha = fg.astype(np.float32)
    edge = fg & ~inner
    alpha[edge] = np.clip((d[edge] - 6) / 40.0, 0.3, 1.0)
    rgb = a.astype(np.float32)
    am = alpha[..., None]
    fix = (am > 0) & (am < 1)
    rgb = np.where(fix, np.clip((rgb - bg * (1 - am)) / np.maximum(am, 1e-3), 0, 255), rgb)
    return rgb, alpha


def poly_mask(pts, shape):
    H, W = shape
    m = Image.new("L", (W, H), 0)
    ImageDraw.Draw(m).polygon(pts, fill=255)
    return np.asarray(m) > 0


def capsule(shape, a, b, r, ext_a=0.0):
    H, W = shape
    yy, xx = np.mgrid[0:H, 0:W]
    a, b = np.array(a, float), np.array(b, float)
    u = (b - a) / np.linalg.norm(b - a)
    a = a - u * ext_a
    L = np.linalg.norm(b - a)
    px, py = xx - a[0], yy - a[1]
    t = np.clip(px * u[0] + py * u[1], 0, L)
    qx, qy = a[0] + u[0] * t, a[1] + u[1] * t
    return np.hypot(xx - qx, yy - qy) <= r


# the multi-scale membrane fill from cut_layers
sys.argv_backup = sys.argv
import importlib.util  # noqa: E402

spec = importlib.util.spec_from_file_location("cl_inpaint", os.path.join(os.path.dirname(__file__), "cut_layers.py"))
_src = open(os.path.join(os.path.dirname(__file__), "cut_layers.py"), encoding="utf-8").read()
_ns = {"np": np, "Image": Image}
exec(_src[_src.index("def _jacobi"):_src.index("report = []")].split("\nreport")[0], _ns)
inpaint = _ns["inpaint"]


def main():
    rgb, alpha = matte(SRC, 0.5)
    H, W = alpha.shape
    yy, xx = np.mgrid[0:H, 0:W]
    art = alpha > 0.02
    free = art.copy()
    label = {}

    def take(name, m):
        nonlocal free
        m = m & free
        label[name] = m
        free = free & ~m

    take("Hero Aim", poly_mask(AIM_POLY, (H, W)))
    body = (yy < BODY_TOP_Y) | poly_mask(LEFT_FLAP, (H, W)) | poly_mask(TABARD, (H, W)) | poly_mask(RIGHT_FLAP, (H, W))
    take("Hero Body", body)
    take("Hero Leg Far", xx < LEG_SPLIT_X)
    take("Hero Leg Near", xx >= LEG_SPLIT_X)
    assert not free.any()

    opaque = alpha > 0.98
    fills = {
        "Hero Body": (poly_mask(TORSO_FILL, (H, W)), label["Hero Aim"] & opaque),
        "Hero Leg Far": (capsule((H, W), J["hipFar"], J["kneeFar"], 58, ext_a=50),
                         (label["Hero Body"] | label["Hero Aim"]) & opaque),
        "Hero Leg Near": (capsule((H, W), J["hipNear"], J["kneeNear"], 58, ext_a=50),
                          (label["Hero Body"] | label["Hero Aim"]) & opaque),
    }
    for name, fname, *_ in LAYERS:
        m = label[name]
        a = alpha * m
        out_rgb = rgb.copy()
        if name in fills:
            region, covered = fills[name]
            hidden = region & covered & ~(m & opaque)
            known = m & opaque
            est = inpaint(rgb, known, hidden)
            out_rgb = np.where(hidden[..., None], est, out_rgb)
            a = np.where(hidden, 1.0, a)
        out = np.dstack([np.clip(out_rgb, 0, 255), np.clip(a * 255, 0, 255)]).astype(np.uint8)
        out[out[..., 3] == 0, :3] = 0
        Image.fromarray(out, "RGBA").save(os.path.join(FULL, fname + ".png"))

    # ---- meshes ----
    reports = []
    for side in ("Far", "Near"):
        fname = "hero_leg_" + side.lower()
        rgba = M.load(fname)
        mask = rgba[..., 3] > M.ALPHA_T
        hp, kn, an, to = (np.array(J[k + side], float) for k in ("hip", "knee", "ankle", "toe"))
        th, sh, ft = M.unit(kn - hp), M.unit(an - kn), M.unit(to - an)
        chain = M.Chain([hp - th * 80, hp, kn, an, to + ft * 30],
                        ["Thigh " + side, "Thigh " + side, "Shin " + side, "Foot " + side],
                        [1.0, 70.0, 40.0])
        ax = [hp - th * 115, hp, kn, an, to + ft * 25]
        s_hp = 115.0
        s_kn = s_hp + np.linalg.norm(kn - hp)
        s_an = s_kn + np.linalg.norm(an - kn)
        s_to = s_an + np.linalg.norm(to - an)
        rows = [0.0, s_hp - 55, s_hp, (s_hp + s_kn) / 2, s_kn - 28, s_kn, s_kn + 28, (s_kn + s_an) / 2,
                s_an - 18, s_an, s_an + 18, s_to + 25]
        V, cn, tris = M.ladder(mask, ax, rows, [s_kn, s_an])
        lid = [l for l in LAYERS if l[1] == fname][0]
        reports.append(M.emit(lid[0], fname, lid[3], V, cn, tris, lambda p, c=chain: c.weights(p),
                              ["Thigh " + side, "Shin " + side, "Foot " + side], 6, rgba))

    for name, fname, _, mesh_id, _ in LAYERS[2:]:
        rgba = M.load(fname)
        mask = rgba[..., 3] > M.ALPHA_T
        bone = "Hero Torso" if fname == "hero_body" else "Hero Aim"
        V, cn, tris = M.blob(mask, [], eps=4, maxlen=90)
        reports.append(M.emit(name, fname, mesh_id, V, cn, tris, lambda p, b=bone: {b: 1.0}, [bone], 0, rgba))

    with open(os.path.join(M.OUT_MESH, "hero_report.json"), "w") as f:
        json.dump(reports, f, indent=1)
    for r in reports:
        print(json.dumps({k: r[k] for k in ("layer", "vertices", "triangles", "art_px_outside", "image")}))

    # ---- prone pose: one rigid image ----
    prgb, palpha = matte(PRONE_SRC, 1.0)
    ys, xs = np.nonzero(palpha > 0.1)
    x0, x1, y0, y1 = xs.min(), xs.max() + 1, ys.min(), ys.max() + 1
    crop = np.dstack([prgb, palpha * 255])[y0:y1, x0:x1].astype(np.uint8)
    pim = Image.fromarray(crop, "RGBA")
    # her body length lying down ~ her standing height (1000 hero units, ankle
    # to crown); the source spans boots to muzzle, so scale the width
    target_w = 1180
    sc = target_w / pim.width
    pim = pim.resize((round(pim.width * sc), round(pim.height * sc)), Image.LANCZOS)
    pim.save(os.path.join(M.OUT_IMG, "hero_prone.png"), optimize=True)
    print(json.dumps({"prone": {"w": pim.width, "h": pim.height}}))

    # ---- bone table ----
    for n, i, p, a, b in BONES:
        ang, (sx, sy), L = bone_world(n)
        pa = bone_world(p)[0] if p else 0.0
        loc = (ang - pa + math.pi) % (2 * math.pi) - math.pi
        print(f"BONE {n:<12} {i} parent={p} start=({sx},{sy}) rot={loc:.6f} len={L:.3f} world={math.degrees(ang):.1f}")


if __name__ == "__main__":
    main()
