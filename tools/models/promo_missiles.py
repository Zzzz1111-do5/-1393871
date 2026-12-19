# 宣传图：全部导弹、炸弹、炮弹排在一起（用户 12-03「再给导弹做一张」「导弹和炮弹哈」）——借 storepics_blender.py 按真实尺寸建的每一枚弹（同挂载窗口的写实挂弹图）
#   /usr/local/bin/blender -b --factory-startup -P tools/models/promo_missiles.py -- <输出.png> [w=2560] [h=1440] [samples=96]
#   摆法：弹头朝上竖着站，按种类分三排台阶（前排炸弹、中排空地 / 反坦克 / 反舰、后排空空 / 地空），每排从矮到高往中间排；深色展台、影棚光
import bpy, math, os, sys
from mathutils import Matrix, Vector

HERE = os.path.dirname(os.path.abspath(__file__))
argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
pos = [a for a in argv if '=' not in a]
opt = dict(a.split('=', 1) for a in argv if '=' in a)
OUT = pos[0]
W, H = int(opt.get('w', 2560)), int(opt.get('h', 1440))

# 把 storepics_blender.py 的建模函数读进来（不跑它最后的 main()）
src = open(os.path.join(HERE, 'storepics_blender.py'), encoding='utf-8').read()
src = src[:src.rindex('\nmain()')]
sys.argv = [sys.argv[0], '--', '/tmp/promo_msl_unused']
g = {'__name__': 'storepics', '__file__': os.path.join(HERE, 'storepics_blender.py')}
exec(compile(src, 'storepics_blender.py', 'exec'), g)
ITEMS = g['ITEMS']
# 炮弹（同弹药栏的写实弹种图：tools/models/ammopics_blender.py 按真弹结构建的，带药筒）
src2 = open(os.path.join(HERE, 'ammopics_blender.py'), encoding='utf-8').read()
src2 = src2[:src2.rindex('\nmain()')]
sys.argv = [sys.argv[0], '--', '/tmp/promo_ammo_unused']
g2 = {'__name__': 'ammopics', '__file__': os.path.join(HERE, 'ammopics_blender.py')}
exec(compile(src2, 'ammopics_blender.py', 'exec'), g2)
AMMO = {k: v for k, v in g2['ITEMS'].items() if v['kind'] == 'ammo' and not v['extra']}

SKIP = {'hydra', 's8', 'fl90', 'tk800', 'tk370', 'tkh', 'tk230'}   # 火箭巢、副油箱不是弹
BOMBS = {'mk82', 'mk84', 'b250', 'b2503', 'fab500', 'gbu12', 'gbu31', 'ls6', 'gbu39'}
AAM = {'aim9l', 'aim9x', 'aim7m', 'aim120', 'aim54', 'aim92', 'igla', 'type91', 'pl2', 'pl5', 'pl8', 'pl10', 'pl12', 'pl15', 'ty90', 'r73', 'r60',
       'r98mr', 'r98mt', 'r27r', 'r77', 'k77m'}

s = g['reset']()
g['init_mats']()
built = []
for nm, fn in ITEMS.items():
    if nm in SKIP:
        continue
    before = set(bpy.data.objects)
    fn()
    new = [o for o in bpy.data.objects if o not in before and o.type == 'MESH']
    root = bpy.data.objects.new('M_' + nm, None)
    s.collection.objects.link(root)
    bpy.context.view_layer.update()
    mn, mx = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    for o in new:
        o.parent = root
        for c in o.bound_box:
            p = o.matrix_world @ Vector(c)
            mn = Vector(map(min, mn, p))
            mx = Vector(map(max, mx, p))
    built.append((nm, root, mn, mx))

# 竖起来：弹轴 +X（弹头）→ +Z
UP = Matrix.Rotation(math.radians(-90), 4, 'Y')   # +X 转到 +Z
g2['init_mats']()
shells = []
for nm, it in AMMO.items():
    before = set(bpy.data.objects)
    g2['CUR']['k'] = None
    try:
        it['fn']()
    except Exception as ex:
        print('跳过', nm, ex)
        continue
    new = [o for o in bpy.data.objects if o not in before and o.type == 'MESH']
    if not new:
        continue
    root = bpy.data.objects.new('S_' + nm, None)
    s.collection.objects.link(root)
    bpy.context.view_layer.update()
    mn, mx = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    for o in new:
        if o.parent is None or o.parent.name.startswith('S_') is False and o.parent not in new:
            o.parent = root
        for c in o.bound_box:
            q = o.matrix_world @ Vector(c)
            mn = Vector(map(min, mn, q))
            mx = Vector(map(max, mx, q))
    shells.append((nm, root, mn, mx))
