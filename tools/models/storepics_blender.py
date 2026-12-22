# 挂载表的写实挂弹图（用户 12-01：「主页飞机挂载ui复刻这个 导弹也要用这个角度 实拍图」——战雷挂载窗口每一格是一枚弹「正面迎着看」的圆形小图）：
#   Blender 无界面渲染（同 tools/models/ammopics_blender.py 的路子：按真弹的尺寸程序化建模，不用网上的模型）
#   /usr/local/bin/blender -b --factory-startup -P tools/models/storepics_blender.py -- <输出目录> [only=aim9l,mk82] [samples=48] [px=256] [threads=2]
#   每一枚按真实尺寸（毫米）建：回转体（弹体、雷达罩 / 导引头玻璃罩、弹头引信、色带）+ 弹翼 / 舵面（平板，X 形）+ 特殊件
#     （栅格尾翼、冲压进气道、联合直接攻击弹药的尾翼套件和边条、宝石路的导引头和大尾翼、火箭巢的发射管口、副油箱的尾翼……）；
#     涂装照实物照片：美军橄榄绿（炸弹）/ 浅灰（导弹）+ 黄带（战斗部）、褐带（发动机），俄式浅灰、中式白 / 浅灰、直升机反坦克弹橄榄绿。
#   摆法（同战雷的圆形小图）：弹头朝镜头、略偏一点——镜头在弹头前方，往右偏 YAW°、往上抬 ELEV°（默认 14° / 10°），透视（真机拍照的样子：
#     尾翼比弹头那一圈小一点），弹体往左上方退远；每一枚按自己的外形塞满一个圆（半径 0.44 帧宽，四周留边：界面上圆形底色衬在后面）。
#   光：大柔光箱左上主光、右前补光、后上方轮廓光（勾出尾翼的边）、下面一盏很弱的反光；环境是暗影棚 + 头顶一条大柔光条（弹体上一道长高光）；
#     AgX Base Contrast；48 采样 + OIDN 降噪 + 限亮点；透明背景。输出 <输出目录>/<名字>.png（px × px）+ meta.json
#   打包：python3 -I tools/models/storepics.py <输出目录>（缩到界面用的尺寸、裁成圆、调色板 + 透明串 → src/ReplicatedStorage/StorePics.lua，
#     图集 models/ui/storepics.glb）
#   尺寸依据：各弹的公开资料（弹长、弹径、翼展、尾翼展）；外形细节照实物照片；△ 是没找到准数、按同族推的
import bpy, bmesh, json, math, os, sys
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else []
pos = [a for a in argv if '=' not in a]
opt = dict(a.split('=', 1) for a in argv if '=' in a)
OUT = pos[0] if pos else '/tmp/storepics'
ONLY = set(opt['only'].split(',')) if opt.get('only') else None
SAMPLES = int(opt.get('samples', 48))
PX = int(opt.get('px', 256))
THREADS = int(opt.get('threads', 2))
YAW = math.radians(float(opt.get('yaw', 6)))
ELEV = math.radians(float(opt.get('elev', 5)))
FIN_T = float(opt.get('fint', 2.5))   # 弹翼加厚几倍（正面看翼面只剩一条线：图上要一两个像素才看得见）
FILL = float(opt.get('fill', 0.44))   # 外形塞进半径 FILL × 帧宽 的圆
MM = 0.001
os.makedirs(OUT, exist_ok=True)


def lin(c):
    out = []
    for v in c[:3]:
        v = v / 255.0
        out.append(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4)
    return (out[0], out[1], out[2], 1.0)


def desat(c, k=0.08):
    l = 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2]
    return tuple(v + (l - v) * k for v in c[:3])


################################################################ 场景
MATS = {}
CREATED = []


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    MATS.clear()
    CREATED.clear()
    s = bpy.context.scene
    s.render.engine = 'CYCLES'
    s.cycles.device = 'CPU'
    s.cycles.samples = SAMPLES
    s.cycles.use_adaptive_sampling = True
    s.cycles.adaptive_threshold = 0.02
    s.cycles.use_denoising = opt.get('denoise', '1') != '0'
    try:
        s.cycles.denoiser = 'OPENIMAGEDENOISE'
        s.cycles.denoising_input_passes = 'RGB_ALBEDO_NORMAL'
        s.cycles.denoising_prefilter = 'ACCURATE'
    except Exception:
        pass
    s.cycles.sample_clamp_direct = 12.0
    s.cycles.sample_clamp_indirect = 3.0
    s.cycles.max_bounces = 6
    s.cycles.glossy_bounces = 4
    s.cycles.blur_glossy = 1.0
    s.cycles.caustics_reflective = False
    s.cycles.caustics_refractive = False
    s.render.threads_mode = 'FIXED'
    s.render.threads = THREADS
    s.render.film_transparent = True
    s.render.image_settings.file_format = 'PNG'
    s.render.image_settings.color_mode = 'RGBA'
    s.render.image_settings.color_depth = '8'
    vt = [v.identifier for v in s.view_settings.bl_rna.properties['view_transform'].enum_items]
    s.view_settings.view_transform = 'AgX' if 'AgX' in vt else 'Filmic'
    try:
        s.view_settings.look = 'AgX - Base Contrast' if 'AgX' in vt else 'None'
    except Exception:
        pass
    s.view_settings.exposure = float(opt.get('ev', -0.1))
    # 环境：暗影棚——头顶一条大柔光条（Generated 坐标的 Z 往上为正：弹体上半截一道长高光）+ 很暗的底（上亮下暗）
    w = bpy.data.worlds.new('W')
    s.world = w
    w.use_nodes = True
    nt = w.node_tree
    bg = nt.nodes['Background']
    tc = nt.nodes.new('ShaderNodeTexCoord')
    sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    nt.links.new(tc.outputs['Generated'], sep.inputs[0])

    def node_math(op, a, b=None, clamp=False):
        n = nt.nodes.new('ShaderNodeMath')
        n.operation = op
        n.use_clamp = clamp
        for i, v in enumerate((a, b)):
            if v is None:
                continue
            if isinstance(v, (int, float)):
                n.inputs[i].default_value = v
            else:
                nt.links.new(v, n.inputs[i])
        return n.outputs[0]

    def above(comp, lo, soft):
        mr = nt.nodes.new('ShaderNodeMapRange')
        mr.interpolation_type = 'SMOOTHSTEP'
        mr.inputs['From Min'].default_value = lo
        mr.inputs['From Max'].default_value = lo + soft
        nt.links.new(comp, mr.inputs['Value'])
        return mr.outputs['Result']
    Z = sep.outputs['Z']
    strip = above(Z, 0.45, 0.3)                                                  # 头顶的柔光条
    amb = node_math('ADD', node_math('MULTIPLY', Z, 0.03), 0.035, clamp=True)   # 很暗的底，上亮一点
    lp = nt.nodes.new('ShaderNodeLightPath')
    gk = node_math('ADD', node_math('MULTIPLY', lp.outputs['Is Glossy Ray'], 0.85), 0.15)   # 柔光条主要给反光用
    v = node_math('ADD', node_math('MULTIPLY', node_math('MULTIPLY', strip, float(opt.get('strip', 1.4))), gk), amb)
    nt.links.new(v, bg.inputs['Color'])
    bg.inputs['Strength'].default_value = 1.0
    return s


def mat(name, col, metal=0.0, rough=0.5, coat=0.0, emit=None):
    key = (name, tuple(col), metal, rough, coat)
    if key in MATS:
        return MATS[key]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    p = m.node_tree.nodes['Principled BSDF']
    p.inputs['Base Color'].default_value = lin(col if metal >= 0.5 else desat(col))
    p.inputs['Metallic'].default_value = metal
    p.inputs['Roughness'].default_value = rough
    if coat > 0:
        try:
            p.inputs['Coat Weight'].default_value = coat
            p.inputs['Coat Roughness'].default_value = 0.08
        except Exception:
            pass
    MATS[key] = m
    return m


class M:
    """常用材质（颜色照实物照片取，sRGB）"""


