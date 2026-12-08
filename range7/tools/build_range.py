# Blender headless: the Range 7 indoor warehouse shooting range -> models/range.glb
#
# usage: blender -b --factory-startup -P tools/build_range.py [-- --preview]
#
# Blender space: Z up, the shooter stands at the origin facing -Y (downrange).
# glTF space after export: Y up, downrange is +Z.
#
# Node layout the game script relies on (range.luau):
#   Static                 every fixed part of the building, one mesh
#   T<n>                   a target's base: rises from / sinks under the floor,
#                          slides along its rail for movers
#   T<n>_Flip              pop-ups only: hinges the silhouette up and down
#   T<n>_Hinge             steel plates only: swings when hit
#   T<n>_Face              the face that takes hits, origin at its centre,
#                          front facing the shooter (glTF -Z), in its local x/y
#   T<n>_Alt               pop-ups only: the no-shoot (civilian) face
#   T<n>_Stand             the stand, moves with the base
# Materials are named for the shader: Concrete, Wall, Steel, Wood, Paper, Plate,
# Hostile, Civilian, Lamp, Paint, Sign, SignText, Sandbag, Backstop, Rail, Panel.
import bpy, bmesh, math, os, sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(os.path.dirname(HERE), 'models')
os.makedirs(OUT, exist_ok=True)
PREVIEW = '--preview' in sys.argv

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene

MATS = {}
COLORS = {
    'Concrete': (0.45, 0.44, 0.42), 'Wall': (0.35, 0.37, 0.38), 'Steel': (0.2, 0.21, 0.22),
    'Wood': (0.5, 0.36, 0.22), 'Paper': (0.92, 0.9, 0.84), 'Plate': (0.85, 0.85, 0.82),
    'Hostile': (0.6, 0.15, 0.12), 'Civilian': (0.6, 0.75, 0.9), 'Lamp': (1, 0.95, 0.8),
    'Paint': (0.95, 0.75, 0.1), 'Sign': (0.08, 0.09, 0.1), 'SignText': (0.95, 0.95, 0.9),
    'Sandbag': (0.45, 0.4, 0.3), 'Backstop': (0.07, 0.07, 0.075), 'Rail': (0.3, 0.3, 0.32),
    'Panel': (0.16, 0.18, 0.2),
}


def mat(name):
    if name not in MATS:
        m = bpy.data.materials.new(name)
        m.diffuse_color = (*COLORS[name], 1)
        m.use_nodes = True
        bsdf = m.node_tree.nodes.get('Principled BSDF')
        if bsdf:
            bsdf.inputs['Base Color'].default_value = (*COLORS[name], 1)
            if name == 'Lamp':
                bsdf.inputs['Emission Color'].default_value = (1, 0.95, 0.8, 1)
                bsdf.inputs['Emission Strength'].default_value = 8
        MATS[name] = m
    return MATS[name]


def link(o, parent=None):
    scene.collection.objects.link(o)
    if parent is not None:
        o.parent = parent
    return o


def box(name, size, loc, material, rot=(0, 0, 0), parent=None):
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co.x *= size[0]; v.co.y *= size[1]; v.co.z *= size[2]
    bm.to_mesh(me); bm.free()
    me.materials.append(mat(material))
    o = bpy.data.objects.new(name, me)
    o.location = loc; o.rotation_euler = rot
    return link(o, parent)


def cyl(name, r, depth, loc, material, axis='Z', verts=24, parent=None):
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=verts, radius1=r, radius2=r, depth=depth)
    bm.to_mesh(me); bm.free()
    me.materials.append(mat(material))
    o = bpy.data.objects.new(name, me)
    o.location = loc
    if axis == 'X':
        o.rotation_euler = (0, math.pi / 2, 0)
    elif axis == 'Y':
        o.rotation_euler = (math.pi / 2, 0, 0)
    for p in o.data.polygons:
        p.use_smooth = False
    return link(o, parent)


