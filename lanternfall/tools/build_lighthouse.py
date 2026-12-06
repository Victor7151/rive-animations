"""Builds the Lanternfall lighthouse in Blender and exports it as glTF.

Run headless:
    blender --background --factory-startup --python tools/build_lighthouse.py -- <out_dir>

Writes <out_dir>/lighthouse.blend, lighthouse.glb and two preview renders.
Units are metres, Z up in Blender (the export converts to Y up). The tower
stands on the world origin; the door faces -Y (the front view), the keeper's
cottage sits on +X. Objects are named for the runtime: Tower, Door, Windows,
Gallery, LanternRoom, Glass, Lens, Cap, Cottage, Headland.
"""
import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Vector

random.seed(7)
OUT = sys.argv[sys.argv.index('--') + 1] if '--' in sys.argv else os.getcwd()

# ------------------------------------------------------------------ scene
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
scene.unit_settings.system = 'METRIC'
scene.unit_settings.scale_length = 1.0

# ------------------------------------------------------------------ materials
def material(name, color, rough, metal=0.0, emit=None, strength=0.0, alpha=1.0):
    m = bpy.data.materials.new(name)
    if hasattr(m, 'use_nodes') and not m.use_nodes:
        m.use_nodes = True
    bsdf = m.node_tree.nodes.get('Principled BSDF')
    c = tuple(int(color[i:i + 2], 16) / 255 for i in (0, 2, 4))
    # sRGB hex -> linear for the shader
    lin = tuple(((v + 0.055) / 1.055) ** 2.4 if v > 0.04045 else v / 12.92 for v in c)
    bsdf.inputs['Base Color'].default_value = (*lin, 1.0)
    bsdf.inputs['Roughness'].default_value = rough
    bsdf.inputs['Metallic'].default_value = metal
    if emit:
        e = tuple(int(emit[i:i + 2], 16) / 255 for i in (0, 2, 4))
        el = tuple(((v + 0.055) / 1.055) ** 2.4 if v > 0.04045 else v / 12.92 for v in e)
        bsdf.inputs['Emission Color'].default_value = (*el, 1.0)
        bsdf.inputs['Emission Strength'].default_value = strength
    if alpha < 1.0:
        bsdf.inputs['Alpha'].default_value = alpha
        m.blend_method = 'BLEND' if hasattr(m, 'blend_method') else None
    m.diffuse_color = (*lin, alpha)
    return m

M = {
    'StoneDark': material('StoneDark', '2A2C30', 0.9),
    'StoneLight': material('StoneLight', 'C9C0A8', 0.85),
    'StoneBase': material('StoneBase', '8C8677', 0.92),
    'Iron': material('Iron', '1C1F22', 0.55, 0.8),
    'Glass': material('Glass', '22343A', 0.08, 0.0, alpha=0.35),
    'Lamp': material('Lamp', 'FFD58E', 0.3, 0.0, 'FFB54A', 6.0),
    'WindowLit': material('WindowLit', 'F2B864', 0.5, 0.0, 'E9A54A', 2.5),
    'Wood': material('Wood', '4A3424', 0.8),
    'Cottage': material('Cottage', '7E7868', 0.9),
    'Slate': material('Slate', '39414A', 0.7),
    'Rock': material('Rock', '4A4A44', 0.95),
    'Moss': material('Moss', '5B5E3C', 0.95),
}

# ------------------------------------------------------------------ helpers
def new_object(name, bm, mats):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for m in mats:
        me.materials.append(M[m])
    ob = bpy.data.objects.new(name, me)
    scene.collection.objects.link(ob)
    return ob