def init_mats():
    M.usgrey = mat('UsGrey', (168, 172, 172), rough=0.5)          # 美军导弹浅灰（FS 36375 一类）
    M.white = mat('White', (214, 216, 212), rough=0.5)            # 白漆（AIM-7、AIM-54、R-27、PL-12……）
    M.offwhite = mat('OffWhite', (196, 194, 184), rough=0.55)     # 雷达罩：偏米色的白
    M.radome_grey = mat('RadomeGrey', (150, 152, 150), rough=0.6) # 灰雷达罩
    M.ruGrey = mat('RuGrey', (182, 186, 186), rough=0.5)          # 俄式弹体浅灰
    M.cnGrey = mat('CnGrey', (190, 194, 194), rough=0.5)          # 中式弹体浅灰
    M.od = mat('OD', (88, 92, 62), rough=0.55)                    # 美军橄榄绿（炸弹、火箭巢）
    M.od2 = mat('OD2', (98, 104, 76), rough=0.55)                 # 浅一点的橄榄（小牛、地狱火）
    M.dkgreen = mat('DkGreen', (62, 78, 60), rough=0.55)          # 深绿（俄 / 中式反坦克弹、炸弹）
    M.khaki = mat('Khaki', (120, 116, 84), rough=0.55)            # 卡其（旋风）
    M.ruBomb = mat('RuBomb', (126, 134, 122), rough=0.55)         # 俄式炸弹：灰绿
    M.tank_grey = mat('TankGrey', (152, 158, 160), rough=0.45)    # 副油箱：灰
    M.tank_lt = mat('TankLt', (172, 176, 176), rough=0.42)        # 解放军副油箱：浅灰
    M.yellow = mat('Yellow', (222, 180, 42), rough=0.5)
    M.brown = mat('Brown', (120, 82, 48), rough=0.55)
    M.red = mat('Red', (170, 46, 38), rough=0.5)
    M.black = mat('Black', (26, 26, 26), rough=0.5)
    M.dark = mat('Dark', (52, 54, 56), rough=0.5)                 # 深灰件（导轨挂钩、尾喷口）
    M.steel = mat('Steel', (176, 178, 182), metal=1.0, rough=0.3)
    M.alu = mat('Alu', (184, 186, 190), metal=1.0, rough=0.38)    # 铝（火箭巢）
    M.fuze = mat('Fuze', (150, 140, 110), metal=1.0, rough=0.35)  # 引信：黄铜 / 镀镉
    # 导引头的罩：红外是一颗深色、带一点青紫反光的玻璃球；电视 / 红外成像是大块深色玻璃；激光是带金色镀膜的
    M.irdome = mat('IrDome', (40, 38, 44), metal=0.3, rough=0.16, coat=0.6)
    M.tvglass = mat('TvGlass', (34, 34, 30), metal=0.25, rough=0.18, coat=0.5)
    M.laser = mat('LaserGlass', (90, 70, 34), metal=0.6, rough=0.12, coat=1.0)
    M.hole = mat('Hole', (10, 10, 10), rough=0.9)                 # 发射管口里面
    M.rkt_tip = mat('RktTip', (120, 124, 108), rough=0.5)         # 管里露出来的火箭头


################################################################ 几何（毫米；弹轴 +X，弹头在 +X 那头）
def link(ob):
    bpy.context.scene.collection.objects.link(ob)
    CREATED.append(ob)
    return ob


def finish(bm, name, m, sharp=32, smooth=True):
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-7)
    if bm.faces and all(e.is_manifold for e in bm.edges):
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    if smooth:
        for p in me.polygons:
            p.use_smooth = True
        try:
            me.set_sharp_from_angle(angle=math.radians(sharp))
        except Exception:
            pass
    ob = bpy.data.objects.new(name, me)
    me.materials.append(m)
    return link(ob)


def rot_x(v, a):
    x, y, z = v
    c, s = math.cos(a), math.sin(a)
    return (x, y * c - z * s, y * s + z * c)


def lathe(prof, m, seg=72, name='L', sharp=32, cap=True):
    """回转体：prof = [(x 毫米, 半径 毫米), …] 从弹尾往弹头；cap = False 两头不封口（环、管口）"""
    bm = bmesh.new()
    pts = []
    for x, r in prof:
        if pts and abs(pts[-1][0] - x) < 1e-9 and abs(pts[-1][1] - r) < 1e-9:
            continue
        pts.append((x, r))
    angs = [2 * math.pi * i / seg for i in range(seg)]
    rings = []
    for x, r in pts:
        if r <= 1e-6:
            rings.append([bm.verts.new((x * MM, 0, 0))])
        else:
            rings.append([bm.verts.new((x * MM, -r * MM * math.cos(a), r * MM * math.sin(a))) for a in angs])
    n = seg
    for A, B in zip(rings, rings[1:]):
        if len(A) == 1 and len(B) == 1:
            continue
        if len(A) == 1:
            for i in range(n):
                bm.faces.new((A[0], B[i], B[(i + 1) % n]))
        elif len(B) == 1:
            for i in range(n):
                bm.faces.new((A[(i + 1) % n], A[i], B[0]))
        else:
            for i in range(n):
                j = (i + 1) % n
                try:
                    bm.faces.new((A[j], A[i], B[i], B[j]))
                except ValueError:
                    pass
    for ring in ((rings[0], rings[-1]) if cap else ()):
        if len(ring) > 2:
            try:
                bm.faces.new(ring)
            except ValueError:
                pass
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return finish(bm, name, m, sharp=sharp)


def band(x0, x1, r, m, lift=0.6):
    """色带：贴在弹体外面一点点的一圈"""
    return lathe([(x0, r + lift), (x1, r + lift)], m, name='band')


def plate(poly, t, m, ang=0.0, name='P'):
    """平板（弹翼、舵面）：poly 是翼平面里的轮廓 (x 沿弹轴, r 径向)，厚 t 毫米，绕弹轴转 ang 度（0 = 竖着朝上）"""
    bm = bmesh.new()
    a = math.radians(ang)
    f, b = [], []
    for x, r in poly:
        f.append(bm.verts.new(rot_x((x * MM, -t / 2 * MM, r * MM), a)))
        b.append(bm.verts.new(rot_x((x * MM, t / 2 * MM, r * MM), a)))
    n = len(poly)
    bm.faces.new(f)
    bm.faces.new(list(reversed(b)))
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((f[i], f[j], b[j], b[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return finish(bm, name, m, sharp=30)


def fins(poly, t, m, n=4, rot0=45.0, name='F'):
    return [plate(poly, t * FIN_T, m, rot0 + 360.0 * i / n, name) for i in range(n)]


def trap(x_root_le, root, tip, span, r0, sweep=None):
    """梯形翼：翼根前缘在 x_root_le（翼根从 x_root_le 往后 root 毫米），翼尖弦长 tip、离弹体表面 span 毫米；
       sweep = 翼尖前缘比翼根前缘往后退多少（默认翼尖后缘和翼根后缘对齐）"""
    if sweep is None:
        sweep = root - tip
    x0 = x_root_le
    return [(x0, r0 - 1), (x0 - root, r0 - 1), (x0 - sweep - tip, r0 + span), (x0 - sweep, r0 + span)]


def box(c, size, m, rot=(0, 0, 0), name='B'):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0] * MM, v.co.y * size[1] * MM, v.co.z * size[2] * MM))
    ob = finish(bm, name, m, sharp=35)
    ob.matrix_world = Matrix.Translation((c[0] * MM, c[1] * MM, c[2] * MM)) @ (
        Matrix.Rotation(math.radians(rot[2]), 4, 'Z') @ Matrix.Rotation(math.radians(rot[1]), 4, 'Y') @ Matrix.Rotation(math.radians(rot[0]), 4, 'X'))
    return ob


def cyl_x(x0, x1, r, m, y=0.0, z=0.0, seg=32, name='C'):
    """沿弹轴的小圆柱（火箭管、栅格翼的框……）：x0～x1、半径 r，中心在 (y, z)"""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=seg, radius1=r * MM, radius2=r * MM, depth=(x1 - x0) * MM)
    ob = finish(bm, name, m, sharp=40)
    ob.matrix_world = Matrix.Translation(((x0 + x1) / 2 * MM, y * MM, z * MM)) @ Matrix.Rotation(math.radians(90), 4, 'Y')
    return ob


def ring(x0, x1, r_in, r_out, m, seg=64, name='R'):
    """一圈环（弹道环、火箭巢的前框）"""
    return lathe([(x0, r_in), (x0, r_out), (x1, r_out), (x1, r_in), (x0, r_in)], m, seg=seg, name=name, cap=False)


