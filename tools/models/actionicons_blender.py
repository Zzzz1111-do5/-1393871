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


ITEMS = {'wAam': aam, 'wAgm': agm, 'wRkt': rkt, 'wBomb': bomb, 'wFlare': flare, 'mg': gun,
         'fRadar': radar, 'fPod': pod, 'fDrop': droptank, 'fFollow': follow, 'fHover': hover, 'fPlow': plow, 'fLaser': laser}
# 火箭巢：筒口那一面朝镜头多转一些（看得见一圈发射管）；雷达：凹面朝右前上方；桨毂、扫雷犁：从斜上方看
ROT = {'wRkt': (18, -40, -48), 'fRadar': (0, -18, -58), 'fHover': (62, 0, 20), 'fPlow': (14, 0, -62), 'fFollow': (18, -35, -14), 'fPod': (18, -30, -24), 'fDrop': (18, -30, -20), 'fLaser': (16, -28, -22)}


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
