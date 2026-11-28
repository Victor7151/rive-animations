"""Cut, paint in and mesh the step-2 enemies: the Sand Raider (a walking
rifleman, rigged like the hero) and the Sand Cannon (a base and a rotating
barrel, both rigid).

Works at half the source resolution. Writes images/raider_*.png,
images/cannon_*.png, work/enemies_full/*.png, work/meshes/raider_*.xml and
prints the raider's bone table.

usage: python tools/enemies.py
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(__file__))
import meshlib as M  # noqa: E402
import hero_side as H  # noqa: E402  (matte, poly_mask, capsule, inpaint)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FULL = os.path.join(ROOT, "work", "enemies_full")
os.makedirs(FULL, exist_ok=True)

# ---- Sand Raider (faces left; "F" = front leg striding left) --------------
J = {
    "root": (450, 630), "hip": (450, 645), "shoulder": (430, 255),
    "hipF": (420, 655), "kneeF": (330, 890), "ankleF": (300, 1060), "toeF": (180, 1090),
    "hipB": (480, 655), "kneeB": (565, 875), "ankleB": (655, 1035), "toeB": (760, 1075),
}
BONES = [
    ("Raider Root", "0:2000", None, "root", "hip"),
    ("Raider Torso", "0:2001", "Raider Root", "hip", "shoulder"),
    ("Raider Pelvis F", "0:2002", "Raider Root", "hip", "hipF"),
    ("Raider Thigh F", "0:2003", "Raider Pelvis F", "hipF", "kneeF"),
    ("Raider Shin F", "0:2004", "Raider Thigh F", "kneeF", "ankleF"),
    ("Raider Foot F", "0:2005", "Raider Shin F", "ankleF", "toeF"),
    ("Raider Pelvis B", "0:2006", "Raider Root", "hip", "hipB"),
    ("Raider Thigh B", "0:2007", "Raider Pelvis B", "hipB", "kneeB"),
    ("Raider Shin B", "0:2008", "Raider Thigh B", "kneeB", "ankleB"),
    ("Raider Foot B", "0:2009", "Raider Shin B", "ankleB", "toeB"),
]
BONE = {b[0]: b for b in BONES}


def bone_world(name):
    _, _, _, a, b = BONE[name]
    (x0, y0), (x1, y1) = J[a], J[b]
    return math.atan2(y1 - y0, x1 - x0), (x0, y0), math.hypot(x1 - x0, y1 - y0)


# back to front: name, file, image id, mesh id, asset id
LAYERS = [
    ("Raider Leg B", "raider_leg_b", "0:2102", "0:2202", "0:2302"),
    ("Raider Leg F", "raider_leg_f", "0:2101", "0:2201", "0:2301"),
    ("Raider Body", "raider_body", "0:2100", "0:2200", "0:2300"),
]
BODY_Y = 640
CAPE = [(515, 600), (880, 470), (880, 720), (650, 730), (515, 705)]
SASH = [(462, 600), (530, 600), (530, 725), (470, 725)]
LEG_SPLIT_X = 470

# ---- Sand Cannon (faces left) ---------------------------------------------
CANNON_PIVOT = (790, 292)
CANNON_TOP = [(120, 140), (1095, 140), (1095, 398), (862, 398), (862, 335), (800, 335),
              (742, 418), (640, 418), (556, 362), (470, 362), (120, 335)]


def save_rgba(rgb, a, path):
    out = np.dstack([np.clip(rgb, 0, 255), np.clip(a * 255, 0, 255)]).astype(np.uint8)
    out[out[..., 3] == 0, :3] = 0
    Image.fromarray(out, "RGBA").save(path)


def crop_save(rgb, a, name):
    ys, xs = np.nonzero(a > 0.02)
    x0, x1, y0, y1 = xs.min() - 2, xs.max() + 3, ys.min() - 2, ys.max() + 3
    out = np.dstack([rgb, a * 255])[y0:y1, x0:x1].astype(np.uint8)
    Image.fromarray(out, "RGBA").save(os.path.join(M.OUT_IMG, name + ".png"), optimize=True)
    w, h = x1 - x0, y1 - y0
    return {"x": x0 + w / 2, "y": y0 + h / 2, "w": int(w), "h": int(h)}


def raider():
    rgb, alpha = H.matte(os.path.join(ROOT, "source", "enemies", "sand_raider.jpg"), 0.5)
    Hh, W = alpha.shape
    yy, xx = np.mgrid[0:Hh, 0:W]
    free = alpha > 0.02
    lab = {}

    def take(n, m):
        nonlocal free
        lab[n] = m & free
        free = free & ~m

    take("Raider Body", (yy < BODY_Y) | H.poly_mask(CAPE, (Hh, W)) | H.poly_mask(SASH, (Hh, W)))
    take("Raider Leg F", xx < LEG_SPLIT_X)
    take("Raider Leg B", xx >= LEG_SPLIT_X)
    opaque = alpha > 0.98
    front = lab["Raider Body"] & opaque
    fills = {
        "Raider Leg F": H.capsule((Hh, W), J["hipF"], J["kneeF"], 70, ext_a=25),
        "Raider Leg B": H.capsule((Hh, W), J["hipB"], J["kneeB"], 70, ext_a=25),
    }
    for name, fname, *_ in LAYERS:
        m = lab[name]
        a = alpha * m
        out_rgb = rgb.copy()
        if name in fills:
            hidden = fills[name] & (front | (lab["Raider Leg F"] & opaque if name == "Raider Leg B" else False)) & ~(m & opaque)
            est = H.inpaint(rgb, m & opaque, hidden)
            out_rgb = np.where(hidden[..., None], est, out_rgb)
            a = np.where(hidden, 1.0, a)
        save_rgba(out_rgb, a, os.path.join(FULL, fname + ".png"))

    M.FULL, M.J, M.BONE, M.bone_world = FULL, J, BONE, bone_world
    reports = []
    for side in ("F", "B"):
        fname = "raider_leg_" + side.lower()
        rgba = M.load(fname)
        mask = rgba[..., 3] > M.ALPHA_T
        hp, kn, an, to = (np.array(J[k + side], float) for k in ("hip", "knee", "ankle", "toe"))
        th, sh, ft = M.unit(kn - hp), M.unit(an - kn), M.unit(to - an)
        chain = M.Chain([hp - th * 120, hp, kn, an, to + ft * 30],
                        ["Raider Thigh " + side, "Raider Thigh " + side, "Raider Shin " + side, "Raider Foot " + side],
                        [1.0, 70.0, 40.0])
        ax = [hp - th * 115, hp, kn, an, to + ft * 55]
        s_hp = 115.0
        s_kn = s_hp + np.linalg.norm(kn - hp)
        s_an = s_kn + np.linalg.norm(an - kn)
        s_to = s_an + np.linalg.norm(to - an)
        rows = [0.0, s_hp - 55, s_hp, (s_hp + s_kn) / 2, s_kn - 28, s_kn, s_kn + 28, (s_kn + s_an) / 2,
                s_an - 18, s_an, s_an + 18, s_to + 55]
        V, cn, tris = M.ladder(mask, ax, rows, [s_kn, s_an])
        lid = [l for l in LAYERS if l[1] == fname][0]
        reports.append(M.emit(lid[0], fname, lid[3], V, cn, tris, lambda p, c=chain: c.weights(p),
                              ["Raider Thigh " + side, "Raider Shin " + side, "Raider Foot " + side], 6, rgba))
    rgba = M.load("raider_body")
    mask = rgba[..., 3] > M.ALPHA_T
    V, cn, tris = M.blob(mask, [], eps=4, maxlen=90)
    reports.append(M.emit("Raider Body", "raider_body", "0:2200", V, cn, tris, lambda p: {"Raider Torso": 1.0},
                          ["Raider Torso"], 0, rgba))
    with open(os.path.join(M.OUT_MESH, "raider_report.json"), "w") as f:
        json.dump(reports, f, indent=1)
    for r in reports:
        print(json.dumps({k: r[k] for k in ("layer", "vertices", "art_px_outside", "image")}))
    for n, i, p, a, b in BONES:
        ang, (sx, sy), L = bone_world(n)
        pa = bone_world(p)[0] if p else 0.0
        loc = (ang - pa + math.pi) % (2 * math.pi) - math.pi
        print(f"BONE {n:<16} {i} start=({sx},{sy}) rot={loc:.6f} len={L:.3f}")


def cannon():
    rgb, alpha = H.matte(os.path.join(ROOT, "source", "enemies", "sand_cannon.jpg"), 0.5)
    Hh, W = alpha.shape
    top = H.poly_mask(CANNON_TOP, (Hh, W)) & (alpha > 0.02)
    base = (alpha > 0.02) & ~top
    opaque = alpha > 0.98
    # paint the base in under the rotating part around the pivot, so a turn
    # shows machinery rather than a hole
    hidden = H.capsule((Hh, W), (CANNON_PIVOT[0] - 60, CANNON_PIVOT[1] + 40), (CANNON_PIVOT[0] + 40, CANNON_PIVOT[1] + 40), 70) & top & opaque
    est = H.inpaint(rgb, base & opaque, hidden)
    base_rgb = np.where(hidden[..., None], est, rgb)
    base_a = np.where(hidden, 1.0, alpha * base)
    top_info = crop_save(rgb, alpha * top, "cannon_barrel")
    base_info = crop_save(base_rgb, base_a, "cannon_base")
    print(json.dumps({"cannon_barrel": top_info, "cannon_base": base_info, "pivot": CANNON_PIVOT,
                      "muzzle": (128, 262), "ground_y": int(np.nonzero((alpha > 0.5).any(1))[0].max())}))


if __name__ == "__main__":
    raider()
    cannon()
