"""Cut the Sandstorm Colossus (Level 2 boss) into rigid parts.

Parts, back to front: far leg (left in the picture), near leg (right),
hull (with the amber core, the weak point), cannon arm (pivots at its
shoulder), missile pod (pivots on its mount). Half-size source pixels.
The legs are painted in a little above their cut so a swing at the hip
does not open a gap under the hull.

usage: python tools/colossus.py
"""
import json
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(__file__))
import hero_side as H  # noqa: E402
import enemies as E  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

POD = [(690, 20), (905, 20), (905, 112), (690, 112)]
CANNON = [(95, 215), (498, 215), (498, 350), (95, 350)]
HULL = [(420, 85), (1005, 85), (1005, 372), (905, 382), (858, 372), (722, 398), (650, 385),
        (482, 378), (420, 348)]
LEG_SPLIT_X = 712
PIVOTS = {"pod": (800, 108), "cannon": (522, 285), "leg_far": (580, 388), "leg_near": (805, 380)}
CORE = (528, 262)
MUZZLE = (112, 280)


def main():
    rgb, alpha = H.matte(os.path.join(ROOT, "source", "bosses", "sandstorm_colossus.jpg"), 0.5)
    Hh, W = alpha.shape
    yy, xx = np.mgrid[0:Hh, 0:W]
    art = alpha > 0.02
    pod = H.poly_mask(POD, (Hh, W)) & art
    cannon = H.poly_mask(CANNON, (Hh, W)) & art & ~pod
    hull = H.poly_mask(HULL, (Hh, W)) & art & ~pod & ~cannon
    legs = art & ~pod & ~cannon & ~hull & (yy >= 355)
    hull = art & ~pod & ~cannon & ~legs     # stray puffs above the hips go with the hull
    far = legs & (xx < LEG_SPLIT_X)
    near = legs & (xx >= LEG_SPLIT_X)
    opaque = alpha > 0.98

    def fill_leg(m, pivot):
        # extend the leg 40 px up under the hull around its hip
        region = H.capsule((Hh, W), (pivot[0] - 60, pivot[1] - 10), (pivot[0] + 60, pivot[1] - 10), 40)
        hidden = region & (hull & opaque) & ~(m & opaque)
        est = H.inpaint(rgb, m & opaque, hidden)
        return np.where(hidden[..., None], est, rgb), np.where(hidden, 1.0, alpha * m)

    far_rgb, far_a = fill_leg(far, PIVOTS["leg_far"])
    near_rgb, near_a = fill_leg(near, PIVOTS["leg_near"])
    out = {
        "colossus_hull": E.crop_save(rgb, alpha * hull, "colossus_hull"),
        "colossus_cannon": E.crop_save(rgb, alpha * cannon, "colossus_cannon"),
        "colossus_pod": E.crop_save(rgb, alpha * pod, "colossus_pod"),
        "colossus_leg_far": E.crop_save(far_rgb, far_a, "colossus_leg_far"),
        "colossus_leg_near": E.crop_save(near_rgb, near_a, "colossus_leg_near"),
        "pivots": PIVOTS,
        "core": CORE,
        "muzzle": MUZZLE,
        "ground_y": int(np.nonzero((alpha > 0.5).any(1))[0].max()),
    }
    print(json.dumps(out, indent=1))


if __name__ == "__main__":
    main()
