# 交战区里的大石头（用户 12-01 夜「像战雷那样你从sketch找一些大石头放上去 让坦克交战打起来有意思」）
#   blender -b --python tools/models/rocks.py -- <下载目录> [preview=<目录>]
#   <下载目录>/<uid>/model.glb：Sketchfab 上下载的原模型（都是 CC BY 4.0，不是从别的游戏里扒的；署名见下面 SPEC 和 models/rocks/credits.txt）
#   每个模型：并成一块 → 摆正（Y 朝上、占地中心在原点、地面在 y = 0）→ 缩到定好的真大小（格，1 米 = 2.8 格）→ 减面出三档
#   （H 近处、M 中等、L 远处：整个交战区的石头一直画着，远的用 L）→ 底色贴图往同一种砂岩色上靠（几个作者的石头颜色差得远）、缩到 1024
#   → models/rocks/rocks.glb（零件叫 P_rk<键>__H / __M / __L：P_ 开头的网格插件自动改成 Precise——三档是自己做的，不要 Roblox 再按距离减面）
#   → src/ReplicatedStorage/RockMeta.lua（每种多大、占地半径、默认埋多深、各档的包围盒）
import bpy, bmesh, sys, os, math, json
import numpy as np
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index('--') + 1:]
DL = argv[0]
opt = dict(a.split('=', 1) for a in argv[1:] if '=' in a)
ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
OUT = os.path.join(ROOT, 'models', 'rocks', 'rocks.glb')
META = os.path.join(ROOT, 'src', 'ReplicatedStorage', 'RockMeta.lua')
MS = 0.28
# fit：('w', 格) 水平最宽处缩到多少格 / ('h', 格) 地面以上多高；ground：地面在模型自己高度的哪里（0 最底、1 最顶；None = 原模型的 z = 0）
# sink：摆的时候默认再埋进沙里多少（占地面以上高度的几成）；tris：三档各多少片三角形；tone：贴图平均色往哪靠（sRGB）
SPEC = [
    dict(key='pile', uid='b9220720cec942fd870fd9c8af9c1494', fit=('w', 84), ground=0.2, sink=0.03, tris=(5200, 1400, 420), tone=(186, 140, 98),
         name='Rocks 3D scan', author='hermes3', url='https://sketchfab.com/3d-models/b9220720cec942fd870fd9c8af9c1494', zh='一堆风化的圆石头（实物扫描）'),
    dict(key='butte', uid='ed2e9c7e976e4768868481e4a5c63f6f', fit=('w', 112), ground=None, sink=0.02, tris=(6000, 1500, 280), tone=(186, 136, 94),
         name='Desert Cliff 6', author='WireframeArt', url='https://sketchfab.com/3d-models/ed2e9c7e976e4768868481e4a5c63f6f', zh='方山一样的大岩体'),
    dict(key='boulder', uid='58bdff69a49645d7a7acbff716aafaa3', fit=('w', 24), ground=0.16, sink=0.05, tris=(2200, 600, 120), tone=(184, 138, 96),
         name='PhotoCatch Rock Scan, Ramon Crater, Israel', author='doron_altaratz', url='https://sketchfab.com/3d-models/58bdff69a49645d7a7acbff716aafaa3', zh='大块的石头（内盖夫沙漠实物扫描）'),
    dict(key='pillar', uid='f50a8315c11c488c8ccaddee814501b0', fit=('h', 50), ground=None, sink=0.02, tris=(3000, 800, 160), tone=(192, 142, 96),
         name='Desert High Cliff', author='div.andromeda', url='https://sketchfab.com/3d-models/f50a8315c11c488c8ccaddee814501b0', zh='高的砂岩柱'),
    dict(key='slab', uid='951aa56853df436e91da66a8720073df', fit=('w', 60), ground=0.06, sink=0.03, tris=(4000, 1000, 200), tone=(180, 134, 94),
         name='Sandstone Cliff Rock | Game Ready | PBR', author='vishalpandey2311', url='https://sketchfab.com/3d-models/951aa56853df436e91da66a8720073df', zh='一道砂岩矮崖'),
    dict(key='column', uid='c8e433bf47b4439595f7ed80db55629b', fit=('h', 34), ground=None, sink=0.02, tris=(1600, 500, 120), tone=(194, 138, 98),
         name='Desert Rock Column - Game-Ready', author='matmadnessart', url='https://sketchfab.com/3d-models/c8e433bf47b4439595f7ed80db55629b', zh='细的石柱'),
    dict(key='round', uid='3f691c5683024aa08224742b16466177', fit=('w', 13), ground=0.22, sink=0.04, tris=(1200, 400, 100), tone=(178, 132, 94),
         name='Boulder', author='Chaddodino', url='https://sketchfab.com/3d-models/3f691c5683024aa08224742b16466177', zh='圆石头'),
]

