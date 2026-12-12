# 带零件名的 OBJ 源文件（Sketchfab「下载源文件」里的 <名字>.obj + .mtl + textures/）→ 中间 GLB（节点名 = 零件名），给 tools/models/blveh.py 接着转
#   12-02 用户发的十个防空车模型里有五个（红旗-17、FK-2000、M42、ADATS、NASAMS）网页转换出来的 GLB 是「按材质合并」的——
#   三十来块、每块两万个三角形、名字是 Object_2…，炮塔、炮、车轮全混在一起；源文件里的 OBJ 每个零件是单独的物体、带名字
#   （bone_turret、gun_barrel、wheel_l_03、antenna_target_location……），按名字分组又准又省事。
#   用法：blender -b --factory-startup -P tools/models/wtobj2glb.py -- <源 .obj> <输出 .glb> [swap=<贴图名里的一段>:<换成的图片文件> …] [keepAlpha=<材质名里的一段>,…]
#   做的事：
#   · 物体名：去掉「vehicle#」前缀和末尾的序号（vehicle#wheel_l_03_2 → wheel_l_03）；重名的第二个起叫 <名>~2、~3……
#     （8 枚导弹都叫 9m331_rocket）；名字里的 # 换成 -（fk_2000_rocket#cap → fk_2000_rocket-cap；点留给 blveh.py 按框拆出来的块）
#   · 材质名：原来是一串乱码，改成底色贴图的文件名（fk_2000_body_c_cn_camo_summer_green → 去掉扩展名）；同一张贴图、一个透明一个不透明的，
#     透明的那个后面加 _a
#   · 透明：Roblox 的网格贴图不认半透明。大灯罩（headlight、不透明度 ≤ 0.2 的那一层）整层删掉——里面还有一层不透明的灯；
#     车窗玻璃（glass）改成不透明的深色玻璃；格栅、伪装网、履带这些「贴图带镂空」的照不透明画
#   · swap：把某张底色贴图换成另一张图（红旗-17：上传的人重画的数码迷彩在外层压缩包里，OBJ 的 .mtl 指的还是原来的绿色）
import bpy, os, re, sys

argv = sys.argv[sys.argv.index('--') + 1:]
SRC, OUT = argv[0], argv[1]
SWAP = dict(a[5:].split(':', 1) for a in argv[2:] if a.startswith('swap='))
GLASS_RGB = (0.012, 0.016, 0.02, 1.0)   # 线性：深色玻璃

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.wm.obj_import(filepath=SRC, forward_axis='NEGATIVE_Z', up_axis='Y', use_split_objects=True, use_split_groups=False)
objs = [o for o in bpy.data.objects if o.type == 'MESH']
print('导入 %d 个物体' % len(objs))

# 物体名
seen = {}
for o in sorted(objs, key=lambda o: o.name):
    if len(o.data.polygons) == 0:
        bpy.data.objects.remove(o, do_unlink=True)
        continue
    b = o.name
    b = re.sub(r'\.\d{3}$', '', b)          # Blender 给重名物体加的 .001
    b = b.replace('vehicle#', '')
    b = re.sub(r'_\d+$', '', b)             # 末尾的节点序号
    b = b.replace('@', '').replace('#', '-')
    n = seen.get(b, 0) + 1
    seen[b] = n
    o.name = b if n == 1 else '%s~%d' % (b, n)
    o.data.name = o.name
objs = [o for o in bpy.data.objects if o.type == 'MESH']


def tex_of(m):
    """材质的底色贴图节点、Principled 节点"""
    if not m or not m.use_nodes:
        return None, None
    bsdf = next((n for n in m.node_tree.nodes if n.type == 'BSDF_PRINCIPLED'), None)
    if not bsdf:
        return None, None
    lk = bsdf.inputs['Base Color'].links
    tex = lk[0].from_node if lk and lk[0].from_node.type == 'TEX_IMAGE' else None
    return tex, bsdf


