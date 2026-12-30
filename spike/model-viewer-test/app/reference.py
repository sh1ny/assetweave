import json, math
from pathlib import Path
import bpy
from mathutils import Vector

out = Path.cwd()
light = Path(__file__).parent / 'data/flutter_assets/studio.exr'
if bpy.app.version != (5, 3, 1):
    raise RuntimeError('Expected Blender 5.3.1')


def bounds(objects):
    graph = bpy.context.evaluated_depsgraph_get()
    points = []
    for obj in objects:
        item = obj.evaluated_get(graph)
        points.extend(item.matrix_world @ Vector(v) for v in item.bound_box)
    low = Vector(tuple(map(min, zip(*points))))
    high = Vector(tuple(map(max, zip(*points))))
    x, y, z = (low + high) / 2
    return [x, z, -y, (high-low).length * 1.48]


def render(name, path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    r = scene.render
    r.engine = 'BLENDER_EEVEE'
    r.resolution_x, r.resolution_y, r.resolution_percentage = 1280, 720, 100
    r.fps = 30
    r.film_transparent = True  # The comparison page puts #555 behind each PNG.
    r.image_settings.file_format = 'PNG'
    r.image_settings.color_mode = 'RGBA'
    scene.display_settings.display_device = 'sRGB'
    scene.view_settings.view_transform = 'Khronos PBR Neutral'
    scene.view_settings.exposure = 0
    if 'FINISHED' not in bpy.ops.import_scene.gltf(filepath=path, guess_original_bind_pose=False):
        raise ValueError(name)
    meshes = [o for o in scene.objects if o.type == 'MESH']
    duration = None
    for obj in scene.objects:
        if obj.type == 'LIGHT':
            obj.hide_render = True
        if obj.animation_data:
            data = obj.animation_data
            track = data.nla_tracks.get('Walk') if name == 'Fox' else None
            if track:
                strip = track.strips[0]
                data.action = strip.action
                data.action_slot = strip.action_slot
                duration = data.action.frame_range[1]
            else:
                data.action = None
                if obj.pose:
                    for bone in obj.pose.bones:
                        bone.matrix_basis.identity()
    for keys in bpy.data.shape_keys:
        keys.animation_data_clear()
        for key in keys.key_blocks:
            key.value = 0
    scene.frame_set(0)
    scene.world = bpy.data.worlds.new('Studio')
    scene.world.use_nodes = True
    tree = scene.world.node_tree
    env = tree.nodes.new('ShaderNodeTexEnvironment')
    env.image = bpy.data.images.load(str(light))
    bg = tree.nodes.get('Background')
    bg.inputs['Strength'].default_value = 1
    tree.links.new(env.outputs['Color'], bg.inputs['Color'])
    camera = bpy.data.cameras.new('Reference')
    camera.sensor_fit = 'VERTICAL'
    camera.lens = camera.sensor_height / (2 * math.tan(math.pi/8))
    eye = bpy.data.objects.new('Reference', camera)
    scene.collection.objects.link(eye)
    scene.camera = eye
    bpy.context.view_layer.update()
    frame = bounds(meshes)
    settings = {'frame': frame, 'fovY': 45, 'fps': 30}

    def shot(label, view=frame, angle=0):
        x, y, z, d = view
        target = Vector((x, -z, y))
        eye.location = target + Vector((d*math.sin(angle), -d*math.cos(angle), 0))
        eye.rotation_euler = (target-eye.location).to_track_quat('-Z', 'Y').to_euler()
        camera.clip_start, camera.clip_end = d/100, d*10
        r.filepath = str(out / f'{name}-{label}.png')
        bpy.ops.render.render(write_still=True)

    shot('front')
    shot('side', angle=math.pi/4)
    if name == 'Fox':
        settings['walkSeconds'] = duration / r.fps
        for pct in (25, 75):
            t = duration*pct/100
            scene.frame_set(int(t), subframe=t-int(t))
            shot(str(pct))
    if name == 'RobotExpressive':
        heads = [o for o in meshes if o.data.shape_keys and 'Angry' in o.data.shape_keys.key_blocks]
        settings['face'] = bounds(heads)
        for label, weight in [('rest', 0), ('angry', 1), ('return', 0)]:
            for head in heads:
                head.data.shape_keys.key_blocks['Angry'].value = weight
            shot(label, settings['face'])
    return settings


models = json.loads((out / 'models.json').read_text(encoding='utf-8'))
frames = {name: render(name, path) for name, path in models.items()}
(out / 'frames.json').write_text(json.dumps(frames, indent=2), encoding='utf-8')
