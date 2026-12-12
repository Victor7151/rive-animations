"""Model the catalog and render every item as isometric image layers.

usage (from the project folder):
    "<blender>" --background --factory-startup --python blender/render_items.py -- [--quick] [item ...]

writes
    art/render/<item>/r<k>_<part>.webp   one image per view k and part
    art/manifest.json                    footprint, height, parts, canvas,
                                         pivot, frames and layers per item
    blender/render.blend                 the last scene, for inspection

How an item becomes layers
  The item is rendered with Cycles through a true isometric orthographic
  camera (60, 0, 45), 100 stage units per tile, at SCALE image pixels per
  stage unit. Every surface has a neutral (near white) albedo; Rive multiplies
  each layer by its part's color, so lighting, grain and weave survive any
  recolor.

  - The base layer is the whole item, with its contact shadow caught on the
    floor (floor items, rugs) or on the wall (wall items). Rive tints it with
    the item's first part.
  - Every other part is a layer of its own, rendered with the rest of the
    item as a holdout (so it is cut exactly where something covers it) and
    drawn over the base, tinted with that part's color.
  - The glow layer (lamp bulbs, screens, window glass) is drawn last and is
    left out of the night tint.

  The sun comes from the front left, high (LIGHT), so top faces are lightest,
  faces toward -Y next and faces toward +X darkest, and both back walls catch
  shadows. A white sky adds soft fill and ambient occlusion.
"""
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)

import bpy                                             # noqa: E402
from mathutils import Euler, Matrix, Vector            # noqa: E402

import items                                           # noqa: E402
from palette import DEFAULTS                           # noqa: E402

UNIT = 100.0            # stage units per Blender unit (tile)
SCALE = 1.5             # image pixels per stage unit
PAD = 8                 # canvas margin, stage units
CAM_ROT = Euler((math.radians(60), 0, math.radians(45)), "XYZ").to_matrix()
RIGHT = CAM_ROT @ Vector((1, 0, 0))         # screen +x, in the world
UP = CAM_ROT @ Vector((0, 1, 0))            # screen up, in the world
TOWARD = CAM_ROT @ Vector((0, 0, 1))        # from the scene toward the camera
LIGHT = Vector((0.30, -0.55, 0.78)).normalized()   # toward the sun
SUN_STRENGTH = float(os.environ.get("RD_SUN", 3.9))
SKY_STRENGTH = float(os.environ.get("RD_SKY", 0.19))
SAMPLES = 64
SUN_ANGLE = 14          # degrees: the softness of the shadows
# softer sun per item (degrees); none at the moment, see NO_SHADOW
SOFT_SUN: dict = {}
# parts that cast no shadow: a lit lamp shade glows, so its shadow (a dark
# blob floating far from the lamp, or with a soft sun a grey cloud reaching
# up the wall) is wrong. The pole, base and bracket still cast theirs.
NO_SHADOW = {"floor_lamp": {"accent", "glow"}, "wall_lamp": {"accent", "glow"}}
# calibration: RD_FRAMES=1 renders only the first view


# ---- surfaces ---------------------------------------------------------------

def _principled(m):
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    return nt, bsdf


def _noise(nt, scale, detail=6.0, roughness=0.6):
    n = nt.nodes.new("ShaderNodeTexNoise")
    n.inputs["Scale"].default_value = scale
    n.inputs["Detail"].default_value = detail
    n.inputs["Roughness"].default_value = roughness
    coord = nt.nodes.new("ShaderNodeTexCoord")
    nt.links.new(coord.outputs["Object"], n.inputs["Vector"])
    return n


def _ramp(nt, src, lo, hi):
    """Map a 0..1 texture output to a grey from lo to hi."""
    r = nt.nodes.new("ShaderNodeValToRGB")
    r.color_ramp.elements[0].color = (lo, lo, lo, 1)
    r.color_ramp.elements[1].color = (hi, hi, hi, 1)
    nt.links.new(src, r.inputs["Fac"])
    return r.outputs["Color"]


def _bump(nt, bsdf, src, strength, distance=0.01):
    b = nt.nodes.new("ShaderNodeBump")
    b.inputs["Strength"].default_value = strength
    b.inputs["Distance"].default_value = distance
    nt.links.new(src, b.inputs["Height"])
    nt.links.new(b.outputs["Normal"], bsdf.inputs["Normal"])


