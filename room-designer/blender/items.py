"""The furniture catalog, modelled in Blender from Python, for rendering.

Run inside Blender (render_items.py does this). Every item is a set of mesh
objects; each object belongs to one recolorable *part* and has one *surface*:

    part:    body | accent | detail | glow   (the colors the player picks)
    surface: fabric | wood | paint | metal | plastic | glass | ceramic |
             leaf | paper | soil | rug       (how it looks under light)

Surfaces are rendered with a neutral (white or grey) albedo. The renderer
writes one image layer per part, and Rive multiplies each layer by the part's
color, so a part keeps its lighting, grain and weave in any color.

Conventions (shared by every item, so the set reads as one family):
  - 1 Blender unit = 1 grid tile. Heights use the same unit; walls are 3 high.
  - The origin is the bottom centre of the item's footprint.
  - Footprint `w` runs along X, `d` along Y. Rotation 0 faces -Y, toward the
    viewer's lower left; its back is at +Y, against the far wall.
  - Hard surfaces get a small bevel; `soft=True` objects (upholstery,
    cushions, bedding) are subdivided with creased edges, so they round off
    like stuffed fabric.

The low-poly set the flat vector style used is kept in legacy/.
"""
import math
import random

import bmesh
import bpy

CYL_SIDES = 40
PARTS = ("body", "accent", "detail", "glow")
SURFACES = ("fabric", "wood", "paint", "metal", "plastic", "glass", "ceramic",
            "leaf", "paper", "soil", "rug")
# bevel width by surface, for hard objects
BEVEL = {"wood": 0.012, "paint": 0.02, "metal": 0.008, "plastic": 0.018,
         "glass": 0.004, "ceramic": 0.01, "paper": 0.006, "rug": 0.01,
         "fabric": 0.03, "soil": 0.0, "leaf": 0.0}


# ---- building blocks --------------------------------------------------------

