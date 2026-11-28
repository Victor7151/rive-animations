"""Cut the Scorpion Queen (boss, step 4) into rigid parts.

Parts: body (head, carapace, the gem), near pincer (pivots at its shoulder),
tail (pivots at its base), front legs and rear legs (pivot under the body).
The pale "ghost" far pincer and far legs are removed inside the zones they
occupy. The body is painted in under the pincer and the tail base, so the
parts can swing without showing a hole. Half-size source pixels.

usage: python tools/queen.py
"""
import json
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(__file__))
import hero_side as H  # noqa: E402
import enemies as E  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# the far pincer is all ghost: everything in this zone goes
FAR_PINCER = [(40, 330), (445, 330), (445, 472), (418, 530), (40, 530)]
GHOST_ZONES = [
    [(440, 548), (580, 548), (580, 735), (440, 735)],          # far front legs
    [(690, 555), (812, 555), (812, 735), (690, 735)],          # far middle legs
    [(918, 545), (1075, 545), (1075, 735), (918, 735)],        # far rear legs
]
TAIL = [(600, 30), (1185, 30), (1185, 485), (1062, 485), (1040, 362), (1000, 322),
        (962, 252), (900, 192), (762, 172), (705, 252), (600, 252)]
PINCER = [(95, 528), (505, 528), (528, 560), (528, 640), (478, 705), (400, 728), (95, 728)]
BODY = [(415, 262), (1062, 262), (1122, 470), (1002, 525), (880, 565), (470, 565), (415, 525)]
# the pincer draws in front of the body: fill the neck it covers. (The tail
# draws behind the body, so nothing is filled for it.)
BODY_FILL = [
    [(430, 500), (522, 500), (522, 592), (430, 582)],
]
PIVOTS = {"pincer": (472, 572), "tail": (1088, 440), "legs_front": (640, 540), "legs_rear": (905, 522)}
GEM = (655, 318)


def main():
    rgb, alpha = H.matte(os.path.join(ROOT, "source", "bosses", "scorpion_queen.jpg"), 0.5)
    Hh, W = alpha.shape
    yy, xx = np.mgrid[0:Hh, 0:W]
    a = rgb.astype(np.int32)
    sat = a.max(-1) - a.min(-1)
    lum = a.mean(-1)
    zone = np.zeros((Hh, W), bool)
    for z in GHOST_ZONES:
        zone |= H.poly_mask(z, (Hh, W))
    ghost = (zone & (sat < 34) & (lum > 50) & (alpha > 0.02)) | H.poly_mask(FAR_PINCER, (Hh, W))
    alpha = np.where(ghost, 0.0, alpha)
    art = alpha > 0.02

    tail = H.poly_mask(TAIL, (Hh, W)) & art
    pincer = H.poly_mask(PINCER, (Hh, W)) & art & ~tail
    body = H.poly_mask(BODY, (Hh, W)) & art & ~tail & ~pincer
    legs = art & ~tail & ~pincer & ~body
    front = legs & (xx < 760)
    rear = legs & (xx >= 760)

    opaque = alpha > 0.98
    fill = np.zeros((Hh, W), bool)
    for f in BODY_FILL:
        fill |= H.poly_mask(f, (Hh, W))
    hidden = fill & (pincer & opaque) & ~(body & opaque)
    est = H.inpaint(rgb, body & opaque, hidden)
    body_rgb = np.where(hidden[..., None], est, rgb)
    body_a = np.where(hidden, 1.0, alpha * body)

    out = {
        "queen_body": E.crop_save(body_rgb, body_a, "queen_body"),
        "queen_pincer": E.crop_save(rgb, alpha * pincer, "queen_pincer"),
        "queen_tail": E.crop_save(rgb, alpha * tail, "queen_tail"),
        "queen_legs_front": E.crop_save(rgb, alpha * front, "queen_legs_front"),
        "queen_legs_rear": E.crop_save(rgb, alpha * rear, "queen_legs_rear"),
        "pivots": PIVOTS,
        "gem": GEM,
        "stinger": (640, 215),
        "ground_y": int(np.nonzero((alpha > 0.5).any(1))[0].max()),
        "ghost_px_removed": int(ghost.sum()),
    }
    print(json.dumps(out, indent=1))


if __name__ == "__main__":
    main()
