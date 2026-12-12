"""The furniture catalog, modelled in Blender from Python.

Run inside Blender (build.py does this). Every item is built from a few
bevelled boxes and low-poly cylinders, one mesh object per *part*:

    <item>_body, <item>_accent, <item>_detail, <item>_glow

The part is also the object's single material slot, named after the part.
Those parts become the independently recolorable groups in Rive.

Conventions (shared by every item, so the set reads as one family):
  - 1 Blender unit = 1 grid tile. Heights use the same unit; walls are 3 high.
  - The origin is the bottom centre of the item's footprint.
  - Footprint `w` runs along X, `d` along Y. Rotation 0 faces -Y, toward the
    viewer's lower left; its back is at +Y, against the far wall.
  - Every edge gets the same bevel: BEVEL wide, 2 segments.
  - Cylinders have CYL_SIDES sides, so round things stay chunky.
"""
import math

import bmesh
import bpy

BEVEL = 0.03
BEVEL_SEGMENTS = 2
CYL_SIDES = 12
PARTS = ("body", "accent", "detail", "glow")


# ---- building blocks --------------------------------------------------------

class Part:
    """Geometry collected for one part of one item, as a bmesh."""

    def __init__(self):
        self.bm = bmesh.new()

    def box(self, x0, x1, y0, y1, z0, z1):
        bm = self.bm
        v = [bm.verts.new(p) for p in (
            (x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0),
            (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1))]
        for f in ((0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4),
                  (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)):
            bm.faces.new([v[i] for i in f])
        return self

    def cyl(self, cx, cy, z0, z1, r0, r1=None, sides=CYL_SIDES):
        """A cylinder, or a cone frustum when r1 differs from r0."""
        r1 = r0 if r1 is None else r1
        bm = self.bm
        # offset half a step so a flat side faces each axis
        a0 = math.pi / sides
        lo = [bm.verts.new((cx + r0 * math.cos(a0 + 2 * math.pi * i / sides),
                            cy + r0 * math.sin(a0 + 2 * math.pi * i / sides), z0))
              for i in range(sides)]
        hi = [bm.verts.new((cx + r1 * math.cos(a0 + 2 * math.pi * i / sides),
                            cy + r1 * math.sin(a0 + 2 * math.pi * i / sides), z1))
              for i in range(sides)]
        bm.faces.new(list(reversed(lo)))
        bm.faces.new(hi)
        for i in range(sides):
            j = (i + 1) % sides
            bm.faces.new((lo[i], lo[j], hi[j], hi[i]))
        return self


class Item:
    def __init__(self, ident, w, d, kind="floor", frames=4, step=90):
        self.id = ident
        self.w = w          # footprint along X, tiles
        self.d = d          # footprint along Y, tiles
        self.kind = kind    # floor | rug | wall | ceiling
        # the views exported: `frames` turns of `step` degrees about Z.
        # Floor items: 4 x 90 (the rotations). Wall items: 2 x 90, one per
        # wall. The ceiling fan: 6 x 15, the frames of its spin.
        self.frames = frames
        self.step = step
        self.parts = {}

    def part(self, name):
        assert name in PARTS, name
        if name not in self.parts:
            self.parts[name] = Part()
        return self.parts[name]


def material(name):
    m = bpy.data.materials.get(name)
    if m is None:
        m = bpy.data.materials.new(name)
    return m


def realise(item):
    """Turn an Item's parts into Blender objects under one collection."""
    coll = bpy.data.collections.new("item_" + item.id)
    bpy.context.scene.collection.children.link(coll)
    root = bpy.data.objects.new(item.id, None)
    root["footprint_w"] = item.w
    root["footprint_d"] = item.d
    root["kind"] = item.kind
    root["frames"] = item.frames
    root["step"] = item.step
    coll.objects.link(root)
    for pname, part in item.parts.items():
        bmesh.ops.remove_doubles(part.bm, verts=part.bm.verts, dist=1e-5)
        mesh = bpy.data.meshes.new(f"{item.id}_{pname}")
        part.bm.to_mesh(mesh)
        part.bm.free()
        mesh.materials.append(material(pname))
        ob = bpy.data.objects.new(f"{item.id}_{pname}", mesh)
        ob.parent = root
        ob["part"] = pname
        mod = ob.modifiers.new("Bevel", "BEVEL")
        mod.width = BEVEL
        mod.segments = BEVEL_SEGMENTS
        mod.limit_method = "ANGLE"
        mod.angle_limit = math.radians(40)
        mod.use_clamp_overlap = True
        coll.objects.link(ob)
    return root