def setup_surfaces():
    """Neutral-albedo materials, one per surface kind."""
    for surface in items.SURFACES:
        m = items.material(surface)
        nt, bsdf = _principled(m)
        base = bsdf.inputs["Base Color"]
        bsdf.inputs["Roughness"].default_value = 0.5
        if surface in ("fabric", "rug"):
            weave = _noise(nt, 900 if surface == "rug" else 500, 4, 0.7)
            nt.links.new(_ramp(nt, weave.outputs["Fac"], 0.70, 0.86), base)
            bsdf.inputs["Roughness"].default_value = 0.95
            bsdf.inputs["Sheen Weight"].default_value = 0.4
            bsdf.inputs["Sheen Roughness"].default_value = 0.5
            _bump(nt, bsdf, weave.outputs["Fac"], 0.35 if surface == "rug" else 0.15, 0.004)
        elif surface == "wood":
            # long fine streaks along the board (object X), with slow
            # variation across it: noise squashed along X
            coord = nt.nodes.new("ShaderNodeTexCoord")
            streak_map = nt.nodes.new("ShaderNodeMapping")
            streak_map.inputs["Scale"].default_value = (0.5, 7.0, 7.0)
            nt.links.new(coord.outputs["Object"], streak_map.inputs["Vector"])
            streak = nt.nodes.new("ShaderNodeTexNoise")
            streak.inputs["Scale"].default_value = 3.0
            streak.inputs["Detail"].default_value = 8.0
            streak.inputs["Roughness"].default_value = 0.55
            nt.links.new(streak_map.outputs["Vector"], streak.inputs["Vector"])
            broad = nt.nodes.new("ShaderNodeTexNoise")
            broad.inputs["Scale"].default_value = 2.5
            broad.inputs["Detail"].default_value = 2.0
            nt.links.new(coord.outputs["Object"], broad.inputs["Vector"])
            grain = _ramp(nt, streak.outputs["Fac"], 0.58, 0.90)
            tone = _ramp(nt, broad.outputs["Fac"], 0.90, 1.0)
            mix = nt.nodes.new("ShaderNodeMix")
            mix.data_type = "RGBA"
            mix.blend_type = "MULTIPLY"
            mix.inputs["Factor"].default_value = 1.0
            nt.links.new(grain, mix.inputs["A"])
            nt.links.new(tone, mix.inputs["B"])
            nt.links.new(mix.outputs["Result"], base)
            bsdf.inputs["Roughness"].default_value = 0.42
            bsdf.inputs["Coat Weight"].default_value = 0.15
            _bump(nt, bsdf, streak.outputs["Fac"], 0.04, 0.002)
        elif surface == "paint":
            base.default_value = (0.84, 0.84, 0.84, 1)
            bsdf.inputs["Roughness"].default_value = 0.32
            bsdf.inputs["Coat Weight"].default_value = 0.25
        elif surface == "metal":
            base.default_value = (0.88, 0.88, 0.88, 1)
            bsdf.inputs["Metallic"].default_value = 1.0
            bsdf.inputs["Roughness"].default_value = 0.3
        elif surface == "plastic":
            base.default_value = (0.84, 0.84, 0.84, 1)
            bsdf.inputs["Roughness"].default_value = 0.38
        elif surface == "glass":
            base.default_value = (0.90, 0.90, 0.90, 1)
            bsdf.inputs["Roughness"].default_value = 0.12
            bsdf.inputs["Coat Weight"].default_value = 0.8
        elif surface == "ceramic":
            base.default_value = (0.85, 0.85, 0.85, 1)
            bsdf.inputs["Roughness"].default_value = 0.22
            bsdf.inputs["Coat Weight"].default_value = 0.4
        elif surface == "leaf":
            vein = _noise(nt, 40, 3, 0.5)
            nt.links.new(_ramp(nt, vein.outputs["Fac"], 0.66, 0.86), base)
            bsdf.inputs["Roughness"].default_value = 0.45
            bsdf.inputs["Coat Weight"].default_value = 0.2
        elif surface == "paper":
            base.default_value = (0.85, 0.85, 0.85, 1)
            bsdf.inputs["Roughness"].default_value = 0.65
        elif surface == "soil":
            grain = _noise(nt, 120, 6, 0.8)
            nt.links.new(_ramp(nt, grain.outputs["Fac"], 0.55, 0.85), base)
            bsdf.inputs["Roughness"].default_value = 1.0
            _bump(nt, bsdf, grain.outputs["Fac"], 0.6, 0.01)


# ---- scene ------------------------------------------------------------------

