# 《赤桥雪谷》：把 codex 在 Blender 里的程序材质原样烘成贴图（要 Blender 的 bpy 模块；Cycles，CPU）。build.py 用烘出来的图，自己不碰 bpy。
#   python3 -I tools/vermilion/bake.py <bpy 所在的 site 目录> <VermilionPass_Studio.blend> <中间文件目录> ground|far [别的参数…]
#   只读 .blend（use_scripts=False 打开），不执行里面的任何脚本。
#   ground：地面材质「01 | Pastures • roads • limestone」的底色——那张 4096² 的地表图 × 两层噪声（1.6 米一团的、15 厘米一粒的）。
#     Blender 里近处的地面不糊靠的就是这两层；原来只贴了那张图（一个像素 0.98 米），贴着地面看是糊的（12-19 用户「还是不如 codex 做的那个 blender」）。
#     codex 的地面是 10 × 10 块 400 米的地块：一块烘一张 1024²（0.39 米一个像素），存成 <中间文件目录>/bake_ground/g<列>_<行>.png
#     （列从西往东、行从北往南，同游戏里地表皮的 2 × 2 块一张图）。参数：res=1024 spp=6
#   far：雪山材质「02 | Dolomite • wind-scoured snow」——见下面 bake_far（要 build.py far 先出一份待烘的网格）
import sys, os, json, time
site, blend, cache, what = sys.argv[1:5]
opt = dict(a.split('=', 1) for a in sys.argv[5:])
sys.path.insert(0, site)
import bpy
import numpy as np
bpy.ops.wm.open_mainfile(filepath=blend, load_ui=False, use_scripts=False)
s = bpy.data.scenes['01 | Alpine art']
try: bpy.context.window.scene = s
except Exception: pass
s.render.engine = 'CYCLES'
s.cycles.device = 'CPU'
s.render.bake.margin = int(opt.get('margin', 3))
s.render.bake.use_clear = True

def bake_target(mat, img):
    """材质里放一个不连线的贴图节点当烘的目标（Cycles 往「当前选中的贴图节点」的图里烘）"""
    nt = mat.node_tree
    n = nt.nodes.get('BAKE_TARGET') or nt.nodes.new('ShaderNodeTexImage')
    n.name = 'BAKE_TARGET'
    n.image = img
    for x in nt.nodes: x.select = False
    n.select = True
    nt.nodes.active = n
    return n

def select_only(objs):
    for o in s.objects: o.select_set(False)
    for o in objs: o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]

def bake_ground():
    res, spp = int(opt.get('res', 1024)), int(opt.get('spp', 6))
    out = os.path.join(cache, 'bake_ground'); os.makedirs(out, exist_ok=True)
    col = [c for c in s.collection.children if c.name.startswith('01')][0]
    tiles = sorted(col.objects, key=lambda o: o.name)
    assert len(tiles) == 100, len(tiles)
    s.cycles.samples = spp
    s.cycles.use_denoising = False
    only = set(opt['only'].split(',')) if opt.get('only') else None
    t0 = time.time(); n = 0
    for o in tiles:
        me = o.data
        co = np.empty(len(me.vertices) * 3); me.vertices.foreach_get('co', co); co = co.reshape(-1, 3)
        w = np.array(o.matrix_world); wc = co @ w[:3, :3].T + w[:3, 3]
        x0, y0 = float(wc[:, 0].min()), float(wc[:, 1].min())
        assert abs(wc[:, 0].max() - x0 - 400) < 0.01 and abs(wc[:, 1].max() - y0 - 400) < 0.01, o.name
        c, r = int(round((x0 + 2000) / 400)), int(round((2000 - (y0 + 400)) / 400))     # 列：西 → 东；行：北 → 南
        name = 'g%d_%d' % (c, r)
        if only and name not in only: continue
        # 烘用的 UV：这一块自己铺满 0～1（u 朝东、v 朝北；图的上边是北）。原来那层 UV（整张地表图上的位置）留着给材质用
        uvb = me.uv_layers.get('bake') or me.uv_layers.new(name='bake')
        li = np.empty(len(me.loops), dtype=np.int32); me.loops.foreach_get('vertex_index', li)
        uv = np.stack([(wc[li, 0] - x0) / 400.0, (wc[li, 1] - y0) / 400.0], axis=1)
        uvb.data.foreach_set('uv', uv.reshape(-1).astype(np.float32))
        me.uv_layers.active = uvb
        for l in me.uv_layers: l.active_render = (l.name != 'bake')
        img = bpy.data.images.new('bake_' + name, res, res, alpha=False)
        img.colorspace_settings.name = 'sRGB'
        bake_target(me.materials[0], img)
        select_only([o])
        bpy.ops.object.bake(type='DIFFUSE', pass_filter={'COLOR'}, use_clear=True, margin=s.render.bake.margin)
        img.filepath_raw = os.path.join(out, name + '.png'); img.file_format = 'PNG'; img.save()
        bpy.data.images.remove(img)
        n += 1
        if n % 10 == 0 or only: print('   %d 块（%s）%.0f 秒' % (n, name, time.time() - t0), flush=True)
    print('地面：烘了 %d 张 %d²（每个像素 %d 次采样），%.0f 秒 → %s' % (n, res, spp, time.time() - t0, out))

