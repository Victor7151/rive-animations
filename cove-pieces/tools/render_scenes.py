"""Cove Pieces: the puzzle pictures, rendered in Blender.

Run headless:
  blender -b --factory-startup -P tools/render_scenes.py
Writes art/level1.png .. art/level3.png (one per level, sized to the
level's grid so every cell maps to the same number of pixels).

The scene reuses the Lanternfall lighthouse (../lanternfall/models/
lighthouse.glb) and adds a cartoon coast around it: sea with wave bands,
a sky backdrop, sun, clouds, gulls, a sailboat, a whale, rocks and
islands. Everything is toon shaded (Shader to RGB -> constant ramp) with
inverted-hull ink outlines, so the renders read as flat illustrations.
"""
import math
import os
import bpy
import mathutils
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
GLB = os.path.join(ROOT, '..', 'lanternfall', 'models', 'lighthouse.glb')
OUT = os.path.join(ROOT, 'art')
CELL_PX = 200  # source pixels per puzzle cell

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def hex_rgb(h):
    h = h.lstrip('#')
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    # sRGB -> linear, so the hex values land exactly with the Standard view.
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c) + (1.0,)


# ---------------------------------------------------------------- materials
TOONS = {}  # material name -> base hex, for every toon material


def toon(name, color, shade=0.72, mid=0.88):
    """Cel material: lit by the sun, quantised into 3 tones, unlit output."""
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    diff = nt.nodes.new('ShaderNodeBsdfDiffuse')
    diff.inputs['Color'].default_value = (1, 1, 1, 1)
    s2r = nt.nodes.new('ShaderNodeShaderToRGB')
    ramp = nt.nodes.new('ShaderNodeValToRGB')
    ramp.color_ramp.interpolation = 'CONSTANT'
    e = ramp.color_ramp.elements
    e[0].position = 0.0
    e[0].color = (shade, shade, shade, 1)
    e[1].position = 0.5
    e[1].color = (1, 1, 1, 1)
    mid_el = e.new(0.22)
    mid_el.color = (mid, mid, mid, 1)
    mix = nt.nodes.new('ShaderNodeMix')
    mix.data_type = 'RGBA'
    mix.blend_type = 'MULTIPLY'
    mix.inputs['Factor'].default_value = 1.0
    mix.inputs[6].default_value = hex_rgb(color)
    TOONS[m.name] = color
    emit = nt.nodes.new('ShaderNodeEmission')
    nt.links.new(diff.outputs[0], s2r.inputs[0])
    nt.links.new(s2r.outputs['Color'], ramp.inputs['Fac'])
    nt.links.new(ramp.outputs['Color'], mix.inputs[7])
    nt.links.new(mix.outputs[2], emit.inputs['Color'])
    nt.links.new(emit.outputs[0], out.inputs[0])
    return m


def apply_tint(tint):
    for name, color in TOONS.items():
        m = bpy.data.materials.get(name)
        if m is None:
            continue
        mix = next(n for n in m.node_tree.nodes if n.bl_idname == 'ShaderNodeMix')
        c = hex_rgb(color)
        mix.inputs[6].default_value = (c[0] * tint[0], c[1] * tint[1], c[2] * tint[2], 1)


