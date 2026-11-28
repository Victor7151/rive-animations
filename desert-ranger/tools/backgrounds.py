"""Prepare the parallax background layers.

Scales each layer to 1080 px tall. For the dunes and foreground layers it
removes the painted sky: in each column the sky runs from the top down to the
first strong edge, and everything above that edge becomes transparent.

usage: python tools/backgrounds.py
"""
import os

import numpy as np
from PIL import Image, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "source", "backgrounds")
OUT = os.path.join(ROOT, "images")
H_OUT = 1080


def scaled(name):
    im = Image.open(os.path.join(SRC, name)).convert("RGB")
    return im.resize((round(im.width * H_OUT / im.height), H_OUT), Image.LANCZOS)


def cut_sky(im, threshold=10, quant=12):
    """Remove the painted sky. The sky grows from the top edge through pixels
    whose colour changes gently from their neighbour AND whose colour already
    appears in the top 12% of the image (the sky palette). Runs at half
    height; the mask is cleaned (median), scaled back and feathered.

    Works for a layer whose subject contrasts with the sky (the rocky
    foreground). Hazy distant dunes share the sky's colours and get eaten,
    so the dunes layer is not cut this way."""
    small = im.resize((im.width * 540 // im.height, 540), Image.BILINEAR)
    a = np.asarray(small.filter(ImageFilter.GaussianBlur(1.0))).astype(np.float32)
    H, W, _ = a.shape
    q = (a // quant).astype(np.int64)
    key = q[..., 0] * 10000 + q[..., 1] * 100 + q[..., 2]
    top = np.unique(key[: int(H * 0.12)])
    near = np.zeros((H, W), bool)
    for dr in (-1, 0, 1):
        for dg in (-1, 0, 1):
            for db in (-1, 0, 1):
                near |= np.isin(key + dr * 10000 + dg * 100 + db, top)
    dx = np.abs(a[:, 1:] - a[:, :-1]).sum(-1) < threshold
    dy = np.abs(a[1:] - a[:-1]).sum(-1) < threshold
    sky = np.zeros((H, W), bool)
    sky[0] = near[0]
    for _ in range(4000):
        g = sky.copy()
        g[1:] |= sky[:-1] & dy
        g[:-1] |= sky[1:] & dy
        g[:, 1:] |= sky[:, :-1] & dx
        g[:, :-1] |= sky[:, 1:] & dx
        g &= near
        if (g == sky).all():
            break
        sky = g
    land_m = np.asarray(Image.fromarray(((~sky) * 255).astype(np.uint8)).filter(ImageFilter.MedianFilter(7))) > 127
    # keep only land connected to the bottom edge: drops floating cloud and
    # haze fragments the sky growth left behind
    keep = np.zeros_like(land_m)
    keep[-1] = land_m[-1]
    for _ in range(4000):
        g = keep.copy()
        g[1:] |= keep[:-1]
        g[:-1] |= keep[1:]
        g[:, 1:] |= keep[:, :-1]
        g[:, :-1] |= keep[:, 1:]
        g &= land_m
        if (g == keep).all():
            break
        keep = g
    land = Image.fromarray((keep * 255).astype(np.uint8))
    land = land.resize(im.size, Image.BILINEAR).filter(ImageFilter.GaussianBlur(1.2))
    rgba = np.dstack([np.asarray(im), np.asarray(land)])
    return Image.fromarray(rgba, "RGBA")


def main():
    sky = scaled("layer1_sky.jpg")
    sky.save(os.path.join(OUT, "bg_sky.webp"), quality=86)
    fore = cut_sky(scaled("layer3_foreground.jpg"))
    fore.save(os.path.join(OUT, "bg_foreground.webp"), quality=86)
    for n in ("bg_sky.webp", "bg_foreground.webp"):
        im = Image.open(os.path.join(OUT, n))
        print(n, im.size, im.mode, os.path.getsize(os.path.join(OUT, n)) // 1024, "KB")


if __name__ == "__main__":
    main()
