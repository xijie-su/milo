# Blender：blender -b -P look.py -- 模型.glb 出图.png  → 正面、左前、侧面、背面，各带一张素模
import bpy, sys, math, mathutils
a = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=a[0])
S = bpy.context.scene; S.render.engine = "BLENDER_WORKBENCH"; S.render.resolution_x = S.render.resolution_y = 700; S.view_settings.view_transform = "Standard"
cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); S.collection.objects.link(cam); S.camera = cam; cam.data.type = "ORTHO"; cam.data.ortho_scale = 1.15
ms = [o for o in S.objects if o.type == "MESH"]; print("面数", sum(len(m.data.polygons) for m in ms), [tuple(round(x, 2) for x in c) for m in ms for c in m.bound_box][::6])
for i, ang in enumerate((0, 40, 90, 180)):
    r = math.radians(ang); cam.location = (3 * math.sin(r), -3 * math.cos(r), 0); cam.rotation_euler = (math.pi / 2, 0, r)
    for j, t in enumerate(("TEXTURE", "SINGLE")):
        sh = S.display.shading; sh.light = "FLAT" if t == "TEXTURE" else "STUDIO"; sh.color_type = t; S.render.filepath = f"{a[1]}_{j}{i}.png"; bpy.ops.render.render(write_still=True)