# ---- the catalog ------------------------------------------------------------

def sofa():
    it = Item("sofa", 3, 1)
    body, acc, det = it.part("body"), it.part("accent"), it.part("detail")
    for x in (-1.36, 1.28):
        for y in (-0.40, 0.32):
            det.box(x, x + 0.08, y, y + 0.08, 0.0, 0.10)
    body.box(-1.46, 1.46, -0.46, 0.46, 0.10, 0.40)           # base
    body.box(-1.46, 1.46, 0.16, 0.46, 0.40, 0.98)            # back
    body.box(-1.46, -1.18, -0.46, 0.16, 0.40, 0.70)          # arms
    body.box(1.18, 1.46, -0.46, 0.16, 0.40, 0.70)
    for i in range(3):                                       # seat cushions
        x0 = -1.16 + i * 0.78
        acc.box(x0, x0 + 0.76, -0.44, 0.15, 0.40, 0.56)
    for i in range(3):                                       # back cushions
        x0 = -1.16 + i * 0.78
        acc.box(x0, x0 + 0.76, 0.02, 0.17, 0.56, 0.90)
    return it


def floor_lamp():
    it = Item("floor_lamp", 1, 1)
    det, acc, glow = it.part("detail"), it.part("accent"), it.part("glow")
    det.cyl(0, 0, 0.0, 0.06, 0.24)                           # weighted base
    det.cyl(0, 0, 0.06, 1.40, 0.035, sides=8)                # pole
    glow.cyl(0, 0, 1.30, 1.38, 0.25)                         # lit rim under the shade
    acc.cyl(0, 0, 1.38, 1.80, 0.32, 0.22)                    # shade
    return it


def tv_unit():
    it = Item("tv_unit", 2, 1)
    body, det = it.part("body"), it.part("detail")
    acc, glow = it.part("accent"), it.part("glow")
    for x in (-0.88, 0.80):
        for y in (-0.36, 0.28):
            det.box(x, x + 0.08, y, y + 0.08, 0.0, 0.10)
    body.box(-0.96, 0.96, -0.40, 0.40, 0.10, 0.56)           # cabinet
    det.box(-0.90, -0.04, -0.43, -0.40, 0.16, 0.50)          # doors
    det.box(0.04, 0.90, -0.43, -0.40, 0.16, 0.50)
    acc.box(-0.16, 0.16, -0.06, 0.10, 0.56, 0.66)            # TV foot
    acc.box(-0.04, 0.04, 0.02, 0.08, 0.66, 0.74)             # neck
    acc.box(-0.74, 0.74, 0.0, 0.10, 0.70, 1.52)              # TV frame
    glow.box(-0.68, 0.68, -0.02, 0.0, 0.76, 1.46)            # screen
    return it


def legs(part, x0, x1, y0, y1, h=0.10, t=0.08):
    """Four square legs inside the rectangle, `t` thick, `h` tall."""
    for x in (x0, x1 - t):
        for y in (y0, y1 - t):
            part.box(x, x + t, y, y + t, 0.0, h)


def armchair():
    it = Item("armchair", 1, 1)
    body, acc, det = it.part("body"), it.part("accent"), it.part("detail")
    legs(det, -0.42, 0.42, -0.40, 0.38)
    body.box(-0.46, 0.46, -0.44, 0.42, 0.10, 0.40)           # base
    body.box(-0.46, 0.46, 0.14, 0.42, 0.40, 0.96)            # back
    body.box(-0.46, -0.30, -0.44, 0.14, 0.40, 0.68)          # arms
    body.box(0.30, 0.46, -0.44, 0.14, 0.40, 0.68)
    acc.box(-0.29, 0.29, -0.42, 0.13, 0.40, 0.56)            # seat cushion
    acc.box(-0.29, 0.29, -0.01, 0.15, 0.56, 0.88)            # back cushion
    return it


