# 飞机动作栏的格子图标（12-02 用户「我不要这种图标」→ 选「像战雷那样的立体弹」）：Blender 无界面渲染
#   python（装了 bpy 模块的那个）tools/models/actionicons_blender.py -- <输出目录> [size=96] [ss=4] [samples=48]
#   六种：空对空（细长弹、前翼 + 尾翼）、空对地（粗弹、玻璃导引头、长条弹翼）、火箭巢（筒口一圈发射管）、炸弹（胖弹体、箱形尾翼、黄环）、
#   热焰弹（三根铝壳药柱、红色端盖）、机炮（三发炮弹：黄铜药筒、钢弹头、彩色弹尖）——程序化建模（不用网上的模型）。
#   摆法：斜 45°（弹头朝右上），略朝镜头转，尾翼、弹头都看得见；灰白金属（铝、钢）+ 玻璃 + 漆环，影棚三点光 + 头顶一条长柔光（金属上一道长高光）；
#   透明背景、正交相机、每张塞满方框（留 6% 边）。输出 <名字>.png（size × ss 像素）；打包 tools/models/actionicons_pack.py
import bpy, bmesh, math, os, sys
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
pos = [a for a in argv if '=' not in a]
opt = dict(a.split('=', 1) for a in argv if '=' in a)
OUT = pos[0] if pos else '/tmp/actionicons'
SIZE = int(opt.get('size', 96))
SS = int(opt.get('ss', 4))
SAMPLES = int(opt.get('samples', 48))
os.makedirs(OUT, exist_ok=True)


