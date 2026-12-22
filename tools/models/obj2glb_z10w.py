# 用户给的直-10W（OBJ + 一张贴图）转成 GLB：每个组一个物体；去掉模糊桨盘、贴花（没有透明遮罩，导进来是一块块方片）
#   blender -b --python obj2glb_z10w.py -- <obj> <贴图> <输出.glb>
import bpy, sys
obj_path, tex_path, out_path = sys.argv[sys.argv.index('--') + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.obj_import(filepath=obj_path, use_split_objects=True, use_split_groups=True)
drop = ('M_MainRotorBlurred', 'M_TailBlurredRotor', 'Z10_Decals', 'Z10_CustomDecal')
for o in list(bpy.data.objects):
    if any(o.name.startswith(d) for d in drop):
        bpy.data.objects.remove(o, do_unlink=True)
img = bpy.data.images.load(tex_path)
for m in list(bpy.data.materials):
    m.use_nodes = True
    nt = m.node_tree
    bsdf = next((n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'), None)
    if bsdf is None:
        continue
    for n in list(nt.nodes):
        if n.type == 'TEX_IMAGE':
            nt.nodes.remove(n)
    if m.name.startswith('Material__25'):
        t = nt.nodes.new('ShaderNodeTexImage')
        t.image = img
        nt.links.new(t.outputs['Color'], bsdf.inputs['Base Color'])
        bsdf.inputs['Roughness'].default_value = 0.7
        bsdf.inputs['Metallic'].default_value = 0.15
        bsdf.inputs['Alpha'].default_value = 1.0
        m.name = 'body'
    elif m.name.startswith('Material__28'):
        bsdf.inputs['Base Color'].default_value = (0.07, 0.09, 0.11, 1.0)
        bsdf.inputs['Alpha'].default_value = 0.4
        bsdf.inputs['Roughness'].default_value = 0.05
        try:
            m.surface_render_method = 'BLENDED'
        except Exception:
            m.blend_method = 'BLEND'
        m.name = 'glass'
print('物体', len(bpy.data.objects), sorted(o.name for o in bpy.data.objects)[:40])
bpy.ops.export_scene.gltf(filepath=out_path, export_format='GLB', export_yup=True)