def text(name, body, loc, size, material, rot=(math.pi / 2, 0, 0), align='CENTER', extrude=0.01):
    cu = bpy.data.curves.new(name, 'FONT')
    cu.body = body
    cu.size = size
    cu.extrude = extrude
    cu.align_x = align
    cu.align_y = 'CENTER'
    o = bpy.data.objects.new(name, cu)
    o.location = loc; o.rotation_euler = rot
    link(o)
    o.data.materials.append(mat(material))
    bpy.context.view_layer.objects.active = o
    o.select_set(True)
    bpy.ops.object.convert(target='MESH')
    o.select_set(False)
    return o


def empty(name, loc=(0, 0, 0), parent=None):
    o = bpy.data.objects.new(name, None)
    o.location = loc
    return link(o, parent)


static = []
S = static.append

# ------------------------------------------------------------------ building
W, NEAR, FAR, H = 8.0, 5.0, -48.0, 8.0
L = NEAR - FAR
S(box('Floor', (2 * W, L, 0.2), (0, (NEAR + FAR) / 2, -0.1), 'Concrete'))
S(box('Roof', (2 * W, L, 0.2), (0, (NEAR + FAR) / 2, H + 0.1), 'Steel'))
S(box('WallL', (0.2, L, H), (-W - 0.1, (NEAR + FAR) / 2, H / 2), 'Wall'))
S(box('WallR', (0.2, L, H), (W + 0.1, (NEAR + FAR) / 2, H / 2), 'Wall'))
S(box('WallNear', (2 * W, 0.2, H), (0, NEAR + 0.1, H / 2), 'Wall'))
S(box('Backstop', (2 * W, 0.6, H), (0, FAR - 0.3, H / 2), 'Backstop'))
# Sloped berm in front of the backstop.
S(box('Berm', (2 * W, 3.0, 1.6), (0, FAR + 1.2, 0.2), 'Backstop', rot=(-0.5, 0, 0)))
# Steel columns and roof trusses every 8 m; a skirt of acoustic panels low on the walls.
for y in range(4, int(FAR), -8):
    for x in (-W + 0.25, W - 0.25):
        S(box('Column', (0.3, 0.3, H), (x, y, H / 2), 'Steel'))
    S(box('Truss', (2 * W, 0.25, 0.45), (0, y, H - 0.6), 'Steel'))
    S(box('TrussLow', (2 * W, 0.12, 0.12), (0, y, H - 1.6), 'Steel'))
    for k in range(8):
        x = -W + 1 + k * 2
        S(box('Strut', (0.08, 0.08, 1.2), (x, y, H - 1.1), 'Steel', rot=(0, 0.6 * (1 if k % 2 else -1), 0)))
for side in (-1, 1):
    for y in range(2, int(FAR) + 6, -4):
        S(box('Baffle', (0.12, 3.6, 2.4), (side * (W - 0.12), y - 2, 1.6), 'Panel'))
# Overhead baffles across the range (stop a stray round from leaving).
for y in (-6, -18, -30):
    S(box('Overhead', (2 * W, 0.3, 1.4), (0, y, H - 2.6), 'Panel'))

# Hanging lamps (the shader lights the range from these positions).
LAMPS = [(0, y) for y in (-1.5, -9, -17, -25, -33, -41)]
for x, y in LAMPS:
    S(box('LampHousing', (1.6, 0.5, 0.18), (x, y, 5.6), 'Steel'))
    S(box('LampTube', (1.45, 0.36, 0.05), (x, y, 5.49), 'Lamp'))
    for dx in (-0.7, 0.7):
        S(box('LampCable', (0.02, 0.02, 2.3), (x + dx, y, 6.85), 'Steel'))
for x, y in [(-5, -5), (5, -5), (-5, -21), (5, -21), (-5, -37), (5, -37)]:
    S(box('SideHousing', (0.5, 1.2, 0.15), (x, y, 6.4), 'Steel'))
    S(box('SideTube', (0.36, 1.05, 0.04), (x, y, 6.31), 'Lamp'))

