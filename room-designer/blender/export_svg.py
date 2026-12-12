"""Model the catalog and export every item as flat isometric vector art.

No rendering: each visible face is projected through the orthographic
camera and written as an SVG path.

usage (from the project folder):
    "<blender>" --background --factory-startup --python blender/export_svg.py -- [item ...]

writes
    art/svg/<item>_r<k>.svg   one per rotation k = 0..3 (0, 90, 180, 270 deg),
                              all on the same canvas with the same pivot
    art/svg/<item>.svg        the four rotations as groups r0..r3 of one
                              canvas: the file `rive svg` converts
    art/manifest.json         footprint, height, parts, canvas and pivot
    blender/catalog.blend     the modelled scene, with the camera

How a face becomes a path
  1. Every part object is evaluated with its bevel and turned to the rotation.
  2. Faces whose normal points away from the camera are dropped.
  3. Each face's tone comes from its normal: the largest of n.up (top, light),
     n.-Y (left, mid) and n.+X (right, dark). Bevel faces fall to the nearest.
  4. Faces are taken front to back (a painter's sort, reversed), and each is
     clipped by the union of everything already in front of it, so what is
     kept is exactly what shows. This is the painter's algorithm without its
     failure cases: no face can wrongly cover another.
  5. Visible pieces of the same part and tone are unioned into one path.
     Since nothing kept overlaps, the paths can draw in any order.
  6. A soft ellipse under the footprint is the contact shadow.

Each path's id is `<part>_<tone>` (`rive svg` keeps ids as shape names, which
is what the Rive file binds colors by) and it also carries data-part and
data-tone.
"""
import colorsys
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "vendor"))

import bpy                                             # noqa: E402
from mathutils import Euler, Matrix, Vector            # noqa: E402
from shapely.geometry import Polygon, box                   # noqa: E402
from shapely.ops import unary_union                    # noqa: E402

import items                                           # noqa: E402

SCALE = 100.0           # screen pixels per Blender unit
PAD = 14.0              # canvas margin, px
CAM_ROT = Euler((math.radians(60), 0, math.radians(45)), "XYZ").to_matrix()
RIGHT = CAM_ROT @ Vector((1, 0, 0))         # screen +x, in the world
UP = CAM_ROT @ Vector((0, 1, 0))            # screen up, in the world
TOWARD = CAM_ROT @ Vector((0, 0, 1))        # from the scene toward the camera
TONE_AXES = (("light", Vector((0, 0, 1))),
             ("mid", Vector((0, -1, 0))),
             ("dark", Vector((1, 0, 0))))

# Default colors, part by part. The SVGs are drawn in these so they read
# right on their own; in Rive every part is recolorable.
DEFAULTS = {
    "sofa": {"body": "#2F8F8A", "accent": "#F4EEE4", "detail": "#8A5A3C"},
    "floor_lamp": {"detail": "#3B3D43", "accent": "#E2B13C", "glow": "#FFE6A3"},
    "tv_unit": {"body": "#C99A6B", "detail": "#8A5A3C", "accent": "#3B3D43", "glow": "#2E3F66"},
    "armchair": {"body": "#E2B13C", "accent": "#F4EEE4", "detail": "#8A5A3C"},
    "bed": {"body": "#C99A6B", "accent": "#9DB592", "detail": "#F7F1E6"},
    "coffee_table": {"body": "#C99A6B", "accent": "#C86B4E", "detail": "#8A5A3C"},
    "fridge": {"body": "#E4DED2", "accent": "#F7F1E6", "detail": "#3B3D43"},
    "bookshelf": {"body": "#C99A6B", "accent": "#C86B4E", "detail": "#2E3F66"},
    "wardrobe": {"body": "#E3C9A0", "accent": "#F7F1E6", "detail": "#8A5A3C"},
    "potted_plant": {"body": "#C86B4E", "accent": "#3F6B4B", "detail": "#5A4030"},
    "rug": {"body": "#C86B4E", "accent": "#F7F1E6", "detail": "#E2B13C"},
    "ac_unit": {"body": "#F7F1E6", "accent": "#DCD3C4", "detail": "#3B3D43"},
    "window": {"body": "#FFFFFF", "accent": "#9DB592", "detail": "#C99A6B", "glow": "#BFE0F2"},
    "picture": {"body": "#3B3D43", "accent": "#E3C9A0", "detail": "#C86B4E"},
    "wall_lamp": {"detail": "#3B3D43", "accent": "#E2B13C", "glow": "#FFE6A3"},
    "ceiling_fan": {"body": "#F7F1E6", "accent": "#C99A6B", "detail": "#3B3D43", "glow": "#FFE6A3"},
}
SHADOW = ("#3B2A1A", 0.18)


def tone_color(hex_color, tone):
    """The three tones of a base color: the same rule as game/tones.luau."""
    r, g, b = (int(hex_color[i:i + 2], 16) / 255 for i in (1, 3, 5))
    h, l, s = colorsys.rgb_to_hls(r, g, b)
    if tone == "light":
        l = min(1.0, l + 0.12)
    elif tone == "dark":
        l = max(0.0, l - 0.13)
    r, g, b = colorsys.hls_to_rgb(h, l, s)
    return "#%02X%02X%02X" % tuple(round(c * 255) for c in (r, g, b))


