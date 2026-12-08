# Blender headless: Mixamo X Bot + rifle clips + the Armory KV-7 -> models/soldier.glb
#
# usage: blender -b --factory-startup -P tools/mixamo_convert.py -- <mixamo folder> [--preview]
#
# The Mixamo files stay local (Adobe's terms don't allow redistributing them on
# their own); only the built .riv is committed. Put these in <mixamo folder>:
#   X Bot.fbx, Rifle Idle.fbx, Rifle Aiming Idle.fbx, Firing Rifle.fbx, Reloading.fbx
#
# The rifle comes from ../armory/models/rifle.glb. It is fitted between the
# palms in the aiming pose (grip in the right hand, handguard in the left) and
# parented to the right hand bone, so every clip carries it.
import bpy, sys, os, math
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
OUT = os.path.join(ROOT, 'models')
RIFLE = os.path.abspath(os.path.join(ROOT, '..', 'armory', 'models', 'rifle.glb'))

args = sys.argv[sys.argv.index('--') + 1:]
SRC = args[0]
PREVIEW = '--preview' in args
os.makedirs(OUT, exist_ok=True)

CLIPS = {
    'Rifle Idle.fbx': 'Idle',
    'Rifle Aiming Idle.fbx': 'Aim',
    'Firing Rifle.fbx': 'Fire',
    'Reloading.fbx': 'Reload',
}
RIFLE_SCALE = 0.82
# Rifle-model points (Blender rifle space, +X muzzle, Z up) that the palms hold.
GRIP = Vector((-0.050, 0.0, -0.085))
FORE = Vector((0.330, 0.0, -0.010))
MUZZLE = Vector((0.790, 0.0, 0.050))

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=os.path.join(SRC, 'X Bot.fbx'))
arm = next(o for o in bpy.data.objects if o.type == 'ARMATURE')
arm.name = 'Soldier'
DECIMATE = 0.4  # X Bot is ~61k triangles; native runtimes give a script call 200 ms to parse it
for o in bpy.data.objects:
    if o.type == 'MESH':
        for m in o.data.materials:
            m.name = 'BotJoints' if 'Joint' in o.name else 'BotSurface'
        before_tris = sum(len(p.vertices) - 2 for p in o.data.polygons)
        mod = o.modifiers.new('Decimate', 'DECIMATE')
        mod.ratio = DECIMATE
        # Decimate first (ahead of the armature deform) so it collapses the rest mesh.
        o.modifiers.move(len(o.modifiers) - 1, 0)
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.modifier_apply(modifier='Decimate')
        print('DECIMATED', o.name, before_tris, '->', sum(len(p.vertices) - 2 for p in o.data.polygons))

# ------------------------------------------------------------------ clips
arm.animation_data_create()
for f, clip in CLIPS.items():
    before = set(bpy.data.actions)
    objs_before = set(bpy.data.objects)
    bpy.ops.import_scene.fbx(filepath=os.path.join(SRC, f))
    action = next(a for a in bpy.data.actions if a not in before)
    action.name = clip
    for o in set(bpy.data.objects) - objs_before:
        bpy.data.objects.remove(o, do_unlink=True)
    # Only the hips move; nothing scales. Drop the rest (smaller, faster to load).
    bags = []
    if hasattr(action, 'layers') and len(action.layers) > 0:
        for layer_strip in action.layers[0].strips:
            bags.extend(layer_strip.channelbags)
    curve_lists = [b.fcurves for b in bags] or [action.fcurves]
    for fcurves in curve_lists:
        for fc in list(fcurves):
            p = fc.data_path
            if p.endswith('.scale') or (p.endswith('.location') and 'mixamorig:Hips' not in p):
                fcurves.remove(fc)
    track = arm.animation_data.nla_tracks.new()
    track.name = clip
    track.strips.new(clip, int(action.frame_range[0]), action)
    track.mute = True
    print('CLIP', clip, tuple(action.frame_range))


def use(name, frame):
    a = bpy.data.actions[name]
    arm.animation_data.action = a
    try:
        arm.animation_data.action_slot = a.slots[0]
    except Exception:
        pass
    bpy.context.scene.frame_set(frame)
    bpy.context.view_layer.update()