################################################################ 部件
def nose_prof(kind, x0, L, r):
    """弹头的回转轮廓：从 x0（和弹体相接处，半径 r）往前 L 毫米；返回 [(x, r)…]（不含 x0 那一点之前的）"""
    pts = []
    if kind == 'ogive':   # 切线卵形
        for i in range(1, 13):
            t = i / 12
            pts.append((x0 + L * t, r * math.sqrt(max(0.0, 1 - t * t)) * (1 - 0.06 * t)))
        pts[-1] = (x0 + L, 0)
    elif kind == 'cone':
        pts = [(x0 + L * 0.85, r * 0.2), (x0 + L, 0)]
    return pts


def missile(L, d, body, nose='radar', nose_len=None, nose_m=None, bands=(), groups=(), boat=0.96, tail_m=None, extra=None):
    """一枚导弹：弹尾 x = 0、弹头 x = L。
       nose：ir 红外（短锥 + 深色玻璃球）、radar 雷达罩（卵形，nose_m 颜色）、arm 反辐射（尖卵形）、laser 激光（截锥 + 金色玻璃）、
       tv 电视 / 红外成像（整个弹径的玻璃半球）、blunt 钝头（反坦克弹）；
       bands：[(离弹头的距离 毫米, 宽 毫米, 材质)]；groups：[(翼的轮廓, 厚, 材质, 片数, 起始角)]"""
    r = d / 2
    nl = nose_len or {'ir': 1.2 * d, 'radar': 2.0 * d, 'arm': 2.6 * d, 'laser': 0.9 * d, 'tv': 0.55 * d, 'blunt': 0.45 * d}.get(nose, 1.5 * d)
    xb = L - nl
    tail_m = tail_m or body
    # 弹体：尾部略收（发动机喷口那一圈）
    lathe([(0, 0), (0, r * boat * 0.7), (6, r * boat), (L * 0.06, r), (xb, r)], body, name='body')
    lathe([(-8, 0), (-8, r * 0.55), (0, r * 0.62)], M.dark, name='nozzle')
    nm = nose_m or body
    if nose == 'ir':   # 导引头：一段收细的锥 + 深色玻璃半球
        rd = r * 0.62
        lathe([(xb, r), (xb + nl * 0.55, r * 0.86), (xb + nl - rd, rd)], nm, name='seeker')
        prof = [(xb + nl - rd, rd)]
        for i in range(1, 9):
            a = i / 8 * math.pi / 2
            prof.append((xb + nl - rd + rd * math.sin(a), rd * math.cos(a)))
        lathe([(xb + nl - rd - 1, 0)] + prof, M.irdome, name='dome')
    elif nose in ('radar', 'arm'):
        lathe([(xb, r)] + nose_prof('ogive', xb, nl, r), nm, name='radome')
    elif nose == 'laser':
        rd = r * 0.55
        lathe([(xb, r), (xb + nl * 0.7, r * 0.82), (xb + nl * 0.72, rd)], nm, name='seeker')
        prof = [(xb + nl * 0.72, rd)]
        for i in range(1, 7):
            a = i / 6 * math.pi / 2
            prof.append((xb + nl * 0.72 + (nl * 0.28) * math.sin(a), rd * math.cos(a)))
        lathe([(xb + nl * 0.72 - 1, 0)] + prof, M.laser, name='dome')
    elif nose == 'tv':
        prof = [(xb, r * 0.97)]
        for i in range(1, 10):
            a = i / 9 * math.pi / 2
            prof.append((xb + nl * math.sin(a), r * 0.97 * math.cos(a)))
        lathe([(xb - 1, 0)] + prof, M.tvglass, name='dome')
        lathe([(xb - 20, r + 1), (xb + 4, r + 1), (xb + 4, r * 0.97)], M.dark, name='domering')
    elif nose == 'blunt':
        lathe([(xb, r), (xb + nl * 0.5, r * 0.92), (xb + nl * 0.85, r * 0.62), (xb + nl, 0)], nm, name='nose')
    for (dx, w, m) in bands:
        band(L - dx - w, L - dx, r, m)
    for g in groups:
        poly, t, m, n, rot0 = g
        fins(poly, t, m, n, rot0)
    if extra:
        extra(L, d)


def bomb(L, d, body, nose_len=None, fins_poly=None, fin_t=8, tail='cone', bands=(), fuze=True, ring_at=None, n_fins=4):
    """常规炸弹：x = 0 弹体末端、x = L 弹头（引信）。tail：cone 低阻锥形尾（Mk 80 系列）/ box 箱形尾（老式）/
       none 弹体一直圆到尾（后面另接制导套件：联合直接攻击弹药、宝石路）"""
    r = d / 2
    nl = nose_len or 1.25 * d
    xb = L - nl
    tl = 0.42 * L if tail == 'cone' else 0.25 * L   # 尾锥长
    if tail == 'cone':
        prof = [(0, r * 0.42), (tl, r * 0.98), (tl + 30, r), (xb, r)]
    elif tail == 'box':
        prof = [(0, r * 0.55), (tl * 0.6, r * 0.9), (tl, r), (xb, r)]
    else:
        prof = [(0, r * 0.93), (0.04 * L, r), (xb, r)]
    for i in range(1, 11):
        t = i / 10
        prof.append((xb + nl * t, max(r * 0.13, r * math.sqrt(max(0.0, 1 - t * t)))))
    lathe([(0, 0)] + prof, body, name='body')
    if fuze:
        lathe([(L - 4, r * 0.13), (L + 22, r * 0.11), (L + 38, r * 0.05), (L + 42, 0)], M.fuze, name='fuze')
    for (dx, w, m) in bands:
        band(L - dx - w, L - dx, r * 0.995, m)
    if ring_at is not None:   # 弹道环（苏式 M-62 弹头上那一圈，四根短撑杆撑着）
        x = L - ring_at
        ring(x - 30, x, r * 1.02, r * 1.16, body)
        for k in range(4):
            a = math.radians(45 + 90 * k)
            box((x - 15, -math.cos(a) * r * 1.06, math.sin(a) * r * 1.06), (26, 8, 8), body)
    if fins_poly:
        fins(fins_poly, fin_t, body, n=n_fins)
    elif tail == 'cone':   # Mk 80 系列：四片后掠的锥形尾翼（翼尖到弹轴 0.7 × 弹径左右）
        fins([(tl * 0.95, r * 0.96), (8, r * 0.44), (8, r * 1.45), (tl * 0.55, r * 1.45)], fin_t, body)
    elif tail == 'box':   # 老式：四片尾翼（X 形）+ 翼尖连成的一圈方框
        rt = r * 1.25
        fins([(tl, r * 0.98), (0, r * 0.6), (0, rt), (tl * 0.8, rt)], fin_t, body)
        h = rt * math.cos(math.radians(45))
        xc, ln = tl * 0.4, tl * 0.8
        for (y, z, sy, sz) in ((0, h, 2 * h, fin_t), (0, -h, 2 * h, fin_t), (h, 0, fin_t, 2 * h), (-h, 0, fin_t, 2 * h)):
            box((xc, y, z), (ln, sy, sz), body, name='boxtail')


def jdam_kit(L, d, body, tk=None):
    """联合直接攻击弹药：弹体（x 0～L）后面接一截尾翼套件（x −tk～0：锥形整流罩 + 四片后掠控制舵）、弹体中段两侧的边条"""
    r = d / 2
    tk = tk or 0.26 * L
    lathe([(-tk, 0), (-tk, r * 0.42), (-tk * 0.5, r * 0.8), (0, r * 0.94)], body, name='tailkit')
    fins([(-tk * 0.2, r * 0.86), (-tk + 25, r * 0.5), (-tk + 60, r * 1.55), (-tk * 0.45, r * 1.55)], 10, body, rot0=45)
    for side in (1, -1):   # 边条：弹体两侧的长条（侧面对着 ±Y）
        plate([(L * 0.66, r - 2), (L * 0.3, r - 2), (L * 0.32, r + d * 0.11), (L * 0.64, r + d * 0.11)], 8, body, ang=90 * side)


def paveway(L, d, body, kit_m=None):
    """宝石路 II：前面导引头（一圈万向环 + 一颗玻璃球）+ 四片鸭翼；后面四片大的弹出式尾翼（矩形）"""
    r = d / 2
    km = kit_m or body
    xs = L   # 弹头
    lathe([(xs - 10, r * 0.7), (xs + 260, r * 0.74), (xs + 300, r * 0.6)], km, name='ccg')
    lathe([(xs + 300, r * 0.6), (xs + 330, r * 0.62), (xs + 420, r * 0.5), (xs + 440, r * 0.3), (xs + 445, 0)], M.dark, name='gimbal')
    lathe([(xs + 400, 0), (xs + 400, r * 0.34)] + [(xs + 400 + 60 * math.sin(i / 6 * math.pi / 2), r * 0.34 * math.cos(i / 6 * math.pi / 2)) for i in range(1, 7)],
          M.laser, name='lens')
    fins([(xs + 230, r * 0.72), (xs + 40, r * 0.72), (xs + 120, r * 1.8), (xs + 200, r * 1.8)], 8, km, rot0=45)
    fins([(L * 0.3, r * 0.6), (10, r * 0.5), (10, r * 2.6), (L * 0.22, r * 2.6)], 6, km, rot0=45)