def project(p):
    return (p.dot(RIGHT) * SCALE, -p.dot(UP) * SCALE)


def tone_of(n):
    return max(TONE_AXES, key=lambda t: n.dot(t[1]))[0]


SPLIT = 0.15    # faces larger than this (tiles) are cut into pieces before sorting


def split_face(pts, n):
    """Cut a planar face into pieces no larger than SPLIT on its own plane.

    The painter's sort orders faces by their centres. Between two large
    overlapping faces (a blanket over a mattress) the centres can lie in the
    wrong order even though one face is in front everywhere they overlap. The
    error is bounded by the size of a face, so small pieces sort right.
    """
    ax = max(range(3), key=lambda i: abs(n[i]))
    u, v = [i for i in range(3) if i != ax]
    flat = [(p[u], p[v]) for p in pts]
    xs, ys = [f[0] for f in flat], [f[1] for f in flat]
    if max(xs) - min(xs) <= SPLIT * 1.5 and max(ys) - min(ys) <= SPLIT * 1.5:
        return [pts]
    poly = Polygon(flat).buffer(0)
    if poly.is_empty:
        return []
    # the plane: n . p = k, solved for the dropped axis
    k = n.dot(pts[0])

    def lift(a, b):
        q = [0.0, 0.0, 0.0]
        q[u], q[v] = a, b
        q[ax] = (k - n[u] * a - n[v] * b) / n[ax]
        return Vector(q)

    out = []
    x0, y0 = math.floor(min(xs) / SPLIT), math.floor(min(ys) / SPLIT)
    x1, y1 = math.ceil(max(xs) / SPLIT), math.ceil(max(ys) / SPLIT)
    for i in range(x0, x1):
        for j in range(y0, y1):
            cell = box(i * SPLIT, j * SPLIT, (i + 1) * SPLIT, (j + 1) * SPLIT)
            piece = poly.intersection(cell)
            for g in ([piece] if piece.geom_type == "Polygon" else getattr(piece, "geoms", [])):
                if g.geom_type == "Polygon" and g.area > 1e-6:
                    out.append([lift(a, b) for a, b in list(g.exterior.coords)[:-1]])
    return out


def faces_of(root, degrees):
    """Visible faces of every part of `root`, turned `degrees` about Z."""
    depsgraph = bpy.context.evaluated_depsgraph_get()
    turn = Matrix.Rotation(math.radians(degrees), 4, "Z")
    out = []
    for ob in root.children:
        part = ob["part"]
        ev = ob.evaluated_get(depsgraph)
        mesh = ev.to_mesh()
        m = turn @ ob.matrix_world
        nm = m.to_3x3().inverted().transposed()
        for f in mesh.polygons:
            n = (nm @ f.normal).normalized()
            if n.dot(TOWARD) <= 1e-4:
                continue
            pts = [m @ mesh.vertices[i].co for i in f.vertices]
            tone = tone_of(n)
            for piece in split_face(pts, n):
                c = sum(piece, Vector()) / len(piece)
                out.append((c.dot(TOWARD), [project(p) for p in piece], part, tone))
        ev.to_mesh_clear()
    return out


def visible_regions(faces):
    """Clip front to back; union what shows by (part, tone)."""
    faces.sort(key=lambda f: -f[0])
    covered = None
    pieces = {}
    for _, pts, part, tone in faces:
        poly = Polygon(pts).buffer(0)
        if poly.is_empty or poly.area < 0.05:
            continue
        vis = poly if covered is None else poly.difference(covered)
        covered = poly if covered is None else covered.union(poly)
        if not vis.is_empty:
            pieces.setdefault((part, tone), []).append(vis)
    regions = {}
    for key, ps in pieces.items():
        # a hair of overlap hides anti-aliasing seams between neighbours
        g = unary_union(ps).buffer(0.35, join_style=2).simplify(0.2)
        if not g.is_empty and g.area > 1.0:
            regions[key] = g
    return regions


def path_d(geom):
    polys = [geom] if geom.geom_type == "Polygon" else list(geom.geoms)
    parts = []
    for p in polys:
        if p.geom_type != "Polygon" or p.area < 1.0:
            continue
        for ring in [p.exterior, *p.interiors]:
            xy = list(ring.coords)[:-1]
            parts.append("M" + " L".join("%.1f %.1f" % c for c in xy) + " Z")
    return " ".join(parts)


def shadow_of(w, d):
    """An ellipse hugging the footprint's diamond on the floor."""
    corners = [project(Vector((sx * w / 2, sy * d / 2, 0)))
               for sx in (-1, 1) for sy in (-1, 1)]
    xs = [c[0] for c in corners]
    ys = [c[1] for c in corners]
    cx, cy = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2
    return cx, cy + 2, (max(xs) - min(xs)) / 2 * 0.84, (max(ys) - min(ys)) / 2 * 0.84


