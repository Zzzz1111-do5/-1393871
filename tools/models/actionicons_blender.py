# 飞机动作栏的格子图标（12-02 用户「我不要这种图标」→ 选「像战雷那样的立体弹」）：Blender 无界面渲染
#   python（装了 bpy 模块的那个）tools/models/actionicons_blender.py -- <输出目录> [size=96] [ss=4] [samples=48]
#   六种弹 + 七种功能（雷达、吊舱、副油箱、跟踪导弹、悬停、扫雷犁、激光照射器，见下面 radar() 起）：空对空（细长弹、前翼 + 尾翼）、空对地（粗弹、玻璃导引头、长条弹翼）、火箭巢（筒口一圈发射管）、炸弹（胖弹体、箱形尾翼、黄环）、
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


def lathe(prof, m, seg=64, name='L', cap=True):
    """回转体：prof = [(x, r) …]（x 沿弹轴，往右为弹头），绕 X 轴车出来；cap = False 两头不封口（环形件：剖面自己围成一圈）"""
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
        if cap and ring[0].co.length > 0 and abs(ring[0].co.y) + abs(ring[0].co.z) > 1e-6:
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


# ---------------------------------------------------------------- 功能格（12-03 用户「把另一个ai做的图标给3d化」：动作栏里留下的那几格
#   ——雷达、光电吊舱、副油箱、跟踪导弹、悬停、扫雷犁——原来是 FuncIcons.lua 用线段画的白色剪影，这里照立体弹的样子建模渲）
def rod(p0, p1, r, m, seg=16, name='R'):
    """任意方向的圆杆：p0 → p1"""
    p0, p1 = Vector(p0), Vector(p1)
    d = p1 - p0
    o = cyl(0.0, d.length, r, m, seg, name)
    o.rotation_euler = d.to_track_quat('X', 'Z').to_euler()
    o.location = p0
    return o


def box(c, size, m, name='B', rot=None):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    if rot:
        for ax, deg in rot:
            bmesh.ops.rotate(bm, verts=bm.verts, cent=(0, 0, 0), matrix=Matrix.Rotation(math.radians(deg), 3, ax))
    bmesh.ops.translate(bm, vec=Vector(c), verts=bm.verts)
    return obj_from_bm(bm, name, m, smooth=False)


def radar():
    dish = mat('dish', WHITE, 0.35, 0.4)
    dark = mat('feed', DARK, 0.4, 0.45)
    ped = mat('ped', GREY, 0.7, 0.35)
    k, R, t = 0.42, 0.72, 0.035   # 抛物面 x = k r²（凹面朝 +x），口径 R，厚 t
    n = 16
    front = [(k * (R * i / n) ** 2, R * i / n) for i in range(n + 1)]
    back = [(x - t, r) for x, r in reversed(front)]
    lathe([(0.0, 0.0)] + front[1:] + back[:-1] + [(-t, 0.0)], dish, 72, 'dish')
    lathe([(k * R * R - 0.02, R * 0.995), (k * R * R + 0.015, R * 1.01)], ped, 72, 'rim')   # 边上一圈加强环
    f = 1 / (4 * k)   # 焦点：馈源
    lathe([(f - 0.08, 0.0), (f - 0.08, 0.05), (f + 0.02, 0.07), (f + 0.03, 0.0)], dark, 32, 'horn')
    for a in (90, 210, 330):
        y, z = R * 0.92 * math.cos(math.radians(a)), R * 0.92 * math.sin(math.radians(a))
        rod((k * (R * 0.92) ** 2, y, z), (f - 0.06, 0.0, 0.0), 0.012, ped, 10, 'strut')
    # 背后的转台：俯仰叉 + 立柱 + 底座
    rod((-t, 0.0, 0.0), (-0.32, 0.0, 0.0), 0.07, ped, 24, 'hub')
    rod((-0.3, 0.0, 0.0), (-0.3, 0.0, -0.95), 0.06, ped, 24, 'mast')
    o = lathe([(-0.12, 0.0), (-0.12, 0.22), (0.0, 0.18), (0.0, 0.0)], ped, 48, 'base')
    o.rotation_euler = (0, math.radians(90), 0)
    o.location = (-0.3, 0.0, -0.95)
    return 0.9


def pod():
    body = mat('body', (196, 198, 196), 0.35, 0.42)
    head = mat('head', (150, 154, 158), 0.7, 0.3)
    glass = mat('glass', (20, 26, 36), 0.0, 0.05, True)
    dark = mat('dark', DARK, 0.3, 0.5)
    r = 0.17
    prof = [(0.0, 0.0)] + [(0.14 * (1 - math.cos(u * math.pi / 2)), r * math.sin(u * math.pi / 2)) for u in [i / 8 for i in range(1, 9)]]
    lathe(prof + [(1.7, r), (1.72, r * 0.98), (1.72, 0.0)], body, 64, 'body')
    lathe([(1.72, 0.0), (1.72, r * 0.98), (1.78, r * 0.98), (1.78, 0.0)], dark, 64, 'joint')   # 转台缝
    # 前端的光电头：同粗的一段转台 + 半球头，侧面一块深色玻璃窗
    lathe([(1.78, 0.0), (1.78, r)] + [(1.98 + r * math.sin(u * math.pi / 2), r * math.cos(u * math.pi / 2)) for u in [i / 12 for i in range(13)]], head, 64, 'head')
    w = cyl(0.0, 0.025, 0.1, glass, 40, 'win')
    w.rotation_euler = (0, 0, math.radians(-90))
    w.location = (2.02, -r + 0.012, -0.02)
    box((0.9, 0.0, r + 0.05), (0.95, 0.1, 0.1), dark, 'pylon')   # 挂架接头
    for x in (0.62, 1.18):
        box((x, 0.0, r + 0.12), (0.07, 0.07, 0.06), head, 'lug')
    return 2.15


def droptank():
    body = mat('body', (206, 208, 210), 0.6, 0.3)
    dark = mat('dark', DARK, 0.3, 0.5)
    r = 0.25
    L = 2.4
    prof = [(0.0, 0.0)]
    for i in range(1, 40):   # 两头尖的长纺锤（副油箱），最粗处在 55%
        u = i / 40
        v = u / 0.55 if u < 0.55 else (1 - u) / 0.45
        prof.append((L * u, r * (1 - (1 - v) ** 2.0) ** 0.6))
    prof.append((L, 0.0))
    lathe(prof, body, 72, 'body')
    lathe([(L * 0.3, r * 0.93), (L * 0.305, r * 0.95), (L * 0.31, r * 0.93)], dark, 72, 'seam')   # 两段的接缝
    lathe([(L * 0.75, r * 0.86), (L * 0.755, r * 0.88), (L * 0.76, r * 0.86)], dark, 72, 'seam2')
    box((L * 0.55, 0.0, r + 0.03), (0.7, 0.08, 0.08), dark, 'pylon')   # 挂架
    cap = cyl(0.0, 0.03, 0.05, dark, 24, 'cap')   # 加油口盖
    cap.rotation_euler = (0, math.radians(-90), 0)
    cap.location = (L * 0.38, 0.0, r * 0.97)
    return L