def palm(side):
    pb = arm.pose.bones
    a = arm.matrix_world @ pb[f'mixamorig:{side}Hand'].head
    b = arm.matrix_world @ pb[f'mixamorig:{side}HandMiddle1'].head
    return a.lerp(b, 0.6)


# ------------------------------------------------------------------ rifle
before = set(bpy.data.objects)
bpy.ops.import_scene.gltf(filepath=RIFLE)
parts = [o for o in set(bpy.data.objects) - before if o.type == 'MESH']
for o in set(bpy.data.objects) - before:
    if o.type != 'MESH':
        bpy.data.objects.remove(o, do_unlink=True)
rifle = bpy.data.objects.new('Rifle', None)
bpy.context.scene.collection.objects.link(rifle)
for o in parts:
    o.parent = rifle
    o.matrix_parent_inverse = Matrix.Identity(4)
muzzle = bpy.data.objects.new('Muzzle', None)
bpy.context.scene.collection.objects.link(muzzle)
muzzle.parent = rifle
muzzle.location = MUZZLE
print('RIFLE parts', sorted(o.name for o in parts))

use('Aim', 1)
rp, lp = palm('Right'), palm('Left')
fwd = (lp - rp).normalized()
side = fwd.cross(Vector((0, 0, 1))).normalized()
up = side.cross(fwd).normalized()
# Rifle space: X along GRIP->FORE, Z up. Tilt so that line is the palm line.
d = (FORE - GRIP)
tilt = math.atan2(d.z, d.x)
basis = Matrix((fwd, -side, up)).transposed()  # columns: x, y, z
basis = basis @ Matrix.Rotation(tilt, 3, 'Y')
s = RIFLE_SCALE
W = Matrix.Translation(rp - basis @ (GRIP * s)) @ basis.to_4x4() @ Matrix.Diagonal((s, s, s, 1))

rifle.parent = arm
rifle.parent_type = 'BONE'
rifle.parent_bone = 'mixamorig:RightHand'
bpy.context.view_layer.update()
rifle.matrix_world = W
bpy.context.view_layer.update()
print('PALMS R', tuple(round(v, 3) for v in rp), 'L', tuple(round(v, 3) for v in lp), 'gap', round((lp - rp).length, 3))
print('MUZZLE aim', tuple(round(v, 3) for v in (muzzle.matrix_world.translation)))

# ------------------------------------------------------------------ preview
if PREVIEW:
    sc = bpy.context.scene
    sc.render.engine = 'BLENDER_EEVEE'
    sc.render.resolution_x, sc.render.resolution_y = 900, 600
    world = bpy.data.worlds.new('W'); world.color = (0.2, 0.2, 0.22); sc.world = world
    sun = bpy.data.objects.new('Sun', bpy.data.lights.new('Sun', 'SUN'))
    sun.data.energy = 3; sun.rotation_euler = (0.8, 0.2, 0.6)
    sc.collection.objects.link(sun)
    cam = bpy.data.objects.new('Cam', bpy.data.cameras.new('Cam'))
    sc.collection.objects.link(cam); sc.camera = cam
    for name, frame in [('Aim', 1), ('Idle', 60), ('Fire', 10), ('Reload', 50)]:
        use(name, frame)
        for k, (loc, tgt) in enumerate([((2.2, -1.2, 1.6), (0, -0.3, 1.25)), ((0.55, 1.9, 1.75), (0.1, -6, 1.3))]):
            cam.location = loc
            direction = Vector(tgt) - Vector(loc)
            cam.rotation_euler = direction.to_track_quat('-Z', 'Y').to_euler()
            sc.render.filepath = os.path.join(OUT, f'preview_{name}_{k}.png')
            bpy.ops.render.render(write_still=True)
    print('PREVIEWS written')

arm.animation_data.action = None
bpy.context.scene.frame_set(1)
bpy.ops.object.select_all(action='SELECT')
bpy.ops.export_scene.gltf(
    filepath=os.path.join(OUT, 'soldier.glb'),
    export_format='GLB',
    export_image_format='NONE',
    export_animation_mode='NLA_TRACKS',
    export_skins=True,
    export_morph=False,
    export_yup=True,
    export_apply=False,
    export_cameras=False,
    export_lights=False,
    export_optimize_animation_size=True,
    export_optimize_animation_keep_anim_armature=False,
)
print('EXPORTED', os.path.getsize(os.path.join(OUT, 'soldier.glb')))