def setup_camera():
    cam = bpy.data.cameras.new("IsoCamera")
    cam.type = "ORTHO"
    cam.ortho_scale = 8.0
    ob = bpy.data.objects.new("IsoCamera", cam)
    ob.rotation_euler = Euler((math.radians(60), 0, math.radians(45)), "XYZ")
    ob.location = TOWARD * 20
    bpy.context.scene.collection.objects.link(ob)
    bpy.context.scene.camera = ob


def export_item(root, out_dir):
    ident = root.name
    w, d = root["footprint_w"], root["footprint_d"]
    colors = DEFAULTS.get(ident, {})
    kind = root["kind"]
    frames, step = root["frames"], root["step"]
    rots = []
    for r in range(frames):
        regions = visible_regions(faces_of(root, r * step))
        fw, fd = (w, d) if r % 2 == 0 else (d, w)
        # only things standing on the floor cast the contact shadow
        rots.append((regions, shadow_of(fw, fd) if kind == "floor" else None))

    # one canvas for all four rotations, pivot (the item's origin) at 0,0
    bx0 = by0 = math.inf
    bx1 = by1 = -math.inf
    for regions, shadow in rots:
        for g in regions.values():
            x0, y0, x1, y1 = g.bounds
            bx0, by0, bx1, by1 = min(bx0, x0), min(by0, y0), max(bx1, x1), max(by1, y1)
        if shadow:
            cx, cy, rx, ry = shadow
            bx0, bx1 = min(bx0, cx - rx), max(bx1, cx + rx)
            by0, by1 = min(by0, cy - ry), max(by1, cy + ry)
    vx, vy = math.floor(bx0 - PAD), math.floor(by0 - PAD)
    vw, vh = math.ceil(bx1 + PAD) - vx, math.ceil(by1 + PAD) - vy
    view = f'viewBox="{vx} {vy} {vw} {vh}" width="{vw}" height="{vh}"'

    def group(r, regions, shadow):
        lines = [f'  <g id="r{r}">']
        if shadow:
            cx, cy, rx, ry = shadow
            lines.append(f'    <ellipse id="shadow" cx="{cx:.1f}" cy="{cy:.1f}" rx="{rx:.1f}" '
                         f'ry="{ry:.1f}" fill="{SHADOW[0]}" fill-opacity="{SHADOW[1]}"/>')
        for part in items.PARTS:
            for tone in ("dark", "mid", "light"):
                g = regions.get((part, tone))
                if g is None:
                    continue
                fill = tone_color(colors.get(part, "#B0B0B0"), tone)
                lines.append(f'    <path id="{part}_{tone}" data-part="{part}" data-tone="{tone}" '
                             f'fill="{fill}" fill-rule="evenodd" d="{path_d(g)}"/>')
        lines.append("  </g>")
        return lines

    head = f'<svg xmlns="http://www.w3.org/2000/svg" {view}>'
    combined = [head]
    counts = []
    for r, (regions, shadow) in enumerate(rots):
        g = group(r, regions, shadow)
        combined += g
        counts.append(sum(1 for line in g if "<path" in line))
        with open(os.path.join(out_dir, f"{ident}_r{r}.svg"), "w") as f:
            f.write("\n".join([head, *g, "</svg>", ""]))
    combined.append("</svg>")
    with open(os.path.join(out_dir, f"{ident}.svg"), "w") as f:
        f.write("\n".join(combined) + "\n")

    height = max((ob.matrix_world @ Vector(c)).z
                 for ob in root.children for c in ob.bound_box)
    base = min((ob.matrix_world @ Vector(c)).z
               for ob in root.children for c in ob.bound_box)
    parts = sorted({ob["part"] for ob in root.children}, key=items.PARTS.index)
    return {
        "id": ident,
        "kind": root["kind"],
        "footprint": [w, d],
        "height": round(height, 3),
        "base": round(base, 3),
        "frames": frames,
        "parts": parts,
        "defaults": {p: colors.get(p, "#B0B0B0") for p in parts},
        "canvas": [vw, vh],
        "pivot": [-vx, -vy],
        "paths_per_rotation": counts,
    }


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out_dir = os.path.join(ROOT, "art", "svg")
    os.makedirs(out_dir, exist_ok=True)
    roots = items.build(only=argv or None)
    setup_camera()
    manifest_path = os.path.join(ROOT, "art", "manifest.json")
    manifest = {}
    if os.path.exists(manifest_path):
        with open(manifest_path) as f:
            manifest = json.load(f)
    for root in roots:
        info = export_item(root, out_dir)
        manifest[info["id"]] = info
        print(f"EXPORT {info['id']}: footprint {info['footprint'][0]}x{info['footprint'][1]} "
              f"tiles, height {info['height']}, canvas {info['canvas']}, "
              f"paths per rotation {info['paths_per_rotation']}")
    with open(manifest_path, "w") as f:
        json.dump(manifest, f, indent=2)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "catalog.blend"))


main()