class Part:
    """Geometry collected for one (part, surface, soft) object, as a bmesh."""

    def __init__(self):
        self.bm = bmesh.new()

    def _quad_box(self, corners):
        bm = self.bm
        v = [bm.verts.new(p) for p in corners]
        for f in ((0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4),
                  (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)):
            bm.faces.new([v[i] for i in f])
        return self

    def box(self, x0, x1, y0, y1, z0, z1):
        return self._quad_box(((x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0),
                               (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)))

    def tilted_box(self, x0, x1, y0, y1, z0, z1, lean):
        """A box whose top is pushed `lean` along +Y (a reclined cushion)."""
        return self._quad_box(((x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0),
                               (x0, y0 + lean, z1), (x1, y0 + lean, z1),
                               (x1, y1 + lean, z1), (x0, y1 + lean, z1)))

    def _rows(self, cx, cy, rings, sides):
        bm = self.bm
        return [[bm.verts.new((cx + r * math.cos(2 * math.pi * i / sides),
                               cy + r * math.sin(2 * math.pi * i / sides), z))
                 for i in range(sides)] for z, r in rings]

    def _loop(self, rows, closed):
        n = len(rows)
        sides = len(rows[0])
        for k in range(n if closed else n - 1):
            a, b = rows[k], rows[(k + 1) % n]
            for i in range(sides):
                j = (i + 1) % sides
                self.bm.faces.new((a[i], a[j], b[j], b[i]))

    def cyl(self, cx, cy, z0, z1, r0, r1=None, sides=CYL_SIDES):
        """An upright cylinder, or a cone frustum when r1 differs from r0."""
        r1 = r0 if r1 is None else r1
        lo, hi = self._rows(cx, cy, ((z0, r0), (z1, r1)), sides)
        self.bm.faces.new(list(reversed(lo)))
        self.bm.faces.new(hi)
        self._loop([lo, hi], closed=False)
        return self

    def ring(self, cx, cy, z0, z1, r_out, r_in, sides=CYL_SIDES):
        """A thick ring (a tube section): pot lips, rims."""
        rows = self._rows(cx, cy, ((z0, r_out), (z1, r_out), (z1, r_in), (z0, r_in)), sides)
        self._loop(rows, closed=True)
        return self

    def shell(self, cx, cy, z0, z1, r0, r1, t=0.012, sides=CYL_SIDES):
        """An open lampshade: a frustum wall `t` thick, open top and bottom."""
        rows = self._rows(cx, cy, ((z0, r0), (z1, r1), (z1, r1 - t), (z0, r0 - t)), sides)
        self._loop(rows, closed=True)
        return self

    def cylx(self, x0, x1, cy, cz, r, sides=24):
        """A cylinder lying along X (rails, rods)."""
        bm = self.bm
        a = [bm.verts.new((x0, cy + r * math.cos(2 * math.pi * i / sides),
                           cz + r * math.sin(2 * math.pi * i / sides))) for i in range(sides)]
        b = [bm.verts.new((x1, cy + r * math.cos(2 * math.pi * i / sides),
                           cz + r * math.sin(2 * math.pi * i / sides))) for i in range(sides)]
        bm.faces.new(list(reversed(a)))
        bm.faces.new(b)
        for i in range(sides):
            j = (i + 1) % sides
            bm.faces.new((a[i], a[j], b[j], b[i]))
        return self

    def sheet(self, fn, nu, nv):
        """A grid surface: fn(u, v) -> (x, y, z), u and v in 0..1."""
        bm = self.bm
        grid = [[bm.verts.new(fn(i / nu, j / nv)) for j in range(nv + 1)] for i in range(nu + 1)]
        for i in range(nu):
            for j in range(nv):
                bm.faces.new((grid[i][j], grid[i + 1][j], grid[i + 1][j + 1], grid[i][j + 1]))
        return self

    def leaf(self, x, y, z, yaw, pitch, length, width, droop=0.6, fold=0.25):
        """One leaf: a pointed blade folded on its midrib, rising at `pitch`
        then drooping toward the tip, turned `yaw` about Z."""
        cy, sy = math.cos(yaw), math.sin(yaw)

        def at(u, v):
            # u along the blade 0..1, v across -1..1
            half = width * 0.5 * math.sin(math.pi * min(1.0, u * 1.05)) ** 0.8
            ang = pitch - droop * u * u
            lx = length * u * math.cos(ang)
            lz = length * u * math.sin(ang) + abs(v) * half * fold
            ly = v * half
            return (x + lx * cy - ly * sy, y + lx * sy + ly * cy, z + lz)

        return self.sheet(lambda u, v: at(u, v * 2 - 1), 8, 4)


class Item:
    def __init__(self, ident, w, d, kind="floor", frames=4, step=90):
        self.id = ident
        self.w = w          # footprint along X, tiles
        self.d = d          # footprint along Y, tiles
        self.kind = kind    # floor | rug | wall | ceiling
        # the views rendered: `frames` turns of `step` degrees about Z.
        # Floor items: 4 x 90 (the rotations). Wall items: 2 x 90, one per
        # wall. The ceiling fan: 6 x 15, the frames of its spin.
        self.frames = frames
        self.step = step
        self.parts = {}

    def part(self, name, surface, soft=False):
        assert name in PARTS, name
        assert surface in SURFACES, surface
        key = (name, surface, soft)
        if key not in self.parts:
            self.parts[key] = Part()
        return self.parts[key]