def lin(c):
    return tuple(((x / 255.0 + 0.055) / 1.055) ** 2.4 if x / 255.0 > 0.04045 else x / 255.0 / 12.92 for x in c)


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.render.engine = 'CYCLES'
    s.cycles.device = 'CPU'
    s.cycles.samples = SAMPLES
    s.cycles.use_denoising = True
    try:
        s.cycles.denoiser = 'OPENIMAGEDENOISE'
    except Exception:
        pass
    s.cycles.sample_clamp_direct = 10.0
    s.cycles.sample_clamp_indirect = 3.0
    s.render.film_transparent = True
    s.render.image_settings.file_format = 'PNG'
    s.render.image_settings.color_mode = 'RGBA'
    s.render.resolution_x = s.render.resolution_y = SIZE * SS
    vt = [v.identifier for v in s.view_settings.bl_rna.properties['view_transform'].enum_items]
    s.view_settings.view_transform = 'AgX' if 'AgX' in vt else 'Filmic'
    s.view_settings.exposure = float(opt.get('ev', 0.1))
    # 环境：暗影棚 + 头顶一条长柔光（金属上一道长高光）
    w = bpy.data.worlds.new('W')
    s.world = w
    w.use_nodes = True
    nt = w.node_tree
    bg = nt.nodes['Background']
    tc = nt.nodes.new('ShaderNodeTexCoord')
    sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    nt.links.new(tc.outputs['Generated'], sep.inputs[0])
    mr = nt.nodes.new('ShaderNodeMapRange')
    mr.interpolation_type = 'SMOOTHSTEP'
    mr.inputs['From Min'].default_value = 0.45
    mr.inputs['From Max'].default_value = 0.8
    mr.inputs['To Min'].default_value = 0.04
    mr.inputs['To Max'].default_value = 1.4
    nt.links.new(sep.outputs['Z'], mr.inputs['Value'])
    nt.links.new(mr.outputs['Result'], bg.inputs['Color'])
    # 三点光：左上大柔光、右前补光、后上轮廓光
    for name, loc, en, size in (('key', (-3, -4, 5), 900, 4.0), ('fill', (4, -3, 1), 260, 3.0), ('rim', (1, 5, 4), 500, 2.0)):
        L = bpy.data.lights.new(name, 'AREA')
        L.energy, L.size = en, size
        o = bpy.data.objects.new(name, L)
        o.location = loc
        o.rotation_euler = (Vector((0, 0, 0)) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
        s.collection.objects.link(o)
    cam = bpy.data.cameras.new('cam')
    cam.type = 'ORTHO'
    co = bpy.data.objects.new('cam', cam)
    co.location = (0, -10, 0)
    co.rotation_euler = (math.radians(90), 0, 0)
    s.collection.objects.link(co)
    s.camera = co
    return s


MATS = {}


def mat(name, col, metal=0.0, rough=0.4, glass=False):
    if name in MATS:
        return MATS[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = (*lin(col), 1.0)
    b.inputs['Metallic'].default_value = metal
    b.inputs['Roughness'].default_value = rough
    if glass:
        b.inputs['Roughness'].default_value = 0.05
        try:
            b.inputs['Coat Weight'].default_value = 1.0
        except Exception:
            pass
    MATS[name] = m
    return m


ROOT = None


def obj_from_bm(bm, name, m, smooth=True):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    if smooth:
        for p in me.polygons:
            p.use_smooth = True
    o = bpy.data.objects.new(name, me)
    o.data.materials.append(m)
    bpy.context.scene.collection.objects.link(o)
    o.parent = ROOT
    return o


def lathe(prof, m, seg=64, name='L'):
    """回转体：prof = [(x, r) …]（x 沿弹轴，往右为弹头），绕 X 轴车出来"""
    bm = bmesh.new()
    rings = []
    for x, r in prof:
        ring = []
        for i in range(seg):
            a = 2 * math.pi * i / seg
            ring.append(bm.verts.new((x, r * math.cos(a), r * math.sin(a))))
        rings.append(ring)
    for k in range(len(rings) - 1):
        for i in range(seg):
            j = (i + 1) % seg
            bm.faces.new((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]))
    for ring, rev in ((rings[0], True), (rings[-1], False)):
        if ring[0].co.length > 0 and abs(ring[0].co.y) + abs(ring[0].co.z) > 1e-6:
            try:
                bm.faces.new(list(reversed(ring)) if rev else ring)
            except ValueError:
                pass
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return obj_from_bm(bm, name, m)


def fin(poly, t, m, ang, name='F'):
    """平板翼：poly = [(x, h) …]（h 离弹轴的高），厚 t，绕弹轴转 ang 度"""
    bm = bmesh.new()
    top = [bm.verts.new((x, -t / 2, h)) for x, h in poly]
    bot = [bm.verts.new((x, t / 2, h)) for x, h in poly]
    bm.faces.new(top)
    bm.faces.new(list(reversed(bot)))
    n = len(poly)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((top[i], top[j], bot[j], bot[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bmesh.ops.rotate(bm, verts=bm.verts, cent=(0, 0, 0), matrix=Matrix.Rotation(math.radians(ang), 3, 'X'))
    return obj_from_bm(bm, name, m, smooth=False)


def fins(n, poly, t, m, rot0=45.0):
    for k in range(n):
        fin(poly, t, m, rot0 + 360.0 * k / n)


def cyl(x0, x1, r, m, seg=48, name='C'):
    return lathe([(x0, 0.0), (x0, r), (x1, r), (x1, 0.0)], m, seg, name)


def ogive(x0, x1, r, n=14):
    """切线卵形头：从半径 r 收到尖"""
    pts = []
    for i in range(n + 1):
        u = i / n
        pts.append((x0 + (x1 - x0) * u, r * math.sqrt(max(0.0, 1 - u * u)) ** 0.9 if u < 1 else 0.0))
    return pts


# ---------------------------------------------------------------- 六种
WHITE = (218, 220, 222)
GREY = (168, 172, 176)
DARK = (48, 52, 56)
YEL = (220, 176, 40)


def aam():
    body = mat('body', WHITE, 0.55, 0.32)
    dome = mat('dome', (30, 34, 40), 0.0, 0.05, True)
    finm = mat('fin', GREY, 0.7, 0.35)
    band = mat('band', (60, 60, 60), 0.2, 0.5)
    r = 0.064
    lathe([(0.0, 0.0), (0.0, r * 0.8), (0.02, r)] + [(2.55, r)] + [(2.56, r * 0.98)], body, name='body')
    lathe([(2.56, r * 0.98)] + [(2.56 + 0.2 * u, r * 0.98 * math.sqrt(max(0, 1 - u * u))) for u in [i / 10 for i in range(1, 11)]], dome, name='dome')
    lathe([(1.7, r * 1.003), (1.74, r * 1.003)], band, name='band')
    fins(4, [(2.18, r), (2.36, r), (2.34, r + 0.09)], 0.008, finm, 45)            # 前面的小三角舵
    fins(4, [(0.02, r), (0.36, r), (0.26, r + 0.2), (0.06, r + 0.2)], 0.008, finm, 45)   # 尾翼
    return 2.76


def agm():
    body = mat('body', WHITE, 0.45, 0.36)
    dome = mat('dome', (26, 30, 36), 0.0, 0.05, True)
    finm = mat('fin', GREY, 0.6, 0.38)
    yel = mat('yel', YEL, 0.0, 0.45)
    r = 0.15
    lathe([(0.0, 0.0), (0.0, r * 0.85), (0.04, r), (2.15, r), (2.17, r * 0.96)], body, name='body')
    lathe([(2.17, r * 0.96)] + [(2.17 + 0.16 * u, r * 0.96 * math.sqrt(max(0, 1 - u * u))) for u in [i / 10 for i in range(1, 11)]], dome, name='dome')
    lathe([(1.88, r * 1.004), (1.94, r * 1.004)], yel, name='yel')
    fins(4, [(0.25, r), (1.45, r), (1.3, r + 0.18), (0.32, r + 0.18)], 0.012, finm, 45)   # 长条弹翼
    fins(4, [(0.02, r), (0.2, r), (0.14, r + 0.12), (0.04, r + 0.12)], 0.01, finm, 0)     # 尾舵
    return 2.33


def rkt():
    body = mat('body', WHITE, 0.5, 0.34)
    dark = mat('tube', (22, 24, 26), 0.2, 0.6)
    tip = mat('tip', (150, 150, 152), 0.8, 0.3)
    R = 0.24
    lathe([(0.0, 0.0), (0.0, R * 0.55), (0.25, R), (1.35, R), (1.36, R * 0.97), (1.36, 0.0)], body, name='pod')
    # 筒口：中间一根、外圈六根
    for k in range(7):
        if k == 0:
            y, z = 0.0, 0.0
        else:
            a = 2 * math.pi * (k - 1) / 6
            y, z = 0.14 * math.cos(a), 0.14 * math.sin(a)
        o = cyl(1.30, 1.365, 0.045, dark, 24, 'tube')
        o.location = (0, y, z)
        o2 = lathe(ogive(1.31, 1.35, 0.03, 6), tip, 16, 'tip')
        o2.location = (0, y, z)
    return 1.4


def bomb():
    body = mat('body', (150, 156, 132), 0.15, 0.5)   # 橄榄灰漆
    finm = mat('fin', (140, 146, 124), 0.15, 0.5)
    yel = mat('yel', YEL, 0.0, 0.45)
    fuze = mat('fuze', (170, 170, 172), 0.8, 0.3)
    r = 0.18
    prof = [(0.0, 0.0), (0.0, 0.07), (0.5, 0.11), (0.95, r)]
    prof += [(0.95 + 0.85 * u, r * (1 - 0.92 * u ** 2.2)) for u in [i / 12 for i in range(1, 13)]]
    lathe(prof, body, name='body')
    lathe([(1.79, 0.0), (1.79, 0.035), (1.86, 0.025), (1.88, 0.0)], fuze, name='fuze')
    lathe([(1.25, r * 0.93), (1.31, r * 0.9)], yel, name='yel')
    fins(4, [(0.0, 0.07), (0.42, 0.1), (0.36, 0.25), (0.0, 0.25)], 0.012, finm, 45)   # 箱形尾翼（四片）
    ring = lathe([(0.0, 0.245), (0.14, 0.245), (0.14, 0.255), (0.0, 0.255)], finm, 48, 'ring')
    return 1.9


def flare():
    al = mat('al', (196, 198, 200), 0.85, 0.28)
    cap = mat('cap', (170, 40, 34), 0.1, 0.45)
    for k, (dy, dz, dx) in enumerate(((0.0, 0.0, 0.0), (0.0, 0.16, -0.12), (0.0, -0.16, -0.24))):
        o = cyl(0.0, 0.9, 0.07, al, 40, 'case')
        o.location = (dx, dy, dz)
        c = cyl(0.9, 0.95, 0.072, cap, 40, 'cap')
        c.location = (dx, dy, dz)
    return 0.95


def gun():
    brass = mat('brass', (204, 164, 92), 0.9, 0.28)
    steel = mat('steel', (150, 152, 156), 0.85, 0.3)
    tipm = mat('tipc', (200, 60, 40), 0.1, 0.4)
    for k, dz in enumerate((0.0, 0.2, -0.2)):
        dx = -0.1 * abs(k)
        cs = lathe([(0.0, 0.0), (0.0, 0.075), (0.02, 0.08), (0.62, 0.08), (0.7, 0.06), (0.8, 0.06)], brass, 40, 'case')
        pr = lathe([(0.8, 0.058), (0.86, 0.06)] + ogive(0.86, 1.15, 0.06, 10), steel, 40, 'proj')
        tp = lathe(ogive(1.08, 1.15, 0.022, 6), tipm, 24, 'tip')
        for o in (cs, pr, tp):
            o.location = (dx, 0, dz)
    return 1.15


ITEMS = {'wAam': aam, 'wAgm': agm, 'wRkt': rkt, 'wBomb': bomb, 'wFlare': flare, 'mg': gun}
# 火箭巢：筒口那一面朝镜头多转一些（看得见一圈发射管）
ROT = {'wRkt': (18, -40, -48)}


def render(name, fn):
    global ROOT
    reset()
    MATS.clear()
    ROOT = bpy.data.objects.new('root', None)
    bpy.context.scene.collection.objects.link(ROOT)
    L = fn()
    # 弹轴放到正中：x 从 0..L 挪到 −L/2..L/2；斜 45°（弹头朝右上），绕弹轴转一点、往镜头偏一点（尾翼看得见）
    for o in list(bpy.context.scene.objects):
        if o.parent == ROOT:
            o.location.x -= L / 2
    rx, ry, rz = ROT.get(name, (18, -45, -14))
    ROOT.rotation_euler = (math.radians(rx), math.radians(ry), math.radians(rz))
    bpy.context.view_layer.update()
    # 按画面上占多大定正交相机的范围（留 6% 边）
    cam = bpy.context.scene.camera
    xs, zs = [], []
    for o in bpy.context.scene.objects:
        if o.type == 'MESH':
            for v in o.data.vertices:
                p = o.matrix_world @ v.co
                xs.append(p.x)
                zs.append(p.z)
    cx, cz = (min(xs) + max(xs)) / 2, (min(zs) + max(zs)) / 2
    span = max(max(xs) - min(xs), max(zs) - min(zs)) * 1.12
    cam.location = (cx, -10, cz)
    cam.data.ortho_scale = span
    bpy.context.scene.render.filepath = os.path.join(OUT, name + '.png')
    bpy.ops.render.render(write_still=True)
    print('渲好了', name)


only = set(opt['only'].split(',')) if opt.get('only') else None
for k, f in ITEMS.items():
    if only and k not in only:
        continue
    render(k, f)
