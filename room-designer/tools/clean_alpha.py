"""Zero out near-invisible alpha in rendered layers.

The shadow catchers leave a 1-3% haze over the whole canvas. On its own it
is invisible, but it ends at the image edge, so a faint rectangle shows
around wall items. Run after every render:

    python tools/clean_alpha.py            # every item and the shell
    python tools/clean_alpha.py sofa rug   # just these folders
"""
import glob
import os
import sys

from PIL import Image

ROOT = os.path.join(os.path.dirname(__file__), "..", "art", "render")
CUTOFF = 6  # alpha 0..255; below this a pixel becomes fully transparent
QUALITY = 86  # matches the Blender WebP output


def clean(path):
    im = Image.open(path).convert("RGBA")
    a = im.getchannel("A")
    cut = a.point(lambda v: 0 if v < CUTOFF else v)
    if cut.tobytes() == a.tobytes():
        return False
    im.putalpha(cut)
    tmp = path + ".tmp"
    im.save(tmp, "WEBP", quality=QUALITY, alpha_quality=100, method=4)
    os.replace(tmp, path)  # never leave a half-written image for the build
    return True


def main():
    names = sys.argv[1:] or sorted(os.listdir(ROOT))
    changed = 0
    for name in names:
        for path in sorted(glob.glob(os.path.join(ROOT, name, "*.webp"))):
            changed += clean(path)
    print(f"cleaned {changed} images in {len(names)} folders")


if __name__ == "__main__":
    main()
