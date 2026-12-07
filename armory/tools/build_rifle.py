"""Builds the KV-7 Tempest rifle and its attachments in Blender, exports glTF.

Run headless:
    blender --background --factory-startup --python tools/build_rifle.py -- <out_dir>

Writes <out_dir>/rifle.glb, rifle.blend and preview renders of three loadouts.

Units are metres, Z up in Blender (the export converts to Y up). The barrel
points down +X, the stock down -X; the bore sits near z = 0.05.

Every swappable part is its own object, named for the runtime:
    Receiver                      always shown
    Sight_0 / Sight_1 / Sight_2   iron sights, reflex sight, 6x scope
    Barrel_0 / Barrel_1 / Barrel_2  flash hider, suppressor, compensator
    Mag_0 / Mag_1 / Mag_2         30-round, 45-round curved, 75-round drum
    Stock_0 / Stock_1 / Stock_2   fixed, skeleton, heavy brace
Transforms are applied, so every node sits at the origin with its mesh in
place; the runtime slides parts in and out by translating their node.

Materials are named for the shader, which recolours them per skin:
    Body (painted), Polymer, Metal, Accent, Glow, Lens, Rubber
"""
import math
import os
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

OUT = os.path.abspath(sys.argv[sys.argv.index('--') + 1] if '--' in sys.argv else os.getcwd())

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


# ------------------------------------------------------------------ materials
def material(name, color, rough, metal=0.0, emit=None, strength=0.0):
    m = bpy.data.materials.new(name)
    if hasattr(m, 'use_nodes') and not m.use_nodes:
        m.use_nodes = True
    bsdf = m.node_tree.nodes.get('Principled BSDF')
    c = tuple(int(color[i:i + 2], 16) / 255 for i in (0, 2, 4))
    lin = tuple(((v + 0.055) / 1.055) ** 2.4 if v > 0.04045 else v / 12.92 for v in c)
    bsdf.inputs['Base Color'].default_value = (*lin, 1.0)
    bsdf.inputs['Roughness'].default_value = rough
    bsdf.inputs['Metallic'].default_value = metal
    if emit:
        bsdf.inputs['Emission Color'].default_value = (*lin, 1.0)
        bsdf.inputs['Emission Strength'].default_value = strength
    m.diffuse_color = (*lin, 1.0)
    return m


M = {
    'Body': material('Body', '4A5360', 0.45, 0.6),
    'Polymer': material('Polymer', '1E2126', 0.7),
    'Metal': material('Metal', '2B2F35', 0.35, 0.9),
    'Accent': material('Accent', 'E2683A', 0.4, 0.3),
    'Glow': material('Glow', '3FE0FF', 0.2, 0.0, emit=True, strength=4.0),
    'Lens': material('Lens', '62C6FF', 0.05, 0.2),
    'Rubber': material('Rubber', '141518', 0.95),
}


# ------------------------------------------------------------------ helpers
def new_object(name, bm, mat):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    me.materials.append(M[mat])
    ob = bpy.data.objects.new(name, me)
    scene.collection.objects.link(ob)
    return ob


def box(name, size, loc, mat, rot=(0, 0, 0), bevel=0.003):
    """A box with softly bevelled edges (flat shaded, hard-surface)."""
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2]))
    if bevel > 0:
        b = min(bevel, min(size) * 0.45)
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=b, segments=2, affect='EDGES', profile=0.6)
    ob = new_object(name, bm, mat)
    ob.location = loc
    ob.rotation_euler = rot
    return ob