def pod(L, d, body, tubes, front_m=None, nose_cone=0.18):
    """火箭巢：圆柱 + 前面一截收口的整流罩，正面一圈一圈的发射管口（里面黑，露出火箭的头）"""
    r = d / 2
    xf = L * (1 - nose_cone)
    lathe([(0, 0), (0, r * 0.9), (40, r), (xf, r), (L, r * 0.93)], body, name='pod')
    fm = front_m or M.dark
    lathe([(L - 2, 0), (L - 2, r * 0.92), (L + 6, r * 0.9), (L + 6, 0)], fm, name='face')
    # 管口：一圈一圈（tubes = 从里往外每圈几根；第一圈 1 根就是正中那根）——每根一个铝管口（环）、里面黑底、露一点火箭的头
    nring = len(tubes)
    rt = min(r * 0.86 / (2 * nring - (1 if tubes[0] == 1 else 0) + 0.4), r * 0.17)   # 管半径：一圈一圈排得下
    for k, n in enumerate(tubes):
        if tubes[0] == 1:
            rr = 0.0 if k == 0 else (r * 0.86 - rt * 1.2) * (k / max(nring - 1, 1))
        else:
            rr = (r * 0.86 - rt * 1.2) * ((k + 1) / nring)
        for i in range(n):
            a = 2 * math.pi * i / n + (math.pi / n if k % 2 else 0)
            y, z = -rr * math.cos(a), rr * math.sin(a)
            for (prof, m, seg) in (([(L - 10, rt), (L - 10, rt * 1.22), (L + 16, rt * 1.22), (L + 16, rt), (L - 10, rt)], M.alu, 24),
                                   ([(L + 5, 0), (L + 5, rt * 1.01), (L + 6, rt * 1.01), (L + 6, 0)], M.hole, 24),
                                   ([(L + 6, rt * 0.62), (L + 10, rt * 0.52), (L + 13, rt * 0.26), (L + 14.5, 0)], M.rkt_tip, 16)):
                lathe(prof, m, seg=seg, name='tube', cap=(m is not M.alu))
                CREATED[-1].location = (0, y * MM, z * MM)


def tank(L, d, body, fins_n=0, nose_ratio=0.32, tail_ratio=0.3):
    """副油箱：卵形头、圆柱、收尖的尾，可选尾翼"""
    r = d / 2
    prof = [(0, 0)]
    tl = L * tail_ratio
    nl = L * nose_ratio
    for i in range(1, 9):
        t = i / 8
        prof.append((tl * t, r * (0.12 + 0.88 * math.sin(t * math.pi / 2))))
    prof.append((L - nl, r))
    for i in range(1, 11):
        t = i / 10
        prof.append((L - nl + nl * t, r * math.sqrt(max(0.0, 1 - t ** 2.2))))
    lathe(prof, body, name='tank')
    if fins_n:
        fins([(tl * 0.9, r * 0.55), (tl * 0.15, r * 0.2), (tl * 0.05, r * 1.5), (tl * 0.4, r * 1.5)], 8, body, n=fins_n, rot0=60 if fins_n == 3 else 45)


def grid_fins(x0, r, span, chord, m, n=4, rot0=45.0):
    """栅格尾翼（R-77）：每片一个方框 + 里面横竖几根格条，薄框沿弹轴深 chord"""
    for k in range(n):
        ang = rot0 + 360.0 * k / n
        w = span * 0.9
        # 外框：四条边（框所在平面垂直于弹轴，绕翼根转 ang）
        for (yy, zz, wy, wz) in ((0, r + span, w, 6), (0, r + 6, w, 6), (-w / 2, r + span / 2, 6, span), (w / 2, r + span / 2, 6, span)):
            ob = box((x0 - chord / 2, yy, zz), (chord, wy, wz), m)
            ob.matrix_world = Matrix.Rotation(math.radians(-ang), 4, 'X') @ ob.matrix_world
        for j in range(1, 4):   # 格条：斜着交叉（栅格翼里是菱形格）
            t = j / 4
            ob = box((x0 - chord / 2, -w / 2 + w * t, r + span / 2), (chord, 3, span), m)
            ob.matrix_world = Matrix.Rotation(math.radians(-ang), 4, 'X') @ ob.matrix_world
            ob = box((x0 - chord / 2, 0, r + 6 + (span - 6) * t), (chord, w, 3), m)
            ob.matrix_world = Matrix.Rotation(math.radians(-ang), 4, 'X') @ ob.matrix_world


################################################################ 每一种挂弹
ITEMS = {}


def item(name):
    def deco(fn):
        ITEMS[name] = fn
        return fn
    return deco


def B(dx, w, m):
    return (dx, w, m)


# ---- 空空导弹
@item('aim9l')
def _():   # AIM-9L / M：2.85 米、弹径 127、双三角鸭翼翼展 640、带滚转稳定陀螺（rolleron）的尾翼翼展 630；浅灰弹体，黄带（战斗部）、褐带（发动机）
    L, d = 2850, 127
    r = d / 2

    def roll(L, d):   # 尾翼外后角的滚转稳定陀螺（小圆片，正面看是翼尖上的一个小圆点）
        for k in range(4):
            a = math.radians(45 + 90 * k)
            cyl_x(-10, 50, 26, M.dark, y=-math.cos(a) * (r + 228), z=math.sin(a) * (r + 228), seg=20, name='rolleron')
    missile(L, d, M.usgrey, nose='ir', bands=(B(330, 40, M.yellow), B(800, 40, M.brown)),
            groups=((trap(L - 300, 190, 30, 255, r, sweep=150), 6, M.usgrey, 4, 45),
                    (trap(400, 400, 160, 250, r, sweep=230), 6, M.usgrey, 4, 45)), extra=roll)


@item('aim9x')
def _():   # AIM-9X：3.02 米、弹径 127；前面一对小的固定鸭翼（几乎只是边条）、尾部小控制舵（翼展约 350），推力矢量；灰弹体，黄带、褐带
    L, d = 3020, 127
    r = d / 2
    missile(L, d, M.usgrey, nose='ir', nose_len=260, bands=(B(330, 36, M.yellow), B(760, 36, M.brown)),
            groups=((trap(L - 360, 150, 60, 45, r), 5, M.usgrey, 4, 45),
                    (trap(230, 220, 120, 115, r, sweep=80), 6, M.usgrey, 4, 45)))


@item('aim7m')
def _():   # AIM-7F / M「麻雀」（阿斯派德同一个外形）：3.66 米、弹径 203；中段四片可动的三角弹翼（翼展 1000）、尾部四片固定尾翼（翼展 810）；白弹体、雷达罩偏米色
    L, d = 3660, 203
    r = d / 2
    missile(L, d, M.white, nose='radar', nose_len=430, nose_m=M.offwhite, bands=(B(760, 50, M.yellow), B(1500, 50, M.brown)),
            groups=((trap(L - 1150, 560, 40, 400, r, sweep=500), 8, M.white, 4, 45),
                    (trap(360, 360, 120, 300, r, sweep=220), 8, M.white, 4, 45)))


@item('aim120')
def _():   # AIM-120C：3.65 米、弹径 178；中段剪短的弹翼（翼展 450）、尾部控制舵（翼展 450）；白弹体，黄带、褐带
    L, d = 3650, 178
    r = d / 2
    missile(L, d, M.white, nose='radar', nose_len=480, nose_m=M.offwhite, bands=(B(900, 44, M.yellow), B(1500, 44, M.brown)),
            groups=((trap(L - 1350, 330, 160, 136, r, sweep=170), 7, M.white, 4, 45),
                    (trap(300, 290, 150, 136, r, sweep=140), 7, M.white, 4, 45)))