def material(surface):
    name = "surface_" + surface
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
    for (pname, surface, soft), part in item.parts.items():
        bmesh.ops.remove_doubles(part.bm, verts=part.bm.verts, dist=1e-5)
        if surface not in ("leaf", "fabric") or soft:
            bmesh.ops.recalc_face_normals(part.bm, faces=part.bm.faces)
        name = f"{item.id}_{pname}_{surface}" + ("_soft" if soft else "")
        mesh = bpy.data.meshes.new(name)
        part.bm.to_mesh(mesh)
        part.bm.free()
        mesh.materials.append(material(surface))
        ob = bpy.data.objects.new(name, mesh)
        ob.parent = root
        ob["part"] = pname
        ob["surface"] = surface
        if soft:
            # creased cage + subdivision: a stuffed, rounded block
            crease = mesh.attributes.new("crease_edge", "FLOAT", "EDGE")
            for i in range(len(mesh.edges)):
                crease.data[i].value = 0.72
            sub = ob.modifiers.new("Soft", "SUBSURF")
            sub.levels = 2
            sub.render_levels = 2
            mesh.shade_smooth()
        elif surface in ("leaf", "soil") or (surface == "fabric" and not soft):
            mesh.shade_smooth()
        else:
            width = BEVEL.get(surface, 0.01)
            if width > 0:
                mod = ob.modifiers.new("Bevel", "BEVEL")
                mod.width = width
                mod.segments = 3
                mod.limit_method = "ANGLE"
                mod.angle_limit = math.radians(40)
                mod.use_clamp_overlap = True
                mod.harden_normals = True
            mesh.shade_smooth()
            mesh.set_sharp_from_angle(angle=math.radians(35))
        coll.objects.link(ob)
    return root


def legs(part, x0, x1, y0, y1, h=0.10, r=0.035, taper=0.7):
    """Four round tapered legs set in from the rectangle's corners."""
    for x in (x0 + r, x1 - r):
        for y in (y0 + r, y1 - r):
            part.cyl(x, y, 0.0, h, r * taper, r, sides=20)


# ---- the catalog ------------------------------------------------------------

def sofa():
    it = Item("sofa", 3, 1)
    body = it.part("body", "fabric", soft=True)
    cush = it.part("accent", "fabric", soft=True)
    wood = it.part("detail", "wood")
    legs(wood, -1.42, 1.42, -0.42, 0.42, h=0.12, r=0.04)
    body.box(-1.46, 1.46, -0.46, 0.46, 0.12, 0.40)           # base
    body.box(-1.46, 1.46, 0.18, 0.46, 0.36, 0.98)            # back
    body.box(-1.46, -1.20, -0.46, 0.20, 0.36, 0.72)          # arms
    body.box(1.20, 1.46, -0.46, 0.20, 0.36, 0.72)
    for i in range(3):                                       # seat cushions
        x0 = -1.19 + i * 0.795
        cush.box(x0, x0 + 0.785, -0.45, 0.17, 0.38, 0.58)
    for i in range(3):                                       # back cushions, reclined
        x0 = -1.19 + i * 0.795
        cush.tilted_box(x0, x0 + 0.785, -0.02, 0.16, 0.56, 0.94, 0.05)
    # two throw pillows in the corners
    cush.tilted_box(-1.16, -0.80, -0.08, 0.06, 0.58, 0.88, 0.06)
    cush.tilted_box(0.80, 1.16, -0.08, 0.06, 0.58, 0.88, 0.06)
    return it


def armchair():
    it = Item("armchair", 1, 1)
    body = it.part("body", "fabric", soft=True)
    cush = it.part("accent", "fabric", soft=True)
    wood = it.part("detail", "wood")
    legs(wood, -0.42, 0.42, -0.40, 0.40, h=0.12, r=0.035)
    body.box(-0.46, 0.46, -0.44, 0.42, 0.12, 0.40)           # base
    body.box(-0.46, 0.46, 0.14, 0.42, 0.36, 0.98)            # back
    body.box(-0.46, -0.28, -0.44, 0.16, 0.36, 0.70)          # arms
    body.box(0.28, 0.46, -0.44, 0.16, 0.36, 0.70)
    cush.box(-0.29, 0.29, -0.43, 0.13, 0.38, 0.58)           # seat cushion
    cush.tilted_box(-0.29, 0.29, -0.02, 0.14, 0.56, 0.90, 0.05)   # back cushion
    return it


