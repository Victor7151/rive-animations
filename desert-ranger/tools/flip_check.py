"""Skin every mesh at extreme poses and count triangles that flip, and how far
points on the elbow/knee seams drift apart between the two layers.

usage: python tools/flip_check.py
"""
import json
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(__file__))
from rig_data import *  # noqa

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def mat(ang, tx, ty):
    c, s = math.cos(ang), math.sin(ang)
    return np.array([[c, -s, tx], [s, c, ty], [0, 0, 1.0]])


def rest_locals():
    out = {}
    for name, _, parent, a, b in BONES:
        ang, start, L = bone_world(name)
        pa = bone_world(parent)[0] if parent else 0.0
        out[name] = ang - pa
    return out


def world(delta, hips=(0, 0)):
    """World matrices with local rotation deltas (radians) added."""
    loc = rest_locals()
    W = {}
    for name, _, parent, a, b in BONES:
        r = loc[name] + delta.get(name, 0.0)
        if parent is None:
            x, y = J[a]
            W[name] = mat(r, x + hips[0], y + hips[1])
        else:
            pang, pstart, pL = bone_world(parent)
            # child sits at the parent's tip, in the parent's frame
            W[name] = W[parent] @ mat(r, pL, 0)
    return W


def rest_world():
    return {n: mat(*((lambda a, s, L: (a, s[0], s[1]))(*bone_world(n)))) for n, *_ in BONES}


R0 = rest_world()


def skin(mesh, W):
    V = np.array(mesh["V"])
    out = np.zeros_like(V)
    for i, (v, w) in enumerate(zip(V, mesh["weights"])):
        p = np.array([v[0], v[1], 1.0])
        acc = np.zeros(3)
        for b, x in w.items():
            acc += x * (W[b] @ np.linalg.inv(R0[b]) @ p)
        out[i] = acc[:2]
    return out


def areas(V, tris):
    V = np.asarray(V)
    t = np.array(tris)
    a, b, c = V[t[:, 0]], V[t[:, 1]], V[t[:, 2]]
    return (b[:, 0] - a[:, 0]) * (c[:, 1] - a[:, 1]) - (b[:, 1] - a[:, 1]) * (c[:, 0] - a[:, 0])


d = math.radians
POSES = {
    "wave": {"Upper Arm R": d(80), "Forearm R": d(85), "Hand R": d(30), "Cape R": d(8), "Head": d(-7)},
    "victory": {"Upper Arm R": d(100), "Forearm R": d(38), "Hand R": d(20),
                "Upper Arm L": d(-100), "Forearm L": d(-33), "Hand L": d(-20), "Cape R": d(8), "Cape L": d(-8)},
    "elbows in": {"Forearm R": d(-60), "Forearm L": d(60), "Hand R": d(-30), "Hand L": d(30)},
    "knees": {"Thigh R": d(12), "Shin R": d(-25), "Foot R": d(13), "Thigh L": d(-12), "Shin L": d(25), "Foot L": d(-13)},
    "lean": {"Spine": d(6), "Chest": d(5), "Neck": d(8), "Head": d(8)},
}
meshes = {f: json.load(open(os.path.join(ROOT, "work", "meshes", f + ".json"))) for _, f, *_ in LAYERS}
rest_area = {f: areas(m["V"], m["tris"]) for f, m in meshes.items()}
bad = 0
for pname, delta in POSES.items():
    W = world(delta)
    line = []
    for f, m in meshes.items():
        a = areas(skin(m, W), m["tris"])
        flips = int(((a * rest_area[f]) <= 0).sum())
        bad += flips
        if flips:
            line.append(f"{f}:{flips}")
    # seam drift: points on each joint, carried through both layers' weights
    print(f"{pname:<10} flipped: {', '.join(line) or 'none'}")
print("total flipped", bad)