@item('aim54')
def _():   # AIM-54「不死鸟」：4 米、弹径 380、长弦弹翼 + 尾舵（翼展 914）；白弹体、灰雷达罩
    L, d = 4000, 380
    r = d / 2
    missile(L, d, M.white, nose='radar', nose_len=760, nose_m=M.offwhite, bands=(B(1050, 60, M.yellow), B(1900, 60, M.brown)),
            groups=((trap(L - 1400, 1000, 420, 267, r, sweep=580), 10, M.white, 4, 45),
                    (trap(560, 540, 260, 267, r, sweep=280), 10, M.white, 4, 45)))


@item('aim92')
def _():   # AIM-92「毒刺」（直升机空空型 ATAS）：1.52 米、弹径 70；鼻锥上一颗小玻璃罩，前面两片小舵、尾部四片弹出式尾翼；墨绿 / 灰
    L, d = 1520, 70
    r = d / 2
    missile(L, d, M.dkgreen, nose='ir', nose_len=110, bands=(B(260, 24, M.yellow), B(560, 24, M.brown)),
            groups=((trap(L - 140, 70, 30, 42, r), 3, M.dkgreen, 2, 0),
                    (trap(90, 90, 70, 60, r, sweep=10), 3, M.dkgreen, 4, 45)))


@item('igla')
def _():   # 9K38「针」（直升机用的针-V）：1.57 米、弹径 72；鼻锥前面一根三脚架的「气动针」（减阻）、前两片小舵、尾部四片小尾翼；橄榄绿
    L, d = 1574, 72
    r = d / 2

    def spike(L, d):
        cyl_x(L + 60, L + 150, 4, M.dark, seg=12, name='spike')
        lathe([(L + 140, 9), (L + 150, 9), (L + 160, 0)], M.dark, seg=16, name='spikecap')
    missile(L, d, M.dkgreen, nose='ir', nose_len=120, bands=(B(260, 22, M.yellow),),
            groups=((trap(L - 150, 70, 30, 40, r), 3, M.dkgreen, 2, 0),
                    (trap(90, 90, 60, 55, r, sweep=20), 3, M.dkgreen, 4, 45)), extra=spike)


@item('type91')
def _():   # 91 式便携防空导弹（OH-1）：1.43 米、弹径 80；成像红外导引头（稍大的玻璃罩）；灰
    L, d = 1430, 80
    r = d / 2
    missile(L, d, M.usgrey, nose='ir', nose_len=120, bands=(B(250, 22, M.yellow),),
            groups=((trap(L - 150, 70, 30, 44, r), 3, M.usgrey, 2, 0),
                    (trap(90, 90, 60, 60, r, sweep=20), 3, M.usgrey, 4, 45)))


@item('pl2')
def _():   # 霹雳-2（同 K-13 / AIM-9B）：2.8 米、弹径 127；锥形导引头 + 小玻璃罩、前面四片三角鸭翼、尾部带陀螺的尾翼（翼展 530）；浅灰
    L, d = 2800, 127
    r = d / 2
    missile(L, d, M.cnGrey, nose='ir', nose_len=230, bands=(B(330, 36, M.yellow),),
            groups=((trap(L - 300, 210, 10, 150, r, sweep=200), 5, M.cnGrey, 4, 45),
                    (trap(340, 330, 130, 200, r, sweep=200), 6, M.cnGrey, 4, 45)))


@item('pl5')
def _():   # 霹雳-5B（歼-8II）：2.89 米、弹径 127；双三角鸭翼（翼展约 500）、尾翼（翼展 657）；白
    L, d = 2890, 127
    r = d / 2
    missile(L, d, M.white, nose='ir', nose_len=240, bands=(B(340, 36, M.yellow),),
            groups=((trap(L - 300, 240, 40, 185, r, sweep=200), 6, M.white, 4, 45),
                    (trap(380, 370, 150, 265, r, sweep=220), 6, M.white, 4, 45)))


@item('pl8')
def _():   # 霹雳-8B（同「怪蛇」3）：2.95 米、弹径 160；导引头后面一对小鸭翼 + 前缘的去稳定小片、后部大后掠弹翼（翼展 860）带陀螺；白
    L, d = 2950, 160
    r = d / 2
    missile(L, d, M.white, nose='ir', nose_len=230, bands=(B(330, 40, M.yellow),),
            groups=((trap(L - 280, 230, 60, 150, r, sweep=170), 6, M.white, 4, 45),
                    (trap(L - 240, 40, 15, 40, r), 4, M.white, 4, 0),
                    (trap(760, 720, 120, 350, r, sweep=600), 7, M.white, 4, 45)))


@item('pl10')
def _():   # 霹雳-10：3 米、弹径 160；成像红外导引头、细长边条、尾部小控制舵（推力矢量）；浅灰
    L, d = 3000, 160
    r = d / 2
    missile(L, d, M.cnGrey, nose='ir', nose_len=280, bands=(B(360, 36, M.yellow),),
            groups=((trap(L - 500, 1500, 1500, 22, r, sweep=0), 5, M.cnGrey, 4, 45),
                    (trap(240, 230, 120, 100, r, sweep=100), 6, M.cnGrey, 4, 45)))


@item('pl12')
def _():   # 霹雳-12：3.85 米、弹径 203；中段长弦窄弹翼、尾舵（翼展 670）；白
    L, d = 3850, 203
    r = d / 2
    missile(L, d, M.white, nose='radar', nose_len=500, nose_m=M.offwhite, bands=(B(900, 44, M.yellow),),
            groups=((trap(L - 1400, 760, 600, 120, r, sweep=160), 7, M.white, 4, 45),
                    (trap(330, 320, 140, 230, r, sweep=180), 7, M.white, 4, 45)))


@item('pl15')
def _():   # 霹雳-15：4 米、弹径 203；没有弹翼、两侧边条，尾部剪短的小控制舵（装得进歼-20 的弹舱）；白、深色雷达罩尖
    L, d = 4000, 203
    r = d / 2
    missile(L, d, M.white, nose='radar', nose_len=560, nose_m=M.offwhite, bands=(B(960, 44, M.yellow),),
            groups=((trap(L - 900, 2000, 2000, 18, r, sweep=0), 5, M.white, 4, 45),
                    (trap(320, 300, 200, 100, r, sweep=100), 7, M.white, 4, 45)))


@item('ty90')
def _():   # 天燕-90：1.86 米、弹径 90；前面四片小鸭翼、尾翼；浅灰
    L, d = 1862, 90
    r = d / 2
    missile(L, d, M.cnGrey, nose='ir', nose_len=150, bands=(B(280, 26, M.yellow),),
            groups=((trap(L - 180, 110, 40, 70, r), 4, M.cnGrey, 4, 45),
                    (trap(150, 150, 80, 80, r, sweep=60), 4, M.cnGrey, 4, 45)))


@item('r73')
def _():   # R-73（R-74M2 同外形、尾翼短）：2.9 米、弹径 170；弹头前一圈去稳定小片 + 四片鸭翼、尾部带副翼的弹翼（翼展 510）；浅灰
    L, d = 2900, 170
    r = d / 2
    missile(L, d, M.ruGrey, nose='ir', nose_len=260, bands=(B(420, 40, M.yellow),),
            groups=((trap(L - 300, 200, 60, 140, r, sweep=120), 6, M.ruGrey, 4, 45),
                    (trap(L - 230, 40, 10, 45, r), 4, M.ruGrey, 4, 0),
                    (trap(360, 340, 140, 170, r, sweep=200), 7, M.ruGrey, 4, 45)))


@item('r60')
def _():   # R-60M：2.09 米、弹径 120；去稳定小片 + 鸭翼、尾翼（翼展 390）；浅灰
    L, d = 2090, 120
    r = d / 2
    missile(L, d, M.ruGrey, nose='ir', nose_len=200, bands=(B(300, 30, M.yellow),),
            groups=((trap(L - 230, 150, 50, 130, r, sweep=100), 5, M.ruGrey, 4, 45),
                    (trap(L - 180, 30, 10, 36, r), 4, M.ruGrey, 4, 0),
                    (trap(240, 230, 110, 135, r, sweep=120), 5, M.ruGrey, 4, 45)))


@item('r98mr')
def _():   # R-98MR（苏-15TM 的半主动雷达弹，北约 AA-3「阿纳布」）：4.27 米、弹径 280；后半段四片大三角弹翼（翼展 1300）、弹尾四片小舵；浅灰、白雷达罩
    L, d = 4270, 280
    r = d / 2
    missile(L, d, M.ruGrey, nose='radar', nose_len=620, nose_m=M.offwhite, bands=(B(1300, 50, M.yellow),),
            groups=((trap(1750, 1250, 250, 510, r, sweep=1000), 10, M.ruGrey, 4, 45),
                    (trap(330, 300, 130, 230, r, sweep=170), 8, M.ruGrey, 4, 45)))