# ------------------------------------------------------------------ firing line
S(box('Counter', (3.2, 0.55, 0.06), (0, -0.95, 1.02), 'Wood'))
S(box('CounterFront', (3.2, 0.05, 0.95), (0, -1.2, 0.5), 'Panel'))
S(box('CounterLip', (3.2, 0.06, 0.08), (0, -1.21, 1.05), 'Paint'))
for x in (-1.65, 1.65):
    S(box('Partition', (0.08, 0.9, 2.2), (x, -0.7, 1.1), 'Panel'))  # counter-depth only: keeps the over-shoulder view clear
    S(box('PartitionTrim', (0.1, 0.92, 0.06), (x, -0.7, 2.2), 'Paint'))
    S(box('Bay', (0.08, 1.9, 2.2), (x * 2.2, -0.2, 1.1), 'Panel'))
for x in (-3.6, 3.6):
    S(box('CounterSide', (3.0, 0.55, 0.06), (x, -0.95, 1.02), 'Wood'))
    S(box('CounterSideFront', (3.0, 0.05, 0.95), (x, -1.2, 0.5), 'Panel'))
S(box('AmmoBox', (0.36, 0.2, 0.16), (-0.95, -0.9, 1.13), 'Steel'))
S(box('AmmoLid', (0.38, 0.22, 0.03), (-0.95, -0.9, 1.22), 'Paint'))
S(box('Mag', (0.08, 0.035, 0.2), (0.85, -0.85, 1.07), 'Steel', rot=(0, 0.2, 1.5)))
S(box('Mag2', (0.08, 0.035, 0.2), (0.95, -0.9, 1.07), 'Steel', rot=(0, 0.2, 1.4)))
S(box('EarMuffs', (0.2, 0.12, 0.08), (1.2, -0.85, 1.09), 'Rail'))
# Firing line and lane paint.
S(box('FiringLine', (2 * W - 0.4, 0.12, 0.012), (0, -1.45, 0.006), 'Paint'))
for y in (-10, -20, -30, -40):
    S(box('DistanceLine', (2 * W - 0.4, 0.08, 0.012), (0, y + 0.6, 0.006), 'SignText'))
for x in (-5.4, -1.8, 1.8, 5.4):
    S(box('LaneLine', (0.06, 44.0, 0.012), (x, -24, 0.006), 'Paint'))

# Distance signs hanging over the lanes, and the range name stencilled on the wall.
for y, label in ((-10, '10 M'), (-20, '20 M'), (-30, '30 M'), (-40, '40 M')):
    for x in (-6.4, 6.4):
        S(box('SignBoard', (1.4, 0.06, 0.6), (x, y, 4.4), 'Sign'))
        S(text('SignLabel', label, (x, y + 0.035, 4.4), 0.38, 'SignText', rot=(math.pi / 2, 0, math.pi)))
        S(box('SignChain', (0.02, 0.02, 3.2), (x, y, 6.3), 'Steel'))
S(text('Stencil', 'RANGE 07', (-W + 0.02, -9, 3.6), 1.6, 'SignText', rot=(math.pi / 2, 0, math.pi / 2), extrude=0.005))
S(text('Stencil2', 'EYES AND EARS ON', (W - 0.02, -3.5, 3.0), 0.55, 'Paint', rot=(math.pi / 2, 0, -math.pi / 2), extrude=0.005))

# Props: crates, drums, sandbags, a weapons rack.
for (x, y, s) in [(-7.0, -3.0, 0.9), (-7.0, -4.1, 0.9), (-7.0, -3.5, 0.7), (7.0, -26.0, 1.0), (6.9, -27.2, 0.8),
                  (-6.9, -31.0, 1.0), (7.0, -8.5, 0.8)]:
    z = s / 2 + (0.9 if (x, y) == (-7.0, -3.5) else 0)
    S(box('Crate', (s, s, s), (x, y, z), 'Wood'))
    S(box('CrateBand', (s + 0.02, 0.08, s + 0.02), (x, y, z), 'Steel'))
for (x, y) in [(6.9, -1.0), (6.9, -1.75), (-6.9, -14.0), (6.8, -38)]:
    S(cyl('Drum', 0.3, 0.9, (x, y, 0.45), 'Hostile', verts=20))
    S(cyl('DrumRim', 0.31, 0.04, (x, y, 0.86), 'Steel', verts=20))
for row in range(3):
    for k in range(9):
        x = -5.6 + k * 1.4 + (0.7 if row % 2 else 0)
        S(box('Sandbag', (1.3, 0.55, 0.32), (x, -44.0, 0.17 + row * 0.3), 'Sandbag', rot=(0, 0, 0.05 * ((k % 3) - 1))))
