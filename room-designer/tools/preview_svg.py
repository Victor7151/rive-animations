"""Draw the exported item SVGs as one contact sheet, to check them by eye.

Reads only what export_svg.py writes (M/L/Z paths, one ellipse), so it needs
no SVG library. Rows are items, columns the exported views (rotations, walls or frames).

usage: python tools/preview_svg.py [item ...]   -> art/preview.png
"""
import json
import os
import re
import sys

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SS = 2      # supersample


def draw_svg(path, cell):
    src = open(path).read()
    vx, vy, vw, vh = map(float, re.search(r'viewBox="([^"]+)"', src).group(1).split())
    img = Image.new("RGBA", (int(vw * SS), int(vh * SS)), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    def pt(x, y):
        return ((x - vx) * SS, (y - vy) * SS)

    m = re.search(r'<ellipse[^>]*cx="([-\d.]+)" cy="([-\d.]+)" rx="([-\d.]+)" ry="([-\d.]+)"', src)
    if m:
        cx, cy, rx, ry = map(float, m.groups())
        sh = Image.new("RGBA", img.size, (0, 0, 0, 0))
        ImageDraw.Draw(sh).ellipse([*pt(cx - rx, cy - ry), *pt(cx + rx, cy + ry)], fill=(59, 42, 26, 46))
        img = Image.alpha_composite(img, sh)
        d = ImageDraw.Draw(img)
    for fill, dd in re.findall(r'<path[^>]*fill="(#[0-9A-Fa-f]{6})"[^>]*d="([^"]+)"', src):
        for ring in re.findall(r"M([^Z]+)Z", dd):
            nums = list(map(float, re.findall(r"-?[\d.]+", ring)))
            d.polygon([pt(nums[i], nums[i + 1]) for i in range(0, len(nums), 2)], fill=fill)
    img = img.resize((int(vw), int(vh)), Image.LANCZOS)
    out = Image.new("RGBA", cell, (246, 239, 228, 255))
    out.alpha_composite(img, ((cell[0] - img.width) // 2, (cell[1] - img.height) // 2))
    return out


def main():
    manifest = json.load(open(os.path.join(ROOT, "art", "manifest.json")))
    names = sys.argv[1:] or list(manifest)
    cell = (max(manifest[n]["canvas"][0] for n in names) + 20,
            max(manifest[n]["canvas"][1] for n in names) + 20)
    cols = max(manifest[n].get("frames", 4) for n in names)
    sheet = Image.new("RGBA", (cell[0] * cols, cell[1] * len(names)), (246, 239, 228, 255))
    for row, n in enumerate(names):
        for r in range(manifest[n].get("frames", 4)):
            sheet.alpha_composite(draw_svg(os.path.join(ROOT, "art", "svg", f"{n}_r{r}.svg"), cell),
                                  (r * cell[0], row * cell[1]))
    sheet.convert("RGB").save(os.path.join(ROOT, "art", "preview.png"))
    print("wrote art/preview.png", sheet.size)


main()