@item('r98mt')
def _():   # R-98MT（红外型）：4.0 米，弹头换成红外导引头（短锥 + 玻璃罩），别的同雷达型
    L, d = 4000, 280
    r = d / 2
    missile(L, d, M.ruGrey, nose='ir', nose_len=420, bands=(B(1100, 50, M.yellow),),
            groups=((trap(1750, 1250, 250, 510, r, sweep=1000), 10, M.ruGrey, 4, 45),
                    (trap(330, 300, 130, 230, r, sweep=170), 8, M.ruGrey, 4, 45)))


@item('r27r')
def _():   # R-27R / ER：4.08 米、弹径 230；中前部四片「蝶形」鸭翼（翼根窄、翼尖宽，翼展 970）、尾部弹翼（翼展 800）；浅灰、白雷达罩
    L, d = 4080, 230
    r = d / 2
    can = [(L - 1050, r - 1), (L - 1250, r - 1), (L - 1500, r + 370), (L - 980, r + 370)]
    missile(L, d, M.ruGrey, nose='radar', nose_len=520, nose_m=M.offwhite, bands=(B(1400, 50, M.yellow),),
            groups=((can, 9, M.ruGrey, 4, 45),
                    (trap(500, 480, 220, 285, r, sweep=260), 9, M.ruGrey, 4, 45)))


@item('r77')
def _():   # R-77-1：3.71 米、弹径 200；中段小边条翼、尾部四片栅格翼（翼展 700）；浅灰、白雷达罩
    L, d = 3710, 200
    r = d / 2
    missile(L, d, M.ruGrey, nose='radar', nose_len=540, nose_m=M.offwhite, bands=(B(950, 44, M.yellow),),
            groups=((trap(L - 1300, 700, 500, 55, r, sweep=100), 6, M.ruGrey, 4, 45),),
            extra=lambda L, d: grid_fins(120, r, 230, 60, M.ruGrey))


@item('k77m')
def _():   # K-77M（180 工程）：3.7 米、弹径 200；两侧细长边条、尾部普通的短尾舵（装弹舱）；浅灰
    L, d = 3700, 200
    r = d / 2
    missile(L, d, M.ruGrey, nose='radar', nose_len=560, nose_m=M.offwhite, bands=(B(950, 44, M.yellow),),
            groups=((trap(L - 1100, 1400, 1400, 30, r, sweep=0), 6, M.ruGrey, 4, 45),
                    (trap(330, 320, 180, 120, r, sweep=140), 7, M.ruGrey, 4, 45)))


# ---- 空地导弹
@item('agm65')
def _():   # AGM-65「小牛」：2.49 米、弹径 305；整颗电视 / 红外成像玻璃半球、后 60% 的长弦三角弹翼（翼展 719）、尾舵；橄榄绿，黄带、褐带
    L, d = 2490, 305
    r = d / 2
    missile(L, d, M.od2, nose='tv', bands=(B(420, 44, M.yellow), B(900, 44, M.brown)),
            groups=((trap(L - 900, 1300, 60, 205, r, sweep=1230), 9, M.od2, 4, 45),
                    (trap(210, 200, 110, 190, r, sweep=90), 8, M.od2, 4, 45)))


@item('agm88')
def _():   # AGM-88 HARM：4.17 米、弹径 254；中段双三角弹翼（翼展 1120）、尾部小尾翼；白，灰雷达罩
    L, d = 4170, 254
    r = d / 2
    missile(L, d, M.white, nose='arm', nose_len=760, nose_m=M.radome_grey, bands=(B(1000, 50, M.yellow), B(2000, 50, M.brown)),
            groups=((trap(L - 1500, 900, 150, 433, r, sweep=700), 9, M.white, 4, 45),
                    (trap(300, 280, 150, 200, r, sweep=130), 8, M.white, 4, 45)))


@item('agm114')
def _():   # AGM-114「地狱火」：1.63 米、弹径 178；激光导引头（截锥 + 金色玻璃）、中段四片小弹翼（翼展 330）、尾舵；橄榄绿 / 黄带、褐带
    L, d = 1630, 178
    r = d / 2
    missile(L, d, M.od2, nose='laser', nose_len=180, bands=(B(250, 30, M.yellow), B(700, 30, M.brown)),
            groups=((trap(L - 700, 300, 260, 76, r, sweep=40), 6, M.od2, 4, 45),
                    (trap(130, 120, 90, 78, r, sweep=30), 6, M.od2, 4, 45)))


@item('akd10')
def _():   # AKD-10（直-10、翼龙）：1.8 米、弹径 170；激光导引头、中段四片小弹翼、尾舵；深绿
    L, d = 1800, 170
    r = d / 2
    missile(L, d, M.dkgreen, nose='laser', nose_len=190, bands=(B(270, 30, M.yellow),),
            groups=((trap(L - 800, 320, 240, 80, r, sweep=60), 6, M.dkgreen, 4, 45),
                    (trap(140, 130, 90, 82, r, sweep=40), 6, M.dkgreen, 4, 45)))


@item('hj8')
def _():   # 红箭-8E（直-9W）：弹长约 875、弹径 120；钝头 + 前伸的炸高探针、四片弹出式弹翼；橄榄绿
    L, d = 875, 120
    r = d / 2

    def probe(L, d):
        cyl_x(L + 20, L + 140, 9, M.dark, seg=14, name='probe')
    missile(L, d, M.od2, nose='blunt', nose_len=120, bands=(B(140, 20, M.yellow),),
            groups=((trap(330, 200, 120, 150, r, sweep=60), 5, M.od2, 4, 45),), extra=probe)


@item('hot3')
def _():   # HOT 3（虎式）：1.3 米、弹径 150；钝头、后部四片弹出式弹翼（翼展 310）；橄榄绿
    L, d = 1300, 150
    r = d / 2
    missile(L, d, M.od2, nose='blunt', nose_len=150, bands=(B(170, 24, M.yellow),),
            groups=((trap(260, 240, 150, 80, r, sweep=60), 5, M.od2, 4, 45),))


@item('tow')
def _():   # BGM-71 陶式（TOW-2）：1.17 米、弹径 152；前伸 380 的炸高探针、中段四片弹翼（翼展 460）、尾部四片尾舵；橄榄绿，黄带
    L, d = 1170, 152
    r = d / 2

    def probe(L, d):
        cyl_x(L + 10, L + 300, 20, M.od2, seg=18, name='probe')
        lathe([(L + 300, 20), (L + 330, 16), (L + 345, 0)], M.dark, seg=18, name='probetip')
    missile(L, d, M.od2, nose='blunt', nose_len=110, bands=(B(130, 22, M.yellow),),
            groups=((trap(L - 380, 120, 90, 155, r, sweep=30), 4, M.od2, 4, 45),
                    (trap(110, 100, 80, 70, r, sweep=20), 4, M.od2, 4, 0)), extra=probe)


@item('ataka')
def _():   # 9M120「攻击」（9M114「突击」同外形）：1.83 米、弹径 130；鼻锥后面两片小鸭舵、尾部四片折叠弹翼；橄榄绿
    L, d = 1830, 130
    r = d / 2
    missile(L, d, M.dkgreen, nose='blunt', nose_len=200, bands=(B(260, 26, M.yellow),),
            groups=((trap(L - 260, 110, 50, 70, r, sweep=40), 4, M.dkgreen, 2, 0),
                    (trap(170, 160, 120, 140, r, sweep=30), 4, M.dkgreen, 4, 45)))


@item('vikhr')
def _():   # 9K121「旋风」：2.75 米、弹径 130；激光驾束、前面四片小鸭舵、尾翼（翼展 380）；卡其
    L, d = 2750, 130
    r = d / 2
    missile(L, d, M.khaki, nose='blunt', nose_len=260, bands=(B(330, 26, M.yellow),),
            groups=((trap(L - 300, 100, 40, 70, r, sweep=50), 4, M.khaki, 4, 0),
                    (trap(180, 170, 120, 125, r, sweep=40), 5, M.khaki, 4, 45)))


@item('kh29')
def _():   # Kh-29L：3.88 米、弹径 380；激光导引头、前面四片鸭翼（翼展 750）、尾部弹翼（翼展 1100）；灰绿
    L, d = 3875, 380
    r = d / 2
    missile(L, d, M.ruBomb, nose='laser', nose_len=420, bands=(B(700, 50, M.yellow),),
            groups=((trap(L - 520, 420, 160, 190, r, sweep=240), 10, M.ruBomb, 4, 45),
                    (trap(700, 680, 260, 360, r, sweep=400), 12, M.ruBomb, 4, 45)))