def fill_gaps(path, flat=None):
    """没烘到的像素（贴图集里块和块之间的缝、空着的格）拿最近的有颜色的像素填上——不然远处用小一号的贴图时黑边会渗进来"""
    from PIL import Image
    im = np.asarray(Image.open(path).convert('RGBA')).copy()
    ok = im[..., 3] > 0
    if flat is not None: im[~ok, :3] = flat
    rgb = im[..., :3].astype(np.float32); k = ok.copy()
    for _ in range(64):
        if k.all(): break
        acc = np.zeros_like(rgb); cnt = np.zeros(k.shape, dtype=np.float32)
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
            sk = np.roll(k, (dy, dx), axis=(0, 1)); sr = np.roll(rgb, (dy, dx), axis=(0, 1))
            if dy == 1: sk[0] = False
            if dy == -1: sk[-1] = False
            if dx == 1: sk[:, 0] = False
            if dx == -1: sk[:, -1] = False
            acc += sr * sk[..., None]; cnt += sk
        new = (~k) & (cnt > 0)
        rgb[new] = acc[new] / cnt[new][:, None]; k |= new
    Image.fromarray(np.clip(rgb + 0.5, 0, 255).astype(np.uint8)).save(path)

def bake_far():
    """雪山：导入 build.py far 出的 models/vermilion/vermilion_far.glb（网格、贴图集里的 UV 都在里面），一张贴图集的块并成一个物体，
    从 codex 的四块雪山（Range | N / S / E / W，比游戏里的网格细：6～34 米一格）往它上面烘（selected to active）两遍：
    底色（雪 / 岩石 / 低处的草色——照 Blender 里按海拔 + 噪声 + 坡向算的那一套，在 codex 的细网格上算）、切线空间的法线贴图
    （细网格的山脊、石棱比游戏里的粗网格多出来的那些起伏，加上材质里那层凹凸）。
    参数：glb=<vermilion_far.glb> spp=4。存成 <中间文件目录>/bake_far/c_<集>.png、n_<集>.png"""
    spec = json.load(open(os.path.join(cache, 'far_bake.json')))
    out = os.path.join(cache, 'bake_far'); os.makedirs(out, exist_ok=True)
    res = int(spec['size'])
    for c in s.collection.children:
        c.hide_render = not c.name.startswith('02')          # 只留 codex 的雪山当「源」
    ranges = [o for o in [c for c in s.collection.children if c.name.startswith('02')][0].objects if o.type == 'MESH']
    assert len(ranges) == 4, [o.name for o in ranges]
    col = bpy.data.collections.new('FAR'); s.collection.children.link(col)
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=opt['glb'], merge_vertices=False)
    objs = {o.name: o for o in bpy.data.objects if o not in before}
    # GLB 里的单位是「格 × 0.28」（Roblox 导入时 1 格 = 0.28 米），游戏里 1 米 = 2.8 格：GLB 的 1 = Blender 的 1 / 0.784 米。放大回真的尺寸
    for o in objs.values():
        for c in list(o.users_collection): c.objects.unlink(o)
        col.objects.link(o)
        o.matrix_world = __import__('mathutils').Matrix.Scale(1 / 0.784, 4) @ o.matrix_world
    bpy.context.view_layer.update()
    tmat = bpy.data.materials.new('BAKE_FAR'); tmat.use_nodes = True
    s.cycles.samples = int(opt.get('spp', 4))
    s.cycles.use_denoising = False
    ext = float(opt.get('extrude', 60.0))
    t0 = time.time()
    only = set(opt['only'].split(',')) if opt.get('only') else None
    for a in spec['atlases']:
        if only and a['name'] not in only: continue
        sel = [objs[nm] for nm in a['objs']]
        for o in sel:
            o.data.materials.clear(); o.data.materials.append(tmat)
        select_only(sel)
        bpy.ops.object.join()
        tgt = bpy.context.view_layer.objects.active
        for kind, btype, kw in (('c', 'DIFFUSE', dict(pass_filter={'COLOR'})), ('n', 'NORMAL', dict(normal_space='TANGENT'))):
            img = bpy.data.images.new('bake_%s_%s' % (kind, a['name']), res, res, alpha=True)
            img.colorspace_settings.name = 'sRGB' if kind == 'c' else 'Non-Color'
            bake_target(tmat, img)
            select_only(ranges + [tgt]); bpy.context.view_layer.objects.active = tgt
            bpy.ops.object.bake(type=btype, use_clear=True, margin=0, use_selected_to_active=True, cage_extrusion=ext, max_ray_distance=ext * 2.5, **kw)
            path = os.path.join(out, '%s_%s.png' % (kind, a['name']))
            img.filepath_raw = path; img.file_format = 'PNG'; img.save()
            bpy.data.images.remove(img)
            fill_gaps(path, flat=(128, 128, 255) if kind == 'n' else None)
        print('   贴图集 %s（%d 块）%.0f 秒' % (a['name'], len(sel), time.time() - t0), flush=True)
    print('雪山：烘了 %d 张贴图集（底色 + 法线，%d²），%.0f 秒 → %s' % (len(spec['atlases']), res, time.time() - t0, out))

if what == 'ground': bake_ground()
if what == 'far': bake_far()