def bed():
    it = Item("bed", 2, 3)
    frame = it.part("body", "wood")
    head = it.part("body", "fabric", soft=True)
    throw = it.part("accent", "fabric", soft=True)
    linen = it.part("detail", "fabric", soft=True)
    legs(frame, -0.94, 0.94, -1.44, 1.44, h=0.12, r=0.04)
    frame.box(-0.97, 0.97, -1.47, 1.47, 0.12, 0.34)          # frame
    frame.box(-0.97, 0.97, 1.36, 1.47, 0.34, 0.56)           # headboard base
    head.box(-0.97, 0.97, 1.32, 1.47, 0.50, 1.16)            # upholstered headboard
    frame.box(-0.97, 0.97, -1.47, -1.39, 0.34, 0.50)         # footboard
    linen.box(-0.92, 0.92, -1.37, 1.30, 0.32, 0.56)          # mattress and sheet
    linen.tilted_box(-0.84, -0.06, 0.86, 1.26, 0.54, 0.72, 0.04)   # pillows
    linen.tilted_box(0.06, 0.84, 0.86, 1.26, 0.54, 0.72, 0.04)
    # the duvet drapes over both sides, with its top turned down
    throw.box(-0.98, 0.98, -1.40, 0.44, 0.40, 0.64)
    throw.box(-0.98, 0.98, 0.40, 0.66, 0.50, 0.68)
    return it


def coffee_table():
    it = Item("coffee_table", 2, 1)
    top = it.part("body", "wood")
    shelf = it.part("accent", "wood")
    wood = it.part("detail", "wood")
    book = it.part("accent", "paper")
    legs(wood, -0.88, 0.88, -0.36, 0.36, h=0.38, r=0.035, taper=0.6)
    top.box(-0.95, 0.95, -0.43, 0.43, 0.38, 0.45)            # top
    shelf.box(-0.84, 0.84, -0.32, 0.32, 0.10, 0.14)          # shelf
    book.box(0.24, 0.64, -0.24, 0.06, 0.45, 0.49)            # books on top
    book.box(0.28, 0.60, -0.20, 0.04, 0.49, 0.53)
    book.box(-0.60, -0.30, -0.10, 0.18, 0.14, 0.19)          # and on the shelf
    return it


def fridge():
    it = Item("fridge", 1, 1)
    cab = it.part("body", "paint")
    door = it.part("accent", "paint")
    metal = it.part("detail", "metal")
    plinth = it.part("detail", "plastic")
    plinth.box(-0.40, 0.40, -0.34, 0.40, 0.0, 0.05)          # plinth
    cab.box(-0.44, 0.44, -0.36, 0.44, 0.05, 1.90)            # cabinet
    door.box(-0.43, 0.43, -0.43, -0.36, 1.31, 1.88)          # freezer door
    door.box(-0.43, 0.43, -0.43, -0.36, 0.07, 1.28)          # main door
    for z0, z1 in ((1.40, 1.76), (0.80, 1.20)):              # bar handles
        metal.box(0.30, 0.34, -0.50, -0.47, z0, z1)
        metal.box(0.30, 0.34, -0.48, -0.43, z0, z0 + 0.03)
        metal.box(0.30, 0.34, -0.48, -0.43, z1 - 0.03, z1)
    return it


def bookshelf():
    it = Item("bookshelf", 2, 1)
    wood = it.part("body", "wood")
    books_a = it.part("accent", "paper")
    books_b = it.part("detail", "paper")
    # boards meet without overlapping, so no two faces share a plane
    wood.box(-0.96, -0.90, 0.02, 0.46, 0.0, 1.76)            # sides
    wood.box(0.90, 0.96, 0.02, 0.46, 0.0, 1.76)
    wood.box(-0.96, 0.96, 0.02, 0.46, 1.76, 1.82)            # top, over the sides
    wood.box(-0.90, 0.90, 0.02, 0.42, 0.0, 0.10)             # bottom
    wood.box(-0.90, 0.90, 0.04, 0.42, 0.58, 0.63)            # shelves, up to the back
    wood.box(-0.90, 0.90, 0.04, 0.42, 1.16, 1.21)
    wood.box(-0.90, 0.90, 0.42, 0.46, 0.0, 1.76)             # back panel
    rng = random.Random(7)
    for z, top in ((0.10, 0.58), (0.63, 1.16), (1.21, 1.76)):
        x = -0.86
        while x < 0.56:
            if rng.random() < 0.10:                          # a gap
                x += rng.uniform(0.08, 0.16)
                continue
            bw = rng.uniform(0.05, 0.10)
            bh = min(top - z - 0.03, rng.uniform(0.30, 0.44))
            bd = rng.uniform(0.24, 0.32)
            part = books_a if rng.random() < 0.55 else books_b
            part.box(x, x + bw - 0.006, 0.40 - bd, 0.40, z, z + bh)
            x += bw
        # a short stack lying flat at the end of the row
        for k in range(3):
            (books_a if k % 2 else books_b).box(0.62, 0.86, 0.14, 0.38,
                                                z + k * 0.045, z + k * 0.045 + 0.04)
    return it