@item('kd88')
def _():   # KD-88：4.8 米、弹径 340；电视导引头、中段四片折叠弹翼、尾翼、弹腹进气口（涡喷）；浅灰
    L, d = 4800, 340
    r = d / 2

    def inlet(L, d):
        box((L * 0.45, 0, -r - 50), (900, 160, 120), M.cnGrey)
        cyl_x(L * 0.45 + 440, L * 0.45 + 452, 60, M.hole, z=-r - 50, seg=20, name='inlet')
    missile(L, d, M.cnGrey, nose='tv', bands=(B(900, 50, M.yellow),),
            groups=((trap(L - 2100, 520, 300, 420, r, sweep=240), 10, M.cnGrey, 4, 45),
                    (trap(380, 360, 180, 260, r, sweep=180), 9, M.cnGrey, 4, 45)), extra=inlet)


@item('yj83k')
def _():   # 鹰击-83K：4.8 米、弹径 360；雷达罩、中段四片弹翼（翼展 1180）、尾翼、弹腹进气口；浅灰
    L, d = 4800, 360
    r = d / 2

    def inlet(L, d):
        box((L * 0.4, 0, -r - 55), (1000, 170, 130), M.cnGrey)
        cyl_x(L * 0.4 + 490, L * 0.4 + 502, 64, M.hole, z=-r - 55, seg=20, name='inlet')
    missile(L, d, M.cnGrey, nose='radar', nose_len=700, nose_m=M.radome_grey, bands=(B(1100, 50, M.yellow),),
            groups=((trap(L - 2300, 640, 300, 410, r, sweep=330), 10, M.cnGrey, 4, 45),
                    (trap(380, 360, 180, 300, r, sweep=180), 9, M.cnGrey, 4, 45)), extra=inlet)


@item('yj91')
def _():   # 鹰击-91（同 Kh-31P）：4.7 米、弹径 360；尖雷达罩、弹体四周四个冲压发动机进气道、中段小弹翼、尾翼；灰
    L, d = 4700, 360
    r = d / 2

    def inlets(L, d):
        for k in range(4):
            ob = box((L * 0.36, 0, r + 60), (1700, 130, 120), M.cnGrey)
            ob.matrix_world = Matrix.Rotation(math.radians(45 + 90 * k), 4, 'X') @ ob.matrix_world
            ob = cyl_x(L * 0.36 + 850, L * 0.36 + 860, 50, M.hole, z=r + 60, seg=16, name='mouth')
            ob.matrix_world = Matrix.Rotation(math.radians(45 + 90 * k), 4, 'X') @ ob.matrix_world
    missile(L, d, M.cnGrey, nose='arm', nose_len=900, nose_m=M.radome_grey, bands=(B(1200, 50, M.yellow),),
            groups=((trap(L - 1700, 380, 120, 240, r, sweep=260), 8, M.cnGrey, 4, 0),
                    (trap(360, 340, 160, 230, r, sweep=180), 9, M.cnGrey, 4, 0)), extra=inlets)


@item('hn1')
def _():   # 「惊雷-1」高超音速战术核导弹（虚构）：约 7 米、弹径 900；深色烧蚀弹头、红黄警示带、尾部四片小舵；白
    L, d = 7000, 900
    r = d / 2
    missile(L, d, M.white, nose='arm', nose_len=2000, nose_m=M.dark, bands=(B(1700, 120, M.red), B(2000, 120, M.yellow)),
            groups=((trap(700, 680, 340, 300, r, sweep=340), 16, M.white, 4, 45),))


# ---- 炸弹
@item('mk82')
def _():   # Mk 82：2.22 米（不含引信）、弹径 273；卵形头、锥形低阻尾翼；橄榄绿，头上一道黄带
    bomb(2220, 273, M.od, bands=(B(330, 50, M.yellow),))


@item('mk84')
def _():   # Mk 84：3.28 米、弹径 458；同一族、更粗；橄榄绿、两道黄带
    bomb(3280, 458, M.od, bands=(B(480, 60, M.yellow), B(600, 60, M.yellow)))


@item('b250')
def _():   # 250-2（中国老式 250 公斤炸弹）：约 1.6 米、弹径 325；钝卵形头、箱形尾（四片尾翼 + 一圈框）；深绿 △
    bomb(1600, 325, M.dkgreen, nose_len=380, tail='box', bands=(B(300, 40, M.yellow),))


@item('b2503')
def _():   # 250-3（中国低阻 250 公斤炸弹）：约 2.1 米、弹径 300；同 Mk 80 系列的低阻外形、锥形尾翼；灰绿 △
    bomb(2100, 300, M.ruBomb, bands=(B(330, 44, M.yellow),))


@item('fab500')
def _():   # FAB-500M-62：2.47 米、弹径 400；头上一圈弹道环、四片后掠尾翼；灰绿
    bomb(2470, 400, M.ruBomb, nose_len=520, ring_at=260, bands=(B(600, 40, M.yellow),))


@item('gbu12')
def _():   # GBU-12「宝石路」II（Mk 82 + 激光制导套件）：3.33 米、弹径 273；前面导引头（万向环 + 玻璃）、四片鸭翼，后面四片大弹出尾翼；橄榄绿
    L, d = 2220, 273
    bomb(L, d, M.od, nose_len=280, tail='none', fuze=False, bands=(B(330, 50, M.yellow),))
    paveway(L, d, M.od)


@item('gbu10')
def _():   # GBU-10「宝石路」II（Mk 84 + 激光制导套件，12-19 跟 F-117A 一起加的）：4.32 米、弹径 458；套件同 GBU-12 那套放大——导引头、四片鸭翼、
    #        后面四片大弹出尾翼；橄榄绿、两道黄带。弹体这一截 3.875 米（Mk 84 的战斗部 + 换下原来锥形尾翼的那段尾舱），前面导引头 0.445 米
    L, d = 3875, 458
    bomb(L, d, M.od, nose_len=520, tail='none', fuze=False, bands=(B(600, 60, M.yellow), B(720, 60, M.yellow)))
    paveway(L, d, M.od)


@item('gbu27')
def _():   # GBU-27「宝石路」III（BLU-109/B 钻地弹体 + 宝石路 III 导引段，专门给 F-117A 的弹舱做的）：4.24 米、弹径 370；
    #        细长的直筒弹体（锻钢壳，头是尖卵形）、一道黄带；前面一截跟弹体一样粗的导引段（适配环 + 导引头舱 + 一整颗玻璃罩——
    #        带云台的比例导引头，不是宝石路 II 那种风标）、四片大的十字控制舵（翼展约 0.9 米）；后面是宝石路 II 那种折叠尾翼
    #        （GBU-24 的大弹翼塞不进弹舱）。弹体 3.60 米、导引段 0.64 米
    L, d = 3600, 370
    r = d / 2
    bomb(L, d, M.od, nose_len=330, tail='none', fuze=False, bands=(B(420, 50, M.yellow),))
    xs = L
    # 导引段：一截锥形适配环套住弹头（从弹体那么粗收到导引段的粗细）、圆筒形的导引头舱、前面一颗玻璃罩
    lathe([(xs - 260, r * 1.0), (xs - 240, r * 1.02), (xs + 40, r * 0.74), (xs + 470, r * 0.74), (xs + 560, r * 0.62)], M.od, name='gcu')
    lathe([(xs + 560, r * 0.62), (xs + 575, r * 0.64), (xs + 590, r * 0.58), (xs + 590, 0)], M.dark, name='gimbal')
    lathe([(xs + 585, 0), (xs + 585, r * 0.56)] + [(xs + 585 + 55 * math.sin(i / 6 * math.pi / 2), r * 0.56 * math.cos(i / 6 * math.pi / 2)) for i in range(1, 7)],
          M.laser, name='lens')
    fins([(xs + 400, r * 0.74), (xs + 150, r * 0.74), (xs + 200, r * 2.4), (xs + 350, r * 2.4)], 8, M.od, rot0=45)
    fins([(L * 0.26, r * 0.7), (10, r * 0.58), (10, r * 2.5), (L * 0.19, r * 2.5)], 6, M.od, rot0=45)


