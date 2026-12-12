"""Model the room shell (floor slab, two walls, skirting) and render it as
image layers, with the same camera, sun and sky as the furniture.

usage (from the project folder):
    "<blender>" --background --factory-startup --python blender/render_shell.py -- [--quick]

writes art/render/shell/<layer>.webp, each covering the RoomShell artboard
(900 x 760, the stage origin at 30, 500) at SCALE pixels per unit:

    walls          the whole room; Rive tints it with the wall color
    floor_plain    the floor and slab, one per pattern, over the walls,
    floor_planks   tinted with the floor color
    floor_tiles
    trim           the skirting boards, white (only the night tints them)

Room: 6 x 6 tiles, the floor top at z = 0 on a slab 0.30 deep. The walls
stand on x = 0 (screen left) and y = 6 (screen right), 3 high, 0.22 thick,
outside the floor.
"""
import math
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)

import bmesh                                           # noqa: E402
import bpy                                             # noqa: E402
from mathutils import Vector                           # noqa: E402

import render_items as R                               # noqa: E402  (camera, light, surfaces)

N = 6
WALL_H = 3.0
WALL_T = 0.22
SLAB = 0.30
SKIRT_H = 0.12
SKIRT_T = 0.025
CANVAS = (-30, -500, 900, 760)      # x, y, w, h in stage units


def mesh_object(name, bm, mat, smooth=False):
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(mat)
    if smooth:
        mesh.shade_smooth()
    ob = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def box(bm, x0, x1, y0, y1, z0, z1, tone=None, layer=None):
    v = [bm.verts.new(p) for p in (
        (x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0),
        (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1))]
    for f in ((0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4),
              (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)):
        face = bm.faces.new([v[i] for i in f])
        if layer is not None:
            for loop in face.loops:
                loop[layer] = (tone, tone, tone, 1.0)


def bevelled(ob, width, segments=2):
    mod = ob.modifiers.new("Bevel", "BEVEL")
    mod.width = width
    mod.segments = segments
    mod.limit_method = "ANGLE"
    mod.use_clamp_overlap = True
    mod.harden_normals = True
    ob.data.shade_smooth()
    return ob


def toned(name, base_fn):
    """A material whose albedo is base_fn's output times the 'tone' color
    attribute (one grey per board or tile)."""
    m = bpy.data.materials.new(name)
    nt, bsdf = R._principled(m)
    attr = nt.nodes.new("ShaderNodeAttribute")
    attr.attribute_name = "tone"
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.blend_type = "MULTIPLY"
    mix.inputs["Factor"].default_value = 1.0
    nt.links.new(base_fn(nt, bsdf), mix.inputs["A"])
    nt.links.new(attr.outputs["Color"], mix.inputs["B"])
    nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
    return m


def wood_albedo(nt, bsdf):
    # the same grain as the furniture's wood, along the boards (Y)
    coord = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    mp.inputs["Scale"].default_value = (7.0, 0.5, 7.0)
    nt.links.new(coord.outputs["Object"], mp.inputs["Vector"])
    streak = nt.nodes.new("ShaderNodeTexNoise")
    streak.inputs["Scale"].default_value = 3.0
    streak.inputs["Detail"].default_value = 8.0
    nt.links.new(mp.outputs["Vector"], streak.inputs["Vector"])
    bsdf.inputs["Roughness"].default_value = 0.4
    bsdf.inputs["Coat Weight"].default_value = 0.25
    R._bump(nt, bsdf, streak.outputs["Fac"], 0.04, 0.002)
    return R._ramp(nt, streak.outputs["Fac"], 0.62, 0.92)


def stone_albedo(nt, bsdf):
    veins = R._noise(nt, 6, 8, 0.6)
    bsdf.inputs["Roughness"].default_value = 0.18
    bsdf.inputs["Coat Weight"].default_value = 0.5
    return R._ramp(nt, veins.outputs["Fac"], 0.84, 0.95)