def lathe(name, profile, sides, mats, seg_mat=None, cap_bottom=True, cap_top=True, smooth=True, phase=0.0):
    """Revolve a (radius, z) profile around Z. seg_mat[i] is the material
    index of the faces between profile points i and i+1."""
    bm = bmesh.new()
    rings = []
    for r, z in profile:
        ring = []
        for s in range(sides):
            a = 2 * math.pi * s / sides + phase
            ring.append(bm.verts.new((r * math.cos(a), r * math.sin(a), z)))
        rings.append(ring)
    for i in range(len(rings) - 1):
        for s in range(sides):
            f = bm.faces.new((rings[i][s], rings[i][(s + 1) % sides],
                              rings[i + 1][(s + 1) % sides], rings[i + 1][s]))
            f.material_index = seg_mat[i] if seg_mat else 0
            f.smooth = smooth
    if cap_bottom and profile[0][0] > 1e-4:
        f = bm.faces.new(list(reversed(rings[0])))
        f.material_index = seg_mat[0] if seg_mat else 0
    if cap_top and profile[-1][0] > 1e-4:
        f = bm.faces.new(rings[-1])
        f.material_index = seg_mat[-1] if seg_mat else 0
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_object(name, bm, mats)


def box(name, size, loc, mat, rot_z=0.0, bevel=0.0):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=1, affect='EDGES')
    ob = new_object(name, bm, [mat])
    ob.location = loc
    ob.rotation_euler = (0, 0, rot_z)
    return ob


def torus(name, major, minor, z, mat, seg=40):
    bpy.ops.mesh.primitive_torus_add(major_radius=major, minor_radius=minor,
                                     major_segments=seg, minor_segments=6, location=(0, 0, z))
    ob = bpy.context.active_object
    ob.name = name
    ob.data.materials.append(M[mat])
    for p in ob.data.polygons:
        p.use_smooth = True
    return ob


def join(name, objs):
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    ob = bpy.context.active_object
    ob.name = name
    ob.data.name = name
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    # Merge duplicate material slots left by the join.
    bpy.ops.object.material_slot_remove_unused()
    return ob


def set_origin(ob, point):
    """Move the object's origin to a world point without moving its mesh."""
    offset = Vector(point) - ob.location
    ob.data.transform(__import__('mathutils').Matrix.Translation(-offset))
    ob.location = Vector(point)

# ------------------------------------------------------------------ dimensions
BASE_Z = 0.6      # top of the plinth
TOP_Z = 19.0      # top of the tower shaft
R_BASE = 2.45
R_TOP = 1.62


def tower_r(z):
    t = (z - BASE_Z) / (TOP_Z - BASE_Z)
    return R_BASE + (R_TOP - R_BASE) * t

# ------------------------------------------------------------------ headland
def headland():
    bm = bmesh.new()
    sides = 22
    levels = [(-4.0, 1.10), (-1.6, 1.0), (-0.35, 0.93), (0.0, 0.86)]
    noise = [0.75 + 0.45 * random.random() for _ in range(sides)]
    rings = []
    for z, k in levels:
        ring = []
        for s in range(sides):
            a = 2 * math.pi * s / sides
            # an elongated, lumpy slab, longer toward the cottage side (+X)
            rx = 7.6 if math.cos(a) > 0 else 5.4
            ry = 5.6
            n = noise[s] * (1.0 + 0.12 * (random.random() - 0.5))
            r = k * n
            ring.append(bm.verts.new((math.cos(a) * rx * r + 1.6, math.sin(a) * ry * r,
                                      z + (random.random() - 0.5) * (0.25 if z < 0 else 0.08))))
        rings.append(ring)
    for i in range(len(rings) - 1):
        for s in range(sides):
            f = bm.faces.new((rings[i][s], rings[i][(s + 1) % sides],
                              rings[i + 1][(s + 1) % sides], rings[i + 1][s]))
            f.material_index = 0
    top = bm.faces.new(rings[-1])
    top.material_index = 1
    bmesh.ops.triangulate(bm, faces=[top])
    bm.faces.new(list(reversed(rings[0])))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    parts = [new_object('HeadlandSlab', bm, ['Rock', 'Moss'])]
    # loose boulders at the foot
    for i in range(7):
        a = random.uniform(0, 2 * math.pi)
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=1.0,
                                              location=(1.6 + math.cos(a) * random.uniform(5.5, 7.5),
                                                        math.sin(a) * random.uniform(4.0, 5.6),
                                                        random.uniform(-1.4, -0.4)))
        b = bpy.context.active_object
        b.scale = (random.uniform(0.7, 1.5), random.uniform(0.6, 1.2), random.uniform(0.5, 0.9))
        b.rotation_euler = (random.random(), random.random(), random.random())
        for v in b.data.vertices:
            v.co *= random.uniform(0.85, 1.15)
        b.data.materials.append(M['Rock'])
        parts.append(b)
    return join('Headland', parts)