def wardrobe():
    it = Item("wardrobe", 2, 1)
    wood = it.part("body", "wood")
    doors = it.part("accent", "wood")
    metal = it.part("detail", "metal")
    legs(metal, -0.92, 0.92, -0.26, 0.42, h=0.08, r=0.03, taper=0.9)
    wood.box(-0.96, 0.96, -0.30, 0.46, 0.08, 2.02)           # carcass
    wood.box(-0.99, 0.99, -0.33, 0.47, 2.02, 2.12)           # cornice
    doors.box(-0.93, -0.015, -0.34, -0.30, 0.12, 1.98)       # doors
    doors.box(0.015, 0.93, -0.34, -0.30, 0.12, 1.98)
    for x0 in (-0.85, 0.09):                                 # raised panels
        doors.box(x0, x0 + 0.76, -0.36, -0.34, 1.10, 1.88)
        doors.box(x0, x0 + 0.76, -0.36, -0.34, 0.22, 0.98)
    for x in (-0.10, 0.10):                                  # handles
        metal.box(x - 0.015, x + 0.015, -0.41, -0.38, 0.90, 1.30)
        metal.box(x - 0.015, x + 0.015, -0.39, -0.34, 0.90, 0.93)
        metal.box(x - 0.015, x + 0.015, -0.39, -0.34, 1.27, 1.30)
    return it


def potted_plant():
    it = Item("potted_plant", 1, 1)
    pot = it.part("body", "ceramic")
    leaves = it.part("accent", "leaf")
    soil = it.part("detail", "soil")
    pot.cyl(0, 0, 0.0, 0.40, 0.19, 0.26)                     # pot
    pot.ring(0, 0, 0.38, 0.46, 0.285, 0.235)                 # lip
    soil.cyl(0, 0, 0.36, 0.42, 0.25)                         # soil
    rng = random.Random(3)
    # stems rising from the soil, each ending in a leaf; taller toward the end
    for k in range(34):
        yaw = k * 2.39996 + rng.uniform(-0.2, 0.2)           # golden angle
        h = 0.46 + rng.uniform(0.05, 0.75) * (0.4 + 0.6 * (k / 34))
        rad = rng.uniform(0.02, 0.10)
        bx, by = rad * math.cos(yaw), rad * math.sin(yaw)
        soil.cyl(bx * 0.4, by * 0.4, 0.40, h, 0.008, 0.006, sides=6)
        pitch = rng.uniform(0.15, 0.85) if h > 0.9 else rng.uniform(-0.1, 0.45)
        leaves.leaf(bx, by, h, yaw, pitch, rng.uniform(0.26, 0.40),
                    rng.uniform(0.12, 0.17), droop=rng.uniform(0.4, 0.9))
    return it