def bed():
    it = Item("bed", 2, 3)
    body, acc, det = it.part("body"), it.part("accent"), it.part("detail")
    legs(body, -0.94, 0.94, -1.44, 1.44)
    body.box(-0.96, 0.96, -1.46, 1.46, 0.10, 0.36)           # frame
    body.box(-0.96, 0.96, 1.30, 1.46, 0.36, 1.10)            # headboard
    body.box(-0.96, 0.96, -1.46, -1.36, 0.36, 0.52)          # footboard
    det.box(-0.92, 0.92, -1.34, 1.28, 0.36, 0.56)            # mattress, sheet
    det.box(-0.82, -0.06, 0.84, 1.24, 0.56, 0.72)            # pillows
    det.box(0.06, 0.82, 0.84, 1.24, 0.56, 0.72)
    acc.box(-0.95, 0.95, -1.36, 0.42, 0.50, 0.64)            # blanket
    acc.box(-0.95, 0.95, 0.42, 0.62, 0.52, 0.66)             # its turned-down fold
    return it


def coffee_table():
    it = Item("coffee_table", 2, 1)
    body, acc, det = it.part("body"), it.part("accent"), it.part("detail")
    legs(det, -0.88, 0.88, -0.36, 0.36, h=0.36)
    body.box(-0.94, 0.94, -0.42, 0.42, 0.36, 0.46)           # top
    acc.box(-0.84, 0.84, -0.32, 0.32, 0.10, 0.15)            # shelf
    acc.box(0.26, 0.66, -0.22, 0.10, 0.46, 0.52)             # a book on top
    acc.box(0.30, 0.60, -0.18, 0.06, 0.52, 0.57)
    return it


def fridge():
    it = Item("fridge", 1, 1)
    body, acc, det = it.part("body"), it.part("accent"), it.part("detail")
    det.box(-0.40, 0.40, -0.36, 0.40, 0.0, 0.05)             # plinth
    body.box(-0.44, 0.44, -0.38, 0.44, 0.05, 1.90)           # cabinet
    acc.box(-0.42, 0.42, -0.43, -0.38, 1.30, 1.86)           # freezer door
    acc.box(-0.42, 0.42, -0.43, -0.38, 0.09, 1.26)           # main door
    det.box(0.26, 0.33, -0.50, -0.43, 1.40, 1.72)            # handles
    det.box(0.26, 0.33, -0.50, -0.43, 0.78, 1.16)
    return it


def bookshelf():
    it = Item("bookshelf", 2, 1)
    body, acc, det = it.part("body"), it.part("accent"), it.part("detail")
    body.box(-0.96, -0.88, 0.02, 0.46, 0.0, 1.80)            # sides
    body.box(0.88, 0.96, 0.02, 0.46, 0.0, 1.80)
    body.box(-0.88, 0.88, 0.02, 0.46, 1.72, 1.80)            # top
    body.box(-0.88, 0.88, 0.02, 0.46, 0.0, 0.10)             # bottom
    body.box(-0.88, 0.88, 0.04, 0.46, 0.58, 0.64)            # shelves
    body.box(-0.88, 0.88, 0.04, 0.46, 1.14, 1.20)
    body.box(-0.88, 0.88, 0.40, 0.46, 0.10, 1.72)            # back panel
    # books: (width, height) runs, alternating two colors, with gaps
    rows = (
        (0.10, ((0.10, 0.40), (0.08, 0.36), (0.12, 0.42), (0.09, 0.34), None,
                (0.10, 0.38), (0.08, 0.40), (0.11, 0.30))),
        (0.64, ((0.09, 0.36), (0.12, 0.42), None, None, (0.10, 0.40), (0.08, 0.34),
                (0.10, 0.38), (0.12, 0.42))),
        (1.20, ((0.11, 0.40), (0.08, 0.32), (0.10, 0.38), None, (0.09, 0.42),
                (0.12, 0.36))),
    )
    for z, books in rows:
        x = -0.84
        for i, b in enumerate(books):
            if b is None:
                x += 0.14
                continue
            bw, bh = b
            (acc if i % 2 == 0 else det).box(x, x + bw - 0.01, 0.10, 0.38, z, z + bh)
            x += bw
    return it