def setup_scene():
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = SAMPLES
    sc.cycles.use_adaptive_sampling = True
    sc.cycles.adaptive_threshold = 0.02
    sc.cycles.use_denoising = True
    sc.cycles.max_bounces = 6
    sc.cycles.diffuse_bounces = 3
    sc.cycles.glossy_bounces = 3
    sc.cycles.transparent_max_bounces = 4
    sc.render.film_transparent = True
    sc.render.use_persistent_data = True    # the layers of a view share one sync
    sc.render.filter_size = 1.2
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    sc.view_settings.exposure = 0.0
    sc.render.resolution_percentage = 100
    im = sc.render.image_settings
    im.file_format = "WEBP"
    im.color_mode = "RGBA"
    im.quality = 86

    world = bpy.data.worlds.new("Sky")
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (1, 1, 1, 1)
    bg.inputs["Strength"].default_value = SKY_STRENGTH
    sc.world = world

    sun = bpy.data.lights.new("Sun", "SUN")
    sun.energy = SUN_STRENGTH
    sun.angle = math.radians(SUN_ANGLE)
    sun_ob = bpy.data.objects.new("Sun", sun)
    # a sun shines along its -Z; point -Z away from LIGHT
    sun_ob.rotation_euler = (-LIGHT).to_track_quat("-Z", "Y").to_euler()
    sc.collection.objects.link(sun_ob)

    cam = bpy.data.cameras.new("IsoCamera")
    cam.type = "ORTHO"
    cam.clip_start = 0.1
    cam.clip_end = 60
    cam_ob = bpy.data.objects.new("IsoCamera", cam)
    cam_ob.rotation_euler = Euler((math.radians(60), 0, math.radians(45)), "XYZ")
    sc.collection.objects.link(cam_ob)
    sc.camera = cam_ob
    return cam_ob


def catcher(name, verts, parent=None):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], [(0, 1, 2, 3)])
    ob = bpy.data.objects.new(name, mesh)
    ob.is_shadow_catcher = True
    # a dark, matte catcher: the room's floor and walls are not white, so
    # they bounce little light back onto the item's sides
    m = bpy.data.materials.get("catcher") or bpy.data.materials.new("catcher")
    m.use_nodes = True
    m.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = (0.18, 0.15, 0.12, 1)
    m.node_tree.nodes["Principled BSDF"].inputs["Roughness"].default_value = 1.0
    mesh.materials.append(m)
    if parent is not None:
        ob.parent = parent
    bpy.context.scene.collection.objects.link(ob)
    return ob


# ---- measuring --------------------------------------------------------------

def project(p):
    return (p.dot(RIGHT) * UNIT, -p.dot(UP) * UNIT)


def frame_points(root, kind, angle=SUN_ANGLE):
    """Screen points (stage units) the current view can cover: every vertex,
    and where the vertices that cast a shadow throw it."""
    dg = bpy.context.evaluated_depsgraph_get()
    pts = []
    casters = []
    for ob in root.children:
        if ob.type != "MESH" or ob.get("part") is None:
            continue
        ev = ob.evaluated_get(dg)
        mesh = ev.to_mesh()
        m = ob.matrix_world
        vs = [m @ v.co for v in mesh.vertices]
        pts += vs
        if ob.visible_shadow:
            casters += vs
        ev.to_mesh_clear()
    shade = []
    if kind in ("floor", "rug"):
        for p in casters[::3]:
            if p.z > 0:
                t = p.z / LIGHT.z
                shade.append((p - LIGHT * t, t))
    elif kind == "wall":
        n = root.matrix_world.to_3x3() @ Vector((0, -1, 0))   # the wall faces -Y
        o = root.matrix_world.translation
        if LIGHT.dot(n) > 0.05:
            for p in casters[::3]:
                t = (p - o).dot(n) / LIGHT.dot(n)
                if t > 0:
                    shade.append((p - LIGHT * t, t))
    out = [project(p) for p in pts]
    # a shadow's edge softens with the distance it falls (the sun's angle)
    for q, t in shade:
        sx, sy = project(q)
        r = (t * math.tan(math.radians(angle) / 2) + 0.04) * UNIT
        out += [(sx - r, sy), (sx + r, sy), (sx, sy - r), (sx, sy + r)]
    return out


# ---- rendering --------------------------------------------------------------