def rug():
    it = Item("rug", 3, 2, kind="rug")
    base = it.part("body", "rug")
    border = it.part("accent", "rug")
    motif = it.part("detail", "rug")
    base.box(-1.46, 1.46, -0.96, 0.96, 0.0, 0.025)
    border.box(-1.34, 1.34, -0.84, -0.75, 0.0, 0.03)         # border
    border.box(-1.34, 1.34, 0.75, 0.84, 0.0, 0.03)
    border.box(-1.34, -1.25, -0.75, 0.75, 0.0, 0.03)
    border.box(1.25, 1.34, -0.75, 0.75, 0.0, 0.03)
    for x in (-0.80, -0.10, 0.60):                           # three panels
        motif.box(x, x + 0.20, -0.50, 0.50, 0.0, 0.03)
    for k in range(24):                                      # fringe on the ends
        y = -0.92 + k * 0.08
        base.box(-1.53, -1.46, y, y + 0.03, 0.0, 0.008)
        base.box(1.46, 1.53, y, y + 0.03, 0.0, 0.008)
    return it


def floor_lamp():
    it = Item("floor_lamp", 1, 1)
    metal = it.part("detail", "metal")
    shade = it.part("accent", "fabric")
    glow = it.part("glow", "glass")
    metal.cyl(0, 0, 0.0, 0.035, 0.20, 0.19)                  # weighted base
    metal.cyl(0, 0, 0.035, 0.06, 0.06, 0.03)
    metal.cyl(0, 0, 0.06, 1.42, 0.016, sides=16)             # pole
    glow.cyl(0, 0, 1.36, 1.52, 0.06, 0.05)                   # the bulb
    shade.shell(0, 0, 1.34, 1.80, 0.30, 0.20, t=0.012)       # open drum shade
    return it


def tv_unit():
    it = Item("tv_unit", 2, 1)
    cab = it.part("body", "wood")
    fronts = it.part("detail", "wood")
    tv = it.part("accent", "plastic")
    screen = it.part("glow", "glass")
    legs(it.part("detail", "metal"), -0.90, 0.90, -0.34, 0.34, h=0.12, r=0.025, taper=1.0)
    cab.box(-0.96, 0.96, -0.40, 0.40, 0.12, 0.56)            # cabinet
    fronts.box(-0.92, -0.01, -0.43, -0.40, 0.16, 0.52)       # drawer fronts
    fronts.box(0.01, 0.92, -0.43, -0.40, 0.16, 0.52)
    tv.box(-0.22, 0.22, -0.10, 0.12, 0.56, 0.58)             # stand plate
    tv.box(-0.03, 0.03, 0.02, 0.07, 0.58, 0.74)              # neck
    tv.box(-0.76, 0.76, 0.0, 0.05, 0.70, 1.54)               # thin bezel
    tv.box(-0.40, 0.40, 0.05, 0.10, 0.82, 1.40)              # the back
    screen.box(-0.735, 0.735, -0.006, 0.0, 0.725, 1.515)     # screen
    return it


def ac_unit():
    it = Item("ac_unit", 2, 1, kind="wall", frames=2)
    body = it.part("body", "plastic", soft=True)
    flap = it.part("accent", "plastic")
    det = it.part("detail", "plastic")
    body.box(-0.70, 0.70, -0.30, 0.0, 2.24, 2.62)            # casing
    flap.tilted_box(-0.64, 0.64, -0.33, -0.27, 2.25, 2.31, -0.03)   # louvre
    for k in range(5):                                       # top intake slots
        x = -0.50 + k * 0.21
        det.box(x, x + 0.16, -0.24, -0.06, 2.60, 2.63)
    det.box(0.44, 0.58, -0.32, -0.29, 2.48, 2.53)            # display
    return it