S(box('Rack', (0.1, 2.4, 1.8), (W - 0.3, 1.6, 0.9), 'Steel'))
for k in range(5):
    S(box('RackRifle', (0.06, 0.08, 1.0), (W - 0.42, 0.7 + k * 0.45, 1.0), 'Sign', rot=(0, -0.12, 0)))

# Rails for the moving targets.
for y in (-14.0, -22.0):
    S(box('Rail', (12.5, 0.08, 0.06), (0, y + 0.15, 0.03), 'Rail'))
    S(box('Rail', (12.5, 0.08, 0.06), (0, y - 0.15, 0.03), 'Rail'))
    S(box('RailEndL', (0.3, 0.5, 0.25), (-6.3, y, 0.12), 'Paint'))
    S(box('RailEndR', (0.3, 0.5, 0.25), (6.3, y, 0.12), 'Paint'))

# ------------------------------------------------------------------ targets
targets = []


def bullseye(n, x, y, size=0.72, height=1.45, mover=False):
    base = empty(f'T{n}', (x, y, 0))
    face = empty(f'T{n}_Face', (0, 0, height), base)
    box(f'T{n}_Board', (size, 0.03, size), (0, 0, 0), 'Wood', parent=face)
    box(f'T{n}_Paper', (size - 0.06, 0.004, size - 0.06), (0, 0.017, 0), 'Paper', parent=face)
    stand = empty(f'T{n}_Stand', (0, 0, 0), base)
    if mover:
        box('Trolley', (0.7, 0.45, 0.2), (0, 0, 0.16), 'Steel', parent=stand)
        box('Post', (0.08, 0.08, height - size / 2), (0, 0, (height - size / 2) / 2 + 0.2), 'Steel', parent=stand)
    else:
        for dx in (-size / 2 + 0.04, size / 2 - 0.04):
            box('Leg', (0.05, 0.05, height - size / 2), (dx, -0.02, (height - size / 2) / 2), 'Wood', parent=stand)
        box('Foot', (size + 0.2, 0.5, 0.06), (0, 0, 0.03), 'Steel', parent=stand)
    targets.append(base)


def plate(n, x, y):
    base = empty(f'T{n}', (x, y, 0))
    stand = empty(f'T{n}_Stand', (0, 0, 0), base)
    for dx in (-0.45, 0.45):
        box('Upright', (0.06, 0.06, 1.75), (dx, 0, 0.875), 'Steel', parent=stand)
    box('TopBar', (0.96, 0.07, 0.07), (0, 0, 1.75), 'Steel', parent=stand)
    box('Feet', (1.1, 0.6, 0.06), (0, 0, 0.03), 'Steel', parent=stand)
    hinge = empty(f'T{n}_Hinge', (0, 0, 1.72), base)
    for dx in (-0.1, 0.1):
        box('Chain', (0.02, 0.02, 0.22), (dx, 0, -0.11), 'Rail', parent=hinge)
    face = empty(f'T{n}_Face', (0, 0, -0.46), hinge)
    cyl(f'T{n}_Disc', 0.25, 0.02, (0, 0, 0), 'Plate', axis='Y', verts=32, parent=face)
    targets.append(base)


def silhouette(face, material):
    box('Torso', (0.46, 0.02, 0.5), (0, 0, -0.16), material, parent=face)
    box('Shoulders', (0.36, 0.02, 0.12), (0, 0, 0.12), material, parent=face)
    box('Neck', (0.12, 0.02, 0.1), (0, 0, 0.2), material, parent=face)
    cyl('Head', 0.12, 0.02, (0, 0, 0.33), material, axis='Y', verts=24, parent=face)


def popup(n, x, y):
    base = empty(f'T{n}', (x, y, 0))
    stand = empty(f'T{n}_Stand', (0, 0, 0), base)
    box('Housing', (0.7, 0.4, 0.22), (0, 0.05, 0.11), 'Steel', parent=stand)
    box('Stripe', (0.72, 0.02, 0.06), (0, 0.26, 0.15), 'Paint', parent=stand)
    flip = empty(f'T{n}_Flip', (0, 0, 0.2), base)
    box('Arm', (0.05, 0.05, 0.62), (0, -0.02, 0.31), 'Steel', parent=flip)
    face = empty(f'T{n}_Face', (0, 0, 1.0), flip)
    silhouette(face, 'Hostile')
    alt = empty(f'T{n}_Alt', (0, 0, 1.0), flip)
    silhouette(alt, 'Civilian')
    targets.append(base)