def flat(name, color, alpha=1.0):
    """Unlit flat colour (sun, sky details, lit windows). alpha < 1 blends it."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    emit = nt.nodes.new('ShaderNodeEmission')
    emit.inputs['Color'].default_value = hex_rgb(color)
    if alpha < 1.0:
        clear = nt.nodes.new('ShaderNodeBsdfTransparent')
        mixs = nt.nodes.new('ShaderNodeMixShader')
        mixs.inputs['Fac'].default_value = alpha
        nt.links.new(clear.outputs[0], mixs.inputs[1])
        nt.links.new(emit.outputs[0], mixs.inputs[2])
        nt.links.new(mixs.outputs[0], out.inputs[0])
        m.surface_render_method = 'BLENDED'
    else:
        nt.links.new(emit.outputs[0], out.inputs[0])
    return m


INK = flat('Ink', '#3B2A22')
INK.use_backface_culling = True


SEA_RAMP = []
SEA_DAY = ('#2F86CF', '#3E9BDD', '#5DB3E8', '#F4FBFF')


def set_sea(colors):
    """deep, mid, light bands and the foam line, in ramp order."""
    els = sorted(SEA_RAMP[0].elements, key=lambda el: el.position)
    for el, c in zip(els, colors):
        el.color = hex_rgb(c)


def sea_material():
    """Toon sea with stylised wave bands and thin foam lines."""
    m = bpy.data.materials.new('Sea')
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    coord = nt.nodes.new('ShaderNodeTexCoord')
    mapping = nt.nodes.new('ShaderNodeMapping')
    mapping.inputs['Scale'].default_value = (0.5, 1.6, 1.0)
    wave = nt.nodes.new('ShaderNodeTexWave')
    wave.wave_type = 'BANDS'
    wave.bands_direction = 'Y'
    wave.inputs['Scale'].default_value = 0.02
    wave.inputs['Distortion'].default_value = 7.0
    wave.inputs['Detail'].default_value = 1.0
    wave.inputs['Detail Scale'].default_value = 1.4
    ramp = nt.nodes.new('ShaderNodeValToRGB')
    ramp.color_ramp.interpolation = 'CONSTANT'
    e = ramp.color_ramp.elements
    e[0].position = 0.0
    e[1].position = 0.97
    e.new(0.55)
    e.new(0.78)
    SEA_RAMP.append(ramp.color_ramp)
    emit = nt.nodes.new('ShaderNodeEmission')
    nt.links.new(coord.outputs['Object'], mapping.inputs['Vector'])
    nt.links.new(mapping.outputs[0], wave.inputs['Vector'])
    nt.links.new(wave.outputs['Fac'], ramp.inputs['Fac'])
    nt.links.new(ramp.outputs['Color'], emit.inputs['Color'])
    nt.links.new(emit.outputs[0], out.inputs[0])
    return m


def sky_material(name, top, horizon):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    coord = nt.nodes.new('ShaderNodeTexCoord')
    sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    ramp = nt.nodes.new('ShaderNodeValToRGB')
    e = ramp.color_ramp.elements
    e[0].position = 0.35
    e[0].color = hex_rgb(horizon)
    e[1].position = 0.85
    e[1].color = hex_rgb(top)
    emit = nt.nodes.new('ShaderNodeEmission')
    nt.links.new(coord.outputs['UV'], sep.inputs[0])
    nt.links.new(sep.outputs['Y'], ramp.inputs['Fac'])
    nt.links.new(ramp.outputs['Color'], emit.inputs['Color'])
    nt.links.new(emit.outputs[0], out.inputs[0])
    return m


# ------------------------------------------------------------------ helpers
def link(ob):
    bpy.context.collection.objects.link(ob)
    return ob


def outline(ob, thickness):
    """Inverted-hull ink: a flipped, offset shell drawn in the ink colour."""
    if ob.type != 'MESH':
        return
    ob.data.materials.append(INK)
    mod = ob.modifiers.new('Ink', 'SOLIDIFY')
    mod.thickness = -thickness
    mod.offset = 1.0
    mod.use_flip_normals = True
    mod.use_rim = False
    mod.material_offset = len(ob.data.materials) - 1


def smooth(ob):
    for p in ob.data.polygons:
        p.use_smooth = True


def prim(kind, name, loc, scale, mat, rot=(0, 0, 0), ink=0.06, **kw):
    getattr(bpy.ops.mesh, 'primitive_' + kind + '_add')(location=loc, rotation=rot, **kw)
    ob = bpy.context.active_object
    ob.name = name
    ob.scale = scale
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    ob.data.materials.append(mat)
    if kind in ('uv_sphere', 'ico_sphere'):
        smooth(ob)
    if ink:
        outline(ob, ink)
    return ob


def group(name, objs):
    empty = bpy.data.objects.new(name, None)
    link(empty)
    for o in objs:
        o.parent = empty
    return empty


# ------------------------------------------------------------ the lighthouse
bpy.ops.import_scene.gltf(filepath=GLB)
PALETTE = {
    'StoneDark': '#2E4A6B', 'StoneLight': '#F7EBD3', 'StoneBase': '#CDBBA0',
    'Iron': '#33404F', 'Glass': '#FFE9A6', 'Lamp': '#FFC93C', 'WindowLit': '#FFD46B',
    'Wood': '#8A5A3B', 'Cottage': '#F4E4C6', 'Slate': '#D0563C', 'Rock': '#C9793F',
    'Moss': '#6CC05A',
}
lighthouse = [o for o in bpy.data.objects if o.type == 'MESH']
for ob in lighthouse:
    for i, m in enumerate(ob.data.materials):
        key = m.name.split('.')[0]
        if key in PALETTE:
            unlit = key in ('Glass', 'Lamp', 'WindowLit')
            ob.data.materials[i] = flat('LH_' + key, PALETTE[key]) if unlit else toon('LH_' + key, PALETTE[key])
    if ob.name not in ('Glass', 'Lens'):
        outline(ob, 0.07)

# ------------------------------------------------------------------ the coast
SEA_Z = -1.6
bpy.ops.mesh.primitive_plane_add(size=6000, location=(0, 0, SEA_Z))
sea = bpy.context.active_object
sea.name = 'Sea'
sea.data.materials.append(sea_material())

M_ROCK = toon('Rock2', '#C9793F')
M_ROCK_D = toon('RockDark', '#A35F33')
M_GRASS = toon('Grass', '#6CC05A')
M_SAND = toon('Sand', '#F2D49B')
M_WHITE = toon('Cloud', '#FFFFFF', shade=0.86, mid=0.94)
M_HULL = toon('Hull', '#E8603C')
M_HULL_T = toon('HullTrim', '#F7EBD3')
M_SAIL = toon('Sail', '#FFF8EA', shade=0.84)
M_MAST = toon('Mast', '#7A4E33')
M_WHALE = toon('Whale', '#3F73C0')
M_BELLY = toon('Belly', '#DCEBF5')
M_EYE = flat('Eye', '#1D1A22')
M_CHEEK = flat('Cheek', '#F39AA0')
M_SUN = flat('Sun', '#FFC93C')
M_RAY = flat('Ray', '#FFD866')
M_GULL = toon('Gull', '#FFFFFF', shade=0.85)
M_STORM = toon('StormCloud', '#8A96A6', shade=0.8, mid=0.9)
M_MOON = flat('Moon', '#FFF3C4')
M_CRATER = flat('Crater', '#EADBA6')
M_STAR = flat('StarDot', '#FFF6D2')
M_RAIN = flat('Rain', '#C9D7E6', alpha=0.75)
M_BOLT = flat('Bolt', '#FFE45C')
M_BEAM = flat('Beam', '#FFE9A0', alpha=0.32)

# Rocks around the headland foot.
rocks = []
for i, (x, y, s) in enumerate([(-6.5, -5.5, 1.8), (-8.4, -3.0, 1.2), (9.5, -5.8, 1.6), (11.6, -3.6, 1.1),
                               (-4.0, -7.4, 1.0), (6.5, -7.6, 1.3)]):
    r = prim('ico_sphere', f'Rock{i}', (x, y, SEA_Z + s * 0.35), (s * 1.3, s, s * 0.9),
             M_ROCK if i % 2 == 0 else M_ROCK_D, rot=(0.3 * i, 0.2, 0.7 * i), ink=0.06, subdivisions=1)
    rocks.append(r)


def sailboat(name, loc, s, heading):
    hull = prim('cube', name + 'Hull', (0, 0, 0.35 * s), (2.2 * s, 0.75 * s, 0.4 * s), M_HULL, ink=0.05 * s)
    bev = hull.modifiers.new('Bevel', 'BEVEL')
    bev.width = 0.25 * s
    bev.segments = 3
    hull.modifiers.move(len(hull.modifiers) - 1, 0)
    trim = prim('cube', name + 'Trim', (0, 0, 0.8 * s), (2.3 * s, 0.8 * s, 0.08 * s), M_HULL_T, ink=0.03 * s)
    mast = prim('cylinder', name + 'Mast', (0.2 * s, 0, 2.6 * s), (0.07 * s, 0.07 * s, 1.9 * s), M_MAST,
                ink=0.03 * s, vertices=8)
    mesh = bpy.data.meshes.new(name + 'SailMesh')
    v = [(0.35 * s, 0, 1.0 * s), (0.35 * s, 0, 4.4 * s), (2.2 * s, 0, 1.0 * s),
         (0.05 * s, 0, 1.2 * s), (0.05 * s, 0, 3.9 * s), (-1.5 * s, 0, 1.2 * s)]
    mesh.from_pydata(v, [], [(0, 1, 2), (3, 5, 4)])
    sail = link(bpy.data.objects.new(name + 'Sail', mesh))
    sail.data.materials.append(M_SAIL)
    sol = sail.modifiers.new('Thick', 'SOLIDIFY')
    sol.thickness = 0.12 * s
    outline(sail, 0.04 * s)
    g = group(name, [hull, trim, mast, sail])
    g.location = loc
    g.rotation_euler = (0, 0, math.radians(heading))
    return g


def whale(name, loc, s, heading):
    body = prim('uv_sphere', name + 'Body', (0, 0, 0), (3.2 * s, 1.5 * s, 1.35 * s), M_WHALE, ink=0.07 * s,
                segments=32, ring_count=16)
    belly = prim('uv_sphere', name + 'Belly', (0.4 * s, -0.55 * s, -0.35 * s), (2.6 * s, 1.0 * s, 0.95 * s),
                 M_BELLY, ink=0.0, segments=32, ring_count=16)
    eye = prim('uv_sphere', name + 'Eye', (2.2 * s, -1.05 * s, 0.35 * s), (0.17 * s, 0.17 * s, 0.17 * s), M_EYE,
               ink=0, segments=12, ring_count=8)
    cheek = prim('uv_sphere', name + 'Cheek', (2.0 * s, -1.2 * s, -0.05 * s), (0.28 * s, 0.1 * s, 0.16 * s),
                 M_CHEEK, ink=0, segments=12, ring_count=8)
    tail_l = prim('uv_sphere', name + 'TailL', (-3.6 * s, 0.0, 1.0 * s), (0.5 * s, 0.9 * s, 0.25 * s), M_WHALE,
                  rot=(0.5, 0.6, 0), ink=0.05 * s, segments=16, ring_count=8)
    tail_r = prim('uv_sphere', name + 'TailR', (-3.6 * s, 0.0, 1.0 * s), (0.5 * s, 0.9 * s, 0.25 * s), M_WHALE,
                  rot=(-0.5, 0.6, 0), ink=0.05 * s, segments=16, ring_count=8)
    spout = []
    for i, (dx, dz, r) in enumerate([(0, 1.9, 0.32), (-0.35, 2.5, 0.28), (0.35, 2.5, 0.28), (-0.6, 2.95, 0.22),
                                     (0.6, 2.95, 0.22)]):
        spout.append(prim('uv_sphere', f'{name}Spout{i}', (1.1 * s + dx * s, 0, dz * s), (r * s,) * 3, M_WHITE,
                          ink=0.035 * s, segments=12, ring_count=8))
    g = group(name, [body, belly, eye, cheek, tail_l, tail_r] + spout)
    g.location = loc
    g.rotation_euler = (0, 0, math.radians(heading))
    return g


def island(name, loc, s):
    hill = prim('uv_sphere', name + 'Hill', (0, 0, 0), (6 * s, 3 * s, 2.6 * s), M_GRASS, ink=0.06 * s,
                segments=32, ring_count=16)
    hill2 = prim('uv_sphere', name + 'Hill2', (4 * s, 0.5 * s, -0.4 * s), (4 * s, 2.5 * s, 1.8 * s), M_GRASS,
                 ink=0.06 * s, segments=32, ring_count=16)
    beach = prim('cylinder', name + 'Beach', (1.5 * s, 0, -0.9 * s), (10 * s, 3.6 * s, 0.5 * s), M_SAND,
                 ink=0.05 * s, vertices=40)
    g = group(name, [hill, hill2, beach])
    g.location = loc
    return g


props = {
    'boat': sailboat('Boat', (18, -16, SEA_Z), 1.6, 15),
    'boat_far': sailboat('BoatFar', (-55, 60, SEA_Z), 2.2, -20),
    'whale': whale('Whale', (-22, -14, SEA_Z + 0.4), 1.6, -25),
    'whale_near': whale('WhaleNear', (-30, -34, SEA_Z + 0.4), 1.5, -35),
    'island': island('Island', (-80, 90, SEA_Z), 3.0),
}

# --------------------------------------------------------------- the camera
cam_data = bpy.data.cameras.new('Cam')
cam = link(bpy.data.objects.new('Cam', cam_data))
scene.camera = cam
cam_data.sensor_fit = 'HORIZONTAL'
cam_data.sensor_width = 36
cam_data.clip_end = 8000

sun_lamp = link(bpy.data.objects.new('Sun', bpy.data.lights.new('Sun', 'SUN')))
sun_lamp.data.energy = 3.2
sun_lamp.rotation_euler = (math.radians(50), 0, math.radians(-35))

world = bpy.data.worlds.new('World')
scene.world = world
world.use_nodes = True
world.node_tree.nodes['Background'].inputs['Color'].default_value = (0.45, 0.48, 0.52, 1)
world.node_tree.nodes['Background'].inputs['Strength'].default_value = 1.0

scene.render.engine = 'BLENDER_EEVEE'
scene.view_settings.view_transform = 'Standard'
scene.view_settings.look = 'None'
scene.render.film_transparent = False
scene.eevee.taa_render_samples = 32

sky_objs = []


def frame_point(sx, sy, dist):
    """World point at normalised frame coords (sx, sy in -0.5..0.5) `dist` ahead of the camera."""
    m = cam.matrix_world
    fwd = -(m.to_3x3() @ Vector((0, 0, 1)))
    right = m.to_3x3() @ Vector((1, 0, 0))
    up = m.to_3x3() @ Vector((0, 1, 0))
    tanh = (cam_data.sensor_width / 2) / cam_data.lens
    tanv = tanh * scene.render.resolution_y / scene.render.resolution_x
    return m.translation + dist * (fwd + right * (sx * 2 * tanh) + up * (sy * 2 * tanv))


def facing(ob):
    ob.rotation_euler = cam.matrix_world.to_euler()


def cloud(sx, sy, size, dist=900, mat=None):
    mat = mat or M_WHITE
    parts = []
    for dx, dy, r in [(0, 0, 1.0), (0.9, -0.15, 0.75), (-0.9, -0.2, 0.7), (0.4, 0.45, 0.7), (-0.35, 0.35, 0.6),
                      (1.6, -0.3, 0.45), (-1.6, -0.3, 0.42)]:
        parts.append(prim('uv_sphere', 'CloudPuff', (dx, dy, 0), (r, r, r * 0.6), mat, ink=0.05,
                          segments=24, ring_count=12))
    for dx in (-1.1, -0.35, 0.4, 1.15):
        parts.append(prim('uv_sphere', 'CloudPuff', (dx, -0.35, 0), (0.55, 0.42, 0.35), mat, ink=0.05,
                          segments=24, ring_count=12))
    g = group('Cloud', parts)
    k = size * dist * 2 * (cam_data.sensor_width / 2) / cam_data.lens
    g.scale = (k, k, k)
    g.location = frame_point(sx, sy, dist)
    facing(g)
    sky_objs.append(g)
    return g


def gull(sx, sy, size, dist=700, flap=25):
    wings = []
    for side in (-1, 1):
        w = prim('uv_sphere', 'GullWing', (side * 0.55, 0, 0), (0.6, 0.09, 0.07), M_GULL,
                 rot=(0, 0, side * math.radians(flap)), ink=0.03, segments=12, ring_count=6)
        wings.append(w)
    g = group('Gull', wings)
    k = size * dist * 2 * (cam_data.sensor_width / 2) / cam_data.lens
    g.scale = (k, k, k)
    g.location = frame_point(sx, sy, dist)
    facing(g)
    sky_objs.append(g)


def sun_disc(sx, sy, size, dist=2500):
    disc = prim('cylinder', 'SunDisc', (0, 0, 0), (1, 1, 0.05), M_SUN, rot=(math.pi / 2, 0, 0), ink=0.04,
                vertices=48)
    rays = []
    for i in range(12):
        a = i * math.tau / 12
        r = prim('cube', 'SunRay', (math.cos(a) * 1.55, 0, math.sin(a) * 1.55), (0.22, 0.04, 0.07), M_RAY,
                 rot=(0, -a, 0), ink=0)
        rays.append(r)
    g = group('SunGroup', [disc] + rays)
    k = size * dist * 2 * (cam_data.sensor_width / 2) / cam_data.lens
    g.scale = (k, k, k)
    g.location = frame_point(sx, sy, dist)
    # Discs are built in the XZ plane facing -Y: turn that toward the camera.
    g.rotation_euler = (cam.matrix_world.to_euler().x - math.pi / 2, 0, cam.matrix_world.to_euler().z)
    sky_objs.append(g)


def cam_scale(size, dist):
    return size * dist * 2 * (cam_data.sensor_width / 2) / cam_data.lens


def disc_facing(g):
    g.rotation_euler = (cam.matrix_world.to_euler().x - math.pi / 2, 0, cam.matrix_world.to_euler().z)


def moon(sx, sy, size, dist=2500):
    parts = [prim('cylinder', 'MoonDisc', (0, 0, 0), (1, 1, 0.05), M_MOON, rot=(math.pi / 2, 0, 0), ink=0.04,
                  vertices=48)]
    for dx, dz, r in [(-0.35, 0.3, 0.22), (0.3, -0.2, 0.3), (0.1, 0.5, 0.12)]:
        parts.append(prim('cylinder', 'Crater', (dx, -0.06, dz), (r, r, 0.03), M_CRATER, rot=(math.pi / 2, 0, 0),
                          ink=0, vertices=24))
    g = group('MoonGroup', parts)
    k = cam_scale(size, dist)
    g.scale = (k, k, k)
    g.location = frame_point(sx, sy, dist)
    disc_facing(g)
    sky_objs.append(g)


def star_field(count, seed=7, dist=3000):
    import random
    rnd = random.Random(seed)
    for i in range(count):
        sx = rnd.uniform(-0.48, 0.48)
        sy = rnd.uniform(0.02, 0.48)
        st = prim('cylinder', 'StarDot', (0, 0, 0), (1, 1, 0.05), M_STAR, rot=(math.pi / 2, 0, 0), ink=0, vertices=10)
        k = cam_scale(rnd.uniform(0.0018, 0.004), dist)
        st.scale = (k, k, k)
        st.location = frame_point(sx, sy, dist)
        disc_facing(st)
        sky_objs.append(st)


def rain(count, seed=3, dist=120):
    import random
    rnd = random.Random(seed)
    for i in range(count):
        sx = rnd.uniform(-0.55, 0.55)
        sy = rnd.uniform(-0.5, 0.5)
        # Built in the camera's plane: local Y is screen-up, so a tall thin
        # box rolled about Z is a slanted streak.
        r = prim('cube', 'Rain', (0, 0, 0), (0.035, 1.0, 0.02), M_RAIN, rot=(0, 0, math.radians(14)), ink=0)
        g = group('RainStreak', [r])
        k = cam_scale(rnd.uniform(0.025, 0.05), dist)
        g.scale = (k, k, k)
        g.location = frame_point(sx, sy, dist)
        facing(g)
        sky_objs.append(g)


def bolt(sx, sy, size, dist=1500):
    pts = [(0.0, 1.0), (0.32, 1.0), (0.12, 0.38), (0.4, 0.42), (-0.18, -1.0), (-0.02, 0.12), (-0.28, 0.08)]
    mesh = bpy.data.meshes.new('BoltMesh')
    mesh.from_pydata([(x, 0, z) for x, z in pts], [], [tuple(range(len(pts)))])
    ob = link(bpy.data.objects.new('Bolt', mesh))
    ob.data.materials.append(M_BOLT)
    sol = ob.modifiers.new('Thick', 'SOLIDIFY')
    sol.thickness = 0.04
    outline(ob, 0.03)
    g = group('BoltGroup', [ob])
    k = cam_scale(size, dist)
    g.scale = (k, k, k)
    g.location = frame_point(sx, sy, dist)
    disc_facing(g)
    sky_objs.append(g)


def beam(direction_deg, length=140, spread=10):
    """A soft light cone from the lens, in world space."""
    lens = Vector((0, 0, 22.3))
    a = math.radians(direction_deg)
    d = Vector((math.cos(a), math.sin(a), 0.05))
    side = Vector((-math.sin(a), math.cos(a), 0))
    tip = lens + d * length
    mesh = bpy.data.meshes.new('BeamMesh')
    mesh.from_pydata([tuple(lens), tuple(tip + side * spread + Vector((0, 0, spread * 0.4))),
                      tuple(tip - side * spread - Vector((0, 0, spread * 0.4)))], [], [(0, 1, 2)])
    ob = link(bpy.data.objects.new('Beam', mesh))
    ob.data.materials.append(M_BEAM)
    sky_objs.append(ob)


def backdrop(top, horizon, dist=6000):
    bpy.ops.mesh.primitive_plane_add(size=1)
    p = bpy.context.active_object
    p.name = 'Sky'
    tanh = (cam_data.sensor_width / 2) / cam_data.lens
    tanv = tanh * scene.render.resolution_y / scene.render.resolution_x
    p.scale = (dist * tanh * 2.2, dist * tanv * 2.2, 1)
    p.location = frame_point(0, 0, dist)
    p.rotation_euler = cam.matrix_world.to_euler()
    p.data.materials.append(sky_material('Sky', top, horizon))
    sky_objs.append(p)


def clear_sky():
    for o in sky_objs:
        for c in [o] + list(o.children):
            bpy.data.objects.remove(c, do_unlink=True)
    sky_objs.clear()


def shot(name, cols, rows, eye, target, lens, sky, sun=None, clouds=(), gulls=(), show=(), tint=(1, 1, 1),
         sea=SEA_DAY, sun_energy=3.2, moon_at=None, stars=0, beams=(), rain_count=0, bolt_at=None,
         storm_clouds=(), res=None):
    scene.render.resolution_x = res[0] if res else cols * CELL_PX
    scene.render.resolution_y = res[1] if res else rows * CELL_PX
    cam_data.lens = lens
    cam.location = eye
    d = Vector(target) - Vector(eye)
    cam.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()
    bpy.context.view_layer.update()
    clear_sky()
    apply_tint(tint)
    set_sea(sea)
    sun_lamp.data.energy = sun_energy
    backdrop(*sky)
    if sun:
        sun_disc(*sun)
    if moon_at:
        moon(*moon_at)
    if stars:
        star_field(stars)
    for b in beams:
        beam(*b)
    for c in clouds:
        cloud(*c)
    for c in storm_clouds:
        cloud(*c, mat=M_STORM)
    if bolt_at:
        bolt(*bolt_at)
    if rain_count:
        rain(rain_count)
    for g in gulls:
        gull(*g)
    for key, ob in props.items():
        vis = key in show
        for c in [ob] + list(ob.children):
            c.hide_render = not vis
    scene.render.filepath = os.path.join(OUT, name + '.png')
    bpy.ops.render.render(write_still=True)
    print('RENDERED', scene.render.filepath)


os.makedirs(OUT, exist_ok=True)
ONLY = os.environ.get('ONLY', '')

SHOTS = [
    # Level 1 (4 x 4): the lighthouse up close on a bright morning.
    dict(name='level1', cols=4, rows=4, eye=(-12, -52, 7), target=(1.5, 0, 12.5), lens=38,
         sky=('#3FA2E6', '#CDEFFA'), sun=(0.3, 0.33, 0.07),
         clouds=[(-0.33, 0.3, 0.09), (0.36, 0.05, 0.07), (-0.05, 0.42, 0.05)],
         gulls=[(-0.22, 0.12, 0.022), (-0.12, 0.2, 0.016), (0.18, 0.24, 0.018)],
         show=('boat',)),
    # Level 2 (5 x 4): the keeper's cottage side, warm late afternoon.
    dict(name='level2', cols=5, rows=4, eye=(42, -66, 7), target=(3, 0, 7), lens=40,
         sky=('#4E8FDB', '#FFD9A8'), sun=(-0.33, 0.12, 0.08),
         clouds=[(0.3, 0.33, 0.08), (-0.1, 0.38, 0.06)],
         gulls=[(0.05, 0.25, 0.018), (0.15, 0.2, 0.014)],
         show=('boat', 'whale')),
    # Level 3 (6 x 5): the whole cove, whale, boats and the island.
    dict(name='level3', cols=6, rows=5, eye=(-24, -82, 11), target=(-7, 0, 7), lens=30,
         sky=('#3A9BE3', '#D2F0FA'), sun=(0.32, 0.34, 0.06),
         clouds=[(-0.35, 0.36, 0.07), (0.05, 0.4, 0.05), (0.25, 0.15, 0.05)],
         gulls=[(-0.1, 0.2, 0.014), (0.0, 0.26, 0.011), (0.12, 0.3, 0.012)],
         show=('boat', 'boat_far', 'whale_near', 'island')),
    # Level 4 (5 x 5): a storm rolls in; rain, lightning, a tossing boat.
    dict(name='level4', cols=5, rows=5, eye=(28, -62, 6), target=(1, 0, 11), lens=34,
         sky=('#3E4B5E', '#8D98A6'), tint=(0.78, 0.82, 0.9), sun_energy=2.2,
         sea=('#284760', '#31556F', '#47708D', '#E3ECF2'),
         storm_clouds=[(-0.3, 0.38, 0.11), (0.2, 0.42, 0.12), (0.42, 0.22, 0.08), (-0.05, 0.26, 0.07)],
         bolt_at=(-0.28, 0.12, 0.09), rain_count=70, show=('boat',)),
    # Level 5 (6 x 5): night watch; moon, stars and the lamp's beam.
    dict(name='level5', cols=6, rows=5, eye=(-18, -72, 7), target=(2, 0, 12), lens=32,
         sky=('#0E1B38', '#2C4A78'), tint=(0.42, 0.5, 0.74), sun_energy=2.6,
         sea=('#10264A', '#173362', '#22457A', '#A9C2E6'),
         moon_at=(0.3, 0.32, 0.06), stars=70, beams=[(200, 150, 12), (20, 150, 12)],
         show=('boat_far',)),
    # Level 6 (7 x 5): harbour sunset; boats, the whale, the island.
    dict(name='level6', cols=7, rows=5, eye=(8, -96, 9), target=(-6, 0, 8), lens=30,
         sky=('#6B5BA8', '#FFC48A'), tint=(1.0, 0.86, 0.78), sun_energy=3.0,
         sea=('#3A5AA0', '#5368AE', '#D98A79', '#FFE6C7'),
         sun=(-0.3, 0.05, 0.07),
         clouds=[(0.28, 0.36, 0.06), (-0.05, 0.4, 0.045)],
         gulls=[(0.1, 0.22, 0.012), (0.18, 0.27, 0.01), (-0.2, 0.3, 0.011)],
         show=('boat', 'boat_far', 'whale_near', 'island')),
    # Level 7 (6 x 5): foggy dawn; pale rose light, a whale close by.
    dict(name='level7', cols=6, rows=5, eye=(26, -62, 3.5), target=(-6, 0, 10), lens=32,
         sky=('#9FB3CF', '#FAD9C1'), tint=(0.95, 0.88, 0.9), sun_energy=2.6,
         sea=('#5C7FA6', '#7A97B8', '#C9A9A8', '#FBE6D8'),
         sun=(-0.32, 0.04, 0.06),
         clouds=[(0.3, 0.34, 0.07), (-0.05, 0.4, 0.05)],
         gulls=[(0.12, 0.2, 0.014), (0.2, 0.25, 0.011)],
         show=('whale', 'boat_far')),
    # Level 8 (6 x 6): gull rock; looking up the tower into a bright sky.
    dict(name='level8', cols=6, rows=6, eye=(-10, -38, 2.5), target=(0, 0, 15), lens=26,
         sky=('#2E8BD8', '#BFE8F8'), sun=(0.34, 0.36, 0.05),
         clouds=[(-0.34, 0.38, 0.08), (0.3, 0.1, 0.06)],
         gulls=[(-0.3, 0.2, 0.03), (-0.18, 0.3, 0.024), (0.2, 0.28, 0.028), (0.3, 0.18, 0.02),
                (-0.05, 0.42, 0.018), (0.12, 0.38, 0.02), (-0.36, 0.05, 0.022)],
         show=('boat',)),
    # Level 9 (7 x 5): twilight sail; violet dusk, the moon up, first stars.
    dict(name='level9', cols=7, rows=5, eye=(-26, -70, 4.5), target=(2, 0, 10.5), lens=34,
         sky=('#2B3A78', '#E59AA0'), tint=(0.72, 0.7, 0.88), sun_energy=2.4,
         sea=('#2A3D74', '#3B4F8A', '#9C7EA6', '#F2D2DC'),
         moon_at=(0.3, 0.3, 0.05), stars=30, beams=[(30, 150, 10)],
         show=('boat', 'boat_far', 'island')),
    # Level 10 (7 x 6): a squall line sweeps across the island.
    dict(name='level10', cols=7, rows=6, eye=(-40, -70, 10), target=(-10, 0, 8), lens=28,
         sky=('#34404F', '#7C8896'), tint=(0.75, 0.8, 0.88), sun_energy=2.2,
         sea=('#284760', '#31556F', '#47708D', '#E3ECF2'),
         storm_clouds=[(-0.32, 0.4, 0.1), (0.0, 0.42, 0.11), (0.3, 0.38, 0.1), (0.42, 0.18, 0.07),
                       (-0.42, 0.2, 0.07)],
         bolt_at=(0.3, 0.15, 0.08), rain_count=90, show=('boat_far', 'island', 'whale')),
    # Level 11 (6 x 6): moonlit whale; the lamp sweeps over a whale at night.
    dict(name='level11', cols=6, rows=6, eye=(-36, -62, 4), target=(-14, 0, 10), lens=30,
         sky=('#0E1B38', '#2C4A78'), tint=(0.42, 0.5, 0.74), sun_energy=2.6,
         sea=('#10264A', '#173362', '#22457A', '#A9C2E6'),
         moon_at=(-0.26, 0.32, 0.07), stars=90, beams=[(160, 150, 12)],
         show=('whale_near',)),
    # Level 12 (7 x 6): last light; the sun touching the sea, the lamp lit.
    dict(name='level12', cols=7, rows=6, eye=(20, -85, 8), target=(-4, 0, 10), lens=30,
         sky=('#3B2C6B', '#FF8A5C'), tint=(1.0, 0.78, 0.72), sun_energy=2.8,
         sea=('#3A3F86', '#5A4C93', '#E27762', '#FFD6A8'),
         sun=(-0.22, -0.01, 0.08), beams=[(200, 150, 12)],
         clouds=[(0.3, 0.38, 0.06), (-0.35, 0.32, 0.05)],
         gulls=[(0.05, 0.22, 0.012), (0.14, 0.27, 0.01)],
         show=('boat', 'boat_far', 'whale', 'island')),
    # Home screen (portrait 900 x 1600): the lighthouse under a big morning
    # sky, left clear at the top for the title and at the bottom for buttons.
    dict(name='home', cols=0, rows=0, res=(900, 1600), eye=(-8, -66, 4.5), target=(1, 0, 13.5), lens=40,
         sky=('#2F93E0', '#CDEFFA'), sun=(0.3, 0.2, 0.09),
         clouds=[(-0.3, 0.16, 0.13), (0.38, 0.34, 0.1), (-0.12, 0.4, 0.08)],
         gulls=[(-0.2, 0.06, 0.03), (-0.08, 0.1, 0.022), (0.22, 0.02, 0.025)],
         show=('boat', 'whale')),
]
for s in SHOTS:
    if ONLY and s['name'] != ONLY:
        continue
    shot(**s)