def follow():
    # 跟踪导弹：一枚粗一点的空空弹（格子里细弹看不清）+ 亮橙色尾焰
    body = mat('body', WHITE, 0.55, 0.32)
    dome = mat('dome', (30, 34, 40), 0.0, 0.05, True)
    finm = mat('fin', GREY, 0.7, 0.35)
    r = 0.11
    lathe([(0.0, 0.0), (0.0, r * 0.8), (0.02, r), (1.7, r), (1.71, r * 0.98)], body, name='body')
    lathe([(1.71, r * 0.98)] + [(1.71 + 0.22 * u, r * 0.98 * math.sqrt(max(0, 1 - u * u))) for u in [i / 10 for i in range(1, 11)]], dome, name='dome')
    fins(4, [(1.38, r), (1.52, r), (1.5, r + 0.1)], 0.012, finm, 45)
    fins(4, [(0.02, r), (0.3, r), (0.22, r + 0.2), (0.06, r + 0.2)], 0.012, finm, 45)
    fl = bpy.data.materials.new('flame')
    fl.use_nodes = True
    nt = fl.node_tree
    for n in list(nt.nodes):
        if n.type != 'OUTPUT_MATERIAL':
            nt.nodes.remove(n)
    em = nt.nodes.new('ShaderNodeEmission')
    em.inputs['Color'].default_value = (1.0, 0.5, 0.1, 1.0)
    em.inputs['Strength'].default_value = 5.0
    nt.links.new(em.outputs[0], nt.nodes['Material Output'].inputs['Surface'])
    lathe([(0.0, 0.08), (-0.2, 0.1), (-0.6, 0.06), (-1.0, 0.0)], fl, 32, 'flame')
    core = bpy.data.materials.new('core')
    core.use_nodes = True
    nt = core.node_tree
    for n in list(nt.nodes):
        if n.type != 'OUTPUT_MATERIAL':
            nt.nodes.remove(n)
    em = nt.nodes.new('ShaderNodeEmission')
    em.inputs['Color'].default_value = (1.0, 0.95, 0.75, 1.0)
    em.inputs['Strength'].default_value = 8.0
    nt.links.new(em.outputs[0], nt.nodes['Material Output'].inputs['Surface'])
    lathe([(0.0, 0.055), (-0.15, 0.06), (-0.45, 0.0)], core, 24, 'core')
    return 1.93


def emit(name, col, strength):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        if n.type != 'OUTPUT_MATERIAL':
            nt.nodes.remove(n)
    em = nt.nodes.new('ShaderNodeEmission')
    em.inputs['Color'].default_value = (*col, 1.0)
    em.inputs['Strength'].default_value = strength
    nt.links.new(em.outputs[0], nt.nodes['Material Output'].inputs['Surface'])
    return m


def laser():
    # 激光照射器（12-04）：一个带遮光罩的发射头（灰白金属壳、深红镜片、底下一个俯仰叉），前面一道红光打到一个亮斑上
    body = mat('body', (196, 198, 196), 0.35, 0.42)
    ring = mat('ring', (150, 154, 158), 0.7, 0.3)
    dark = mat('dark', DARK, 0.3, 0.5)
    lens = mat('lens', (70, 10, 8), 0.0, 0.05, True)
    r = 0.3
    lathe([(0.0, 0.0), (0.0, r * 0.82), (0.06, r), (0.86, r), (0.9, r * 1.1), (1.12, r * 1.1), (1.12, r * 0.92), (0.96, r * 0.9), (0.96, 0.0)], body, 64, 'house')
    lathe([(0.3, r), (0.3, r * 1.06), (0.38, r * 1.06), (0.38, r)], ring, 64, 'band')          # 壳上一道箍
    cyl(0.93, 0.965, r * 0.88, lens, 48, 'lens')
    lathe([(-0.12, 0.0), (-0.12, 0.1), (0.0, 0.13), (0.0, 0.0)], dark, 32, 'gland')            # 尾部的电缆接头
    # 俯仰叉 + 底座
    for y in (-r - 0.05, r + 0.05):
        box((0.48, y, -0.18), (0.16, 0.06, 0.62), ring, 'arm')
        o = cyl(0.0, 0.05, 0.09, dark, 24, 'pin')
        o.rotation_euler = (0, 0, math.radians(90 if y > 0 else -90))
        o.location = (0.48, y - (0.03 if y > 0 else -0.03), 0.0)
    box((0.48, 0.0, -0.5), (0.3, 2 * r + 0.22, 0.08), ring, 'yoke')
    o = lathe([(-0.14, 0.0), (-0.14, 0.24), (0.0, 0.2), (0.0, 0.0)], dark, 40, 'base')
    o.rotation_euler = (0, math.radians(90), 0)
    o.location = (0.48, 0.0, -0.54)
    # 光束 + 落点的亮斑
    beam = emit('beam', (1.0, 0.02, 0.01), 2.6)
    spot = emit('spot', (1.0, 0.16, 0.08), 5.0)
    cyl(1.0, 2.3, 0.045, beam, 16, 'beam')
    lathe([(2.3 + 0.09 * math.sin(u * math.pi) * 0 + 0.09 * (-math.cos(u * math.pi)), 0.09 * math.sin(u * math.pi)) for u in [i / 12 for i in range(13)]], spot, 24, 'spot')
    for a in (0, 60, 120, 180, 240, 300):
        y, z = math.cos(math.radians(a)), math.sin(math.radians(a))
        rod((2.3, 0.14 * y, 0.14 * z), (2.3, 0.28 * y, 0.28 * z), 0.022, beam, 8, 'ray')
    return 2.42


def hover():
    hub = mat('hub', GREY, 0.75, 0.32)
    blade = mat('blade', (60, 64, 68), 0.25, 0.45)
    tip = mat('tip', YEL, 0.0, 0.45)
    o = rod((0.0, 0.0, -0.55), (0.0, 0.0, 0.08), 0.06, hub, 32, 'mast')
    lathe([(0.0, 0.0), (0.0, 0.17), (0.12, 0.15), (0.12, 0.0)], hub, 48, 'hubd').rotation_euler = (0, math.radians(-90), 0)
    lathe([(0.12, 0.0), (0.12, 0.08), (0.2, 0.0)], hub, 32, 'cap').rotation_euler = (0, math.radians(-90), 0)
    lathe([(-0.4, 0.0), (-0.4, 0.2), (-0.34, 0.2), (-0.34, 0.0)], hub, 48, 'swash').rotation_euler = (0, math.radians(-90), 0)   # 斜盘
    for k in range(4):
        a = math.radians(45 + 90 * k)
        c, s_ = math.cos(a), math.sin(a)
        box((c * 0.7, s_ * 0.7, 0.06), (1.1, 0.18, 0.03), blade, 'blade', rot=[('X', 8), ('Z', math.degrees(a))])
        box((c * 1.22, s_ * 1.22, 0.06), (0.08, 0.181, 0.032), tip, 'tip', rot=[('X', 8), ('Z', math.degrees(a))])
        rod((c * 0.18, s_ * 0.18, 0.04), (c * 0.19, s_ * 0.19, -0.37), 0.014, hub, 8, 'link')   # 变距拉杆
    return 0.0


