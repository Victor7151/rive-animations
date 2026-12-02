# Blender headless: Mixamo FBXs -> one .glb with named clips + diffuse textures.
# usage: blender -b --factory-startup --python convert.py -- <mixamo folder> <out folder>
import bpy, sys, os

args = sys.argv[sys.argv.index('--') + 1:]
src, out = args[0], args[1]
os.makedirs(out, exist_ok=True)

CLIPS = {
    'Breathing Idle.fbx': 'Idle',
    'Waving Gesture.fbx': 'Wave',
    'Standing 2H Magic Area Attack 01.fbx': 'Magic',
    'Standing Thumbs Up.fbx': 'ThumbsUp',
    'Shaking Head No.fbx': 'No',
    'Victory Idle.fbx': 'Victory',
    'Hip Hop Dancing.fbx': 'Dance',
}
# material -> texture slot used by the shader (and output file name)
SLOTS = {'Bodymat': 'body', 'Topmat': 'top', 'Bottommat': 'bottom', 'Shoesmat': 'shoes', 'Hairmat': 'hair'}

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.fbx(filepath=os.path.join(src, 'Remy.fbx'))
arm = next(o for o in bpy.data.objects if o.type == 'ARMATURE')

# Drop the eyelashes: a tiny alpha-tested card mesh.
for o in list(bpy.data.objects):
    if o.type == 'MESH' and o.name == 'Eyelashes':
        bpy.data.objects.remove(o, do_unlink=True)

# Textures: diffuse only, 1024 max; hair keeps its opacity in alpha.
def node_image(mat, socket_name):
    for n in mat.node_tree.nodes:
        if n.type == 'TEX_IMAGE' and n.image:
            for o in n.outputs:
                for l in o.links:
                    if l.to_socket.name == socket_name:
                        return n.image
    return None

for mat in bpy.data.materials:
    slot = SLOTS.get(mat.name)
    if slot is None:
        continue
    diffuse = node_image(mat, 'Base Color')
    img = diffuse.copy()
    if img.size[0] > 1024:
        img.scale(1024, 1024)
    if slot == 'hair':
        opacity = node_image(mat, 'Alpha').copy()
        if opacity.size[0] != img.size[0]:
            opacity.scale(img.size[0], img.size[1])
        px = list(img.pixels)
        op = list(opacity.pixels)
        for i in range(0, len(px), 4):
            px[i + 3] = op[i]  # opacity is greyscale: take its red channel
        img.pixels[:] = px
        img.filepath_raw = os.path.join(out, f'remy_{slot}.png')
        img.file_format = 'PNG'
    else:
        img.filepath_raw = os.path.join(out, f'remy_{slot}.jpg')
        img.file_format = 'JPEG'
    bpy.context.scene.render.image_settings.quality = 88
    img.save()
    print('TEX', slot, img.size[:], img.filepath_raw)
    mat.name = f'slot_{slot}'

# Animations: one NLA track per clip, named for the clip.
arm.animation_data_create()
for f, clip in CLIPS.items():
    before = set(bpy.data.actions)
    objs_before = set(bpy.data.objects)
    bpy.ops.import_scene.fbx(filepath=os.path.join(src, f))
    action = next(a for a in bpy.data.actions if a not in before)
    action.name = clip
    for o in set(bpy.data.objects) - objs_before:
        bpy.data.objects.remove(o, do_unlink=True)
    # Mixamo keys every bone's location and scale on every frame, but only the
    # hips move and nothing scales: drop those curves (smaller file, faster load).
    bags = []
    if hasattr(action, 'layers') and len(action.layers) > 0:
        for layer_strip in action.layers[0].strips:
            bags.extend(layer_strip.channelbags)
    curve_lists = [b.fcurves for b in bags] or [action.fcurves]
    dropped = 0
    for fcurves in curve_lists:
        for fc in list(fcurves):
            path = fc.data_path
            if path.endswith('.scale') or (path.endswith('.location') and 'mixamorig:Hips' not in path):
                fcurves.remove(fc)
                dropped += 1
    print('TRIM', clip, 'dropped', dropped, 'curves')
    track = arm.animation_data.nla_tracks.new()
    track.name = clip
    strip = track.strips.new(clip, int(action.frame_range[0]), action)
    track.mute = True
    print('CLIP', clip, tuple(action.frame_range))

# Hand path during the magic attack (world space, Blender Z up -> report as height).
magic = bpy.data.actions['Magic']
arm.animation_data.action = magic
try:
    arm.animation_data.action_slot = magic.slots[0]
except Exception:
    pass
scene = bpy.context.scene
for frame in range(int(magic.frame_range[0]), int(magic.frame_range[1]) + 1, 3):
    scene.frame_set(frame)
    l = arm.matrix_world @ arm.pose.bones['mixamorig:LeftHand'].head
    r = arm.matrix_world @ arm.pose.bones['mixamorig:RightHand'].head
    print(f'HAND f={frame:3d} t={(frame - 1) / 30:.2f}s  L=({l.x:+.2f},{l.y:+.2f},{l.z:+.2f})  R=({r.x:+.2f},{r.y:+.2f},{r.z:+.2f})')
arm.animation_data.action = None

bpy.ops.object.select_all(action='SELECT')
bpy.ops.export_scene.gltf(
    filepath=os.path.join(out, 'remy.glb'),
    export_format='GLB',
    export_image_format='NONE',
    export_animation_mode='NLA_TRACKS',
    export_skins=True,
    export_morph=False,
    export_yup=True,
    export_apply=False,
    # Drop channels that never change (Mixamo's per-bone location/scale).
    export_optimize_animation_size=True,
    export_optimize_animation_keep_anim_armature=False,
)
print('EXPORTED', os.path.getsize(os.path.join(out, 'remy.glb')))