# ------------------------------------------------------------------ tower
def tower():
    # Plinth and banded shaft: dark, cream, dark, cream, dark (bottom to top).
    bands = [BASE_Z, 4.6, 8.3, 11.8, 15.4, TOP_Z]
    prof = [(R_BASE + 0.45, 0.0), (R_BASE + 0.45, 0.45), (R_BASE + 0.2, BASE_Z)]
    seg = [2, 2]
    for i in range(len(bands) - 1):
        z0, z1 = bands[i], bands[i + 1]
        n = 3
        for k in range(n):
            z = z0 + (z1 - z0) * k / n
            prof.append((tower_r(z), z))
            seg.append(0 if i % 2 == 0 else 1)
    prof.append((tower_r(TOP_Z), TOP_Z))
    # corbel: a stepped flare carrying the gallery
    prof += [(R_TOP + 0.08, TOP_Z + 0.15), (R_TOP + 0.3, TOP_Z + 0.55),
             (R_TOP + 0.55, TOP_Z + 0.85), (2.45, 20.0)]
    # Material per segment, from its mid height: plinth, then the bands.
    seg = []
    for i in range(len(prof) - 1):
        zm = (prof[i][1] + prof[i + 1][1]) / 2
        if zm < BASE_Z:
            seg.append(2)
        elif zm >= TOP_Z:
            seg.append(0)
        else:
            band = max(k for k in range(len(bands) - 1) if zm >= bands[k])
            seg.append(0 if band % 2 == 0 else 1)
    t = lathe('TowerShaft', prof, 28, ['StoneDark', 'StoneLight', 'StoneBase'], seg)
    # thin moulding rings between bands
    rings = []
    for z in bands[1:-1]:
        rings.append(torus(f'Band{z}', tower_r(z) + 0.02, 0.04, z, 'StoneDark', seg=28))
    return join('Tower', [t] + rings)

# ------------------------------------------------------------------ windows and door
def on_tower(angle_deg, z, out):
    a = math.radians(angle_deg)
    r = tower_r(z) + out
    return Vector((math.cos(a) * r, math.sin(a) * r, z)), a + math.pi / 2


def windows_and_frames():
    panes, frames = [], []
    # front column (angle -90 = -Y) plus a spiral round the sides
    spots = [(-90, 6.5), (-90, 10.2), (-90, 13.9), (-20, 8.4), (-160, 12.0), (160, 16.6), (40, 15.0), (110, 5.4)]
    for i, (ang, z) in enumerate(spots):
        p, rot = on_tower(ang, z, 0.0)
        frames.append(box(f'WinFrame{i}', (0.66, 0.16, 1.05), p, 'StoneLight', rot))
        sill_p, _ = on_tower(ang, z - 0.55, 0.06)
        frames.append(box(f'WinSill{i}', (0.8, 0.22, 0.1), sill_p, 'StoneLight', rot))
        pane_p, _ = on_tower(ang, z, 0.045)
        panes.append(box(f'Pane{i}', (0.44, 0.12, 0.8), pane_p, 'WindowLit', rot))
        # a little arch on top of each pane
        arch_p, _ = on_tower(ang, z + 0.4, 0.045)
        bpy.ops.mesh.primitive_cylinder_add(vertices=10, radius=0.22, depth=0.12, location=arch_p,
                                            rotation=(math.pi / 2, 0, rot))
        arch = bpy.context.active_object
        arch.data.materials.append(M['WindowLit'])
        panes.append(arch)
    # cottage window (front, -Y face)
    panes.append(box('CottagePane', (0.75, 0.1, 0.95), (4.7, -2.28, 1.65), 'WindowLit'))
    frames.append(box('CottageWinFrame', (0.95, 0.12, 1.15), (4.7, -2.24, 1.65), 'Wood'))
    return join('Windows', panes), frames