def plow():
    paint = mat('paint', (122, 128, 104), 0.25, 0.5)   # 橄榄绿漆
    steel = mat('steel', (178, 180, 182), 0.85, 0.28)
    # 两块犁板（左右各一，中间断开）：前倾的弯板（几条窄板拼出弧面）+ 下沿一排犁齿 + 外侧滑橇；后面一根横梁连起来
    for side in (-1, 1):
        yc = side * 0.48
        R, n = 0.42, 12   # 弯板：一段圆弧（半径 R，从竖直往后仰到 75°），n 条窄板拼成
        for k in range(n):
            t0 = math.radians(75 * k / n)
            t1 = math.radians(75 * (k + 1) / n)
            tm = (t0 + t1) / 2
            x = 0.12 - R * (1 - math.cos(tm))
            z = -0.25 + R * math.sin(tm)
            box((x, yc, z), (0.03, 0.62, R * (t1 - t0) * 1.15), paint, 'mold', rot=[('Y', -math.degrees(tm))])
        for j in range(5):   # 犁齿
            y = yc + (j - 2) * 0.13
            box((0.22, y, -0.36), (0.32, 0.05, 0.05), steel, 'tine', rot=[('Y', 32)])
        box((0.05, yc + side * 0.34, -0.3), (0.5, 0.04, 0.12), paint, 'skid')
    box((-0.12, 0.0, 0.18), (0.12, 1.55, 0.12), paint, 'beam')
    for y in (-0.3, 0.3):
        box((-0.36, y, 0.24), (0.5, 0.08, 0.08), paint, 'arm', rot=[('Y', -10)])
    return 0.0


# ---------------------------------------------------------------- 改装树的图标（12-04 用户「每一个坦克的改造都开一个科技树」：ModTree.lua 的卡片）
#   通用改装一项一个：履带、轮胎、悬挂、制动、滤清器、传动、发动机、乘员、水平驱动、高低机、火炮校正、发动机烟幕、夜视 / 热像、
#   激光测距、光学测距仪、激光告警、推土铲、空袭、侦察无人机、伪装网、防护套件（零备件 / 灭火 / 炮火支援 / 烟幕弹 / 光学设备用弹药栏工具格那几张）。
#   画的都是那样东西本身（程序化建模，不照任何游戏的图标）：钢、橡胶、漆、玻璃；摆法每个自己定（ROT）
STEEL = (150, 154, 158)
IRON = (74, 77, 81)
RUBBER = (26, 26, 28)
OLIVE = (112, 120, 92)


def along(o, axis, loc=(0.0, 0.0, 0.0)):
    """lathe / cyl 出来的东西轴在 X：转到 Y / Z 再挪到 loc"""
    if axis == 'Z':
        o.rotation_euler = (0, math.radians(-90), 0)
    elif axis == 'Y':
        o.rotation_euler = (0, 0, math.radians(90))
    o.location = loc
    return o