def cyl(name, r, length, loc, mat, axis='X', r2=None, verts=28, rot_extra=(0, 0, 0)):
    """A cylinder (or cone when r2 is given) of `length` centred on loc."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=verts,
                          radius1=r, radius2=r if r2 is None else r2, depth=length)
    for f in bm.faces:
        # smooth the sides, keep the caps flat
        f.smooth = abs(f.normal.z) < 0.5
    ob = new_object(name, bm, mat)
    ob.location = loc
    if axis == 'X':
        ob.rotation_euler = (0, math.pi / 2, 0)
    elif axis == 'Y':
        ob.rotation_euler = (math.pi / 2, 0, 0)
    else:
        ob.rotation_euler = rot_extra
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
    bpy.ops.object.material_slot_remove_unused()
    return ob


def place(ob, loc, rot=(0, 0, 0)):
    """Move a joined part into position, then bake the transform in."""
    ob.location = loc
    ob.rotation_euler = rot
    bpy.ops.object.select_all(action='DESELECT')
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return ob


# ------------------------------------------------------------------ receiver
def receiver():
    p = []
    # Upper and lower receiver, painted.
    p.append(box('Upper', (0.44, 0.068, 0.085), (0.09, 0, 0.0425), 'Body', bevel=0.007))
    p.append(box('TopCover', (0.40, 0.060, 0.016), (0.09, 0, 0.090), 'Polymer', bevel=0.004))
    p.append(box('Lower', (0.30, 0.062, 0.060), (0.03, 0, -0.030), 'Body', bevel=0.006))
    p.append(box('Magwell', (0.095, 0.066, 0.055), (0.125, 0, -0.075), 'Body', bevel=0.006))
    # Side plates in the accent colour.
    p.append(box('SidePlate', (0.10, 0.0705, 0.030), (0.000, 0, 0.032), 'Accent', bevel=0.004))
    # Ejection port (a dark inset) and charging handle.
    p.append(box('Port', (0.075, 0.0700, 0.024), (0.175, 0, 0.052), 'Metal', bevel=0.003))
    p.append(box('Charger', (0.030, 0.095, 0.012), (-0.100, 0, 0.074), 'Accent', bevel=0.003))
    # Top rail with teeth.
    p.append(box('Rail', (0.62, 0.030, 0.012), (0.24, 0, 0.104), 'Metal', bevel=0.002))
    for k in range(24):
        p.append(box('Tooth', (0.012, 0.034, 0.008), (-0.058 + k * 0.025, 0, 0.114), 'Metal', bevel=0.0015))
    # Handguard with vents and a glow strip along each side.
    p.append(box('Handguard', (0.30, 0.074, 0.088), (0.46, 0, 0.035), 'Polymer', bevel=0.010))
    for k in range(4):
        p.append(box('Vent', (0.040, 0.0765, 0.014), (0.37 + 0.06 * k, 0, 0.040), 'Metal', bevel=0.004))
    p.append(box('GlowStrip', (0.24, 0.0770, 0.006), (0.46, 0, 0.004), 'Glow', bevel=0.002))
    p.append(box('GlowMark', (0.07, 0.0712, 0.005), (0.08, 0, 0.068), 'Glow', bevel=0.002))
    # Barrel stub and gas block.
    p.append(cyl('Barrel', 0.013, 0.11, (0.66, 0, 0.050), 'Metal'))
    p.append(box('GasBlock', (0.030, 0.034, 0.034), (0.625, 0, 0.050), 'Metal', bevel=0.004))
    # Pistol grip with a rubber panel, trigger and guard.
    p.append(box('Grip', (0.052, 0.058, 0.150), (-0.045, 0, -0.115), 'Polymer', rot=(0, 0.32, 0), bevel=0.010))
    p.append(box('GripPanel', (0.030, 0.0605, 0.100), (-0.050, 0, -0.120), 'Rubber', rot=(0, 0.32, 0), bevel=0.004))
    p.append(box('GuardBar', (0.075, 0.012, 0.008), (0.020, 0, -0.108), 'Metal', bevel=0.002))
    p.append(box('GuardFront', (0.008, 0.012, 0.050), (0.055, 0, -0.084), 'Metal', bevel=0.002))
    p.append(box('Trigger', (0.008, 0.008, 0.032), (0.022, 0, -0.078), 'Accent', rot=(0, 0.3, 0), bevel=0.002))
    # Buffer tube stub the stocks fit over.
    p.append(cyl('Buffer', 0.020, 0.06, (-0.155, 0, 0.045), 'Metal'))
    return join('Receiver', p)


# ------------------------------------------------------------------ sights
def sight_iron():
    p = [
        box('RearBase', (0.030, 0.030, 0.020), (-0.040, 0, 0.128), 'Metal'),
        box('RearPostL', (0.014, 0.007, 0.028), (-0.040, 0.010, 0.150), 'Metal', bevel=0.002),
        box('RearPostR', (0.014, 0.007, 0.028), (-0.040, -0.010, 0.150), 'Metal', bevel=0.002),
        box('FrontBase', (0.030, 0.030, 0.022), (0.530, 0, 0.128), 'Metal'),
        box('FrontPost', (0.006, 0.006, 0.030), (0.530, 0, 0.152), 'Accent', bevel=0.0015),
        box('FrontWingL', (0.022, 0.006, 0.036), (0.530, 0.014, 0.150), 'Metal', bevel=0.002),
        box('FrontWingR', (0.022, 0.006, 0.036), (0.530, -0.014, 0.150), 'Metal', bevel=0.002),
    ]
    return join('Sight_0', p)


def sight_reflex():
    p = [
        box('Base', (0.090, 0.036, 0.018), (0.100, 0, 0.124), 'Polymer', bevel=0.004),
        box('Body', (0.055, 0.052, 0.020), (0.115, 0, 0.142), 'Body', bevel=0.005),
        box('PostL', (0.050, 0.008, 0.052), (0.115, 0.025, 0.176), 'Body', bevel=0.003),
        box('PostR', (0.050, 0.008, 0.052), (0.115, -0.025, 0.176), 'Body', bevel=0.003),
        box('Hood', (0.060, 0.060, 0.010), (0.115, 0, 0.204), 'Body', bevel=0.003),
        box('Lens', (0.004, 0.042, 0.044), (0.128, 0, 0.176), 'Lens', bevel=0.0),
        box('Knob', (0.020, 0.012, 0.014), (0.100, 0.034, 0.142), 'Accent', bevel=0.003),
    ]
    return join('Sight_1', p)


def sight_scope():
    z = 0.172
    p = [
        box('RingA', (0.022, 0.040, 0.050), (0.030, 0, 0.132), 'Metal', bevel=0.004),
        box('RingB', (0.022, 0.040, 0.050), (0.170, 0, 0.132), 'Metal', bevel=0.004),
        cyl('Tube', 0.020, 0.280, (0.100, 0, z), 'Body'),
        cyl('Objective', 0.020, 0.055, (0.268, 0, z), 'Body', r2=0.031),
        cyl('Eyepiece', 0.027, 0.045, (-0.062, 0, z), 'Body', r2=0.020),
        cyl('ObjLens', 0.028, 0.004, (0.296, 0, z), 'Lens'),
        cyl('EyeLens', 0.024, 0.004, (-0.085, 0, z), 'Lens'),
        cyl('ElevTurret', 0.012, 0.022, (0.100, 0, z + 0.028), 'Accent', axis='Z'),
        cyl('WindTurret', 0.012, 0.022, (0.100, 0.028, z), 'Accent', axis='Y'),
        cyl('ObjRing', 0.0325, 0.010, (0.290, 0, z), 'Accent'),
    ]
    return join('Sight_2', p)


# ------------------------------------------------------------------ muzzles
def barrel_hider():
    p = [cyl('Hider', 0.017, 0.065, (0.745, 0, 0.050), 'Metal')]
    for k in range(4):
        p.append(box('Slot', (0.040, 0.036, 0.005), (0.752, 0, 0.050), 'Polymer',
                     rot=(k * math.pi / 4, 0, 0), bevel=0.0))
    return join('Barrel_0', p)


def barrel_suppressor():
    p = [
        cyl('Can', 0.028, 0.240, (0.830, 0, 0.050), 'Body'),
        cyl('CapA', 0.030, 0.014, (0.716, 0, 0.050), 'Metal'),
        cyl('CapB', 0.030, 0.014, (0.944, 0, 0.050), 'Metal'),
        cyl('Band', 0.0288, 0.022, (0.800, 0, 0.050), 'Accent'),
        cyl('Bore', 0.009, 0.004, (0.952, 0, 0.050), 'Rubber'),
    ]
    return join('Barrel_1', p)


def barrel_comp():
    p = [box('Brake', (0.105, 0.046, 0.046), (0.765, 0, 0.050), 'Accent', bevel=0.008)]
    for k in range(3):
        p.append(box('Port', (0.012, 0.050, 0.022), (0.740 + 0.025 * k, 0, 0.052), 'Polymer', bevel=0.002))
        p.append(box('TopPort', (0.012, 0.022, 0.050), (0.740 + 0.025 * k, 0, 0.058), 'Polymer', bevel=0.002))
    p.append(cyl('Bore', 0.009, 0.004, (0.819, 0, 0.050), 'Rubber'))
    return join('Barrel_2', p)


# ------------------------------------------------------------------ magazines
MAG_TOP = (0.125, 0, -0.100)


def mag_standard():
    p = [
        box('Mag', (0.064, 0.032, 0.160), (0, 0, -0.080), 'Polymer', bevel=0.006),
        box('Rib', (0.050, 0.0335, 0.008), (0, 0, -0.050), 'Metal', bevel=0.002),
        box('Plate', (0.072, 0.036, 0.014), (0, 0, -0.163), 'Accent', bevel=0.004),
    ]
    return place(join('Mag_0', p), MAG_TOP, (0, -0.12, 0))


def mag_extended():
    p = []
    x, z, phi, L = 0.0, 0.0, 0.08, 0.090
    for k in range(3):
        d = Vector((math.sin(phi), 0, -math.cos(phi)))
        c = Vector((x, 0, z)) + d * (L / 2)
        p.append(box('Seg', (0.064, 0.032, L + 0.004), tuple(c), 'Polymer', rot=(0, -phi, 0), bevel=0.005))
        x, z = x + d.x * L, z + d.z * L
        phi += 0.13
    p.append(box('Plate', (0.072, 0.036, 0.014), (x, 0, z - 0.004), 'Accent', rot=(0, -(phi - 0.13), 0), bevel=0.004))
    p.append(box('Window', (0.012, 0.0335, 0.06), (0.0, 0, -0.06), 'Glow', bevel=0.002))
    return place(join('Mag_1', p), MAG_TOP)


def mag_drum():
    p = [
        box('Neck', (0.064, 0.032, 0.070), (0, 0, -0.035), 'Polymer', bevel=0.005),
        cyl('Drum', 0.085, 0.068, (0.015, 0, -0.140), 'Polymer', axis='Y', verts=40),
        cyl('Face', 0.060, 0.072, (0.015, 0, -0.140), 'Accent', axis='Y', verts=40),
        cyl('Key', 0.014, 0.090, (0.015, 0, -0.140), 'Metal', axis='Y'),
        cyl('Rim', 0.087, 0.012, (0.015, 0, -0.140), 'Metal', axis='Y', verts=40),
    ]
    return place(join('Mag_2', p), MAG_TOP, (0, -0.08, 0))


# ------------------------------------------------------------------ stocks
def stock_fixed():
    p = [
        box('Main', (0.26, 0.050, 0.080), (-0.300, 0, 0.032), 'Polymer', bevel=0.010),
        box('Belly', (0.17, 0.048, 0.070), (-0.355, 0, -0.020), 'Polymer', bevel=0.012),
        box('Stripe', (0.13, 0.052, 0.012), (-0.300, 0, 0.050), 'Accent', bevel=0.003),
        box('Pad', (0.026, 0.058, 0.170), (-0.440, 0, 0.000), 'Rubber', bevel=0.008),
    ]
    return join('Stock_0', p)


def stock_skeleton():
    p = [
        cyl('TopTube', 0.012, 0.25, (-0.295, 0, 0.050), 'Metal'),
        box('Strut', (0.25, 0.014, 0.012), (-0.300, 0, -0.025), 'Metal', rot=(0, -0.29, 0), bevel=0.003),
        box('Plate', (0.020, 0.050, 0.160), (-0.425, 0, -0.005), 'Body', bevel=0.005),
        box('Pad', (0.014, 0.054, 0.150), (-0.440, 0, -0.005), 'Rubber', bevel=0.004),
        box('Cheek', (0.10, 0.030, 0.016), (-0.330, 0, 0.072), 'Polymer', bevel=0.004),
        box('Clamp', (0.030, 0.034, 0.034), (-0.185, 0, 0.045), 'Accent', bevel=0.004),
    ]
    return join('Stock_1', p)


def stock_brace():
    p = [
        box('Block', (0.30, 0.060, 0.110), (-0.310, 0, 0.020), 'Body', bevel=0.014),
        box('Riser', (0.16, 0.050, 0.030), (-0.300, 0, 0.088), 'Polymer', bevel=0.008),
        box('Spur', (0.12, 0.055, 0.060), (-0.400, 0, -0.050), 'Polymer', bevel=0.012),
        box('StripeA', (0.20, 0.0625, 0.010), (-0.300, 0, 0.046), 'Accent', bevel=0.002),
        box('StripeB', (0.20, 0.0625, 0.010), (-0.300, 0, 0.026), 'Accent', bevel=0.002),
        box('Pad', (0.036, 0.066, 0.200), (-0.472, 0, 0.004), 'Rubber', bevel=0.010),
    ]
    return join('Stock_2', p)


# ------------------------------------------------------------------ build
objects = [
    receiver(),
    sight_iron(), sight_reflex(), sight_scope(),
    barrel_hider(), barrel_suppressor(), barrel_comp(),
    mag_standard(), mag_extended(), mag_drum(),
    stock_fixed(), stock_skeleton(), stock_brace(),
]
tris = 0
for ob in objects:
    ob.data.calc_loop_triangles()
    tris += len(ob.data.loop_triangles)
    print(f'  {ob.name:10s} {len(ob.data.loop_triangles):6d} tris  '
          f'{", ".join(m.name for m in ob.data.materials)}')
print(f'  total      {tris:6d} tris')

for ob in bpy.data.objects:
    ob.select_set(ob in objects)
glb = os.path.join(OUT, 'rifle.glb')
bpy.ops.export_scene.gltf(filepath=glb, export_format='GLB', use_selection=True,
                          export_yup=True, export_apply=True, export_animations=False,
                          export_cameras=False, export_lights=False)
print('wrote', glb, os.path.getsize(glb), 'bytes')

# ------------------------------------------------------------------ previews
scene.render.engine = 'BLENDER_WORKBENCH'
scene.display.shading.light = 'STUDIO'
scene.display.shading.color_type = 'MATERIAL'
scene.display.shading.show_cavity = True
scene.display.shading.show_shadows = False
cam_data = bpy.data.cameras.new('Cam')
cam = bpy.data.objects.new('Cam', cam_data)
scene.collection.objects.link(cam)
scene.camera = cam
scene.render.resolution_x, scene.render.resolution_y = 1400, 700


def shot(path, loadout, loc, target, ortho=None):
    for ob in objects:
        name = ob.name
        show = name == 'Receiver' or any(name == f'{slot}_{loadout[i]}'
                                         for i, slot in enumerate(('Sight', 'Barrel', 'Mag', 'Stock')))
        ob.hide_render = not show
    cam.location = loc
    cam.rotation_euler = (Vector(target) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
    if ortho:
        cam_data.type = 'ORTHO'
        cam_data.ortho_scale = ortho
    else:
        cam_data.type = 'PERSP'
        cam_data.lens = 50
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)


for k in range(3):
    shot(os.path.join(OUT, f'preview_side_{k}.png'), (k, k, k, k), (0.2, -3, 0.0), (0.2, 0, 0.0), ortho=1.45)
shot(os.path.join(OUT, 'preview_34.png'), (1, 1, 1, 1), (1.3, -1.6, 0.7), (0.2, 0, 0.0))
bpy.ops.wm.save_as_mainfile(filepath=os.path.join(OUT, 'rifle.blend'))