def wardrobe():
    it = Item("wardrobe", 2, 1)
    body, acc, det = it.part("body"), it.part("accent"), it.part("detail")
    legs(det, -0.92, 0.92, -0.26, 0.42, h=0.08)
    body.box(-0.96, 0.96, -0.30, 0.46, 0.08, 2.02)           # carcass
    body.box(-0.99, 0.99, -0.33, 0.46, 2.02, 2.12)           # cornice
    acc.box(-0.92, -0.02, -0.34, -0.30, 0.14, 1.96)          # doors
    acc.box(0.02, 0.92, -0.34, -0.30, 0.14, 1.96)
    det.box(-0.14, -0.08, -0.39, -0.34, 0.90, 1.30)          # handles
    det.box(0.08, 0.14, -0.39, -0.34, 0.90, 1.30)
    return it


def potted_plant():
    it = Item("potted_plant", 1, 1)
    body, acc, det = it.part("body"), it.part("accent"), it.part("detail")
    body.cyl(0, 0, 0.0, 0.42, 0.20, 0.27)                    # pot
    body.cyl(0, 0, 0.42, 0.50, 0.30)                         # rim
    det.cyl(0, 0, 0.50, 0.52, 0.26)                          # soil
    det.cyl(0, 0, 0.50, 0.74, 0.04, sides=8)                 # stem
    acc.cyl(0, 0, 0.64, 0.86, 0.18, 0.40)                    # foliage, a round bush
    acc.cyl(0, 0, 0.86, 1.12, 0.40, 0.34)
    acc.cyl(0, 0, 1.12, 1.30, 0.34, 0.12)
    acc.cyl(0.16, -0.12, 1.18, 1.44, 0.18, 0.04)             # a top tuft
    return it


def rug():
    it = Item("rug", 3, 2, kind="rug")
    body, acc, det = it.part("body"), it.part("accent"), it.part("detail")
    body.box(-1.46, 1.46, -0.96, 0.96, 0.0, 0.03)
    acc.box(-1.34, 1.34, -0.84, -0.74, 0.02, 0.05)           # border
    acc.box(-1.34, 1.34, 0.74, 0.84, 0.02, 0.05)
    acc.box(-1.34, -1.24, -0.74, 0.74, 0.02, 0.05)
    acc.box(1.24, 1.34, -0.74, 0.74, 0.02, 0.05)
    for x in (-0.80, -0.10, 0.60):                           # three panels
        det.box(x, x + 0.20, -0.50, 0.50, 0.02, 0.05)
    return it


# Wall items: the origin is on the wall's face, at floor level, centred on the
# item's width; the item stands out toward -Y. Two views: r0 hangs on the
# right wall (y = N), r1 on the left wall (x = 0).

def ac_unit():
    it = Item("ac_unit", 2, 1, kind="wall", frames=2)
    body, acc, det = it.part("body"), it.part("accent"), it.part("detail")
    body.box(-0.70, 0.70, -0.32, 0.0, 2.24, 2.62)            # casing
    acc.box(-0.64, 0.64, -0.35, -0.28, 2.26, 2.33)           # louvre
    det.box(-0.60, 0.60, -0.33, -0.30, 2.35, 2.37)           # vent line
    det.box(0.42, 0.58, -0.34, -0.32, 2.48, 2.54)            # display
    return it