def window():
    it = Item("window", 2, 1, kind="wall", frames=2)
    frame = it.part("body", "paint")
    glass = it.part("glow", "glass")
    sill = it.part("detail", "wood")
    rod = it.part("detail", "metal")
    curtains = it.part("accent", "fabric")
    glass.box(-0.72, 0.72, -0.03, -0.02, 0.92, 2.22)         # the glass: sky
    frame.box(-0.80, 0.80, -0.10, 0.02, 2.20, 2.30)          # frame
    frame.box(-0.80, 0.80, -0.10, 0.02, 0.88, 0.94)
    frame.box(-0.80, -0.72, -0.10, 0.02, 0.94, 2.20)
    frame.box(0.72, 0.80, -0.10, 0.02, 0.94, 2.20)
    frame.box(-0.025, 0.025, -0.08, -0.02, 0.94, 2.20)       # mullion
    frame.box(-0.72, 0.72, -0.075, -0.025, 1.62, 1.67)       # transom
    sill.box(-0.88, 0.88, -0.20, 0.02, 0.84, 0.89)           # sill
    rod.cylx(-1.06, 1.06, -0.18, 2.44, 0.014)                # curtain rod
    rod.cyl(-1.06, -0.18, 2.42, 2.46, 0.022, sides=12)       # finials
    rod.cyl(1.06, -0.18, 2.42, 2.46, 0.022, sides=12)

    def curtain(x0, x1, folds):
        def at(u, v):
            # folds deepen toward the hem
            amp = 0.025 + 0.02 * (1 - v)
            return (x0 + (x1 - x0) * u,
                    -0.18 + amp * math.sin(u * folds * 2 * math.pi),
                    0.66 + (2.42 - 0.66) * v)
        curtains.sheet(at, folds * 8, 12)

    curtain(-1.04, -0.78, 3)
    curtain(0.78, 1.04, 3)
    return it


def picture():
    it = Item("picture", 1, 1, kind="wall", frames=2)
    frame = it.part("body", "wood")
    paper = it.part("accent", "paper")
    ink = it.part("detail", "paper")
    frame.box(-0.36, 0.36, -0.05, 0.0, 1.30, 1.34)           # frame rails
    frame.box(-0.36, 0.36, -0.05, 0.0, 1.82, 1.86)
    frame.box(-0.36, -0.32, -0.05, 0.0, 1.34, 1.82)
    frame.box(0.32, 0.36, -0.05, 0.0, 1.34, 1.82)
    paper.box(-0.32, 0.32, -0.03, -0.01, 1.34, 1.82)         # mount and print
    ink.box(-0.22, 0.02, -0.035, -0.029, 1.42, 1.58)         # its shapes
    ink.box(0.06, 0.20, -0.035, -0.029, 1.42, 1.68)
    ink.box(0.08, 0.18, -0.035, -0.029, 1.70, 1.76)
    return it


def wall_lamp():
    it = Item("wall_lamp", 1, 1, kind="wall", frames=2)
    shade = it.part("accent", "fabric")
    metal = it.part("detail", "metal")
    glow = it.part("glow", "glass")
    metal.box(-0.07, 0.07, -0.03, 0.0, 1.68, 1.94)           # back plate
    metal.box(-0.015, 0.015, -0.32, -0.03, 1.79, 1.82)       # arm
    glow.cyl(0, -0.34, 1.80, 1.90, 0.035, 0.03)              # the bulb
    shade.shell(0, -0.34, 1.78, 2.06, 0.10, 0.17, t=0.008)   # up-light shade
    return it


def ceiling_fan():
    it = Item("ceiling_fan", 1, 1, kind="ceiling", frames=6, step=15)
    body = it.part("body", "metal")
    blades = it.part("accent", "wood")
    rod = it.part("detail", "metal")
    glow = it.part("glow", "glass")
    rod.cyl(0, 0, 2.58, 3.0, 0.016, sides=12)                # down rod
    body.cyl(0, 0, 2.95, 3.0, 0.10, 0.09)                    # canopy
    body.cyl(0, 0, 2.46, 2.60, 0.16, 0.12)                   # motor
    glow.cyl(0, 0, 2.36, 2.46, 0.10, 0.14)                   # light bowl
    for a in range(4):                                       # four blades
        ang = a * math.pi / 2
        c, s = math.cos(ang), math.sin(ang)
        r0, r1, w = 0.15, 0.86, 0.085
        corners = []
        for z in (2.488, 2.512):
            for rr, t in ((r0, -w * 0.8), (r1, -w), (r1, w), (r0, w * 0.8)):
                corners.append((rr * c - t * s, rr * s + t * c, z))
        blades._quad_box(corners)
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