def clear():
    bpy.ops.wm.read_factory_settings(use_empty=True)

def base_image(obj):
    for m in obj.data.materials:
        if m and m.use_nodes:
            bsdf = next((n for n in m.node_tree.nodes if n.type == 'BSDF_PRINCIPLED'), None)
            if bsdf:
                inp = bsdf.inputs.get('Base Color')
                if inp and inp.is_linked:
                    n = inp.links[0].from_node
                    # 中间可能隔着混合节点：一路往回找到贴图
                    seen = 0
                    while n and n.type != 'TEX_IMAGE' and seen < 6:
                        nxt = None
                        for i in n.inputs:
                            if i.is_linked: nxt = i.links[0].from_node; break
                        n, seen = nxt, seen + 1
                    if n and n.type == 'TEX_IMAGE' and n.image: return n.image
            for n in m.node_tree.nodes:
                if n.type == 'TEX_IMAGE' and n.image: return n.image
    return None

def load_rock(sp):
    path = os.path.join(DL, sp['uid'], 'model.glb')
    before = set(bpy.context.scene.objects)
    bpy.ops.import_scene.gltf(filepath=path)
    fresh = [o for o in bpy.context.scene.objects if o not in before]
    objs = [o for o in fresh if o.type == 'MESH']
    img = base_image(objs[0])
    for o in bpy.context.scene.objects: o.select_set(False)
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    # 世界坐标烘进顶点（导入器已经换成 Z 朝上）
    for o in objs:
        mw = o.matrix_world.copy()
        o.parent = None
        o.matrix_world = mw
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    if len(objs) > 1: bpy.ops.object.join()
    ob = bpy.context.view_layer.objects.active
    # 删掉这次导入带进来的别的东西（空物体、相机）
    for o in fresh:
        try:
            if o != ob and o.name in bpy.data.objects and o.type != 'MESH': bpy.data.objects.remove(o, do_unlink=True)
        except ReferenceError:
            pass
    me = ob.data
    bm = bmesh.new(); bm.from_mesh(me)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-7 * max(ob.dimensions))
    bm.to_mesh(me); bm.free()
    co = np.array([v.co[:] for v in me.vertices])
    mn, mx = co.min(0), co.max(0)
    hz = mx[2] - mn[2]
    g = sp['ground']
    z0 = 0.0 if g is None else mn[2] + hz * g
    if g is None and not (mn[2] <= 0.0 <= mx[2]): z0 = mn[2]
    # 占地中心：地面以上那部分顶点的水平范围
    above = co[co[:, 2] >= z0]
    cx, cy = (above[:, 0].min() + above[:, 0].max()) / 2, (above[:, 1].min() + above[:, 1].max()) / 2
    wmax = max(above[:, 0].max() - above[:, 0].min(), above[:, 1].max() - above[:, 1].min())
    hup = mx[2] - z0
    k = (sp['fit'][1] / wmax) if sp['fit'][0] == 'w' else (sp['fit'][1] / hup)
    M = Matrix.Scale(k, 4) @ Matrix.Translation(Vector((-cx, -cy, -z0)))
    me.transform(M)
    me.update()
    # 地面以下太深的那截削掉（留一点埋进沙里：摆的时候还要再埋）
    keep = -0.3 * hup * k
    bm = bmesh.new(); bm.from_mesh(me)
    res = bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], plane_co=(0, 0, keep), plane_no=(0, 0, -1), clear_outer=True)
    bm.to_mesh(me); bm.free()
    me.update()
    return ob, img