# 材质：改名、处理透明
drop_mats = set()
used = {}
for m in list(bpy.data.materials):
    tex, bsdf = tex_of(m)
    if not bsdf:
        continue
    alpha = bsdf.inputs['Alpha'].default_value
    alpha_linked = bool(bsdf.inputs['Alpha'].links)
    base = os.path.splitext(os.path.basename(tex.image.filepath))[0] if tex and tex.image else 'flat'
    name = base
    if alpha < 0.5:
        name += '_a'
    k = used.get(name, 0) + 1
    used[name] = k
    m.name = name if k == 1 else '%s~%d' % (name, k)
    low = base.lower()
    if alpha < 0.5 and 'headlight' in low:
        drop_mats.add(m.name)          # 大灯罩：删
        continue
    if alpha < 0.5 or ('glass' in low and 'headlight' not in low):   # 车窗：不透明的深色玻璃
        for lk in list(bsdf.inputs['Base Color'].links):
            m.node_tree.links.remove(lk)
        bsdf.inputs['Base Color'].default_value = GLASS_RGB
        bsdf.inputs['Roughness'].default_value = 0.12
        bsdf.inputs['Metallic'].default_value = 0.0
    # 一律不透明
    for lk in list(bsdf.inputs['Alpha'].links):
        m.node_tree.links.remove(lk)
    bsdf.inputs['Alpha'].default_value = 1.0
    m.blend_method = 'OPAQUE'
    # 只留底色贴图：法线、高光、环境光遮蔽那几张不带（Roblox 这边只用底色，带着白占文件）
    for inp in ('Normal', 'Roughness', 'Metallic', 'Specular IOR Level', 'Specular Tint', 'Emission Color'):
        if inp in bsdf.inputs:
            for lk in list(bsdf.inputs[inp].links):
                m.node_tree.links.remove(lk)
    bsdf.inputs['Roughness'].default_value = max(bsdf.inputs['Roughness'].default_value, 0.6) if 'glass' not in low else 0.12
    bsdf.inputs['Metallic'].default_value = 0.0
    if tex and tex.image:
        for key, path in SWAP.items():
            if key in base:
                img = bpy.data.images.load(path)
                tex.image = img
                print('  换贴图 %s → %s（%d × %d）' % (base, os.path.basename(path), img.size[0], img.size[1]))
# 没用上的贴图节点、图片清掉
for m in bpy.data.materials:
    if not m.use_nodes:
        continue
    tex, bsdf = tex_of(m)
    for n in list(m.node_tree.nodes):
        if n.type in ('TEX_IMAGE', 'NORMAL_MAP', 'MAPPING', 'TEX_COORD') and n is not tex and not any(o.links for o in n.outputs):
            m.node_tree.nodes.remove(n)
    for n in list(m.node_tree.nodes):   # 法线贴图节点删了以后，它前面那张图也悬空了
        if n.type == 'TEX_IMAGE' and n is not tex and not any(o.links for o in n.outputs):
            m.node_tree.nodes.remove(n)
for im in list(bpy.data.images):
    if im.users == 0:
        bpy.data.images.remove(im)

# 删掉大灯罩那一层
if drop_mats:
    import bmesh
    for o in list(objs):
        idx = {i for i, m in enumerate(o.data.materials) if m and m.name in drop_mats}
        if not idx:
            continue
        bm = bmesh.new()
        bm.from_mesh(o.data)
        dead = [f for f in bm.faces if f.material_index in idx]
        if dead:
            bmesh.ops.delete(bm, geom=dead, context='FACES')
            bm.to_mesh(o.data)
        bm.free()
        if len(o.data.polygons) == 0:
            bpy.data.objects.remove(o, do_unlink=True)
    objs = [o for o in bpy.data.objects if o.type == 'MESH']

tot = sum(len(o.data.polygons) for o in objs)
print('物体 %d 个、%d 个面；材质：%s' % (len(objs), tot, sorted(m.name for m in bpy.data.materials if m.users)))
bpy.ops.object.select_all(action='DESELECT')
for o in objs:
    o.select_set(True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format='GLB', use_selection=True, export_yup=True, export_apply=True,
                          export_image_format='AUTO')
print('写好了 %s' % OUT)