def torus(c, R, r, m, axis='X', seg=48, sub=12, name='T', a0=0.0, a1=360.0):
    """圆环（a0～a1 度的一段）：环面绕 axis"""
    bm = bmesh.new()
    full = abs(a1 - a0) >= 359.9
    cnt = seg if full else seg + 1
    rings = []
    for i in range(cnt):
        a = math.radians(a0 + (a1 - a0) * i / seg)
        ring = []
        for j in range(sub):
            b = 2 * math.pi * j / sub
            rr = R + r * math.cos(b)
            ring.append(bm.verts.new((r * math.sin(b), rr * math.cos(a), rr * math.sin(a))))
        rings.append(ring)
    for i in range(len(rings) - (0 if full else 1)):
        r0, r1 = rings[i], rings[(i + 1) % len(rings)]
        for j in range(sub):
            k = (j + 1) % sub
            bm.faces.new((r0[j], r0[k], r1[k], r1[j]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    if axis == 'Y':
        bmesh.ops.rotate(bm, verts=bm.verts, cent=(0, 0, 0), matrix=Matrix.Rotation(math.radians(90), 3, 'Z'))
    elif axis == 'Z':
        bmesh.ops.rotate(bm, verts=bm.verts, cent=(0, 0, 0), matrix=Matrix.Rotation(math.radians(-90), 3, 'Y'))
    bmesh.ops.translate(bm, vec=Vector(c), verts=bm.verts)
    return obj_from_bm(bm, name, m)


def gear(c, R, t, n, m, axis='Y', th=None, hole=0.0, name='G', phase=0.0):
    """直齿轮：轮盘（半径 R、厚 t）+ n 个齿；axis 是轴的方向"""
    th = th or (2 * math.pi * R / n * 0.5)
    h = th * 1.1
    prof = [(-t / 2, hole), (-t / 2, R), (t / 2, R), (t / 2, hole)]
    o = lathe(prof, m, 64, name)
    along(o, axis, c)
    for k in range(n):
        a = phase + 360.0 * k / n
        ar = math.radians(a)
        if axis == 'Y':     # 齿在 XZ 平面里绕一圈
            box((c[0] + (R + h / 2) * math.cos(ar), c[1], c[2] + (R + h / 2) * math.sin(ar)), (h * 1.15, t, th), m, 'tooth', rot=[('Y', -a)])
        elif axis == 'X':
            box((c[0], c[1] + (R + h / 2) * math.cos(ar), c[2] + (R + h / 2) * math.sin(ar)), (t, h * 1.15, th), m, 'tooth', rot=[('X', a)])
        else:
            box((c[0] + (R + h / 2) * math.cos(ar), c[1] + (R + h / 2) * math.sin(ar), c[2]), (h * 1.15, th, t), m, 'tooth', rot=[('Z', a)])
    return o


def sphere(c, r, m, name='S', seg=32):
    o = lathe([(-r * math.cos(u * math.pi), r * math.sin(u * math.pi)) for u in [i / 16 for i in range(17)]], m, seg, name)
    o.location = c
    return o


def m_tracks():
    # 一段履带：五块履带板顺着一段弧排开——钢板体、两块橡胶垫、中间的诱导齿、两头的销耳
    steel = mat('trk', IRON, 0.8, 0.42)
    pad = mat('pad', RUBBER, 0.0, 0.85)
    pin = mat('pin', STEEL, 0.9, 0.3)
    R = 1.5
    for k in range(5):
        a = math.radians(-34 + 17 * k)
        ca, sa = math.cos(a), math.sin(a)
        x, z = R * sa, R * ca - R

        def at(dx, dz):
            return (x + dx * ca + dz * sa, z - dx * sa + dz * ca)
        deg = math.degrees(a)
        box((x, 0.0, z), (0.4, 1.24, 0.08), steel, 'shoe', rot=[('Y', deg)])
        for y in (-0.33, 0.33):
            px, pz = at(0.0, 0.065)
            box((px, y, pz), (0.3, 0.44, 0.06), pad, 'pad', rot=[('Y', deg)])
        hx, hz = at(0.0, -0.12)
        box((hx, 0.0, hz), (0.16, 0.1, 0.2), steel, 'horn', rot=[('Y', deg)])
        for dx in (-0.21, 0.21):
            ex, ez = at(dx, 0.0)
            rod((ex, -0.64, ez), (ex, 0.64, ez), 0.045, pin, 12, 'pin')
    return 0.0


def m_tires():
    # 一只越野轮：粗花纹轮胎 + 钢轮辋 + 一圈螺母
    tire = mat('tire', RUBBER, 0.0, 0.8)
    rim = mat('rim', OLIVE, 0.3, 0.45)
    nut = mat('nut', STEEL, 0.9, 0.3)
    prof = [(-0.2, 0.46), (-0.26, 0.6), (-0.24, 0.78), (-0.12, 0.86), (0.12, 0.86), (0.24, 0.78), (0.26, 0.6), (0.2, 0.46)]
    along(lathe(prof, tire, 72, 'tire'), 'Y')
    for k in range(20):
        a = 18 * k
        ar = math.radians(a)
        for y, sk in ((-0.11, 14), (0.11, -14)):
            box((0.88 * math.cos(ar), y, 0.88 * math.sin(ar)), (0.07, 0.2, 0.13), tire, 'lug', rot=[('X', sk), ('Y', -a)])
    along(lathe([(-0.16, 0.0), (-0.16, 0.2), (-0.1, 0.42), (-0.2, 0.47), (0.2, 0.47), (0.1, 0.42), (0.14, 0.2), (0.14, 0.0)], rim, 64, 'rim'), 'Y')
    for k in range(8):
        ar = math.radians(45 * k)
        rod((0.26 * math.cos(ar), -0.2, 0.26 * math.sin(ar)), (0.26 * math.cos(ar), -0.14, 0.26 * math.sin(ar)), 0.035, nut, 6, 'nut')
    rod((0.0, -0.24, 0.0), (0.0, -0.14, 0.0), 0.1, nut, 24, 'hub')
    return 0.0


def m_susp():
    # 减震器外面套螺旋弹簧，两头吊耳
    body = mat('shock', (60, 62, 66), 0.6, 0.35)
    shaft = mat('shaft', (200, 202, 204), 1.0, 0.12)
    spring = mat('spring', (176, 60, 40), 0.3, 0.4)
    eye = mat('eye', STEEL, 0.85, 0.3)
    cyl(-0.15, 0.55, 0.2, body, 40, 'tube')
    cyl(0.55, 1.2, 0.09, shaft, 24, 'rod')
    cyl(-0.3, -0.22, 0.34, eye, 40, 'seat0')
    cyl(1.12, 1.2, 0.34, eye, 40, 'seat1')
    turns, n = 6, 20
    pts = []
    for i in range(turns * n + 1):
        u = i / (turns * n)
        ang = 2 * math.pi * turns * u
        pts.append((-0.22 + 1.34 * u, 0.29 * math.cos(ang), 0.29 * math.sin(ang)))
    for i in range(len(pts) - 1):
        rod(pts[i], pts[i + 1], 0.045, spring, 8, 'coil')
    for x in (-0.48, 1.38):
        torus((x, 0.0, 0.0), 0.13, 0.06, eye, 'Y', 32, 10, 'ring')
    cyl(-0.4, -0.3, 0.08, eye, 16, 'neck0')
    cyl(1.2, 1.3, 0.08, eye, 16, 'neck1')
    return 0.9


def m_brake():
    # 制动盘 + 卡钳
    disc = mat('disc', (168, 170, 172), 0.95, 0.22)
    hat = mat('hat', IRON, 0.7, 0.4)
    cal = mat('cal', (170, 40, 30), 0.2, 0.38)
    bolt = mat('bolt', STEEL, 0.9, 0.3)
    along(lathe([(-0.035, 0.34), (-0.035, 0.9), (0.035, 0.9), (0.035, 0.34)], disc, 80, 'disc'), 'Y')
    along(lathe([(-0.12, 0.0), (-0.12, 0.3), (-0.035, 0.36), (0.035, 0.36), (0.035, 0.0)], hat, 64, 'hat'), 'Y')
    for k in range(5):
        ar = math.radians(72 * k + 18)
        rod((0.2 * math.cos(ar), -0.16, 0.2 * math.sin(ar)), (0.2 * math.cos(ar), -0.11, 0.2 * math.sin(ar)), 0.035, bolt, 6, 'lug')
    for k in range(18):   # 通风槽
        a = 20 * k
        ar = math.radians(a)
        box((0.64 * math.cos(ar), -0.037, 0.64 * math.sin(ar)), (0.34, 0.012, 0.035), hat, 'slot', rot=[('Y', -a - 22)])
    # 卡钳：跨在盘的右上方
    for k in range(7):
        a = 20 + 8 * k
        ar = math.radians(a)
        box((0.86 * math.cos(ar), 0.0, 0.86 * math.sin(ar)), (0.3, 0.3, 0.16), cal, 'cal', rot=[('Y', -a)])
    for a in (28, 60):
        ar = math.radians(a)
        rod((0.84 * math.cos(ar), -0.2, 0.84 * math.sin(ar)), (0.84 * math.cos(ar), -0.15, 0.84 * math.sin(ar)), 0.05, bolt, 12, 'pist')
    return 0.0


def m_filter():
    # 空气滤清器滤芯：一圈折纸 + 上下端盖 + 中间的网筒
    paper = mat('paper', (214, 196, 150), 0.0, 0.7)
    cap = mat('cap', (176, 96, 36), 0.25, 0.45)
    mesh = mat('mesh', STEEL, 0.85, 0.35)
    for k in range(36):
        a = 10 * k
        ar = math.radians(a)
        for sk in (-18, 18):
            box((0.0, 0.5 * math.cos(ar), 0.5 * math.sin(ar)), (1.5, 0.2, 0.03), paper, 'pleat', rot=[('X', sk), ('X', a)])
    cyl(-0.88, -0.75, 0.66, cap, 64, 'cap0')
    cyl(0.75, 0.88, 0.66, cap, 64, 'cap1')
    lathe([(0.88, 0.0), (0.88, 0.3), (0.98, 0.3), (0.98, 0.22), (0.9, 0.22), (0.9, 0.0)], mesh, 48, 'neck')
    cyl(-0.75, 0.75, 0.36, mesh, 32, 'core')
    return 0.0


def m_trans():
    # 一大一小两只啮合的齿轮 + 各自的轴
    g1 = mat('g1', (176, 178, 180), 0.95, 0.25)
    g2 = mat('g2', (120, 124, 128), 0.9, 0.3)
    sh = mat('sh', IRON, 0.8, 0.35)
    gear((-0.32, 0.0, -0.1), 0.62, 0.22, 20, g1, 'Y', hole=0.0, name='big')
    gear((0.62, 0.0, 0.34), 0.34, 0.26, 11, g2, 'Y', name='small', phase=16.0)
    rod((-0.32, -0.5, -0.1), (-0.32, 0.5, -0.1), 0.12, sh, 24, 'shaft1')
    rod((0.62, -0.42, 0.34), (0.62, 0.6, 0.34), 0.09, sh, 24, 'shaft2')
    along(lathe([(-0.16, 0.0), (-0.16, 0.26), (-0.11, 0.3), (-0.11, 0.0)], sh, 40, 'boss'), 'Y', (-0.32, 0.0, -0.1))
    for k in range(6):   # 大齿轮辐板上的减重孔（画成深色圆片）
        ar = math.radians(60 * k)
        rod((-0.32 + 0.4 * math.cos(ar), -0.115, -0.1 + 0.4 * math.sin(ar)), (-0.32 + 0.4 * math.cos(ar), -0.105, -0.1 + 0.4 * math.sin(ar)), 0.09, sh, 20, 'hole')
    return 0.0


def m_engine():
    # V 型发动机：曲轴箱、左右两排气缸（各六个缸盖）、进气歧管、排气管、前头的飞轮
    block = mat('block', (92, 96, 100), 0.7, 0.4)
    head = mat('head', (150, 154, 158), 0.85, 0.3)
    pipe = mat('pipe', (140, 96, 62), 0.8, 0.4)
    blk = mat('blk', IRON, 0.6, 0.45)
    box((0.0, 0.0, -0.28), (1.9, 0.56, 0.5), block, 'case')
    for side in (-1, 1):
        tilt = -side * 32
        tr = math.radians(-tilt)
        cy, cz = side * 0.34, 0.14
        box((0.0, cy, cz), (1.8, 0.4, 0.5), block, 'bank', rot=[('X', tilt)])
        box((0.0, cy + side * 0.2 * 0.6, cz + 0.26), (1.84, 0.36, 0.1), head, 'cover', rot=[('X', tilt)])
        for k in range(6):
            x = -0.75 + 0.3 * k
            rod((x, cy + side * 0.3, cz + 0.02), (x, cy + side * 0.62, cz - 0.18), 0.05, pipe, 10, 'exh')
        rod((-0.8, side * 0.64, -0.06), (0.92, side * 0.64, -0.06), 0.07, pipe, 14, 'coll')
    for k in range(6):
        x = -0.75 + 0.3 * k
        rod((x, -0.16, 0.3), (x, 0.16, 0.3), 0.045, head, 10, 'runner')
    rod((-0.84, 0.0, 0.34), (0.84, 0.0, 0.34), 0.09, head, 16, 'plenum')
    along(lathe([(-0.06, 0.0), (-0.06, 0.46), (0.06, 0.46), (0.06, 0.0)], blk, 64, 'fly'), 'X', (1.02, 0.0, -0.2))
    gear((1.02, 0.0, -0.2), 0.46, 0.08, 40, blk, 'X', name='ring')
    rod((-1.1, 0.0, -0.3), (-0.95, 0.0, -0.3), 0.12, head, 20, 'pulley')
    return 0.0


def m_crew():
    # 坦克帽：软帽壳 + 顶上三道缓冲垫 + 两边的耳机罩 + 下颏带
    shell = mat('shell', (58, 60, 54), 0.0, 0.85)
    padm = mat('padm', (38, 40, 36), 0.0, 0.9)
    cup = mat('cup', (28, 28, 30), 0.2, 0.6)
    R = 0.72
    o = lathe([(R * math.cos(u * math.pi / 2), R * math.sin(u * math.pi / 2)) for u in [i / 14 for i in range(15)]] + [(-0.08, R), (-0.08, 0.0)], shell, 64, 'dome')
    along(o, 'Z')
    for y in (-0.3, 0.0, 0.3):   # 前后走向的三道垫
        rr = math.sqrt(max(R * R - y * y, 0.01))
        torus((0.0, y, 0.0), rr + 0.02, 0.085, padm, 'Y', 40, 10, 'rib', 6.0, 174.0)
    torus((0.0, 0.0, 0.02), R + 0.02, 0.07, padm, 'Z', 56, 10, 'band')
    for side in (-1, 1):
        rod((0.02, side * 0.66, -0.2), (0.02, side * 0.8, -0.2), 0.26, cup, 32, 'cup')
        box((0.02, side * 0.68, -0.02), (0.36, 0.06, 0.5), shell, 'flap')
    torus((0.05, 0.0, -0.26), 0.7, 0.03, padm, 'X', 40, 8, 'chin', 200.0, 340.0)
    return 0.0


def m_hdrive():
    # 炮塔座圈：一圈内齿圈 + 方向机的小齿轮 + 电机
    ringm = mat('ringm', (150, 154, 158), 0.9, 0.3)
    mot = mat('mot', (64, 80, 60), 0.3, 0.45)
    pin = mat('pinm', (196, 170, 96), 0.9, 0.3)
    along(lathe([(-0.09, 0.86), (-0.09, 1.02), (0.09, 1.02), (0.09, 0.86), (-0.09, 0.86)], ringm, 96, 'ring', cap=False), 'Z')
    for k in range(60):
        a = 6 * k
        ar = math.radians(a)
        box((0.82 * math.cos(ar), 0.82 * math.sin(ar), 0.0), (0.1, 0.045, 0.18), ringm, 'tooth', rot=[('Z', a)])
    for k in range(12):
        ar = math.radians(30 * k)
        rod((0.94 * math.cos(ar), 0.94 * math.sin(ar), 0.09), (0.94 * math.cos(ar), 0.94 * math.sin(ar), 0.13), 0.035, pin, 6, 'bolt')
    gear((0.56, -0.34, 0.0), 0.16, 0.2, 9, pin, 'Z', name='pinion')
    rod((0.56, -0.34, 0.1), (0.56, -0.34, 0.7), 0.2, mot, 32, 'motor')
    rod((0.56, -0.34, 0.7), (0.56, -0.34, 0.8), 0.14, mot, 24, 'cap')
    box((0.56, -0.34, 0.2), (0.5, 0.5, 0.06), mot, 'flange')
    return 0.0


def m_vdrive():
    # 高低机：一段齿弧 + 小齿轮 + 手轮
    arc = mat('arc', (150, 154, 158), 0.9, 0.3)
    pin = mat('pinv', (196, 170, 96), 0.9, 0.3)
    wheel = mat('wheel', IRON, 0.6, 0.4)
    R = 1.1
    for k in range(16):   # 齿弧（−10°～80°）的弧板
        a = -10 + 6 * k
        ar = math.radians(a)
        box((R * math.cos(ar) - 0.5, 0.0, R * math.sin(ar) - 0.5), (0.2, 0.12, R * math.radians(6) * 1.1), arc, 'seg', rot=[('Y', -a)])
        box(((R + 0.14) * math.cos(ar) - 0.5, 0.0, (R + 0.14) * math.sin(ar) - 0.5), (0.11, 0.12, 0.055), arc, 'tooth', rot=[('Y', -a)])
    for a in (-10, 80):   # 两根辐条到圆心
        ar = math.radians(a)
        rod((-0.5, 0.0, -0.5), (R * math.cos(ar) - 0.5, 0.0, R * math.sin(ar) - 0.5), 0.05, arc, 12, 'spoke')
    rod((-0.5, -0.12, -0.5), (-0.5, 0.12, -0.5), 0.12, arc, 24, 'hub')
    ar = math.radians(35)
    px, pz = (R + 0.34) * math.cos(ar) - 0.5, (R + 0.34) * math.sin(ar) - 0.5
    gear((px, 0.0, pz), 0.13, 0.16, 8, pin, 'Y', name='pinion', phase=12.0)
    rod((px, -0.5, pz), (px, 0.1, pz), 0.045, wheel, 12, 'axle')
    torus((px, -0.5, pz), 0.26, 0.035, wheel, 'Y', 40, 8, 'hand')
    for k in range(3):
        br = math.radians(120 * k + 20)
        rod((px, -0.5, pz), (px + 0.26 * math.cos(br), -0.5, pz + 0.26 * math.sin(br)), 0.022, wheel, 8, 'sp')
    return 0.0


def m_adj():
    # 火炮校正：一截炮管（抽烟装置、炮口的基准镜）+ 炮口前面的校靶十字
    barrel = mat('barrel', (96, 104, 86), 0.35, 0.45)
    steel = mat('adjs', STEEL, 0.9, 0.3)
    red = emit('aim', (1.0, 0.1, 0.05), 3.0)
    lathe([(0.0, 0.0), (0.0, 0.2), (0.6, 0.19), (0.66, 0.27), (1.1, 0.27), (1.16, 0.18), (2.0, 0.16), (2.0, 0.19), (2.12, 0.19), (2.12, 0.11), (2.0, 0.11), (2.0, 0.0)], barrel, 64, 'tube')
    box((2.02, 0.0, 0.25), (0.14, 0.12, 0.1), steel, 'mrs')
    torus((2.62, 0.0, 0.0), 0.46, 0.035, steel, 'X', 56, 10, 'ring')
    torus((2.62, 0.0, 0.0), 0.2, 0.022, steel, 'X', 40, 8, 'ring2')
    rod((2.62, -0.6, 0.0), (2.62, 0.6, 0.0), 0.024, steel, 8, 'h')
    rod((2.62, 0.0, -0.6), (2.62, 0.0, 0.6), 0.024, steel, 8, 'v')
    sphere((2.62, 0.0, 0.0), 0.07, red, 'dot', 16)
    return 2.7


def m_ess():
    # 发动机烟幕：排气管的一段弯头 + 斜着插进去的喷油嘴和油管
    pipe = mat('epipe', (104, 98, 94), 0.85, 0.4)
    puff = mat('epuff', (214, 216, 218), 0.0, 1.0)
    fl = mat('efl', IRON, 0.7, 0.4)
    inj = mat('einj', (196, 170, 96), 0.9, 0.28)
    cyl(-0.9, 0.3, 0.3, pipe, 48, 'run')
    torus((0.3, 0.0, 0.5), 0.5, 0.3, pipe, 'Y', 24, 24, 'bend', -90.0, 0.0)
    rod((0.8, 0.0, 0.5), (0.8, 0.0, 0.95), 0.3, pipe, 48, 'up')
    torus((0.8, 0.0, 0.95), 0.3, 0.05, fl, 'Z', 48, 10, 'lip')
    cyl(-0.98, -0.9, 0.4, fl, 48, 'flange')
    for k in range(6):
        ar = math.radians(60 * k)
        rod((-1.0, 0.35 * math.cos(ar), 0.35 * math.sin(ar)), (-0.88, 0.35 * math.cos(ar), 0.35 * math.sin(ar)), 0.035, inj, 6, 'bolt')
    rod((-0.35, -0.2, 0.2), (-0.62, -0.62, 0.62), 0.07, inj, 16, 'nozzle')
    rod((-0.62, -0.62, 0.62), (-0.7, -0.74, 0.74), 0.1, inj, 6, 'nut')
    pts = [(-0.7, -0.74, 0.74), (-0.95, -0.95, 0.9), (-1.25, -0.9, 0.7), (-1.4, -0.7, 0.3)]
    for i in range(len(pts) - 1):
        rod(pts[i], pts[i + 1], 0.035, fl, 10, 'line')
    for (x, y, z, r) in ((0.86, 0.0, 1.28, 0.3), (1.12, 0.06, 1.6, 0.36), (0.72, -0.04, 1.72, 0.3), (1.02, 0.0, 2.02, 0.4), (1.44, 0.02, 1.9, 0.3)):   # 管口冒出来的几团烟
        sphere((x, y, z), r, puff, 'puff', 24)
    return 0.0


def m_nvd():
    # 夜视仪：双目的微光镜（两只镜筒、绿膜物镜、后面的眼罩、中间的桥）
    body = mat('nvb', (52, 56, 50), 0.2, 0.55)
    ringm = mat('nvr', IRON, 0.6, 0.4)
    lens = emit('nvl', (0.08, 0.85, 0.3), 1.6)
    cup = mat('nvc', RUBBER, 0.0, 0.85)
    for y in (-0.3, 0.3):
        o = lathe([(-0.5, 0.0), (-0.5, 0.2), (0.15, 0.2), (0.22, 0.26), (0.6, 0.26), (0.6, 0.0)], body, 48, 'tube')
        o.location = (0.0, y, 0.0)
        cyl(0.585, 0.62, 0.225, lens, 40, 'lens').location = (0.0, y, 0.0)
        lathe([(0.56, 0.24), (0.56, 0.28), (0.66, 0.28), (0.66, 0.24), (0.56, 0.24)], ringm, 48, 'hood', cap=False).location = (0.0, y, 0.0)   # 遮光罩：空心的环
        lathe([(-0.72, 0.16), (-0.72, 0.24), (-0.5, 0.2), (-0.5, 0.14)], cup, 40, 'cup').location = (0.0, y, 0.0)
    box((-0.1, 0.0, 0.06), (0.5, 0.36, 0.2), body, 'bridge')
    rod((-0.1, 0.0, 0.16), (-0.1, 0.0, 0.3), 0.08, ringm, 20, 'knob')
    return 0.0


def m_nvd2():
    # 热像仪：方壳、前面一块深色的锗窗（泛琥珀色）、后面的制冷机筒
    body = mat('thb', (96, 104, 86), 0.3, 0.5)
    win = mat('thw', (120, 60, 20), 0.6, 0.06, True)
    ringm = mat('thr', IRON, 0.6, 0.4)
    cool = mat('thc', STEEL, 0.9, 0.3)
    box((0.0, 0.0, 0.0), (1.1, 0.8, 0.7), body, 'house')
    box((0.56, 0.0, 0.02), (0.04, 0.6, 0.5), ringm, 'bezel')
    box((0.585, 0.0, 0.02), (0.02, 0.5, 0.4), win, 'win')
    box((0.62, 0.0, 0.4), (0.3, 0.86, 0.05), body, 'hood')
    cyl(-0.95, -0.55, 0.22, cool, 40, 'cooler')
    for k in range(5):
        cyl(-0.9 + 0.08 * k, -0.87 + 0.08 * k, 0.26, cool, 40, 'fin')
    box((0.0, 0.0, -0.42), (0.6, 0.5, 0.14), ringm, 'mount')
    return 0.0


def m_lrf():
    # 激光测距仪：扁方壳，前面一大一小两个窗（发射、接收），接收窗泛红
    body = mat('lrb', (96, 104, 86), 0.3, 0.5)
    ringm = mat('lrr', IRON, 0.6, 0.4)
    lens = emit('lrl', (0.9, 0.05, 0.03), 0.9)
    lens2 = mat('lrl2', (20, 30, 40), 0.0, 0.05, True)
    beam = emit('lrbeam', (1.0, 0.03, 0.02), 2.4)
    box((0.0, 0.0, 0.0), (1.0, 1.0, 0.56), body, 'house')
    for y, r, lm in ((-0.22, 0.2, lens), (0.26, 0.13, lens2)):
        lathe([(0.5, r), (0.5, r + 0.05), (0.6, r + 0.05), (0.6, r), (0.5, r)], ringm, 40, 'ring', cap=False).location = (0.0, y, 0.0)   # 窗框：空心的环
        cyl(0.5, 0.54, r, lm, 40, 'lens').location = (0.0, y, 0.0)
    box((-0.2, 0.0, 0.32), (0.4, 0.5, 0.08), ringm, 'top')
    box((0.0, 0.0, -0.34), (0.5, 0.6, 0.12), ringm, 'mount')
    rod((0.6, -0.22, 0.0), (1.9, -0.22, 0.0), 0.03, beam, 12, 'beam')
    return 0.7


def m_rf():
    # 光学测距仪：一根横着的长筒，两头是带窗的棱镜盒，中间朝后一个目镜
    body = mat('rfb', (96, 104, 86), 0.3, 0.5)
    ringm = mat('rfr', IRON, 0.6, 0.4)
    lens = mat('rfl', (30, 44, 60), 0.0, 0.05, True)
    rod((0.0, -1.1, 0.0), (0.0, 1.1, 0.0), 0.16, body, 40, 'tube')
    for side in (-1, 1):
        box((0.02, side * 1.18, 0.0), (0.42, 0.3, 0.4), body, 'head')
        rod((0.22, side * 1.18, 0.0), (0.27, side * 1.18, 0.0), 0.13, lens, 32, 'win')
        torus((0.25, side * 1.18, 0.0), 0.15, 0.03, ringm, 'X', 32, 8, 'rim')
    rod((-0.14, 0.0, 0.0), (-0.5, 0.0, 0.0), 0.1, ringm, 24, 'eye')
    rod((-0.5, 0.0, 0.0), (-0.6, 0.0, 0.0), 0.14, mat('rfc', RUBBER, 0.0, 0.85), 24, 'cup')
    for y in (-0.5, 0.5):
        torus((0.0, y, 0.0), 0.18, 0.035, ringm, 'Y', 32, 8, 'clamp')
        box((0.0, y, -0.3), (0.2, 0.1, 0.3), ringm, 'leg')
    return 0.0


def m_lws():
    # 激光告警器：短杆顶上一个六棱的探头，四周各一块深色窗，顶上一个小圆罩
    body = mat('lwb', (96, 104, 86), 0.3, 0.5)
    win = mat('lww', (50, 10, 10), 0.0, 0.05, True)
    ringm = mat('lwr', IRON, 0.6, 0.4)
    rod((0.0, 0.0, -0.9), (0.0, 0.0, -0.2), 0.1, ringm, 24, 'mast')
    along(lathe([(-0.22, 0.0), (-0.22, 0.5), (0.3, 0.5), (0.36, 0.42), (0.36, 0.0)], body, 6, 'head'), 'Z')
    for k in range(6):
        a = 60 * k + 30
        ar = math.radians(a)
        box((0.44 * math.cos(ar), 0.44 * math.sin(ar), 0.04), (0.03, 0.3, 0.3), win, 'win', rot=[('Z', a)])
    along(lathe([(0.36, 0.0), (0.36, 0.24)] + [(0.36 + 0.2 * math.sin(u * math.pi / 2), 0.24 * math.cos(u * math.pi / 2)) for u in [i / 8 for i in range(1, 9)]], win, 32, 'dome'), 'Z')
    along(lathe([(-0.28, 0.0), (-0.28, 0.3), (-0.22, 0.3), (-0.22, 0.0)], ringm, 32, 'collar'), 'Z')
    along(lathe([(-1.0, 0.0), (-1.0, 0.34), (-0.9, 0.3), (-0.9, 0.0)], ringm, 32, 'base'), 'Z')
    return 0.0


def m_dozer():
    # 推土铲：一整块前倾的弯板 + 下沿的刃口 + 两根推臂 + 两个液压缸
    paint = mat('dzp', (112, 120, 92), 0.25, 0.5)
    steel = mat('dzs', (178, 180, 182), 0.9, 0.25)
    R, n = 0.6, 12
    for k in range(n):
        t0 = math.radians(80 * k / n)
        t1 = math.radians(80 * (k + 1) / n)
        tm = (t0 + t1) / 2
        x = 0.2 - R * (1 - math.cos(tm))
        z = -0.35 + R * math.sin(tm)
        box((x, 0.0, z), (0.04, 2.0, R * (t1 - t0) * 1.15), paint, 'mold', rot=[('Y', -math.degrees(tm))])
    box((0.26, 0.0, -0.42), (0.2, 2.02, 0.05), steel, 'edge', rot=[('Y', 24)])
    box((-0.32, 0.0, 0.26), (0.16, 2.02, 0.05), paint, 'lip', rot=[('Y', -70)])
    for y in (-1.02, 1.02):
        box((0.02, y, -0.08), (0.5, 0.04, 0.62), paint, 'cheek')
    for y in (-0.5, 0.0, 0.5):
        rod((0.3, y, -0.36), (0.3, y, -0.33), 0.04, steel, 8, 'bolt')
    for y in (-0.6, 0.6):
        box((-0.55, y, -0.2), (0.9, 0.1, 0.1), paint, 'arm', rot=[('Y', -6)])
        rod((-0.25, y, 0.1), (-0.8, y, 0.3), 0.06, paint, 16, 'cyl')
        rod((-0.02, y, 0.0), (-0.3, y, 0.12), 0.035, steel, 12, 'ram')
    return 0.0


def m_air():
    # 空袭：一架后掠翼的攻击机（机身、机翼、平尾、垂尾、座舱盖），机翼下两枚炸弹
    skin = mat('ask', (150, 156, 160), 0.5, 0.35)
    glass = mat('agl', (20, 28, 40), 0.0, 0.05, True)
    dark = mat('adk', IRON, 0.5, 0.4)
    bombm = mat('abm', (86, 92, 70), 0.2, 0.5)
    lathe([(0.0, 0.0), (0.05, 0.08), (0.3, 0.15), (1.5, 0.16), (1.9, 0.13)] + ogive(1.9, 2.5, 0.13), skin, 48, 'fus')
    cyl(-0.06, 0.02, 0.1, dark, 32, 'nozzle')
    for side in (-1, 1):
        fin([(0.95, 0.12), (1.45, 0.12), (0.75, 1.15), (0.5, 1.15)], 0.04, skin, 90 * side)      # 机翼（在水平面里）
        fin([(0.05, 0.1), (0.4, 0.1), (0.12, 0.5), (-0.05, 0.5)], 0.03, skin, 90 * side)         # 平尾
        o = lathe([(0.0, 0.0), (0.05, 0.05), (0.4, 0.05)] + ogive(0.4, 0.55, 0.05), bombm, 20, 'bomb')
        o.location = (0.75, side * 0.6, -0.12)
    fin([(0.05, 0.12), (0.5, 0.12), (0.15, 0.62), (-0.02, 0.62)], 0.03, skin, 0)                 # 垂尾
    o = lathe([(1.55, 0.0)] + [(1.55 + 0.4 * u, 0.1 * math.sin(u * math.pi)) for u in [i / 10 for i in range(1, 10)]] + [(1.95, 0.0)], glass, 24, 'canopy')
    o.location = (0.0, 0.0, 0.1)
    return 1.25


def m_uav():
    # 侦察无人机：四旋翼（机身、四根臂、四只桨、肚子下面的相机球、起落架）
    body = mat('ub', (60, 64, 68), 0.3, 0.45)
    arm = mat('ua', IRON, 0.5, 0.4)
    prop = mat('up', (190, 194, 198), 0.2, 0.3)
    glass = mat('ug', (20, 28, 40), 0.0, 0.05, True)
    box((0.0, 0.0, 0.0), (0.6, 0.4, 0.2), body, 'hull')
    box((0.1, 0.0, 0.12), (0.3, 0.26, 0.08), arm, 'gps')
    for sx, sy in ((1, 1), (1, -1), (-1, 1), (-1, -1)):
        ex, ey = sx * 0.72, sy * 0.72
        rod((sx * 0.2, sy * 0.14, 0.02), (ex, ey, 0.06), 0.04, arm, 12, 'arm')
        rod((ex, ey, 0.0), (ex, ey, 0.16), 0.08, body, 20, 'motor')
        for k in range(2):
            box((ex, ey, 0.18), (0.78, 0.07, 0.014), prop, 'blade', rot=[('X', 8), ('Z', 35 + 90 * k + (20 if sx * sy > 0 else -20))])
        rod((ex, ey, 0.16), (ex, ey, 0.21), 0.03, arm, 10, 'hub')
    sphere((0.2, 0.0, -0.17), 0.12, glass, 'cam', 24)
    rod((0.2, 0.0, -0.1), (0.2, 0.0, -0.04), 0.05, arm, 12, 'gimbal')
    for sy in (-1, 1):
        rod((-0.25, sy * 0.2, -0.1), (-0.25, sy * 0.3, -0.32), 0.02, arm, 8, 'leg')
        rod((0.28, sy * 0.2, -0.1), (0.28, sy * 0.3, -0.32), 0.02, arm, 8, 'leg')
        rod((-0.34, sy * 0.3, -0.32), (0.37, sy * 0.3, -0.32), 0.02, arm, 8, 'skid')
    return 0.0


def m_net():
    # 伪装网：卷成一卷、两道捆带扎着，一头松开搭下来一片，网上缀着布条
    net = mat('net', (98, 108, 72), 0.0, 0.9)
    net2 = mat('net2', (126, 116, 78), 0.0, 0.9)
    strap = mat('strap', (60, 52, 40), 0.0, 0.8)
    prof = [(-0.95, 0.0)] + [(-0.95 + 1.9 * i / 20, 0.36 + 0.03 * math.sin(i * 2.1) + 0.02 * math.cos(i * 5.3)) for i in range(21)] + [(0.95, 0.0)]
    lathe(prof, net, 28, 'roll')
    for x in (-0.5, 0.5):
        torus((x, 0.0, 0.0), 0.39, 0.035, strap, 'X', 32, 8, 'strap')
    import random
    rnd = random.Random(7)
    for i in range(70):   # 缀在网上的布条
        x = rnd.uniform(-0.9, 0.9)
        a = rnd.uniform(0, 360)
        ar = math.radians(a)
        box((x, 0.4 * math.cos(ar), 0.4 * math.sin(ar)), (rnd.uniform(0.12, 0.22), 0.07, 0.012), net2 if i % 3 else net, 'leaf',
            rot=[('Z', rnd.uniform(-40, 40)), ('X', a - 90)])
    for i in range(6):   # 松开搭下来的一片
        for j in range(5):
            if (i + j) % 2 == 0:
                box((0.5 + 0.1 * i, -0.36 - 0.02 * j, -0.3 - 0.13 * j), (0.11, 0.02, 0.12), net2 if (i * j) % 3 else net, 'flap', rot=[('X', -12 + 5 * j)])
    return 0.0


def m_kit():
    # 防护套件：一块斜放的底板上排着六块爆炸反应装甲盒（盒面上四颗螺栓）
    plate = mat('kp', (96, 104, 86), 0.3, 0.5)
    brick = mat('kb', (112, 120, 92), 0.25, 0.5)
    bolt = mat('kbo', STEEL, 0.9, 0.3)
    box((0.0, 0.0, -0.06), (1.9, 1.3, 0.08), plate, 'base')
    for i in range(3):
        for j in range(2):
            cx, cy = -0.6 + 0.6 * i, -0.3 + 0.6 * j
            box((cx, cy, 0.08), (0.52, 0.52, 0.2), brick, 'era')
            box((cx, cy, 0.19), (0.44, 0.44, 0.03), plate, 'lid')
            for dx in (-0.19, 0.19):
                for dy in (-0.19, 0.19):
                    rod((cx + dx, cy + dy, 0.2), (cx + dx, cy + dy, 0.235), 0.03, bolt, 6, 'bolt')
    return 0.0


ITEMS = {'wAam': aam, 'wAgm': agm, 'wRkt': rkt, 'wBomb': bomb, 'wFlare': flare, 'mg': gun,
         'fRadar': radar, 'fPod': pod, 'fDrop': droptank, 'fFollow': follow, 'fHover': hover, 'fPlow': plow, 'fLaser': laser,
         'mTracks': m_tracks, 'mTires': m_tires, 'mSusp': m_susp, 'mBrake': m_brake, 'mFilter': m_filter, 'mTrans': m_trans, 'mEngine': m_engine,
         'mCrew': m_crew, 'mHdrive': m_hdrive, 'mVdrive': m_vdrive, 'mAdj': m_adj, 'mEss': m_ess, 'mNvd': m_nvd, 'mNvd2': m_nvd2, 'mLrf': m_lrf,
         'mRf': m_rf, 'mLws': m_lws, 'mDozer': m_dozer, 'mAir': m_air, 'mUav': m_uav, 'mNet': m_net, 'mKit': m_kit}
# 火箭巢：筒口那一面朝镜头多转一些（看得见一圈发射管）；雷达：凹面朝右前上方；桨毂、扫雷犁：从斜上方看
ROT = {'wRkt': (18, -40, -48), 'fRadar': (0, -18, -58), 'fHover': (62, 0, 20), 'fPlow': (14, 0, -62), 'fFollow': (18, -35, -14), 'fPod': (18, -30, -24), 'fDrop': (18, -30, -20), 'fLaser': (16, -28, -22),
       'mTracks': (28, 0, -32), 'mTires': (10, 0, -32), 'mSusp': (16, -30, -18), 'mBrake': (10, 0, -30), 'mFilter': (20, -28, -24), 'mTrans': (12, 0, -30),
       'mEngine': (24, 0, -34), 'mCrew': (14, 0, -40), 'mHdrive': (56, 0, 24), 'mVdrive': (8, 0, -26), 'mAdj': (14, -24, -30), 'mEss': (10, 0, -24),
       'mNvd': (18, 0, -52), 'mNvd2': (16, 0, -40), 'mLrf': (16, 0, -44), 'mRf': (20, 0, 36), 'mLws': (14, 0, -24), 'mDozer': (24, 0, -34),
       'mAir': (50, -30, -24), 'mUav': (50, 0, -32), 'mNet': (20, -24, -22), 'mKit': (48, 0, -34)}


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
