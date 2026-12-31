# 直升机原模型短翼下自带的导弹架、火箭巢删掉（游戏按选的挂载另画，不然两套叠在一起）：按三角形重心在不在框里删——
#   这些架子跟挂架、短翼的顶点焊在一起，sf_air.py 按连通块挑不出来
#   blender -b --python tools/models/heli_strip.py -- <模型键> <输入.glb> <输出.glb>
#   框是网页版坐标（米）：x 前、|y| 左右、z 上（没减地面，原模型自己的高度）；s 是原模型一个单位多少米
import bpy, bmesh, sys
key, src, dst = sys.argv[sys.argv.index('--') + 1:]
BOXES = {
    # 直-10（用户给的文件，单位约 3 厘米）：外侧挂点下的四联装导弹架
    'z10': {'s': 0.0312, 'node': 'Mesh_0198', 'boxes': [(-0.75, 0.9, 1.95, 2.48, 0.6, 1.16)]},
    # 直-10W（用户给的文件，单位英寸）：外侧四联装导弹（发射轨、横梁一起）、内侧火箭巢；挂架本身留着
    'z10w': {'s': 0.0254, 'node': None, 'boxes': [(-1.2, 0.5, 2.15, 2.85, -1.95, -1.42), (-1.2, 0.5, 1.3, 1.7, -1.75, -1.41)]},
}
C = BOXES[key]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
S = C['s']
n = 0
for o in bpy.data.objects:
    if o.type != 'MESH' or (C['node'] and o.name != C['node']):
        continue
    bm = bmesh.new()
    bm.from_mesh(o.data)
    M = o.matrix_world
    kill = []
    for f in bm.faces:
        c = M @ f.calc_center_median()   # Blender 里：glTF 的 +z（机头）→ −y、glTF 的 +y（上）→ +z、glTF 的 +x（左）→ +x
        fwd, left, up = -c.y * S, c.x * S, c.z * S
        for x0, x1, y0, y1, z0, z1 in C['boxes']:
            if x0 <= fwd <= x1 and y0 <= abs(left) <= y1 and z0 <= up <= z1:
                kill.append(f)
                break
    n += len(kill)
    bmesh.ops.delete(bm, geom=kill, context='FACES')
    bm.to_mesh(o.data)
    bm.free()
print('删掉', n, '个面')
bpy.ops.export_scene.gltf(filepath=dst, export_format='GLB', export_yup=True)