def render_item(root, cam_ob, out_dir, quick=False):
    ident = root.name
    kind = root["kind"]
    frames, step = root["frames"], root["step"]
    w, d = root["footprint_w"], root["footprint_d"]
    obs = [ob for ob in root.children if ob.get("part") is not None]
    parts = sorted({ob["part"] for ob in obs}, key=items.PARTS.index)
    base_part = next(p for p in parts if p != "glow")
    layers = [base_part] + [p for p in parts if p != base_part]

    # the catcher the shadow lands on, turning with the item
    if kind in ("floor", "rug"):
        catch = catcher(ident + "_floor", [(-5, -5, 0), (5, -5, 0), (5, 5, 0), (-5, 5, 0)])
    elif kind == "wall":
        catch = catcher(ident + "_wall", [(-4, 0, 0), (4, 0, 0), (4, 0, 3.2), (-4, 0, 3.2)],
                        parent=root)
    else:
        catch = None

    for ob in obs:
        ob.visible_shadow = ob["part"] not in NO_SHADOW.get(ident, ())
    angle = SOFT_SUN.get(ident, SUN_ANGLE)
    bpy.data.objects["Sun"].data.angle = math.radians(angle)

    # one canvas for every view, pivot (the item's origin) inside it
    x0 = y0 = math.inf
    x1 = y1 = -math.inf
    for r in range(frames):
        root.rotation_euler = (0, 0, math.radians(r * step))
        bpy.context.view_layer.update()
        for (px, py) in frame_points(root, kind, angle):
            x0, y0, x1, y1 = min(x0, px), min(y0, py), max(x1, px), max(y1, py)
    vx, vy = math.floor(x0 - PAD), math.floor(y0 - PAD)
    vw, vh = math.ceil(x1 + PAD) - vx, math.ceil(y1 + PAD) - vy
    vw += vw % 2
    vh += vh % 2

    sc = bpy.context.scene
    sc.render.resolution_x = round(vw * SCALE)
    sc.render.resolution_y = round(vh * SCALE)
    cam = cam_ob.data
    cam.ortho_scale = max(vw, vh) / UNIT
    cx, cy = vx + vw / 2, vy + vh / 2
    cam_ob.location = RIGHT * (cx / UNIT) - UP * (cy / UNIT) + TOWARD * 25
    sc.cycles.samples = 24 if quick else SAMPLES

    os.makedirs(out_dir, exist_ok=True)
    for r in range(min(frames, int(os.environ.get("RD_FRAMES", frames)))):
        root.rotation_euler = (0, 0, math.radians(r * step))
        for layer in layers:
            full = layer == base_part
            for ob in obs:
                ob.is_holdout = (not full) and ob["part"] != layer
            if catch is not None:
                catch.is_holdout = not full
            sc.render.filepath = os.path.join(out_dir, f"r{r}_{layer}.webp")
            bpy.ops.render.render(write_still=True)
            print(f"RENDER {ident} r{r} {layer}", flush=True)
    root.rotation_euler = (0, 0, 0)
    if catch is not None:
        bpy.data.objects.remove(catch)

    height = max((ob.matrix_world @ Vector(c)).z for ob in obs for c in ob.bound_box)
    base = min((ob.matrix_world @ Vector(c)).z for ob in obs for c in ob.bound_box)
    colors = DEFAULTS.get(ident, {})
    return {
        "id": ident,
        "kind": kind,
        "footprint": [w, d],
        "height": round(height, 3),
        "base": round(base, 3),
        "frames": frames,
        "parts": parts,
        "layers": layers,
        "defaults": {p: colors.get(p, "#B0B0B0") for p in parts},
        "canvas": [vw, vh],
        "pivot": [-vx, -vy],
        "scale": SCALE,
        "image": [sc.render.resolution_x, sc.render.resolution_y],
    }


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    quick = "--quick" in argv
    only = [a for a in argv if not a.startswith("--")]
    roots = items.build(only=only or None)
    setup_surfaces()
    cam_ob = setup_scene()
    # render one item at a time: hide the others
    manifest_path = os.path.join(ROOT, "art", "manifest.json")
    manifest = {}
    if os.path.exists(manifest_path):
        with open(manifest_path) as f:
            manifest = json.load(f)
    for root in roots:
        for other in roots:
            hide = other is not root
            for ob in [other] + list(other.children):
                ob.hide_render = hide
        info = render_item(root, cam_ob, os.path.join(ROOT, "art", "render", root.name), quick)
        manifest[info["id"]] = info
        print(f"ITEM {info['id']}: canvas {info['canvas']}, image {info['image']}, "
              f"layers {info['layers']}", flush=True)
        with open(manifest_path, "w") as f:
            json.dump(manifest, f, indent=2)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "render.blend"))


if __name__ == "__main__":
    main()