@item('gbu31')
def _():   # GBU-31 / 32 / 38 联合直接攻击弹药（Mk 84 / 83 / 82 + 卫星制导尾翼套件、弹体边条）：橄榄绿，黄带
    L, d = 3000, 458
    bomb(L, d, M.od, tail='none', bands=(B(480, 60, M.yellow),))
    jdam_kit(L, d, M.od, tk=880)


@item('ls6')
def _():   # 雷石-6（500 公斤滑翔制导炸弹）：约 3.6 米、弹径 380；背上折叠的菱形弹翼、尾翼套件；浅灰 △
    L, d = 3000, 380
    r = d / 2
    bomb(L, d, M.cnGrey, tail='none', bands=(B(450, 50, M.yellow),))
    jdam_kit(L, d, M.cnGrey, tk=600)
    box((L * 0.5, 0, r + 22), (1900, 250, 16), M.cnGrey, name='wingfold')   # 折着的弹翼：背上一块（同弹体灰）
    box((L * 0.5, 0, r + 8), (420, 110, 18), M.dark, name='wingroot')


@item('gbu39')
def _():   # GBU-39 小直径炸弹：1.8 米、弹径 190（近似方截面）；背上折叠的菱形弹翼、尾部四片小舵；灰
    L, d = 1800, 190
    r = d / 2
    lathe([(0, 0), (0, r * 0.6), (180, r), (L - 420, r)] + nose_prof('ogive', L - 420, 420, r), M.usgrey, seg=40, name='body')
    fins([(260, r * 0.7), (10, r * 0.6), (30, r * 1.6), (180, r * 1.6)], 7, M.usgrey, rot0=45)
    box((L * 0.55, 0, r + 14), (1000, 170, 12), M.usgrey, name='wingfold')   # 背上折着的菱形弹翼（同弹体灰）
    box((L * 0.55, 0, r + 5), (300, 60, 14), M.dark, name='wingroot')
    band(L - 520, L - 490, r, M.yellow)


# ---- 火箭巢
@item('hydra')
def _():   # LAU-61 / LAU-3 十九管 70 毫米火箭巢（九头蛇 / FFAR 同一种巢）：1.68 米、直径 400；正面十九个管口；橄榄绿
    pod(1680, 400, M.od, (1, 6, 12))


@item('s8')
def _():   # B-8M1（B-8V20）二十管 80 毫米火箭巢：2.76 米、直径 520；前面一截收口的整流罩；铝灰
    pod(2760, 520, M.alu, (1, 7, 12), front_m=M.dark, nose_cone=0.22)


@item('fl90')
def _():   # 90-1 型 90 毫米火箭巢（十二管）：约 1.9 米、直径 450；深绿 △
    pod(1900, 450, M.dkgreen, (3, 9))


# ---- 副油箱
@item('tk800')
def _():   # 解放军 800 升副油箱：约 4.5 米、直径 600；尾部三片小安定面；浅灰
    tank(4500, 600, M.tank_lt, fins_n=3)


@item('tk370')
def _():   # 美军 370 加仑副油箱：约 4.9 米、直径 680；灰
    tank(4900, 680, M.tank_grey, fins_n=0)


@item('tkh')
def _():   # 直升机外挂油箱（解放军）：约 2.5 米、直径 600；深绿
    tank(2500, 600, M.dkgreen, fins_n=0, nose_ratio=0.3, tail_ratio=0.25)


@item('tk230')
def _():   # 230 加仑直升机外挂油箱（美军）：约 2.9 米、直径 630；橄榄绿
    tank(2900, 630, M.od, fins_n=0, nose_ratio=0.3, tail_ratio=0.25)


################################################################ 镜头、光、渲染
def cam_basis():
    """镜头在弹头前方（+X）、往右偏 YAW、往上抬 ELEV，看向弹体：返回 右、上、看的方向"""
    e, y = ELEV, YAW
    to_cam = Vector((math.cos(e) * math.cos(y), -math.cos(e) * math.sin(y), math.sin(e)))
    fwd = -to_cam
    right = fwd.cross(Vector((0, 0, 1))).normalized()
    up = right.cross(fwd).normalized()
    return right, up, fwd


def verts_world():
    for ob in bpy.context.scene.objects:
        if ob.type != 'MESH':
            continue
        mw = ob.matrix_world
        for v in ob.data.vertices:
            yield mw @ v.co


def area(name, loc, target, energy, size):
    l = bpy.data.lights.new(name, 'AREA')
    l.energy = energy
    l.shape = 'DISK'
    l.size = size
    ob = bpy.data.objects.new(name, l)
    ob.location = loc
    bpy.context.scene.collection.objects.link(ob)
    d = target - loc
    ob.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()
    return ob


def render(name, fn):
    s = reset()
    init_mats()
    fn()
    pts = list(verts_world())
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    size = (hi - lo).length
    right, up, fwd = cam_basis()
    # 透视：镜头离弹头 2.6 倍外形大小（尾翼看起来比弹头那一圈小一点，像真拍的），对准外形在画面上的中心、按投影后的外接圆定视场
    nose = Vector((hi.x, (lo.y + hi.y) / 2, (lo.z + hi.z) / 2))
    dist = float(opt.get('dist', 2.2)) * size
    aim = (lo + hi) / 2
    cam = bpy.data.cameras.new('Cam')
    cam.type = 'PERSP'
    cam.sensor_fit = 'HORIZONTAL'
    cam.sensor_width = 36.0
    cam.clip_start = 0.001
    cam.clip_end = 1000
    co = bpy.data.objects.new('Cam', cam)
    s.collection.objects.link(co)
    s.camera = co
    pos_cam = aim - fwd * dist
    for _ in range(3):   # 外接圆的中心对到画面正中：挪两三次瞄准点
        look = (aim - pos_cam).normalized()
        rt = look.cross(Vector((0, 0, 1))).normalized()
        upv = rt.cross(look).normalized()
        xs, ys = [], []
        for p in pts:
            q = p - pos_cam
            z = q.dot(look)
            xs.append(q.dot(rt) / z)
            ys.append(q.dot(upv) / z)
        cx, cy = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2
        aim = aim + (rt * cx + upv * cy) * (aim - pos_cam).length
    look = (aim - pos_cam).normalized()
    rt = look.cross(Vector((0, 0, 1))).normalized()
    upv = rt.cross(look).normalized()
    rad = 0.0
    for p in pts:
        q = p - pos_cam
        z = q.dot(look)
        rad = max(rad, math.hypot(q.dot(rt) / z, q.dot(upv) / z))
    half = rad / (FILL * 2)   # 帧宽的一半对应的 tan：外接圆半径 = FILL × 帧宽
    cam.lens = 18.0 / half
    rot = Matrix((rt, upv, -look)).transposed()
    co.matrix_world = Matrix.Translation(pos_cam) @ rot.to_4x4()
    if opt.get("debug"):
        print("DEBUG look", tuple(round(v, 3) for v in look), "pos", tuple(round(v, 3) for v in pos_cam), "aim", tuple(round(v, 3) for v in aim), "lo", tuple(lo), "hi", tuple(hi))
    # 光：都跟着镜头转——主光左上前、补光右前、轮廓光后上方（勾尾翼的边）、底下一盏很弱的反光
    c = aim
    k = size * size
    E = float(opt.get('exp', 1.0))
    area('Key', c + (-rt * 1.1 + upv * 1.2 - look * 1.0) * size, c, 60 * k * E, 2.4 * size)
    area('Fill', c + (rt * 1.4 - upv * 0.2 - look * 0.9) * size, c, 18 * k * E, 2.2 * size)
    area('Rim', c + (rt * 0.3 + upv * 1.1 + look * 1.3) * size, c, 42 * k * E, 1.0 * size)
    area('Bounce', c + (-upv * 1.4 - look * 0.4) * size, c, 6 * k * E, 1.6 * size)
    s.render.resolution_x = PX
    s.render.resolution_y = PX
    s.render.resolution_percentage = 100
    s.render.filepath = os.path.join(OUT, name + '.png')
    bpy.ops.render.render(write_still=True)
    _ = nose
    return dict(name=name, px=PX, rad=round(rad, 5))


def main():
    metaf = os.path.join(OUT, 'meta.json')
    meta = json.load(open(metaf)) if os.path.exists(metaf) else {}
    for nm, fn in ITEMS.items():
        if ONLY and nm not in ONLY:
            continue
        meta[nm] = render(nm, fn)
        print('STOREPIC', nm, json.dumps(meta[nm]))
        json.dump(meta, open(metaf, 'w'), indent=1, sort_keys=True)


main()