def window():
    it = Item("window", 2, 1, kind="wall", frames=2)
    body, acc, det, glow = (it.part("body"), it.part("accent"),
                            it.part("detail"), it.part("glow"))
    glow.box(-0.72, 0.72, -0.02, 0.0, 0.92, 2.22)            # the glass: sky
    body.box(-0.80, 0.80, -0.10, 0.02, 2.20, 2.30)           # frame
    body.box(-0.80, -0.72, -0.10, 0.02, 0.92, 2.20)
    body.box(0.72, 0.80, -0.10, 0.02, 0.92, 2.20)
    body.box(-0.03, 0.03, -0.08, 0.02, 0.92, 2.20)           # mullion
    body.box(-0.72, 0.72, -0.08, 0.02, 1.62, 1.68)           # transom
    det.box(-0.88, 0.88, -0.18, 0.02, 0.84, 0.92)            # sill
    acc.box(-1.00, -0.80, -0.16, -0.08, 0.70, 2.40)          # curtains
    acc.box(0.80, 1.00, -0.16, -0.08, 0.70, 2.40)
    det.box(-1.00, 1.00, -0.14, -0.10, 2.40, 2.44)           # rail
    return it


def picture():
    it = Item("picture", 1, 1, kind="wall", frames=2)
    body, acc, det = it.part("body"), it.part("accent"), it.part("detail")
    body.box(-0.36, 0.36, -0.06, 0.0, 1.30, 1.86)            # frame
    acc.box(-0.28, 0.28, -0.08, -0.06, 1.38, 1.78)           # the print
    det.box(-0.24, 0.02, -0.09, -0.08, 1.42, 1.58)           # its shapes
    det.box(0.06, 0.20, -0.09, -0.08, 1.42, 1.66)
    det.box(0.08, 0.18, -0.09, -0.08, 1.68, 1.74)
    return it


def wall_lamp():
    it = Item("wall_lamp", 1, 1, kind="wall", frames=2)
    acc, det, glow = it.part("accent"), it.part("detail"), it.part("glow")
    det.box(-0.08, 0.08, -0.04, 0.0, 1.66, 1.96)             # back plate
    det.box(-0.03, 0.03, -0.30, -0.04, 1.78, 1.84)           # arm
    glow.cyl(0, -0.34, 1.76, 1.82, 0.10)                     # lit rim
    acc.cyl(0, -0.34, 1.80, 2.08, 0.11, 0.18)                # up-light shade
    return it


def ceiling_fan():
    it = Item("ceiling_fan", 1, 1, kind="ceiling", frames=6, step=15)
    body, acc, det, glow = (it.part("body"), it.part("accent"),
                            it.part("detail"), it.part("glow"))
    det.cyl(0, 0, 2.58, 3.0, 0.03, sides=8)                  # down rod
    body.cyl(0, 0, 2.92, 3.0, 0.11)                          # canopy
    body.cyl(0, 0, 2.44, 2.60, 0.17, 0.12)                   # motor
    glow.cyl(0, 0, 2.36, 2.44, 0.12, 0.15)                   # light bowl
    acc.box(0.14, 0.86, -0.08, 0.08, 2.48, 2.52)             # four blades
    acc.box(-0.86, -0.14, -0.08, 0.08, 2.48, 2.52)
    acc.box(-0.08, 0.08, 0.14, 0.86, 2.48, 2.52)
    acc.box(-0.08, 0.08, -0.86, -0.14, 2.48, 2.52)
    return it


CATALOG = {
    "sofa": sofa,
    "floor_lamp": floor_lamp,
    "tv_unit": tv_unit,
    "armchair": armchair,
    "bed": bed,
    "coffee_table": coffee_table,
    "fridge": fridge,
    "bookshelf": bookshelf,
    "wardrobe": wardrobe,
    "potted_plant": potted_plant,
    "rug": rug,
    "ac_unit": ac_unit,
    "window": window,
    "picture": picture,
    "wall_lamp": wall_lamp,
    "ceiling_fan": ceiling_fan,
}


def build(only=None):
    """Clear the scene and model every item (or just `only`)."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    roots = []
    for name, fn in CATALOG.items():
        if only and name not in only:
            continue
        roots.append(realise(fn()))
    return roots