def door():
    parts = []
    p, rot = on_tower(-90, BASE_Z + 1.15, 0.05)
    parts.append(box('DoorFrame', (1.55, 0.3, 2.5), p, 'StoneLight', rot))
    p2, _ = on_tower(-90, BASE_Z + 1.05, 0.15)
    parts.append(box('DoorLeaf', (1.05, 0.2, 2.1), p2, 'Wood', rot, bevel=0.02))
    # two steps in front of the door
    parts.append(box('Step1', (1.9, 0.7, 0.3), (0, -R_BASE - 0.75, 0.45), 'StoneBase'))
    parts.append(box('Step2', (2.2, 0.75, 0.3), (0, -R_BASE - 1.25, 0.15), 'StoneBase'))
    return join('Door', parts)

# ------------------------------------------------------------------ gallery
def gallery():
    parts = [lathe('Deck', [(1.6, 20.0), (2.55, 20.0), (2.55, 20.25), (1.6, 20.25)], 32, ['Iron'], smooth=False)]
    posts = 30
    for i in range(posts):
        a = 2 * math.pi * i / posts
        parts.append(box(f'Post{i}', (0.05, 0.05, 1.0), (math.cos(a) * 2.42, math.sin(a) * 2.42, 20.75), 'Iron'))
    parts.append(torus('TopRail', 2.42, 0.045, 21.25, 'Iron'))
    parts.append(torus('MidRail', 2.42, 0.025, 20.75, 'Iron'))
    return join('Gallery', parts)

# ------------------------------------------------------------------ lantern room
LANTERN_Z0 = 21.35
LANTERN_Z1 = 23.25


def lantern_room():
    parts = []
    # watch room under the glass
    parts.append(lathe('WatchRoom', [(1.5, 20.25), (1.5, LANTERN_Z0 - 0.1), (1.58, LANTERN_Z0 - 0.1),
                                     (1.58, LANTERN_Z0)], 16, ['Iron'], smooth=False))
    # glazing bars: 8 uprights and a diamond lattice of helical bars
    up = 8
    for i in range(up):
        a = 2 * math.pi * i / up
        parts.append(box(f'Mullion{i}', (0.07, 0.07, LANTERN_Z1 - LANTERN_Z0),
                         (math.cos(a) * 1.36, math.sin(a) * 1.36, (LANTERN_Z0 + LANTERN_Z1) / 2), 'Iron', a))
    h = LANTERN_Z1 - LANTERN_Z0
    for direction in (1, -1):
        for i in range(up):
            a0 = 2 * math.pi * i / up
            steps = 6
            pts = []
            for k in range(steps + 1):
                t = k / steps
                a = a0 + direction * t * (2 * math.pi / up) * 1.0
                pts.append(Vector((math.cos(a) * 1.355, math.sin(a) * 1.355, LANTERN_Z0 + t * h)))
            for k in range(steps):
                a_mid = (pts[k] + pts[k + 1]) / 2
                d = pts[k + 1] - pts[k]
                b = box(f'Lattice{direction}{i}{k}', (0.03, 0.03, d.length), a_mid, 'Iron')
                b.rotation_mode = 'QUATERNION'
                b.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(d)
                parts.append(b)
    parts.append(torus('SillRing', 1.38, 0.06, LANTERN_Z0, 'Iron', seg=24))
    parts.append(torus('HeadRing', 1.38, 0.07, LANTERN_Z1, 'Iron', seg=24))
    room = join('LanternRoom', parts)
    glass = lathe('Glass', [(1.33, LANTERN_Z0), (1.33, LANTERN_Z1)], 16, ['Glass'],
                  cap_bottom=False, cap_top=False, smooth=False)
    return room, glass