def decimate(ob, target, name):
    new = ob.copy(); new.data = ob.data.copy(); new.name = name; new.data.name = name
    bpy.context.scene.collection.objects.link(new)
    # 贴图接缝上拆开的顶点先并上（不并的话减面在接缝处卡住）
    bm = bmesh.new(); bm.from_mesh(new.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.02)
    bm.to_mesh(new.data); bm.free()
    new.data.update()
    # 一遍减不到的（切口的边拦着）再减几遍
    for _ in range(6):
        me = new.data
        me.calc_loop_triangles()
        n = len(me.loop_triangles)
        if n <= target * 1.12: break
        mod = new.modifiers.new('dec', 'DECIMATE')
        mod.decimate_type = 'COLLAPSE'
        mod.ratio = max(0.02, target / n)
        mod.use_collapse_triangulate = True
        for o in bpy.context.scene.objects: o.select_set(False)
        new.select_set(True); bpy.context.view_layer.objects.active = new
        bpy.ops.object.modifier_apply(modifier='dec')
    # 全部光滑着色（石头上不要一片片棱面）
    for p in new.data.polygons: p.use_smooth = True
    new.data.update()
    new.data.calc_loop_triangles()
    return new, len(new.data.loop_triangles)

def tone_image(img, tone, size=1024):
    w, h = img.size
    px = np.array(img.pixels[:], dtype=np.float32).reshape(h, w, 4)
    rgb = px[:, :, :3]
    # 像素是线性的？Blender 里 sRGB 贴图的 pixels 是 sRGB 编码的数（不做色彩管理），直接按 sRGB 算
    lum = rgb.mean(axis=2)
    mask = lum > 0.02
    mean = rgb[mask].mean(axis=0) if mask.any() else np.array([0.5, 0.5, 0.5])
    t = np.array(tone, dtype=np.float32) / 255.0
    # 亮度的起伏留着（按原来的亮度比例），颜色往目标色上靠八成
    gray = (rgb / np.maximum(mean, 1e-3)).mean(axis=2, keepdims=True)
    gray = 1 + (gray - 1) * 0.9
    tinted = gray * t
    ratio = rgb / np.maximum(mean, 1e-3) * t
    out = np.clip(tinted * 0.8 + ratio * 0.2, 0, 1)
    px[:, :, :3] = out
    px[:, :, 3] = 1.0
    new = bpy.data.images.new(img.name + '_tone', w, h, alpha=False)
    new.pixels = px.reshape(-1).tolist()
    if max(w, h) > size: new.scale(size * w // max(w, h), size * h // max(w, h))
    return new, (mean * 255).round().astype(int).tolist()

def set_material(ob, img, key):
    mat = bpy.data.materials.new('rk' + key)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED')
    tex = nt.nodes.new('ShaderNodeTexImage'); tex.image = img
    nt.links.new(tex.outputs['Color'], bsdf.inputs['Base Color'])
    bsdf.inputs['Roughness'].default_value = 0.95
    bsdf.inputs['Metallic'].default_value = 0.0
    ob.data.materials.clear()
    ob.data.materials.append(mat)
    return mat

clear()
meta = {}
x_at = 0.0
made = []
for sp in SPEC:
    ob, img = load_rock(sp)
    timg, mean0 = tone_image(img, sp['tone'])
    timg.pack()
    timg.filepath_raw = '//rk%s.png' % sp['key']
    timg.file_format = 'PNG'
    mat = None
    lods = {}
    for tag, target in zip('HML', sp['tris']):
        o2, n = decimate(ob, target, 'P_rk%s__%s' % (sp['key'], tag))
        if mat is None: mat = set_material(o2, timg, sp['key'])
        else:
            o2.data.materials.clear(); o2.data.materials.append(mat)
        co = np.array([v.co[:] for v in o2.data.vertices])
        mn, mx = co.min(0), co.max(0)
        # Blender（Z 朝上）→ 游戏（Y 朝上）：(x, y, z) → (x, z, −y)
        c = ((mn[0] + mx[0]) / 2, (mn[2] + mx[2]) / 2, -(mn[1] + mx[1]) / 2)
        s = (mx[0] - mn[0], mx[2] - mn[2], mx[1] - mn[1])
        lods[tag] = dict(c=c, s=s, tris=n)
        made.append((o2, sp['key'], tag))
    co = np.array([v.co[:] for v in made[-3][0].data.vertices])
    up = co[co[:, 2] >= 0]
    r = float(max(np.abs(up[:, 0]).max(), np.abs(up[:, 1]).max()))
    h = float(co[:, 2].max())
    # 「挡得住车」的半径：地面以上 2～9 格那一截的水平范围（寻路、摆东西用），再取外接的八成
    band = co[(co[:, 2] >= 2) & (co[:, 2] <= 9)]
    rb = float(np.sqrt((band[:, 0] ** 2 + band[:, 1] ** 2)).max()) if len(band) else r
    meta[sp['key']] = dict(r=min(r, rb) * 0.9, rmax=r, h=h, sink=h * sp['sink'], lods=lods, mean0=mean0, sp=sp)
    bpy.data.objects.remove(ob, do_unlink=True)
    print('%-8s 宽 %.1f × %.1f、高 %.1f 格（%.1f 米）；占地半径 %.1f；三档 %s 片；原贴图平均色 %s → %s' % (
        sp['key'], lods['H']['s'][0], lods['H']['s'][2], h, h * MS, meta[sp['key']]['r'], '/'.join(str(lods[t]['tris']) for t in 'HML'), mean0, list(sp['tone'])))

# 排开（导入以后在 Studio 里一眼看得见是哪几块；游戏不看导入的位置）、换成米
x = 0.0
for i in range(0, len(made), 3):
    wmax = max(o.dimensions.x for o, _, _ in made[i:i + 3])
    for j, (o, key, tag) in enumerate(made[i:i + 3]):
        o.location = Vector((x + wmax / 2, j * -160.0, 0))
    x += wmax + 30
for o, _, _ in made:
    o.scale = (MS, MS, MS)
    o.location = o.location * MS
bpy.context.view_layer.update()
for o in bpy.context.scene.objects: o.select_set(o.type == 'MESH')
os.makedirs(os.path.dirname(OUT), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format='GLB', use_selection=True, export_apply=True, export_yup=True, export_image_format='JPEG', export_jpeg_quality=88,
                          export_normals=True, export_tangents=False, export_materials='EXPORT', export_cameras=False, export_lights=False, export_animations=False)
print('写了', os.path.relpath(OUT, ROOT), '%.1f MB' % (os.path.getsize(OUT) / 1e6))

def f(v): return ('%.2f' % v).rstrip('0').rstrip('.')
L = ['-- 交战区里的大石头（models/rocks/rocks.glb）：tools/models/rocks.py 生成，别手改',
     '--   [键] = { key 导入以后的文件夹（Imported.Rocks.<key>，零件 P_<key>__H / __M / __L 三档）, r 挡得住车的半径（格，缩放 1）, rmax 最宽处的半径,',
     '--     h 地面以上多高, sink 默认埋进沙里多深, lods[档] = { c 包围盒中心（相对占地中心、地面）, s 包围盒大小, tris }, name 中文名, credit 署名 }',
     'return {']
for sp in SPEC:
    m = meta[sp['key']]
    lod = ', '.join('%s = { c = { %s, %s, %s }, s = { %s, %s, %s }, tris = %d }' % (t, f(m['lods'][t]['c'][0]), f(m['lods'][t]['c'][1]), f(m['lods'][t]['c'][2]),
        f(m['lods'][t]['s'][0]), f(m['lods'][t]['s'][1]), f(m['lods'][t]['s'][2]), m['lods'][t]['tris']) for t in 'HML')
    credit = '%s，作者 %s（%s），CC BY 4.0；改动：缩放、摆正、减面成三档、贴图调成砂岩色' % (sp['name'], sp['author'], sp['url'])
    L.append('  %s = { key = "rk%s", r = %s, rmax = %s, h = %s, sink = %s, name = "%s",' % (sp['key'], sp['key'], f(m['r']), f(m['rmax']), f(m['h']), f(m['sink']), sp['zh']))
    L.append('    lods = { %s },' % lod)
    L.append('    credit = "%s" },' % credit)
L.append('}')
open(META, 'w', encoding='utf-8').write('\n'.join(L) + '\n')
print('写了 RockMeta.lua')
cr = ['交战区的大石头（models/rocks/rocks.glb，2026-12-01）：都是 Sketchfab 上 CC BY 4.0（署名）授权的模型，不是从别的游戏里取的',
      '改动：每个都缩到定好的大小（1 米 = 2.8 格）、摆正、减面成近 / 中 / 远三档、底色贴图调成同一种砂岩色并缩到 1024', '']
for sp in SPEC:
    cr.append('- %s（rk%s）：「%s」，作者 %s，%s，CC BY 4.0（http://creativecommons.org/licenses/by/4.0/）' % (sp['zh'], sp['key'], sp['name'], sp['author'], sp['url']))
open(os.path.join(ROOT, 'models', 'rocks', 'credits.txt'), 'w', encoding='utf-8').write('\n'.join(cr) + '\n')
if 'preview' in opt:
    import math as _m
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    sc.cycles.samples = 24
    sc.cycles.device = 'CPU'
    sc.render.resolution_x, sc.render.resolution_y = 560, 360
    sc.view_settings.view_transform = 'Standard'
    world = bpy.data.worlds.new('w'); sc.world = world; world.use_nodes = True
    world.node_tree.nodes['Background'].inputs[0].default_value = (0.55, 0.68, 0.9, 1)
    world.node_tree.nodes['Background'].inputs[1].default_value = 0.9
    sun = bpy.data.objects.new('sun', bpy.data.lights.new('sun', 'SUN')); sun.data.energy = 4.0
    sun.rotation_euler = (_m.radians(52), 0, _m.radians(35)); sc.collection.objects.link(sun)
    gm = bpy.data.materials.new('sand'); gm.use_nodes = True
    gm.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (0.855, 0.527, 0.162, 1)
    bpy.ops.mesh.primitive_plane_add(size=4000 * MS); ground = bpy.context.active_object; ground.data.materials.append(gm)
    tm = bpy.data.materials.new('tank'); tm.use_nodes = True
    tm.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (0.12, 0.16, 0.1, 1)
    bpy.ops.mesh.primitive_cube_add(size=1); tank = bpy.context.active_object; tank.data.materials.append(tm)
    cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam')); sc.collection.objects.link(cam); sc.camera = cam
    cam.data.lens = 35
    for o, key, tag in made: o.hide_render = True
    for o, key, tag in made:
        if tag not in ('H', 'L'): continue
        m = meta[key]
        o.hide_render = False
        c = o.location.copy()
        ground.location = (c.x, c.y, m['sink'] * MS)     # 摆的时候默认埋这么深
        rr = max(m['rmax'], 14) * MS
        tank.scale = (10 * MS, 28 * MS, 8 * MS)
        tank.location = (c.x + rr + 9 * MS, c.y, m['sink'] * MS + 4 * MS)
        d = max(rr * 3.4, m['h'] * MS * 2.6) + 6
        cam.location = (c.x + d * 0.75, c.y - d * 0.66, m['sink'] * MS + d * 0.32)
        tgt = Vector((c.x + 4 * MS, c.y, m['h'] * MS * 0.4))
        cam.rotation_euler = (tgt - cam.location).to_track_quat('-Z', 'Y').to_euler()
        sc.render.filepath = os.path.join(opt['preview'], 'pv_%s_%s.png' % (key, tag))
        bpy.ops.render.render(write_still=True)
        o.hide_render = True
    json.dump({k: dict(r=v['r'], h=v['h']) for k, v in meta.items()}, open(os.path.join(opt['preview'], 'rockmeta.json'), 'w'))
