"""Cut the step-3 enemies into rigid parts (no meshes: they only rotate).

Dune Crawler: shell/head body + three leg groups (front, middle, rear) that
pivot where they leave the underside. The faint grey "ghost" legs the
generator drew for the far side are removed.
Scavenger Drone: body + far wing (behind) + near wing (in front), each wing
pivoting at its shoulder; the torso under the near wing is painted in.

Half-size source pixels. Writes images/crawler_*.png, images/drone_*.png and
prints each part's crop centre (artboard position) for the markup.

usage: python tools/creatures.py
"""
import json
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(__file__))
import hero_side as H  # noqa: E402
import enemies as E  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

CRAWLER_BODY = [(95, 130), (1075, 130), (1075, 470), (990, 505), (905, 480), (870, 560), (560, 565),
                (520, 525), (460, 525), (330, 475), (260, 530), (95, 530)]
CRAWLER_PIVOTS = {"front": (400, 480), "middle": (680, 505), "rear": (930, 492)}

DRONE_NEAR_WING = [(735, 95), (1245, 25), (1245, 485), (1000, 485), (872, 462), (802, 425), (768, 330), (742, 300)]
DRONE_FAR_WING = [(45, 105), (520, 105), (520, 335), (470, 372), (420, 425), (300, 405), (45, 340)]
DRONE_TORSO_FILL = [(700, 300), (760, 270), (812, 285), (812, 470), (700, 470)]
DRONE_PIVOTS = {"far": (505, 322), "near": (792, 305)}


def creature_crawler():
    rgb, alpha = H.matte(os.path.join(ROOT, "source", "enemies", "dune_crawler.jpg"), 0.5)
    Hh, W = alpha.shape
    yy, xx = np.mgrid[0:Hh, 0:W]
    a = rgb.astype(np.int32)
    sat = a.max(-1) - a.min(-1)
    lum = a.mean(-1)
    body = H.poly_mask(CRAWLER_BODY, (Hh, W)) & (alpha > 0.02)
    legs = (alpha > 0.02) & ~body
    # ghost legs: greyish, mid-light, low saturation strokes on the far side
    ghost = legs & (sat < 32) & (lum > 50)
    legs &= ~ghost
    alpha = np.where(ghost, 0.0, alpha)
    out = {}
    out["crawler_body"] = E.crop_save(rgb, alpha * body, "crawler_body")
    groups = {"front": xx < 520, "middle": (xx >= 520) & (xx < 880), "rear": xx >= 880}
    for g, m in groups.items():
        out["crawler_legs_" + g] = E.crop_save(rgb, alpha * (legs & m), "crawler_legs_" + g)
    ys = np.nonzero((alpha > 0.5).any(1))[0]
    out["ground_y"] = int(ys.max())
    out["pivots"] = CRAWLER_PIVOTS
    return out


def creature_drone():
    rgb, alpha = H.matte(os.path.join(ROOT, "source", "enemies", "scavenger_drone.jpg"), 0.5)
    Hh, W = alpha.shape
    art = alpha > 0.02
    near = H.poly_mask(DRONE_NEAR_WING, (Hh, W)) & art
    far = H.poly_mask(DRONE_FAR_WING, (Hh, W)) & art & ~near
    body = art & ~near & ~far
    opaque = alpha > 0.98
    hidden = H.poly_mask(DRONE_TORSO_FILL, (Hh, W)) & near & opaque
    est = H.inpaint(rgb, body & opaque, hidden)
    body_rgb = np.where(hidden[..., None], est, rgb)
    body_a = np.where(hidden, 1.0, alpha * body)
    out = {
        "drone_body": E.crop_save(body_rgb, body_a, "drone_body"),
        "drone_wing_near": E.crop_save(rgb, alpha * near, "drone_wing_near"),
        "drone_wing_far": E.crop_save(rgb, alpha * far, "drone_wing_far"),
        "pivots": DRONE_PIVOTS,
        "muzzle": (362, 560),
    }
    return out


if __name__ == "__main__":
    print(json.dumps({"crawler": creature_crawler(), "drone": creature_drone()}, indent=1))