def lens():
    # A faceted Fresnel stack: a barrel of glowing bands, origin on the axis
    # so the runtime can spin it about its own Z (glTF Y).
    zc = (LANTERN_Z0 + LANTERN_Z1) / 2
    prof = [(0.0, zc - 0.62), (0.36, zc - 0.6), (0.5, zc - 0.4), (0.56, zc - 0.15),
            (0.58, zc), (0.56, zc + 0.15), (0.5, zc + 0.4), (0.36, zc + 0.6), (0.0, zc + 0.62)]
    ob = lathe('Lens', prof, 12, ['Lamp'], cap_bottom=False, cap_top=False, smooth=False)
    set_origin(ob, (0, 0, zc))
    # pedestal
    ped = lathe('LensPedestal', [(0.22, LANTERN_Z0 - 0.1), (0.22, zc - 0.6)], 10, ['Iron'])
    return ob, ped

# ------------------------------------------------------------------ cap
def cap():
    z0 = LANTERN_Z1
    prof = [(1.62, z0), (1.62, z0 + 0.12), (1.5, z0 + 0.14)]
    for k in range(1, 9):
        t = k / 8
        prof.append((1.5 * math.cos(t * math.pi / 2), z0 + 0.14 + 1.05 * math.sin(t * math.pi / 2)))
    parts = [lathe('Dome', prof, 24, ['Iron'], cap_top=False)]
    bpy.ops.mesh.primitive_uv_sphere_add(segments=12, ring_count=8, radius=0.24, location=(0, 0, z0 + 1.38))
    ball = bpy.context.active_object
    ball.data.materials.append(M['Iron'])
    for p in ball.data.polygons:
        p.use_smooth = True
    parts.append(ball)
    parts.append(lathe('VaneRod', [(0.035, z0 + 1.5), (0.035, z0 + 2.45)], 6, ['Iron'], smooth=False))
    parts.append(box('VaneArrow', (1.0, 0.04, 0.1), (0.0, 0.0, z0 + 2.25), 'Iron', 0.6))
    parts.append(box('VaneTail', (0.06, 0.32, 0.3), (0.0, 0.0, z0 + 2.25), 'Iron', 0.6))
    parts.append(box('VaneNS', (0.04, 0.7, 0.04), (0, 0, z0 + 2.0), 'Iron'))
    parts.append(box('VaneEW', (0.7, 0.04, 0.04), (0, 0, z0 + 2.0), 'Iron'))
    # a small vent ring under the ball
    parts.append(lathe('Vent', [(0.32, z0 + 1.1), (0.32, z0 + 1.2), (0.2, z0 + 1.26)], 12, ['Iron'], smooth=False))
    return join('Cap', parts)

# ------------------------------------------------------------------ cottage
def cottage(frames):
    parts = list(frames)
    x0, x1, y0, y1, h = 1.9, 7.5, -2.2, 2.2, 3.1
    parts.append(box('Walls', (x1 - x0, y1 - y0, h), ((x0 + x1) / 2, 0, h / 2), 'Cottage'))
    # quoins: lighter corner stones
    for x in (x1,):
        for y in (y0, y1):
            parts.append(box(f'Quoin{x}{y}', (0.34, 0.34, h), (x - 0.15, y + (0.15 if y < 0 else -0.15), h / 2), 'StoneBase'))
    # gable roof, ridge along X, with an overhang
    bm = bmesh.new()
    o = 0.3
    ridge = h + 1.9
    xa, xb = x0 - 0.1, x1 + o
    v = [bm.verts.new(c) for c in [
        (xa, y0 - o, h - 0.15), (xb, y0 - o, h - 0.15), (xb, 0, ridge), (xa, 0, ridge),
        (xa, y1 + o, h - 0.15), (xb, y1 + o, h - 0.15)]]
    bm.faces.new((v[0], v[1], v[2], v[3]))
    bm.faces.new((v[3], v[2], v[5], v[4]))
    bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=0.18)
    parts.append(new_object('Roof', bm, ['Slate']))
    # gable end walls (triangles) at both ends
    for x, name in ((x1, 'GableE'), (x0 + 0.02, 'GableW')):
        bm = bmesh.new()
        tri = [bm.verts.new(c) for c in [(x, y0, h), (x, y1, h), (x, 0, ridge - 0.05)]]
        bm.faces.new(tri)
        bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=0.1)
        parts.append(new_object(name, bm, ['Cottage']))
    # chimney on the far gable
    parts.append(box('Chimney', (0.7, 0.75, 2.4), (x1 - 0.6, 1.1, ridge - 0.3), 'StoneBase'))
    parts.append(box('ChimneyCap', (0.85, 0.9, 0.15), (x1 - 0.6, 1.1, ridge + 0.95), 'StoneDark'))
    for dx in (-0.15, 0.15):
        parts.append(lathe(f'Pot{dx}', [(0.1, ridge + 1.0), (0.1, ridge + 1.35)], 8,
                           ['StoneDark'], smooth=False))
        parts[-1].location.x = x1 - 0.6 + dx
        parts[-1].location.y = 1.1
    return join('Cottage', parts)