n = 0
for x in (-3.2, -1.6, 0.0, 1.6, 3.2):        # 1-5   drill 1: basics
    bullseye(n := n + 1, x, -10.0)
for x in (-2.4, 0.0, 2.4):                   # 6-8   drill 2: recoil (steel)
    plate(n := n + 1, x, -16.0)
for (x, y) in [(-4.0, -12.0), (-1.5, -14.0), (1.5, -13.0), (4.0, -15.0), (-2.8, -20.0), (2.8, -21.0)]:
    popup(n := n + 1, x, y)                  # 9-14  drills 3 and 6: pop-ups
for y in (-14.0, -22.0):                     # 15-16 drill 4: movers
    bullseye(n := n + 1, 0.0, y, size=0.62, height=1.35, mover=True)
for x in (-1.6, 0.0, 1.6):                   # 17-19 drill 5: precision at 40 m
    bullseye(n := n + 1, x, -40.0, size=0.5, height=1.5)
print('TARGETS', n)

# ------------------------------------------------------------------ join the static parts
bpy.ops.object.select_all(action='DESELECT')
for o in static:
    o.select_set(True)
bpy.context.view_layer.objects.active = static[0]
bpy.ops.object.join()
static[0].name = 'Static'

# Each target's mesh parts: join them per parent so a node has one mesh.
def join_children(parent_name):
    p = bpy.data.objects[parent_name]
    kids = [c for c in p.children if c.type == 'MESH']
    if not kids:
        return
    bpy.ops.object.select_all(action='DESELECT')
    for c in kids:
        c.select_set(True)
    bpy.context.view_layer.objects.active = kids[0]
    if len(kids) > 1:
        bpy.ops.object.join()
    # Bake the mesh's own placement so its local space is the parent's: the
    # game's hit tests and the shader's bullet holes both use face-local x/y.
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    kids[0].name = parent_name + '_Mesh'

for k in range(1, n + 1):
    for suffix in ('_Face', '_Alt', '_Stand', '_Flip', '_Hinge'):
        if (f'T{k}{suffix}') in bpy.data.objects:
            join_children(f'T{k}{suffix}')

tris = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in bpy.data.objects if o.type == 'MESH')
print('TRIS', tris, 'OBJECTS', len(bpy.data.objects))

if PREVIEW:
    scene.render.engine = 'BLENDER_EEVEE'
    scene.render.resolution_x, scene.render.resolution_y = 1280, 720
    world = bpy.data.worlds.new('W'); world.color = (0.05, 0.05, 0.06); scene.world = world
    for x, y in LAMPS:
        l = bpy.data.objects.new('L', bpy.data.lights.new('L', 'POINT'))
        l.data.energy = 900; l.location = (x, y, 5.2); scene.collection.objects.link(l)
    cam = bpy.data.objects.new('Cam', bpy.data.cameras.new('Cam'))
    cam.data.lens = 24
    scene.collection.objects.link(cam); scene.camera = cam
    from mathutils import Vector
    for k, (loc, tgt) in enumerate([((-0.6, 1.9, 1.75), (0, -14, 1.3)), ((6, 3, 5), (-2, -20, 1))]):
        cam.location = loc
        cam.rotation_euler = (Vector(tgt) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
        scene.render.filepath = os.path.join(OUT, f'range_preview_{k}.png')
        bpy.ops.render.render(write_still=True)

bpy.ops.object.select_all(action='SELECT')
bpy.ops.export_scene.gltf(filepath=os.path.join(OUT, 'range.glb'), export_format='GLB', use_selection=True,
                          export_yup=True, export_apply=True, export_animations=False,
                          export_cameras=False, export_lights=False)
print('EXPORTED', os.path.getsize(os.path.join(OUT, 'range.glb')))