shells.sort(key=lambda t: (t[3] - t[2]).x)
MSL = {'malyutka', 'konkurs', 'kornet', 'tow2', 's57e6', 's9m31', 'refleks', 'mlrs'}   # 弹药栏里的导弹 / 火箭：放导弹那排
msl2 = [t for t in shells if t[0] in MSL]
shells = [t for t in shells if t[0] not in MSL]
rows = {0: shells[0::2], 1: shells[1::2], 2: [], 3: list(msl2), 4: []}
for t in built:
    rows[2 if t[0] in BOMBS else (4 if t[0] in AAM else 3)].append(t)
ROW_Y = {0: -1.0, 1: -0.1, 2: 0.9, 3: 2.2, 4: 3.5}
ROW_Z = {0: 0.0, 1: 0.25, 2: 0.5, 3: 0.85, 4: 1.2}   # 台阶
for ri, row in rows.items():
    row.sort(key=lambda t: (t[3] - t[2]).x)
    order = row[1::2] + row[0::2][::-1]   # 高的在中间
    widths = [max((mx - mn).y, (mx - mn).z) + 0.16 for (_, _, mn, mx) in order]
    x = -sum(widths) / 2
    for (nm, root, mn, mx), w in zip(order, widths):
        c = Vector((mn.x, (mn.y + mx.y) / 2, (mn.z + mx.z) / 2))   # 弹尾中心立在台面上
        root.matrix_world = Matrix.Translation(Vector((x + w / 2, ROW_Y[ri], ROW_Z[ri]))) @ Matrix.Rotation(math.radians(25), 4, 'Z') @ UP @ Matrix.Translation(-c)
        x += w
    # 台阶
    bpy.ops.mesh.primitive_cube_add(size=1, location=(0, ROW_Y[ri], ROW_Z[ri] - 0.5))
    st = bpy.context.object
    st.scale = (sum(widths) + 1.2, 1.3 if ri >= 2 else 0.9, 1.0)

# 展台、背景材质
dark = bpy.data.materials.new('stage')
dark.use_nodes = True
bs = dark.node_tree.nodes['Principled BSDF']
bs.inputs['Base Color'].default_value = (0.025, 0.022, 0.02, 1)
bs.inputs['Roughness'].default_value = 0.28
bs.inputs['Metallic'].default_value = 0.2
for o in s.collection.objects:
    if o.type == 'MESH' and o.name.startswith('Cube'):
        o.data.materials.append(dark)
bpy.ops.mesh.primitive_plane_add(size=200, location=(0, 0, -1.0))
bpy.context.object.data.materials.append(dark)

# 光：暖色主光左上、冷白补光右、背后一排轮廓光
def area(name, loc, tgt, e, size, col=(1, 1, 1)):
    L = bpy.data.lights.new(name, 'AREA')
    L.energy, L.size, L.color = e, size, col
    o = bpy.data.objects.new(name, L)
    o.location = loc
    o.rotation_euler = (Vector(tgt) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
    s.collection.objects.link(o)
area('key', (-6, -7, 8), (0, 1, 1.5), 3200, 6, (1.0, 0.88, 0.72))
area('fill', (7, -6, 3), (0, 1, 1.5), 900, 5, (0.95, 0.97, 1.0))
area('rim', (0, 9, 7), (0, 1, 2), 2600, 10, (1.0, 0.8, 0.55))
area('top', (0, 1.5, 9), (0, 1.5, 0), 700, 12)

cam = bpy.data.cameras.new('cam')
cam.lens = float(opt.get('lens', 26))
co = bpy.data.objects.new('cam', cam)
s.collection.objects.link(co)
s.camera = co
eye = Vector((0, -13.5, float(opt.get('cz', 3.6))))
tgt = Vector((0, 1.3, float(opt.get('tz', 2.3))))
co.location = eye
co.rotation_euler = (tgt - eye).to_track_quat('-Z', 'Y').to_euler()
s.render.film_transparent = False
s.world.use_nodes = True
bg = s.world.node_tree.nodes.get('Background')
if bg:
    for l in list(bg.inputs['Color'].links):
        s.world.node_tree.links.remove(l)
    bg.inputs['Color'].default_value = (0.012, 0.01, 0.009, 1)
    bg.inputs['Strength'].default_value = 1.0
s.cycles.samples = int(opt.get('samples', 96))
s.render.resolution_x, s.render.resolution_y = W, H
s.render.resolution_percentage = 100
s.render.image_settings.color_mode = 'RGB'
s.render.filepath = OUT
bpy.ops.render.render(write_still=True)
print('渲好了', OUT, {k: len(v) for k, v in rows.items()})