def build():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    R.setup_surfaces()
    plaster = bpy.data.materials.new("plaster")
    nt, bsdf = R._principled(plaster)
    grain = R._noise(nt, 60, 6, 0.7)
    nt.links.new(R._ramp(nt, grain.outputs["Fac"], 0.86, 0.92), bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.9
    R._bump(nt, bsdf, grain.outputs["Fac"], 0.08, 0.003)
    paint = R.items.material("paint")
    rng = random.Random(11)

    # walls: left on x = 0, right on y = N, meeting in a corner block
    bm = bmesh.new()
    box(bm, -WALL_T, 0, 0, N, -SLAB, WALL_H)
    box(bm, 0, N, N, N + WALL_T, -SLAB, WALL_H)
    box(bm, -WALL_T, 0, N, N + WALL_T, -SLAB, WALL_H)
    walls = bevelled(mesh_object("walls", bm, plaster), 0.006)

    # skirting boards on the inner faces
    bm = bmesh.new()
    box(bm, 0, SKIRT_T, 0, N, 0, SKIRT_H)
    box(bm, 0, N, N - SKIRT_T, N, 0, SKIRT_H)
    trim = bevelled(mesh_object("trim", bm, paint), 0.006)

    floors = {}
    # plain: one smooth slab
    bm = bmesh.new()
    box(bm, 0, N, 0, N, -SLAB, 0)
    floors["floor_plain"] = [bevelled(mesh_object("floor_plain", bm, R.items.material("paint")), 0.01)]

    # planks along Y, 16 rows, staggered joints, a grey per board
    planks_mat = toned("planks", wood_albedo)
    bm = bmesh.new()
    tone = bm.loops.layers.color.new("tone")
    rows = 16
    pw = N / rows
    for i in range(rows):
        y = -rng.uniform(0.2, 1.8)
        while y < N:
            length = rng.uniform(1.4, 2.6)
            y0, y1 = max(0.0, y), min(N, y + length)
            if y1 - y0 > 0.05:
                box(bm, i * pw + 0.004, (i + 1) * pw - 0.004, y0 + 0.004, y1 - 0.004,
                    -0.03, 0.0, rng.uniform(0.80, 1.0), tone)
            y += length
    planks = bevelled(mesh_object("floor_planks", bm, planks_mat), 0.006)
    bm = bmesh.new()
    box(bm, 0, N, 0, N, -SLAB, -0.03)
    under = bevelled(mesh_object("floor_planks_slab", bm, R.items.material("wood")), 0.01)
    floors["floor_planks"] = [planks, under]

    # tiles: half-tile squares in a soft checker, set in grout
    tiles_mat = toned("tiles", stone_albedo)
    bm = bmesh.new()
    tone = bm.loops.layers.color.new("tone")
    k = 12
    tw = N / k
    for i in range(k):
        for j in range(k):
            shade = 1.0 if (i + j) % 2 == 0 else 0.80
            box(bm, i * tw + 0.007, (i + 1) * tw - 0.007, j * tw + 0.007, (j + 1) * tw - 0.007,
                -0.02, 0.0, shade * rng.uniform(0.96, 1.0), tone)
    tiles = bevelled(mesh_object("floor_tiles", bm, tiles_mat), 0.005)
    bm = bmesh.new()
    box(bm, 0, N, 0, N, -SLAB, -0.012)
    grout = bevelled(mesh_object("floor_tiles_grout", bm, R.items.material("paper")), 0.01)
    floors["floor_tiles"] = [tiles, grout]
    return walls, trim, floors


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    quick = "--quick" in argv
    walls, trim, floors = build()
    cam_ob = R.setup_scene()
    sc = bpy.context.scene
    vx, vy, vw, vh = CANVAS
    sc.render.resolution_x = round(vw * R.SCALE)
    sc.render.resolution_y = round(vh * R.SCALE)
    cam_ob.data.ortho_scale = max(vw, vh) / R.UNIT
    cx, cy = vx + vw / 2, vy + vh / 2
    cam_ob.location = R.RIGHT * (cx / R.UNIT) - R.UP * (cy / R.UNIT) + R.TOWARD * 25
    sc.cycles.samples = 24 if quick else R.SAMPLES
    out_dir = os.path.join(ROOT, "art", "render", "shell")
    os.makedirs(out_dir, exist_ok=True)

    every = [walls, trim] + [ob for obs in floors.values() for ob in obs]

    def shoot(name, show, keep):
        for ob in every:
            ob.hide_render = ob not in show
            ob.is_holdout = ob in show and ob not in keep
        sc.render.filepath = os.path.join(out_dir, name + ".webp")
        bpy.ops.render.render(write_still=True)
        print("RENDER shell", name, flush=True)

    plain = floors["floor_plain"]
    shoot("walls", [walls, trim] + plain, [walls, trim] + plain)
    for name, obs in floors.items():
        shoot(name, [walls, trim] + obs, obs)
    shoot("trim", [walls, trim] + plain, [trim])
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "render_shell.blend"))


main()