# ------------------------------------------------------------------ build
head = headland()
tw = tower()
win, frames = windows_and_frames()
# window frames belong to the tower (stone), the cottage frame to the cottage
tower_frames = [f for f in frames if not f.name.startswith('CottageWin')]
cottage_frames = [f for f in frames if f.name.startswith('CottageWin')]
tw = join('Tower', [tw] + tower_frames)
dr = door()
gal = gallery()
room, glass = lantern_room()
ln, ped = lens()
room = join('LanternRoom', [room, ped])
cp = cap()
ct = cottage(cottage_frames)

objects = [tw, dr, win, gal, room, glass, ln, cp, ct, head]
tris = 0
for ob in objects:
    ob.data.calc_loop_triangles()
    tris += len(ob.data.loop_triangles)
    print(f'  {ob.name:12s} {len(ob.data.loop_triangles):6d} tris  materials: '
          f'{", ".join(m.name for m in ob.data.materials)}')
print(f'  total        {tris:6d} tris')

# ------------------------------------------------------------------ export
for ob in bpy.data.objects:
    ob.select_set(ob in objects)
glb = os.path.join(OUT, 'lighthouse.glb')
bpy.ops.export_scene.gltf(filepath=glb, export_format='GLB', use_selection=True,
                          export_yup=True, export_apply=True, export_animations=False,
                          export_cameras=False, export_lights=False)
print('wrote', glb, os.path.getsize(glb), 'bytes')

# ------------------------------------------------------------------ previews
scene.render.engine = 'BLENDER_WORKBENCH'
scene.display.shading.light = 'STUDIO'
scene.display.shading.color_type = 'MATERIAL'
scene.display.shading.show_cavity = True
scene.display.shading.show_shadows = True
scene.render.film_transparent = False
scene.world = bpy.data.worlds.new('Grey') if scene.world is None else scene.world
scene.display.shading.background_type = 'VIEWPORT' if hasattr(scene.display.shading, 'background_type') else None
scene.render.resolution_x = 900
scene.render.resolution_y = 1200

cam_data = bpy.data.cameras.new('Cam')
cam = bpy.data.objects.new('Cam', cam_data)
scene.collection.objects.link(cam)
scene.camera = cam

def shot(path, loc, target, ortho=None, res=(900, 1200)):
    scene.render.resolution_x, scene.render.resolution_y = res
    cam.location = loc
    d = Vector(target) - Vector(loc)
    cam.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()
    if ortho:
        cam_data.type = 'ORTHO'
        cam_data.ortho_scale = ortho
    else:
        cam_data.type = 'PERSP'
        cam_data.lens = 50
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)

shot(os.path.join(OUT, 'preview_front.png'), (0, -60, 12.5), (0, 0, 12.5), ortho=30)
shot(os.path.join(OUT, 'preview_34.png'), (-38, -46, 22), (1.5, 0, 12), res=(1000, 1200))

bpy.data.objects.remove(cam)
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, 'lighthouse.blend'))
print('done')
