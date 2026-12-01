# 发动机后段（尾喷口 + 加力筒里面）的精细模型 → Roblox 导入用的 models/air/aft.glb + 元数据 ImportedAir.m.aft
#   用户 12-01（给了一张战雷台风战斗机开加力的截图）：「然后发动机不要加那个红色的贴片了 非常出戏 你根据这个图片 然后也自己去找资源
#   看一下发动机内部的样子 这个你做了10次效果都不达标 你需要把他当成一个非常精细的建模去做」
#   用法（仓库根目录；两种跑法出来的 GLB 一样）：
#     blender -b --factory-startup -t 2 --python tools/models/aft_engine.py -- [输出 GLB] [元数据] [blend=存一份 .blend]
#     预览图：blender -b --factory-startup -t 2 --python tools/models/aft_render.py -- <aft.glb> <目录> [glow=0 冷车 / glow=7 开加力]
#     python3 -I tools/models/aft_engine.py [输出 GLB，默认 models/air/aft.glb] [元数据，默认 src/ReplicatedStorage/ImportedAir.lua]
#   全是程序算出来的（不用任何别人的模型、贴图），照公开照片自己建的：
#     EJ200（维基共享资源「Nozzle of EJ200 afterburning turbofan」「Afterburner Eurojet EJ200 … ILA Berlin 2016」、台风尾部照片）、
#     F100（「F100-IHI-100 / -220E turbofan engine afterburner inside view」）、F110（「F110-GE viewed through exhaust nozzle of an F-14」「F110 Ugello」）、
#     AL-31F、NK-25 / R-29 / R-25（「Kuznetsov NK-25 afterburner」「MiG-23 afterburner exhaust」）、J79；点着的样子照台风 / F-15 / F-16 / 苏-27 开加力的照片
#     和战雷官方「Firebirds」特效视频里 F-15E、苏-34 从后面看的画面。照着做的东西：
#     · 外调节片 12 片：带厚度，一片压一片（主片 + 压在下一片底下的副片），前头片与片之间露出楔形的暗缝，后缘收成一个个圆角的舌头（从后面看是锯齿边）
#     · 内调节片 12 片：收敛段 + 扩张段在喉道处折一个角，平板拼成十二边形的筒；片与片之间压着密封片（靠气流那一面，比主片高一层）；
#       每片后缘背面一个连杆支座（从后面看喷口边上一圈小方块）
#     · 外罩：贴着飞机原来的喷口往后接的一圈，后沿一道唇边盖住外调节片的铰链；里面一圈暗的衬圈（喷口偏转时不露缝）
#     · 加力筒：一节节搭接的隔热屏（每节后沿一道朝后的台阶，从后面看是一圈圈同心环）、靠近稳定器的一段多孔的防振屏、最里面的后墙
#     · 火焰稳定器：一圈 V 形槽（开口朝后）+ 往外 18 根、往里 9 根径向的短 V 形槽，支杆；前面一圈 18 根喷油杆和一圈环形油管
#     · 尾锥（顶上一个平台）、涡轮后支板 9 片、末级涡轮（44 片叶片 + 轮盘，游戏里跟着转速转）
#     · 烧红的零件（用户 12-01「加热里面的纹路其实是发动机出火的位置以及部件被烧红的位置造成的」；Neon 材质不认贴图，只认零件颜色 × 顶点色）：
#       贴着稳定器的槽（火就贴在槽后面烧：最亮）、尾锥（锥尖最热）、隔热屏（一圈圈暗红，每圈深浅不一样）各一层薄壳，各是各的块——
#       游戏里各给各的颜色和浓淡，只在开加力时淡入（AirModels.lua）；不烧时全透明，喷口里看到的是带贴图的金属件。
#       调节片内壁不另贴发光壳：游戏里喷口里放一盏橙色的灯，照亮真的那一面（近处亮、往喷口边暗下去）
#     · 热浪用的凹凸锥体（Haze，见下面「热浪」那段）：游戏里设成玻璃材质，折射背后的画面
#   坐标：飞机的模型坐标（X 右、Y 上、+Z 朝后＝喷口朝外），单位格（1 米 = 2.8 格）；原点在内调节片铰链那一圈的中心（同原来的 tvc.glb），
#     外罩半径 2.1 格（0.75 米），游戏里按每架飞机原来的喷口半径整体缩放。调节片照「停机 / 慢车」的开度（U_REF）建，每片记铰链点和轴，
#     游戏里按油门绕铰链转（内片转角和开度成正比，外片按表插值——它的后缘跟着内片的后缘走）
#   贴图：一张 1024 × 1024 的图集（底色 / 法线 / 粗糙度 + 金属度），全是这里用噪声、渐变、铆钉 / 孔的图案画出来的；发光内衬不带贴图、带顶点色
#   每块 MeshPart 叫 A_aft__<块名>；元数据 parts 里是块的中心、大小，aft = { 尺寸、开度表、每片的铰链、哪些块是发光内衬 / 跟着喷口偏 / 不偏的内芯 }
import json, math, os, re, struct, sys, zlib
import numpy as np

try:
    import bpy   # 在 Blender 里跑：另外建一套物体（好存 .blend、渲染预览图）
except ImportError:
    bpy = None

rad = math.radians
S = 2.8
KEY = 'aft'
N = 12                       # 调节片片数（内、外各 12）
PITCH = 2 * math.pi / N
R_S = 2.10                   # 外罩半径
Z_F = -0.42                  # 外罩前沿（贴着飞机原来的喷口出口）
A_H = 1.64                   # 内调节片铰链那条边离轴线多远（十二边形的边心距）
R_L = 1.68                   # 加力筒内径
L_C, L_D = 0.95, 2.20        # 收敛段、扩张段的长
PHI0, PHI1 = rad(23.0), rad(9.0)   # 收敛段往里收的角度：全关、全开
KINK = rad(24.0)             # 喉道处折的角（扩张段往外张的角 = KINK − 收敛角）
U_REF = 0.45                 # 建模用的开度（游戏里停机 / 慢车就是这个开度：机库里凑近看的就是它）
Z_OH, R_OH = 0.30, 2.03      # 外调节片铰链（外表面那条线）
T_O0, T_O1 = 0.06, 0.035     # 外调节片的厚度：铰链处、后缘
T_F, T_SEAL = 0.05, 0.03     # 内调节片、密封片的厚度
TIP_CLR, TIP_AFT = 0.03, 0.10   # 外片后缘：里面离内片的角多远、比内片多伸出去多少
C15, S15 = math.cos(PITCH / 2), math.sin(PITCH / 2)
# 内芯（不跟着喷口偏）各站位的 z（原点往前是负的）
Z_LIP, Z_LOUV, Z_PERF, Z_FH, Z_SPRAY, Z_STRUT0, Z_STRUT1, Z_TURB, Z_BACK = -0.08, -1.75, -2.60, -2.05, -2.50, -2.86, -2.46, -3.00, -3.18
R_FH = 1.02                  # 稳定器那圈 V 形槽的半径

ATLAS = 1024
PAD = 3


def kin(u):
    """开度 u（0 全关～1 全开）时的样子：收敛角、扩张角、喉道 / 出口的边心距和 z、外片的角度"""
    phi = PHI0 + (PHI1 - PHI0) * u
    de = KINK - phi
    at, zt = A_H - L_C * math.sin(phi), L_C * math.cos(phi)
    ae, ze = at + L_D * math.sin(de), zt + L_D * math.cos(de)
    rtip = ae / C15 + TIP_CLR + T_O1           # 外片后缘外表面
    ztip = ze + TIP_AFT
    psi = math.atan2(rtip - R_OH, ztip - Z_OH)
    return dict(phi=phi, de=de, at=at, zt=zt, ae=ae, ze=ze, rtip=rtip, ztip=ztip, psi=psi, lo=math.hypot(rtip - R_OH, ztip - Z_OH))


K0 = kin(U_REF)
L_O = K0['lo']               # 外调节片的长（铰链到后缘）


def er(th):
    return np.array([math.sin(th), math.cos(th), 0.0])


def et(th):
    return np.array([math.cos(th), -math.sin(th), 0.0])


EZ = np.array([0.0, 0.0, 1.0])


def cyl(rho, th, z):
    return np.array([rho * math.sin(th), rho * math.cos(th), z])


# ---------------------------------------------------------------- 图集上的格子（像素；左上角原点）
class Tile:
    def __init__(self, x, y, w, h):
        self.x, self.y, self.w, self.h = x, y, w, h

    def uv(self, u, v):
        return ((self.x + PAD + min(max(u, 0.0), 1.0) * (self.w - 2 * PAD)) / ATLAS, (self.y + PAD + min(max(v, 0.0), 1.0) * (self.h - 2 * PAD)) / ATLAS)


TILES = {
    'liner0': Tile(0, 0, 132, 512), 'liner1': Tile(132, 0, 132, 512), 'liner2': Tile(264, 0, 132, 512), 'liner3': Tile(396, 0, 132, 512),
    'of0': Tile(528, 0, 176, 448), 'of1': Tile(704, 0, 176, 448), 'ofin': Tile(880, 0, 64, 448), 'ipback': Tile(944, 0, 64, 448),
    'ipd0': Tile(0, 512, 144, 352), 'ipd1': Tile(144, 512, 144, 352), 'seal': Tile(288, 512, 96, 352),
    'ipc': Tile(384, 512, 144, 152), 'sealc': Tile(528, 512, 64, 152),
    'shroud': Tile(384, 672, 176, 128), 'shin': Tile(560, 672, 64, 128),
    'fh': Tile(624, 512, 128, 256), 'cone': Tile(752, 512, 128, 192), 'back': Tile(880, 512, 128, 128), 'disc': Tile(880, 640, 128, 128),
    'blade': Tile(752, 704, 64, 128), 'strut': Tile(816, 704, 64, 128), 'steel': Tile(624, 768, 64, 64), 'lip': Tile(688, 768, 64, 64),
    'bracket': Tile(384, 800, 64, 64), 'bar': Tile(448, 800, 64, 64),
}


# ---------------------------------------------------------------- 网格
class Mesh:
    def __init__(self, name, group, kind, glow=False):
        self.name, self.group, self.kind, self.glow = name, group, kind, glow
        self.P, self.Nn, self.UV, self.C, self.I = [], [], [], [], []
        self.hinge = None   # (点, 轴)：绕它正转是往外张

    def vert(self, p, n, uv, c=None):
        self.P.append(np.asarray(p, float))
        self.Nn.append(np.asarray(n, float))
        self.UV.append(uv)
        self.C.append((1.0, 1.0, 1.0) if c is None else c)
        return len(self.P) - 1

    @staticmethod
    def _want(want, c):
        return np.asarray(want(c) if callable(want) else want, float)

    def quad(self, pts, uvs, want, cols=None):
        """平的四边形（四个角按圈的顺序给）：面的朝向照 want（向量或 中心 → 向量），顶点顺序自动调"""
        p = [np.asarray(q, float) for q in pts]
        n = np.cross(p[1] - p[0], p[3] - p[0])
        if np.linalg.norm(n) < 1e-10:
            n = np.cross(p[2] - p[1], p[3] - p[1])
        ln = np.linalg.norm(n)
        if ln < 1e-12:
            return
        n = n / ln
        order = [0, 1, 2, 3]
        if n @ self._want(want, sum(p) / 4) < 0:
            order, n = [0, 3, 2, 1], -n
        ids = [self.vert(p[i], n, uvs[i], None if cols is None else cols[i]) for i in order]
        self.I += [ids[0], ids[1], ids[2], ids[0], ids[2], ids[3]]

    def tri(self, pts, uvs, want, cols=None):
        p = [np.asarray(q, float) for q in pts]
        n = np.cross(p[1] - p[0], p[2] - p[0])
        ln = np.linalg.norm(n)
        if ln < 1e-12:
            return
        n = n / ln
        order = [0, 1, 2]
        if n @ self._want(want, sum(p) / 3) < 0:
            order, n = [0, 2, 1], -n
        self.I += [self.vert(p[i], n, uvs[i], None if cols is None else cols[i]) for i in order]

    def grid(self, P, UV, want, C=None, closed=False, Nrm=None):
        """一张网（ni × nj 个点）：法线按相邻的面平均（光滑）；closed：第一列和最后一列是同一圈（法线接上）"""
        P = np.asarray(P, float)
        ni, nj = P.shape[0], P.shape[1]
        fn = np.zeros((ni - 1, nj - 1, 3))
        for i in range(ni - 1):
            for j in range(nj - 1):
                a, b, c, d = P[i, j], P[i + 1, j], P[i + 1, j + 1], P[i, j + 1]
                n = np.cross(c - a, d - b)
                ln = np.linalg.norm(n)
                fn[i, j] = n / ln if ln > 1e-12 else 0
        # 朝向：挑一个不退化的面和 want 比
        flip = False
        for i in range(ni - 1):
            for j in range(nj - 1):
                if np.linalg.norm(fn[i, j]) > 0.5:
                    ctr = (P[i, j] + P[i + 1, j] + P[i + 1, j + 1] + P[i, j + 1]) / 4
                    flip = fn[i, j] @ self._want(want, ctr) < 0
                    break
            else:
                continue
            break
        if flip:
            fn = -fn
        if Nrm is None:
            vn = np.zeros((ni, nj, 3))
            for i in range(ni - 1):
                for j in range(nj - 1):
                    for (a, b) in ((i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)):
                        vn[a, b] += fn[i, j]
            if closed:
                vn[0] = vn[-1] = vn[0] + vn[-1]
            ln = np.linalg.norm(vn, axis=2, keepdims=True)
            vn = vn / np.maximum(ln, 1e-12)
        else:
            vn = np.asarray(Nrm, float)
        ids = [[self.vert(P[i, j], vn[i, j], UV[i][j], None if C is None else C[i][j]) for j in range(nj)] for i in range(ni)]
        for i in range(ni - 1):
            for j in range(nj - 1):
                if np.linalg.norm(fn[i, j]) < 0.5:
                    continue
                a, b, c, d = ids[i][j], ids[i + 1][j], ids[i + 1][j + 1], ids[i][j + 1]
                self.I += [a, d, c, a, c, b] if flip else [a, b, c, a, c, d]

    def box(self, c, ax, hs, tile, want_out=True):
        """长方体：中心 c，三条轴 ax（3 × 3，每行一条单位向量），半长 hs"""
        c, ax = np.asarray(c, float), np.asarray(ax, float)
        for a in range(3):
            b, d = (a + 1) % 3, (a + 2) % 3
            for sg in (-1, 1):
                o = c + ax[a] * hs[a] * sg
                pts = [o - ax[b] * hs[b] - ax[d] * hs[d], o + ax[b] * hs[b] - ax[d] * hs[d], o + ax[b] * hs[b] + ax[d] * hs[d], o - ax[b] * hs[b] + ax[d] * hs[d]]
                self.quad(pts, [tile.uv(0, 0), tile.uv(1, 0), tile.uv(1, 1), tile.uv(0, 1)], ax[a] * sg)

    def arrays(self):
        P = np.array(self.P, float)
        return P, np.array(self.Nn, float), np.array(self.UV, float), np.array(self.C, float), np.array(self.I, np.int64).reshape(-1, 3)

    def tris(self):
        return len(self.I) // 3

    def check(self):
        """每个三角形的几何法线和顶点法线同一边（朝向没反）"""
        P, Nn, _, _, I = self.arrays()
        g = np.cross(P[I[:, 1]] - P[I[:, 0]], P[I[:, 2]] - P[I[:, 0]])
        d = (g * (Nn[I[:, 0]] + Nn[I[:, 1]] + Nn[I[:, 2]])).sum(1)
        return int((d < -1e-9).sum())


def toward_axis(c):
    return np.array([-c[0], -c[1], 0.0])


def from_axis(c):
    return np.array([c[0], c[1], 0.0])


AFT, FWD = EZ, -EZ


def hash01(*k):
    """确定的伪随机数 0～1（每次生成的模型一样）"""
    h = 2166136261
    for x in k:
        for b in struct.pack('<d', float(x)):
            h = ((h ^ b) * 16777619) & 0xFFFFFFFF
    h ^= h >> 15
    h = (h * 2246822519) & 0xFFFFFFFF
    h ^= h >> 13
    return (h & 0xFFFFFF) / float(0x1000000)


# ---------------------------------------------------------------- 外调节片
def of_point(th, xa, s, h, psi):
    """外片上的一点：th 这一片正中的方位，xa 沿表面横着的弧长，s 从铰链往后多远，h 离外表面多高（往里是负的）"""
    rho0 = R_OH + s * math.sin(psi)
    rho = rho0 + h * math.cos(psi)
    z = Z_OH + s * math.cos(psi) - h * math.sin(psi)
    return cyl(rho, th + xa / max(rho0, 0.3), z)


def of_halfwidth(s):
    L1 = L_O - 0.30
    if s <= L1:
        return 0.44 + (0.40 - 0.44) * s / L1
    t = (s - L1) / (L_O - L1)
    return 0.40 - (0.40 - 0.25) * (t ** 1.6)   # 后缘收成圆角的舌头


def build_outer_flap(k):
    th, psi = k * PITCH, K0['psi']
    m = Mesh('OF%02d_1' % (k + 1), 'OF%02d' % (k + 1), 'out')
    tile = TILES['of%d' % (k % 2)]
    L1 = L_O - 0.30
    ss = [0.0, 0.34, 0.86, 1.40, 1.94, L1, L1 + 0.10, L1 + 0.19, L1 + 0.26, L_O]
    fx = [-1.0, -0.5, 0.0, 0.5, 1.0]
    thick = lambda s: T_O0 + (T_O1 - T_O0) * s / L_O
    WREF = 0.46
    top = [[of_point(th, f * of_halfwidth(s), s, 0.0, psi) for f in fx] for s in ss]
    uvt = [[tile.uv(0.5 + f * of_halfwidth(s) / (2 * WREF), s / L_O) for f in fx] for s in ss]
    m.grid(top, uvt, from_axis)
    tin = TILES['ofin']
    bot = [[of_point(th, f * of_halfwidth(s), s, -thick(s), psi) for f in fx] for s in ss]
    m.grid(bot, [[tin.uv(0.5 + f * 0.45, s / L_O) for f in fx] for s in ss], toward_axis)
    for i in range(len(ss) - 1):   # 两条侧边
        for sg in (-1, 1):
            a, b = ss[i], ss[i + 1]
            pts = [of_point(th, sg * of_halfwidth(a), a, 0.0, psi), of_point(th, sg * of_halfwidth(b), b, 0.0, psi),
                   of_point(th, sg * of_halfwidth(b), b, -thick(b), psi), of_point(th, sg * of_halfwidth(a), a, -thick(a), psi)]
            m.quad(pts, [tin.uv(0.05, a / L_O), tin.uv(0.05, b / L_O), tin.uv(0.2, b / L_O), tin.uv(0.2, a / L_O)], et(th) * sg)
    for j in range(len(fx) - 1):   # 后缘的端面、铰链那头的端面
        for (s, want) in ((L_O, AFT), (0.0, FWD)):
            a, b = fx[j] * of_halfwidth(s), fx[j + 1] * of_halfwidth(s)
            pts = [of_point(th, a, s, 0.0, psi), of_point(th, b, s, 0.0, psi), of_point(th, b, s, -thick(s), psi), of_point(th, a, s, -thick(s), psi)]
            m.quad(pts, [tin.uv(0.05, 0.98), tin.uv(0.2, 0.98), tin.uv(0.2, 1.0), tin.uv(0.05, 1.0)], want)
    # 副片：压在下一片（+ 方位那边）底下的一条，张开时露出来
    sl = [0.04, 0.60, 1.30, 1.95, L1 - 0.04]
    ext = lambda s: 0.10 + 0.36 * s / L1
    H_S, T_S = -0.045, 0.028
    for (h, want, tl, u0, u1) in ((H_S, from_axis, tin, 0.66, 0.98), (H_S - T_S, toward_axis, tin, 0.3, 0.6)):
        g = [[of_point(th, of_halfwidth(s) - 0.06 + f * (ext(s) + 0.06), s, h, psi) for f in (0.0, 0.5, 1.0)] for s in sl]
        m.grid(g, [[tl.uv(u0 + (u1 - u0) * f, s / L_O) for f in (0.0, 0.5, 1.0)] for s in sl], want)
    for i in range(len(sl) - 1):   # 副片的外边
        a, b = sl[i], sl[i + 1]
        pts = [of_point(th, of_halfwidth(a) + ext(a), a, H_S, psi), of_point(th, of_halfwidth(b) + ext(b), b, H_S, psi),
               of_point(th, of_halfwidth(b) + ext(b), b, H_S - T_S, psi), of_point(th, of_halfwidth(a) + ext(a), a, H_S - T_S, psi)]
        m.quad(pts, [tin.uv(0.3, a / L_O), tin.uv(0.3, b / L_O), tin.uv(0.4, b / L_O), tin.uv(0.4, a / L_O)], et(th))
    s = sl[-1]   # 副片的后端面
    pts = [of_point(th, of_halfwidth(s) - 0.06, s, H_S, psi), of_point(th, of_halfwidth(s) + ext(s), s, H_S, psi),
           of_point(th, of_halfwidth(s) + ext(s), s, H_S - T_S, psi), of_point(th, of_halfwidth(s) - 0.06, s, H_S - T_S, psi)]
    m.quad(pts, [tin.uv(0.3, 0.9), tin.uv(0.4, 0.9), tin.uv(0.4, 0.92), tin.uv(0.3, 0.92)], AFT)
    m.hinge = (cyl(R_OH - T_O0 * 0.5, th, Z_OH), -et(th))
    return m


# ---------------------------------------------------------------- 内调节片（收敛段 + 扩张段 + 密封片 + 后缘支座）
def ip_frames(k_or_th, K):
    """这一片的局部坐标：返回 (局部点 → 模型坐标的函数, 各站位)"""
    th = k_or_th
    M = np.stack([et(th), er(th), EZ], axis=1)
    phi, de = K['phi'], K['de']
    cdir = np.array([0.0, -math.sin(phi), math.cos(phi)])
    ddir = np.array([0.0, math.sin(de), math.cos(de)])
    nc = np.array([0.0, -math.cos(phi), -math.sin(phi)])   # 靠气流那一面的法线
    nd = np.array([0.0, -math.cos(de), math.sin(de)])
    T = cdir * L_C
    E = T + ddir * L_D
    to = lambda p: M @ (np.asarray(p, float) + np.array([0.0, A_H, 0.0]))
    return to, M, cdir, ddir, nc, nd, T, E


HW_H, HW_T, HW_E = 0.44, 0.35, 0.355    # 内片的半宽：铰链、喉道、后缘


def build_inner_petal(k):
    th = k * PITCH
    to, M, cdir, ddir, nc, nd, T, E = ip_frames(th, K0)
    m = Mesh('IP%02d_1' % (k + 1), 'IP%02d' % (k + 1), 'in')
    X = np.array([1.0, 0.0, 0.0])
    wn = lambda v: (lambda c, v=v: M @ v)
    tc, td, tb = TILES['ipc'], TILES['ipd%d' % (k % 2)], TILES['ipback']
    # 收敛段：靠气流的面、背面
    nsc = 2
    for i in range(nsc):
        f0, f1 = i / nsc, (i + 1) / nsc
        w0, w1 = HW_H + (HW_T - HW_H) * f0, HW_H + (HW_T - HW_H) * f1
        p = [cdir * L_C * f0 - X * w0, cdir * L_C * f0 + X * w0, cdir * L_C * f1 + X * w1, cdir * L_C * f1 - X * w1]
        m.quad([to(q) for q in p], [tc.uv(0.5 - w0 / 0.9, f0), tc.uv(0.5 + w0 / 0.9, f0), tc.uv(0.5 + w1 / 0.9, f1), tc.uv(0.5 - w1 / 0.9, f1)], wn(nc))
        m.quad([to(q - nc * T_F) for q in p], [tb.uv(0.1, f0 * 0.3), tb.uv(0.9, f0 * 0.3), tb.uv(0.9, f1 * 0.3), tb.uv(0.1, f1 * 0.3)], wn(-nc))
    # 扩张段
    nsd = 4
    for i in range(nsd):
        f0, f1 = i / nsd, (i + 1) / nsd
        w0, w1 = HW_T + (HW_E - HW_T) * f0, HW_T + (HW_E - HW_T) * f1
        p = [T + ddir * L_D * f0 - X * w0, T + ddir * L_D * f0 + X * w0, T + ddir * L_D * f1 + X * w1, T + ddir * L_D * f1 - X * w1]
        m.quad([to(q) for q in p], [td.uv(0.5 - w0 / 0.74, f0), td.uv(0.5 + w0 / 0.74, f0), td.uv(0.5 + w1 / 0.74, f1), td.uv(0.5 - w1 / 0.74, f1)], wn(nd))
        m.quad([to(q - nd * T_F) for q in p], [tb.uv(0.1, 0.3 + f0 * 0.7), tb.uv(0.9, 0.3 + f0 * 0.7), tb.uv(0.9, 0.3 + f1 * 0.7), tb.uv(0.1, 0.3 + f1 * 0.7)], wn(-nd))
    # 侧边、后缘端面
    for sg in (-1, 1):
        for (a, b, wa, wb, n) in ((np.zeros(3), T, HW_H, HW_T, nc), (T, E, HW_T, HW_E, nd)):
            p = [a + X * wa * sg, b + X * wb * sg, b + X * wb * sg - n * T_F, a + X * wa * sg - n * T_F]
            m.quad([to(q) for q in p], [tb.uv(0.02, 0.0), tb.uv(0.02, 1.0), tb.uv(0.08, 1.0), tb.uv(0.08, 0.0)], wn(X * sg))
    p = [E - X * HW_E, E + X * HW_E, E + X * HW_E - nd * T_F, E - X * HW_E - nd * T_F]
    m.quad([to(q) for q in p], [tb.uv(0.1, 0.97), tb.uv(0.9, 0.97), tb.uv(0.9, 1.0), tb.uv(0.1, 1.0)], wn(ddir))
    # 密封片：摆在这一片和下一片（+ 方位）之间那条缝的角平分面上，压在两片靠气流的那一面
    seal_faces(m, th, K0, 0.0, True)
    # 后缘背面的连杆支座（从后面看喷口边上一圈小方块）
    c = E - ddir * 0.20 - nd * (T_F + 0.05)
    m.box(to(c), np.stack([M @ X, M @ (-nd), M @ ddir]), (0.13, 0.05, 0.17), TILES['bracket'])
    m.box(to(c - ddir * 0.02 - nd * 0.07), np.stack([M @ X, M @ (-nd), M @ ddir]), (0.045, 0.045, 0.05), TILES['bracket'])
    m.hinge = (er(th) * A_H, -et(th))
    return m


def seal_stations(th, K):
    """密封片四个站位（铰链、喉道、后缘前一点）：(中心点, 往下一片那边的方向, 这一站的 (往本片伸多宽, 往下一片伸多宽), 面的法线)"""
    tb = th + PITCH / 2
    eb, tbv = er(tb), et(tb)
    out = []
    for (a, z, hw, wk, wk1) in ((A_H, 0.0, HW_H, 0.03, 0.03), (K['at'], K['zt'], HW_T, 0.12, 0.21), (K['ae'], K['ze'], HW_E, 0.22, 0.41)):
        rho = hw * S15 + a * C15 - 0.035
        out.append((eb * rho + EZ * z, tbv, wk, wk1))
    return out, eb


def seal_faces(m, th, K, lift, with_edges, cols=None, nseg=(2, 4), tiles=None):
    st, eb = seal_stations(th, K)
    tl = tiles or (TILES['sealc'], TILES['seal'])
    for part in (0, 1):
        (c0, tv, a0, b0), (c1, _, a1, b1) = st[part], st[part + 1]
        if part == 1:   # 扩张段的密封片比主片短一点
            c1, a1, b1 = c0 + (c1 - c0) * 0.97, a0 + (a1 - a0) * 0.97, b0 + (b1 - b0) * 0.97
        d = (c1 - c0) / np.linalg.norm(c1 - c0)
        n_in = -np.cross(tv, d)
        if n_in @ eb > 0:
            n_in = -n_in
        ns = nseg[part]
        for i in range(ns):
            f0, f1 = i / ns, (i + 1) / ns
            p = []
            for (f, sg) in ((f0, -1), (f0, 1), (f1, 1), (f1, -1)):
                c = c0 + (c1 - c0) * f
                w = (a0 + (a1 - a0) * f) if sg < 0 else (b0 + (b1 - b0) * f)
                p.append(c + tv * w * sg + n_in * lift)
            uv = [tl[part].uv(0.0, f0), tl[part].uv(1.0, f0), tl[part].uv(1.0, f1), tl[part].uv(0.0, f1)]
            cc = None if cols is None else [cols(part, f0, -1), cols(part, f0, 1), cols(part, f1, 1), cols(part, f1, -1)]
            m.quad(p, uv, n_in, cc)
            if with_edges:
                tb_ = TILES['ipback']
                for sg in (-1, 1):
                    q0 = c0 + (c1 - c0) * f0 + tv * ((a0 + (a1 - a0) * f0) if sg < 0 else (b0 + (b1 - b0) * f0)) * sg
                    q1 = c0 + (c1 - c0) * f1 + tv * ((a0 + (a1 - a0) * f1) if sg < 0 else (b0 + (b1 - b0) * f1)) * sg
                    m.quad([q0, q1, q1 - n_in * T_SEAL, q0 - n_in * T_SEAL], [tb_.uv(0.92, f0), tb_.uv(0.92, f1), tb_.uv(0.98, f1), tb_.uv(0.98, f0)], tv * sg)
        if with_edges and part == 1:
            q0, q1 = c1 - tv * a1, c1 + tv * b1
            m.quad([q0, q1, q1 - n_in * T_SEAL, q0 - n_in * T_SEAL], [TILES['ipback'].uv(0.92, 0.97), TILES['ipback'].uv(0.98, 0.97), TILES['ipback'].uv(0.98, 1.0), TILES['ipback'].uv(0.92, 1.0)], d)


# ---------------------------------------------------------------- 发光内衬的顶点色
# ---------------------------------------------------------------- 回转面（一圈 12 段，每段 4 格，贴图每段重复）
def revolve(m, prof, want, tile_of, vmap, cols=None, nseg=4, crease=35.0):
    """prof：[(z, r), …] 母线；tile_of(k) 第 k 段用哪个格子；vmap(i) 母线第 i 个点在贴图上的 v；每段单独一张网（贴图在段边上断开）。
    母线上拐得急的地方（超过 crease 度）断开成硬棱，别的地方法线是光滑的"""
    n = len(prof)
    runs, start = [], 0
    for i in range(1, n - 1):
        a, b, c = prof[i - 1], prof[i], prof[i + 1]
        v0, v1 = (b[0] - a[0], b[1] - a[1]), (c[0] - b[0], c[1] - b[1])
        l0, l1 = math.hypot(*v0), math.hypot(*v1)
        if l0 < 1e-9 or l1 < 1e-9 or (v0[0] * v1[0] + v0[1] * v1[1]) / (l0 * l1) < math.cos(rad(crease)):
            runs.append((start, i))
            start = i
    runs.append((start, n - 1))
    for (i0, i1) in runs:
        ids = list(range(i0, i1 + 1))
        if len(ids) < 2 or math.hypot(prof[i1][0] - prof[i0][0], prof[i1][1] - prof[i0][1]) < 1e-9:
            continue
        for k in range(N):
            tl = tile_of(k)
            P = [[cyl(prof[i][1], (k - 0.5 + f / nseg) * PITCH, prof[i][0]) for f in range(nseg + 1)] for i in ids]
            UV = [[tl.uv(f / nseg, vmap(i)) for f in range(nseg + 1)] for i in ids]
            C = None if cols is None else [[cols(i, k + f / nseg - 0.5) for f in range(nseg + 1)] for i in ids]
            # 法线：解析的（母线的法向转到这个方位），段和段之间接得上
            Nrm = np.zeros((len(ids), nseg + 1, 3))
            for q, i in enumerate(ids):
                a, b = prof[max(i - 1, i0)], prof[min(i + 1, i1)]
                dz, dr = b[0] - a[0], b[1] - a[1]
                ln = math.hypot(dz, dr) or 1.0
                nz, nr = -dr / ln, dz / ln          # 往外（r 大的那边）
                for f in range(nseg + 1):
                    Nrm[q, f] = er((k - 0.5 + f / nseg) * PITCH) * nr + EZ * nz
            ctr = cyl((prof[i0][1] + prof[i0 + 1][1]) / 2, k * PITCH, (prof[i0][0] + prof[i0 + 1][0]) / 2)
            if Nrm[0, nseg // 2] @ Mesh._want(want, ctr) < 0:
                Nrm = -Nrm
            m.grid(P, UV, want, C=C, Nrm=Nrm)


def ring_face(m, z, r0, r1, want, tile, cols=None, nseg=4):
    """一圈环形的平面（z 处，半径 r0～r1）"""
    for k in range(N):
        P = [[cyl(r, (k - 0.5 + f / nseg) * PITCH, z) for f in range(nseg + 1)] for r in (r0, r1)]
        UV = [[tile.uv(f / nseg, v) for f in range(nseg + 1)] for v in (0.0, 1.0)]
        C = None if cols is None else [[cols(r, k + f / nseg - 0.5) for f in range(nseg + 1)] for r in (r0, r1)]
        m.grid(P, UV, want, C=C)


def build_shroud():
    m = Mesh('Shroud_1', 'Shroud', 'noz')
    ts, ti = TILES['shroud'], TILES['shin']
    outer = [(Z_F, R_S), (-0.20, R_S), (0.06, R_S), (0.22, R_S - 0.012), (0.36, R_S - 0.03), (0.44, R_S - 0.055)]
    revolve(m, outer, from_axis, lambda k: ts, lambda i: i / (len(outer) - 1))
    lip_in = R_OH + 0.015
    ring_face(m, 0.44, lip_in, R_S - 0.055, AFT, TILES['lip'])                       # 唇边的端面
    revolve(m, [(0.44, lip_in), (0.26, lip_in), (0.20, R_OH - 0.03)], toward_axis, lambda k: ti, lambda i: i / 2)   # 唇边里面
    revolve(m, [(0.20, R_OH - 0.03), (0.10, 1.90), (0.04, 1.76)], lambda c: toward_axis(c) + AFT * 2, lambda k: ti, lambda i: i / 2)   # 衬圈后沿斜上去，封住外片里面
    revolve(m, [(0.04, 1.76), (-0.20, 1.76), (Z_F, 1.76)], toward_axis, lambda k: ti, lambda i: i / 2)   # 衬圈（喷口偏转时不露缝）
    ring_face(m, Z_F, 1.76, R_S, FWD, ti)                                             # 前端面
    # 每片外调节片铰链上一个小整流包（外罩后沿一圈 12 个）
    for k in range(N):
        th = k * PITCH
        c = cyl(R_S - 0.012, th, 0.27)
        m.box(c, np.stack([et(th), er(th), EZ]), (0.20, 0.026, 0.13), TILES['bracket'])
    return m


# ---------------------------------------------------------------- 内芯：加力筒、稳定器、喷油杆、尾锥、支板、涡轮
#   12-01 用户看了第一版的预览：「小件不够细节」「你看你那边的参考图吧你哪个更精致」——照参考照片（EJ200 / F100 / F110 加力筒里面）重做：
#   · 加力筒：18 圈波纹隔热屏（每圈靠气流的面朝后斜着，从后面看是一圈压一圈的同心环，圈口一道磨亮的棱），往里一段多孔的防振屏、三道加强箍
#   · 火焰稳定器：一圈带厚度的 V 形槽（外皮、内皮、两条唇边）+ 18 根往外、9 根往里的径向 V 形槽（越往头上越窄，头上封板、一颗销钉），
#     里面再一圈小的值班稳定器；18 根支杆带两头的耳片；点火电嘴
#   · 喷油杆 18 根（根上六角接头、杆上三个喷嘴）+ 一圈环形油管和 18 个三通
#   · 尾锥：36 边、圆头，锥底一圈法兰和 18 颗螺栓；涡轮后支板 12 片（翼型截面，顺着旋流斜着）；末级涡轮 64 片叶片 + 轮盘 12 颗螺栓
#   开加力时的样子（用户 12-01「加热里面的纹路其实是发动机出火的位置以及部件被烧红的位置造成的」）：不再是一整层发光的壳——
#   · 烧红的零件各是各的块、各有各的颜色和浓淡（元数据 hot：稳定器的槽里最亮、尾锥暗橙、筒壁一圈圈暗红、调节片内壁最淡）
#   · 火长在槽后面：元数据 fire 给出每道槽的位置（圈：半径、z；辐条：两头），游戏里（AirModels.lua）顺着它们摆柔边的火带
NS = 3            # 回转面一段（30°）分几格：一圈 36 边
N_LOUV = 18       # 隔热屏几圈
H_LOUV = 0.036    # 每圈前沿比筒壁往里收多少
N_OUT, N_IN = 18, 9          # 稳定器往外、往里的径向槽
GUT = dict(W=0.125, DEP=0.23, T=0.014)   # 稳定器那一圈槽：半宽、深、板厚
R_PILOT = 0.50               # 值班稳定器那一圈的半径
N_STRUT, N_BLADE = 12, 64


def unit(v):
    v = np.asarray(v, float)
    n = np.linalg.norm(v)
    return v / n if n > 1e-12 else v


def perp(d):
    u = np.cross(d, EZ)
    if np.linalg.norm(u) < 1e-6:
        u = np.cross(d, np.array([1.0, 0.0, 0.0]))
    u = unit(u)
    return u, np.cross(d, u)


def rod(m, a, b, rr, tile, sides=6, r1=None):
    """一根圆杆（a → b，半径 rr；r1 给了就是锥的：b 那头的半径）"""
    a, b = np.asarray(a, float), np.asarray(b, float)
    d = unit(b - a)
    u, v = perp(d)
    P, UV, Nr = [], [], []
    for (q, vv, r) in ((a, 0.0, rr), (b, 1.0, rr if r1 is None else r1)):
        P.append([q + (u * math.cos(2 * math.pi * i / sides) + v * math.sin(2 * math.pi * i / sides)) * r for i in range(sides + 1)])
        Nr.append([u * math.cos(2 * math.pi * i / sides) + v * math.sin(2 * math.pi * i / sides) for i in range(sides + 1)])
        UV.append([tile.uv(i / sides, vv) for i in range(sides + 1)])
    mid = (a + b) / 2
    m.grid(P, UV, lambda c: c - mid - d * ((c - mid) @ d), Nrm=Nr)


def bolt(m, c, axis, r, h, tile):
    """六角螺栓头：底面中心 c，沿 axis 伸出 h，外接圆半径 r"""
    c, axis = np.asarray(c, float), unit(axis)
    u, v = perp(axis)
    ring = [(u * math.cos(i * math.pi / 3) + v * math.sin(i * math.pi / 3)) * r for i in range(6)]
    for i in range(6):
        a, b = ring[i], ring[(i + 1) % 6]
        m.quad([c + a, c + b, c + b + axis * h, c + a + axis * h], [tile.uv(0.1, 0.1), tile.uv(0.9, 0.1), tile.uv(0.9, 0.3), tile.uv(0.1, 0.3)], a + b)
    top = [c + q + axis * h for q in ring]
    uvs = [tile.uv(0.5 + 0.4 * math.cos(i * math.pi / 3), 0.5 + 0.4 * math.sin(i * math.pi / 3)) for i in range(6)]
    m.quad([top[0], top[1], top[2], top[3]], [uvs[0], uvs[1], uvs[2], uvs[3]], axis)
    m.quad([top[0], top[3], top[4], top[5]], [uvs[0], uvs[3], uvs[4], uvs[5]], axis)


def liner_tile(k):
    return TILES['liner%d' % (k % 4)]


def liner_v(z):
    return (0.02 - z) / (0.02 - Z_BACK)


def build_liner():
    m = Mesh('Liner_1', 'Liner', 'core')
    # 调节片铰链上的一圈压环
    revolve(m, [(0.02, 1.585), (Z_LIP, 1.585)], toward_axis, liner_tile, lambda i: liner_v((0.02, Z_LIP)[i]), nseg=NS)
    # 波纹隔热屏：每圈后沿贴着筒壁、往前收进去 H_LOUV（靠气流的面朝后：从后面看得见），圈口一小段平的；
    #   圈和圈之间朝前的那道台阶从后面永远看不见，不做（省一千多个三角形）
    ln = (Z_LIP - Z_LOUV) / N_LOUV
    for i in range(N_LOUV):
        z1 = Z_LIP - i * ln
        z0 = z1 - ln
        prof = [(z1, R_L), (z0 + 0.016, R_L - H_LOUV), (z0, R_L - H_LOUV - 0.003)]
        zs = [p[0] for p in prof]
        revolve(m, prof, toward_axis, liner_tile, lambda j, zs=zs: liner_v(zs[j]), nseg=NS, crease=60.0)
    # 多孔的防振屏（稳定器那一段）、最里面涡轮那一段
    prof = [(Z_LOUV, R_L - 0.012), (Z_PERF, R_L - 0.012), (Z_BACK, R_L - 0.012)]
    zs = [p[0] for p in prof]
    revolve(m, prof, toward_axis, liner_tile, lambda j: liner_v(zs[j]), nseg=NS)
    ring_face(m, Z_LOUV, R_L - H_LOUV - 0.003, R_L - 0.012, AFT, TILES['lip'], nseg=NS)   # 隔热屏最里一圈和防振屏之间的台阶
    # 三道加强箍（半圆的筋）
    ts = TILES['steel']
    for zc in (Z_LOUV - 0.04, Z_FH - 0.30, Z_PERF - 0.03):
        hoop = [(zc + 0.028, R_L - 0.012), (zc + 0.016, R_L - 0.036), (zc - 0.016, R_L - 0.036), (zc - 0.028, R_L - 0.012)]
        revolve(m, hoop, lambda c: toward_axis(c) + AFT * 0.4, lambda k: ts, lambda j: j / 3, nseg=NS, crease=80.0)
    ring_face(m, Z_BACK, 0.0, R_L - 0.012, AFT, TILES['back'], nseg=NS)
    return m


# ---- V 形槽（开口朝后）
def vring_skins(m, z, R, W, DEP, T, tin, tout, lift=0.0, cols=None, only_inner=False):
    """一圈 V 形槽：外皮（朝前）、内皮（槽里，朝后）、两条唇边；lift：整体往后挪一点（发光壳用）；only_inner：只要槽里那一面"""
    zt = z + lift
    inner = [(zt, R - W + T), (zt - DEP + T * 1.9, R), (zt, R + W - T)]
    vm_in = lambda i: (0.03, 0.55, 0.03)[i]
    revolve(m, inner, AFT, lambda k: tin, vm_in, cols=cols, nseg=NS, crease=20.0)
    if only_inner:
        return
    outer = [(z, R - W), (z - DEP, R), (z, R + W)]
    revolve(m, outer, FWD, lambda k: tout, lambda i: (0.0, 0.5, 1.0)[i], nseg=NS, crease=20.0)
    ring_face(m, z, R - W, R - W + T, AFT, TILES['lip'], nseg=NS)
    ring_face(m, z, R + W - T, R + W, AFT, TILES['lip'], nseg=NS)


def vbar(m, p0, p1, w0, w1, dep, T, tin, tout, lift=0.0, cols=None, only_inner=False, cap=True):
    """一根直的 V 形槽（p0 → p1 是两条唇边中间那条线，开口朝后）：外皮、内皮、唇边，p1 那头封板"""
    p0, p1 = np.asarray(p0, float), np.asarray(p1, float)
    d = unit(p1 - p0)
    o = unit(AFT - d * (AFT @ d))
    l = np.cross(o, d)
    L = o * lift
    st = [(p0, w0), (p1, w1)]
    tipL = [c - l * w for (c, w) in st]
    tipR = [c + l * w for (c, w) in st]
    apex = [c - o * dep for (c, w) in st]
    tiL = [c - l * (w - T) + L for (c, w) in st]
    tiR = [c + l * (w - T) + L for (c, w) in st]
    api = [c - o * (dep - T * 1.9) + L for (c, w) in st]
    cc = (lambda a, b: None) if cols is None else (lambda a, b: [cols(a), cols(b), cols(b), cols(a)])
    # 槽里两面（贴图：u 0.5 是槽底，v 0.6～1 沿着槽）
    m.quad([tiL[0], api[0], api[1], tiL[1]], [tin.uv(0.05, 0.62), tin.uv(0.5, 0.62), tin.uv(0.5, 0.98), tin.uv(0.05, 0.98)], l * 0.6 + o, cc(0, 1))
    m.quad([tiR[0], api[0], api[1], tiR[1]], [tin.uv(0.95, 0.62), tin.uv(0.5, 0.62), tin.uv(0.5, 0.98), tin.uv(0.95, 0.98)], -l * 0.6 + o, cc(0, 1))
    if only_inner:
        return
    m.quad([tipL[0], apex[0], apex[1], tipL[1]], [tout.uv(0.0, 0.0), tout.uv(0.5, 0.0), tout.uv(0.5, 1.0), tout.uv(0.0, 1.0)], -l - o * 0.6)
    m.quad([tipR[0], apex[0], apex[1], tipR[1]], [tout.uv(1.0, 0.0), tout.uv(0.5, 0.0), tout.uv(0.5, 1.0), tout.uv(1.0, 1.0)], l - o * 0.6)
    tl = TILES['lip']
    m.quad([tipL[0], tiL[0] - L, tiL[1] - L, tipL[1]], [tl.uv(0, 0), tl.uv(1, 0), tl.uv(1, 1), tl.uv(0, 1)], o)
    m.quad([tipR[0], tiR[0] - L, tiR[1] - L, tipR[1]], [tl.uv(0, 0), tl.uv(1, 0), tl.uv(1, 1), tl.uv(0, 1)], o)
    if cap:   # 头上封板（一块三角板）+ 板上一颗销钉
        m.tri([tipL[1], apex[1], tipR[1]], [tout.uv(0.0, 0.9), tout.uv(0.5, 0.6), tout.uv(1.0, 0.9)], d)
        bolt(m, p1 - o * dep * 0.45, d, w1 * 0.32, 0.018, TILES['bracket'])


def holder_layout():
    """稳定器各道槽在哪（建模、发光壳、元数据里「火长在哪」都用这一份）：
    返回 (圈 [(半径, 半宽, 深)], 辐条 [(p0, p1, w0, w1, 深)])"""
    R, W, DEP = R_FH, GUT['W'], GUT['DEP']
    rings = [(R, W, DEP), (R_PILOT, 0.055, 0.11)]
    bars = []
    for i in range(N_OUT):   # 往外：从圈的外唇到快碰着筒壁，头上往后掠一点
        th = (i + 0.5) * 2 * math.pi / N_OUT
        bars.append((cyl(R + W * 0.8, th, Z_FH), cyl(R_L - 0.11, th, Z_FH + 0.09), 0.078, 0.052, 0.17))
    for i in range(N_IN):    # 往里：从圈的内唇到值班稳定器
        th = i * 2 * math.pi / N_IN
        bars.append((cyl(R - W * 0.8, th, Z_FH), cyl(R_PILOT + 0.05, th, Z_FH + 0.03), 0.070, 0.048, 0.15))
    return rings, bars


def build_flameholder():
    m = Mesh('Holder_1', 'Holder', 'core')
    tin, tout, ts, tb = TILES['fh'], TILES['bar'], TILES['bar'], TILES['bracket']
    rings, bars = holder_layout()
    for (R, W, DEP) in rings:
        vring_skins(m, Z_FH if R > 0.8 else Z_FH + 0.03, R, W, DEP, GUT['T'] if R > 0.8 else 0.010, tin, tout)
    for (p0, p1, w0, w1, dep) in bars:
        vbar(m, p0, p1, w0, w1, dep, 0.011, tin, tout)
    # 支杆（稳定器 → 筒壁、值班稳定器 → 尾锥），两头各一个耳片
    for i in range(9):
        th = (i + 0.5) * 2 * math.pi / 9
        for (a, b) in ((cyl(R_FH + 0.07, th, Z_FH - 0.21), cyl(R_L - 0.03, th + 0.10, Z_FH - 0.66)),
                       (cyl(R_PILOT - 0.02, th, Z_FH - 0.07), cyl(0.36, th - 0.10, Z_FH - 0.36))):
            rod(m, a, b, 0.020, ts, 5)
            d = unit(b - a)
            u, v = perp(d)
            for q in (a, b):
                m.box(q, np.stack([d, u, v]), (0.045, 0.030, 0.022), tb)
    # 点火电嘴：从筒壁斜着伸到圈槽边上，头上一截白瓷
    th = rad(15)
    a, b = cyl(R_L - 0.02, th, Z_FH - 0.08), cyl(R_FH + 0.20, th, Z_FH + 0.03)
    rod(m, a, a + (b - a) * 0.78, 0.034, ts, 6)
    rod(m, a + (b - a) * 0.78, b, 0.024, TILES['lip'], 6)
    bolt(m, a + unit(b - a) * 0.02, unit(b - a), 0.055, 0.05, tb)
    return m


def build_spray():
    """喷油杆、环形油管（稳定器前面）"""
    m = Mesh('Spray_1', 'Spray', 'core')
    ts, tb = TILES['bar'], TILES['bracket']
    R_RING, rr = 1.38, 0.030
    for i in range(18):
        th = i * 2 * math.pi / 18
        e = er(th)
        a, b = cyl(R_L - 0.014, th, Z_SPRAY), cyl(0.72, th, Z_SPRAY + 0.06)
        rod(m, a, b, 0.024, ts, 6, r1=0.017)
        bolt(m, cyl(R_L - 0.014, th, Z_SPRAY), -e, 0.058, 0.06, tb)            # 根上的六角接头
        for r in (0.86, 1.08, 1.30):                                           # 杆上三个喷嘴：朝后的小管
            q = a + (b - a) * ((R_L - 0.014 - r) / (R_L - 0.014 - 0.72))
            rod(m, q, q + AFT * 0.05, 0.012, tb, 4)
        m.box(cyl(R_RING, th, Z_SPRAY - 0.07), np.stack([et(th), e, EZ]), (0.045, 0.045, 0.040), tb)   # 油管上的三通
    P, UV, Nr = [], [], []
    for i in range(37):   # 环形油管
        th = i * 2 * math.pi / 36
        P.append([cyl(R_RING + rr * math.cos(a), th, Z_SPRAY - 0.07 + rr * math.sin(a)) for a in [j * 2 * math.pi / 6 for j in range(7)]])
        Nr.append([er(th) * math.cos(a) + EZ * math.sin(a) for a in [j * 2 * math.pi / 6 for j in range(7)]])
        UV.append([ts.uv(j / 6, (i % 6) / 6) for j in range(7)])
    m.grid(P, UV, lambda c: from_axis(c) * (1 if math.hypot(c[0], c[1]) > R_RING else -1) + EZ * (c[2] - (Z_SPRAY - 0.07)) * 40, Nrm=Nr)
    return m


CONE = [(-2.92, 0.620), (-2.80, 0.626), (-2.62, 0.610), (-2.44, 0.575), (-2.25, 0.520), (-2.08, 0.452), (-1.95, 0.382), (-1.84, 0.312),
        (-1.76, 0.248), (-1.70, 0.192), (-1.66, 0.142), (-1.635, 0.094), (-1.620, 0.046), (-1.615, 0.0)]   # 尾锥的母线（z, r）：圆头


def cone_v(i):
    return 1.0 - i / (len(CONE) - 1)


def build_cone():
    m = Mesh('Cone_1', 'Cone', 'core')
    tl, tb = TILES['cone'], TILES['bracket']
    revolve(m, CONE, from_axis, lambda k: tl, cone_v, nseg=NS, crease=50.0)
    # 锥底的法兰和一圈螺栓
    zf = CONE[0][0]
    revolve(m, [(zf, 0.620), (zf, 0.715), (zf - 0.05, 0.715)], lambda c: from_axis(c) + AFT * 2, lambda k: TILES['steel'], lambda i: i / 2, nseg=NS, crease=60.0)
    for i in range(18):
        bolt(m, cyl(0.668, (i + 0.5) * 2 * math.pi / 18, zf), AFT, 0.030, 0.024, tb)
    return m


def ndir_of(q, mid, e, cdir):
    """点 q 离支板的弦面（过 mid、由 e 和 cdir 张成）哪一边：返回往外的方向（面的朝向用）"""
    n = np.cross(e, cdir)
    d = (q - mid) @ n
    return n * (1.0 if d >= 0 else -1.0) * 0.5


def build_struts():
    """涡轮后支板：翼型截面，顺着涡轮出来的旋流斜着"""
    m = Mesh('Struts_1', 'Struts', 'core')
    ts = TILES['strut']
    sec = [(0.0, 0.0), (0.06, 0.62), (0.25, 1.0), (0.55, 0.82), (0.82, 0.42), (1.0, 0.06)]   # (沿弦, 厚度的几成)
    CH, TH, SW = Z_STRUT1 - Z_STRUT0, 0.036, rad(13)
    for i in range(N_STRUT):
        th = i * 2 * math.pi / N_STRUT
        e, t = er(th), et(th)
        cdir = EZ * math.cos(SW) + t * math.sin(SW)       # 弦的方向（从前缘到后缘）
        ndir = t * math.cos(SW) - EZ * math.sin(SW)       # 厚度的方向
        loop = [(c, +h) for (c, h) in sec] + [(c, -h) for (c, h) in reversed(sec[1:-1])]
        loop.append(loop[0])
        st = [(e * 0.58 + EZ * Z_STRUT0, 0.0), (e * (R_L - 0.02) + EZ * (Z_STRUT0 + 0.07), 1.0)]
        P = [[base + cdir * (c * CH) + ndir * (h * TH) for (base, v) in st] for (c, h) in loop]      # 一圈截面 × 两头
        UV = [[ts.uv(c, v) for (base, v) in st] for (c, h) in loop]
        mid = e * 1.1 + EZ * (Z_STRUT0 + CH / 2) + cdir * 0.0
        axis_c = mid + cdir * 0.0
        m.grid(P, UV, lambda q, mid=mid, e=e, cdir=cdir: (q - (mid - cdir * (CH / 2) + cdir * (((q - mid) @ cdir) + CH / 2))) - e * ((q - mid) @ e) + ndir_of(q, mid, e, cdir), closed=True)
    return m


def build_turbine():
    m = Mesh('Turbine_1', 'Turbine', 'spin')
    tb, td, tk = TILES['blade'], TILES['disc'], TILES['bracket']
    for i in range(N_BLADE):
        th = i * 2 * math.pi / N_BLADE
        e, t = er(th), et(th)
        rs = [0.62, 1.10, 1.62]
        tw = [rad(30), rad(45), rad(58)]        # 叶片从根到尖越来越斜
        ch = [0.19, 0.18, 0.16]
        for sg in (1, -1):
            P, UV = [], []
            for (r, a, c) in zip(rs, tw, ch):
                d = t * math.cos(a) * c / 2 + EZ * math.sin(a) * c / 2
                off = unit(np.cross(d, e)) * 0.007 * sg
                P.append([e * r + EZ * Z_TURB - d + off, e * r + EZ * Z_TURB + off * 1.8, e * r + EZ * Z_TURB + d + off])
                UV.append([tb.uv(0.1, (r - 0.62)), tb.uv(0.5, (r - 0.62)), tb.uv(0.9, (r - 0.62))])
            nrm = np.cross(t * math.cos(tw[1]) + EZ * math.sin(tw[1]), e) * sg
            m.grid(P, UV, nrm)
    for k in range(36):   # 轮盘
        a0, a1 = k * math.pi / 18, (k + 1) * math.pi / 18
        m.quad([cyl(0.22, a0, Z_TURB + 0.035), cyl(0.22, a1, Z_TURB + 0.035), cyl(0.64, a1, Z_TURB), cyl(0.64, a0, Z_TURB)],
               [td.uv(0.5 + 0.16 * math.sin(a0), 0.5 + 0.16 * math.cos(a0)), td.uv(0.5 + 0.16 * math.sin(a1), 0.5 + 0.16 * math.cos(a1)),
                td.uv(0.5 + 0.48 * math.sin(a1), 0.5 + 0.48 * math.cos(a1)), td.uv(0.5 + 0.48 * math.sin(a0), 0.5 + 0.48 * math.cos(a0))], AFT)
        m.tri([np.array([0, 0, Z_TURB + 0.035]), cyl(0.22, a0, Z_TURB + 0.035), cyl(0.22, a1, Z_TURB + 0.035)],
              [td.uv(0.5, 0.5), td.uv(0.5 + 0.16 * math.sin(a0), 0.5 + 0.16 * math.cos(a0)), td.uv(0.5 + 0.16 * math.sin(a1), 0.5 + 0.16 * math.cos(a1))], AFT)
    for i in range(12):
        bolt(m, cyl(0.42, i * math.pi / 6, Z_TURB + 0.018), AFT, 0.028, 0.022, tk)
    return m


# ---------------------------------------------------------------- 烧红的零件（各是各的块：游戏里各给各的颜色、浓淡，只在开加力时淡入）
ZERO = Tile(0, 0, 8, 8)


#   每层壳离真的表面 0.02～0.045（游戏里整套缩到一半上下，剩 0.01～0.02 格）：再贴近，离镜头远了会和底下的面抢深度、一闪一闪
def hot_mesh(name, kind, col, alpha):
    m = Mesh(name + '_1', name, kind, glow=True)
    m.col, m.alpha = col, alpha
    return m


def build_holder_glow():
    """稳定器的槽里（火就贴在这儿烧）：最亮"""
    m = hot_mesh('HolderGlow', 'cglow', (255, 226, 168), 0.92)
    rings, bars = holder_layout()
    for (R, W, DEP) in rings:
        vring_skins(m, Z_FH if R > 0.8 else Z_FH + 0.03, R, W, DEP, GUT['T'] if R > 0.8 else 0.010, ZERO, ZERO, lift=0.022,
                    cols=lambda i, a: (1.0, 1.0, 1.0) if i == 1 else (1.0, 0.90, 0.74), only_inner=True)
    for (p0, p1, w0, w1, dep) in bars:
        vbar(m, p0, p1, w0, w1, dep, 0.011, ZERO, ZERO, lift=0.022, cols=lambda s: (1.0, 0.98, 0.92) if s == 0 else (1.0, 0.84, 0.62), only_inner=True)
    return m


def build_cone_glow():
    """尾锥：锥尖最热，往锥底暗下去"""
    m = hot_mesh('ConeGlow', 'cglow', (255, 150, 78), 0.70)
    cz = [(z, r + 0.028) for (z, r) in CONE[2:]]
    n = len(cz)
    revolve(m, cz, from_axis, lambda k: ZERO, lambda i: 0.0, nseg=NS, crease=50.0,
            cols=lambda i, a: tuple(min(1.0, (0.42 + 0.58 * (i / (n - 1)) ** 1.3) * k) for k in (1.0, 0.92, 0.80)))
    return m


def build_liner_glow():
    """筒壁：贴着隔热屏的一圈圈暗红（每圈深浅不一样，越往喷口越暗）"""
    m = hot_mesh('LinerGlow', 'cglow', (232, 96, 44), 0.55)
    ln = (Z_LIP - Z_LOUV) / N_LOUV
    for i in range(N_LOUV):
        z1 = Z_LIP - i * ln
        z0 = z1 - ln
        prof = [(z1 - 0.006, R_L - 0.026), (z0 + 0.016, R_L - H_LOUV - 0.026)]
        I = (0.45 + 0.55 * (i / (N_LOUV - 1))) * (0.78 + 0.34 * hash01(i, 77))
        revolve(m, prof, toward_axis, lambda k: ZERO, lambda j: 0.0, nseg=NS,
                cols=lambda j, a, I=I: tuple(min(1.0, I * (0.90 + 0.2 * hash01(math.floor(a * 3), 5)) * k) for k in (1.0, 0.86, 0.70)))
    prof = [(Z_LOUV, R_L - 0.045), (Z_PERF, R_L - 0.045)]   # 防振屏那一段：亮一点（火就在旁边）
    revolve(m, prof, toward_axis, lambda k: ZERO, lambda j: 0.0, nseg=NS, cols=lambda j, a: (1.0, 0.90, 0.78))
    return m


# ---------------------------------------------------------------- 热浪（用户 12-01「我这版里面没有热浪」）
#   Roblox 没有自定义着色器，能折射背后画面的只有玻璃（Glass）材质。做法（DevForum「Hidden Glass Distortion Effect」「Help with Heatwave Blurs
#   for Airplane Engine」里飞机发动机热浪的做法——「a cone with bumps」）：一只表面凹凸不平的锥体，材质玻璃、透明度大于 1（玻璃本身看不见，
#   只剩折射，数越大扭得越厉害）、里面放一个填充和描边都全透明的 Highlight（不放的话透明度大于 1 的零件不画）；绕轴转起来，凹凸一挪背后的画面就一晃一晃。
#   这里只出那只锥体：轴朝后（+Z），前头在 z = 0（塞在喷口里一点），长 HAZE_L；半径是「喷口半径 = 1」的倍数，游戏里按喷口半径、要多长分别缩放
HAZE_L, HAZE_NA, HAZE_NZ = 8.0, 20, 18
HAZE_WAVES = [(2, 1.0, 0.115, 0.3), (3, -2.0, 0.095, 1.7), (5, 3.0, 0.075, 4.1), (4, -4.5, 0.06, 2.6), (7, 6.0, 0.045, 5.3)]   # 绕几瓣、沿轴几个来回、幅度、相位


def haze_r(t):
    """基本半径（t = 0 喷口那头 ～ 1 尾巴）：0.80 → 中段 1.5 → 尾巴收到 0.55"""
    def sm(a, b, x):
        u = min(max((x - a) / (b - a), 0.0), 1.0)
        return u * u * (3 - 2 * u)
    return 0.80 + 0.70 * sm(0.0, 0.5, t) - 0.95 * sm(0.55, 1.0, t)


def build_haze():
    m = Mesh('Haze_1', 'Haze', 'haze', glow=True)
    m.col, m.alpha = (255, 255, 255), 1.0
    zero = (0.0, 0.0)
    P = []
    for i in range(HAZE_NA + 1):
        th = 2 * math.pi * (i % HAZE_NA) / HAZE_NA
        row = []
        for j in range(HAZE_NZ + 1):
            t = j / HAZE_NZ
            env = min(t * 5.0, 1.0)            # 喷口那头是圆的（藏在喷口里），往后才鼓包
            b = sum(a * math.sin(mt * th + 2 * math.pi * nz * t + ph) for (mt, nz, a, ph) in HAZE_WAVES)
            row.append(cyl(haze_r(t) * (1.0 + b * env), th, t * HAZE_L))
        P.append(row)
    m.grid(P, [[zero] * (HAZE_NZ + 1) for _ in range(HAZE_NA + 1)], from_axis, closed=True)
    for (j, zc, want) in ((0, -0.12, -EZ), (HAZE_NZ, HAZE_L + 0.35, EZ)):      # 两头封上（前头一个浅盖，尾巴一个尖）
        c = np.array([0.0, 0.0, zc])
        for i in range(HAZE_NA):
            m.tri([P[i][j], P[i + 1][j], c], [zero, zero, zero], want)
    return m


def fire_layout():
    """火长在哪（游戏里顺着这些摆柔边的火带）：圈 { r 半径, z, w 槽的半宽 }，辐条 { a = 一头, b = 另一头, w }"""
    rings, bars = holder_layout()
    rr = [{'r': round(R, 3), 'z': round(-(Z_FH if R > 0.8 else Z_FH + 0.03), 3), 'w': round(W, 3)} for (R, W, DEP) in rings]
    bb = [{'a': [round(float(x), 3) for x in p0], 'b': [round(float(x), 3) for x in p1], 'w': round((w0 + w1) / 2, 3)} for (p0, p1, w0, w1, dep) in bars]
    return {'rings': rr, 'bars': bb}


def build_all():
    parts = [build_shroud()]
    parts += [build_outer_flap(k) for k in range(N)]
    parts += [build_inner_petal(k) for k in range(N)]
    parts += [build_liner(), build_flameholder(), build_spray(), build_cone(), build_struts(), build_turbine()]
    parts += [build_holder_glow(), build_cone_glow(), build_liner_glow()]
    parts.append(build_haze())
    return parts


# ---------------------------------------------------------------- 贴图（图集）：见 aft_paint.py（同目录；纯 numpy）
def paint():
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import aft_paint
    return aft_paint.paint(TILES, ATLAS, dict(L_O=L_O, L_D=L_D, L_C=L_C, nl=N_LOUV, zs=dict(lip=Z_LIP, louv=Z_LOUV, perf=Z_PERF, fh=Z_FH, back=Z_BACK)))


def png(img):
    """8 位 RGB / 灰度图 → PNG 字节"""
    img = np.ascontiguousarray(img, np.uint8)
    h, w = img.shape[:2]
    ch = 1 if img.ndim == 2 else img.shape[2]
    raw = b''.join(b'\x00' + img[y].tobytes() for y in range(h))

    def chunk(tag, data):
        return struct.pack('>I', len(data)) + tag + data + struct.pack('>I', zlib.crc32(tag + data) & 0xFFFFFFFF)
    return b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, {1: 0, 3: 2, 4: 6}[ch], 0, 0, 0)) + chunk(b'IDAT', zlib.compress(raw, 9)) + chunk(b'IEND', b'')


# ---------------------------------------------------------------- 写 GLB
def write_glb(parts, tex, path):
    bufs = bytearray()
    views, accs, meshes, nodes, info = [], [], [], [], {}

    def view(b, target=None):
        while len(bufs) % 4:
            bufs.append(0)
        v = {'buffer': 0, 'byteOffset': len(bufs), 'byteLength': len(b)}
        if target:
            v['target'] = target
        bufs.extend(b)
        views.append(v)
        return len(views) - 1

    def acc(arr, ctype, typ, target, minmax=False):
        a = {'bufferView': view(arr.tobytes(), target), 'componentType': ctype, 'count': int(arr.shape[0]) if arr.ndim > 1 else int(arr.size), 'type': typ}
        if minmax:
            a['min'], a['max'] = arr.min(0).tolist(), arr.max(0).tolist()
        accs.append(a)
        return len(accs) - 1
    for m in parts:
        P, Nn, UV, C, I = m.arrays()
        lo, hi = P.min(0), P.max(0)
        c = (lo + hi) / 2
        attr = {'POSITION': acc((P - c).astype(np.float32), 5126, 'VEC3', 34962, True), 'NORMAL': acc(Nn.astype(np.float32), 5126, 'VEC3', 34962)}
        if m.glow:
            attr['COLOR_0'] = acc(np.concatenate([C, np.ones((len(C), 1))], axis=1).astype(np.float32), 5126, 'VEC4', 34962)
        else:
            attr['TEXCOORD_0'] = acc(UV.astype(np.float32), 5126, 'VEC2', 34962)
        idx = I.reshape(-1).astype(np.uint16 if len(P) < 65535 else np.uint32)
        ia = acc(idx, 5123 if idx.dtype == np.uint16 else 5125, 'SCALAR', 34963)
        meshes.append({'name': m.name, 'primitives': [{'attributes': attr, 'indices': ia, 'material': 1 if m.glow else 0}]})
        nodes.append({'name': 'A_%s__%s' % (KEY, m.name), 'mesh': len(meshes) - 1, 'translation': [float(x) for x in c]})
        e = {'g': m.group, 'c': [round(float(x), 3) for x in c], 's': [round(float(max(x, 0.02)), 3) for x in (hi - lo)]}
        if m.glow:
            e['col'], e['glow'] = [int(x) for x in getattr(m, 'col', (255, 150, 90))], round(float(getattr(m, 'alpha', 1.0)), 2)
        info[m.name] = e
    nodes.append({'name': 'A_' + KEY, 'children': list(range(len(nodes)))})
    images, textures = [], []
    for name in ('base', 'orm', 'normal'):
        b = png(tex[name])
        images.append({'bufferView': view(b), 'mimeType': 'image/png', 'name': 'aft_' + name})
        textures.append({'source': len(images) - 1, 'sampler': 0})
    gl = {'asset': {'version': '2.0', 'generator': 'tools/models/aft_engine.py'}, 'scene': 0, 'scenes': [{'nodes': [len(nodes) - 1]}], 'nodes': nodes, 'meshes': meshes,
          'materials': [{'name': 'AftMetal', 'pbrMetallicRoughness': {'baseColorTexture': {'index': 0}, 'metallicRoughnessTexture': {'index': 1}, 'metallicFactor': 1.0, 'roughnessFactor': 1.0},
                         'normalTexture': {'index': 2}},
                        {'name': 'AftGlow', 'pbrMetallicRoughness': {'baseColorFactor': [1.0, 0.59, 0.35, 1.0], 'metallicFactor': 0.0, 'roughnessFactor': 1.0}}],
          'textures': textures, 'images': images, 'samplers': [{'magFilter': 9729, 'minFilter': 9987, 'wrapS': 33071, 'wrapT': 33071}],
          'accessors': accs, 'bufferViews': views, 'buffers': [{'byteLength': 0}]}
    while len(bufs) % 4:
        bufs.append(0)
    gl['buffers'][0]['byteLength'] = len(bufs)
    js = json.dumps(gl, separators=(',', ':')).encode()
    js += b' ' * ((4 - len(js) % 4) % 4)
    glb = struct.pack('<III', 0x46546C67, 2, 12 + 8 + len(js) + 8 + len(bufs)) + struct.pack('<II', len(js), 0x4E4F534A) + js + struct.pack('<II', len(bufs), 0x004E4942) + bytes(bufs)
    os.makedirs(os.path.dirname(path) or '.', exist_ok=True)
    open(path, 'wb').write(glb)
    return info, len(glb)


def lua(v):
    if isinstance(v, dict):
        items = []
        for k in sorted(v, key=str):
            kk = ('[%d]' % k) if isinstance(k, int) else (k if re.match(r'^[A-Za-z_]\w*$', k) else '[%s]' % json.dumps(k, ensure_ascii=False))
            items.append('%s = %s' % (kk, lua(v[k])))
        return '{ ' + ', '.join(items) + ' }'
    if isinstance(v, (list, tuple)):
        return '{ ' + ', '.join(lua(x) for x in v) + ' }'
    if isinstance(v, (bool, np.bool_)):
        return 'true' if v else 'false'
    if isinstance(v, str):
        return json.dumps(v, ensure_ascii=False)
    if isinstance(v, (float, np.floating)):
        return ('%.4f' % v).rstrip('0').rstrip('.')
    return str(v)


CREDIT = '发动机后段（尾喷口、加力筒、火焰稳定器、涡轮）：本项目自己建的模型（tools/models/aft_engine.py 程序生成，照公开的真机照片建，没有用别人的模型和贴图）'


def metadata(parts, info):
    us = [0.0, 0.25, 0.5, 0.75, 1.0]
    oA = [round(kin(u)['psi'] - K0['psi'], 4) for u in us]          # 外片：各开度相对建模那一刻转多少
    hinges = []
    for m in parts:
        if m.hinge is not None:
            p, a = m.hinge
            hinges.append({'g': m.group, 'k': m.kind, 'p': [round(float(x), 3) for x in p], 'a': [round(float(x), 4) for x in a]})
    core = sorted(m.group for m in parts if m.kind in ('core', 'spin', 'cglow'))
    return {'parts': info, 'credit': CREDIT, 'gear': False, 'len': round(K0['ztip'] - Z_F, 3), 'w': R_S * 2, 'h': R_S * 2,
            'aft': {'r': R_S, 'front': -Z_F, 'exit': round(K0['ztip'], 3), 'u0': U_REF, 'A': round(PHI0 - PHI1, 4), 'oA': oA, 'petals': hinges,
                    'core': core, 'spin': 'Turbine', 'zb': -Z_BACK, 'rl': R_L, 'zfh': -Z_FH,
                    # 烧红的块各自的颜色、最浓到几成（只在开加力时淡入）；fire：火长在哪（圈、辐条；z 是离铰链那一圈往前多远）
                    'hot': {m.group: {'col': [int(x) for x in m.col], 'a': round(float(m.alpha), 2)} for m in parts if m.glow and m.kind == 'cglow'},
                    # 热浪那只锥体：哪一块、前头在哪（z，离铰链那一圈）、多长；半径按「喷口半径 = 1」建的
                    'haze': {'g': 'Haze', 'len': HAZE_L, 'r': 1.0},
                    'fire': fire_layout(),
                    # 各开度出口、喉道的内切半径和离铰链多远（游戏里摆喷口里的光、算尾焰多粗用）
                    'ex': [[round(kin(u)['ae'], 3), round(kin(u)['ze'], 3)] for u in us], 'th': [[round(kin(u)['at'], 3), round(kin(u)['zt'], 3)] for u in us]}}


def write_meta(meta, path):
    txt = open(path, encoding='utf-8').read()
    line = '    %s = %s,\n' % (KEY, lua(meta))
    mm = re.search(r'\n    %s = \{.*?\n' % KEY, txt)
    if mm:
        txt = txt[:mm.start() + 1] + line + txt[mm.end():]
    else:   # 按键名的顺序插进去
        keys = [(x.start(), x.group(1)) for x in re.finditer(r'\n    (\w+) = \{', txt)]
        pos = next((p for (p, k) in keys if k > KEY), None)
        assert pos is not None
        txt = txt[:pos + 1] + line + txt[pos + 1:]
    open(path, 'w', encoding='utf-8').write(txt)


def write_credit(path):
    if not os.path.exists(path):
        return
    t = open(path, encoding='utf-8').read()
    entry = '- %s（aft.glb）' % CREDIT
    if '（aft.glb）' in t:
        t = re.sub(r'- [^\n]*（aft\.glb）[^\n]*', entry, t)
    else:
        t = t.rstrip('\n') + '\n' + entry + '\n'
    open(path, 'w', encoding='utf-8').write(t)


def main(argv):
    args = [a for a in argv if '=' not in a]
    opt = dict(a.split('=', 1) for a in argv if '=' in a)
    out = args[0] if len(args) > 0 else 'models/air/aft.glb'
    meta_path = args[1] if len(args) > 1 else 'src/ReplicatedStorage/ImportedAir.lua'
    parts = build_all()
    bad = [(m.name, m.check()) for m in parts if m.check()]
    assert not bad, '面的朝向反了：%s' % bad
    tex = paint()
    info, size = write_glb(parts, tex, out)
    tris = sum(m.tris() for m in parts)
    print('写好了 %s：%d 块、%d 个三角形、%.2f MB' % (out, len(parts), tris, size / 1e6))
    for kind in ('noz', 'out', 'in', 'core', 'spin', 'cglow', 'haze'):
        ms = [m for m in parts if m.kind == kind]
        print('  %-6s %2d 块 %5d 个三角形' % (kind, len(ms), sum(m.tris() for m in ms)))
    for u in (0.0, 0.15, U_REF, 1.0):
        k = kin(u)
        print('  开度 %.2f：喉道 %.3f、出口 %.3f（边心距）、出口 z %.3f，外片 %.1f°（长 %.3f，建模长 %.3f）' % (u, k['at'], k['ae'], k['ze'], math.degrees(k['psi']), k['lo'], L_O))
    if meta_path != '-':
        write_meta(metadata(parts, info), meta_path)
        write_credit(os.path.join(os.path.dirname(out), 'credits.txt'))
        print('元数据：m.%s 写进 %s' % (KEY, meta_path))
    if bpy is not None:
        blender_scene(parts, tex, opt)


def blender_scene(parts, tex, opt):
    """在 Blender 里把同一套网格建成物体（一块一个，带 UV、顶点色、材质），好存 .blend、渲染"""
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)
    tmp = opt.get('tmp', '/tmp')
    imgs = {}
    for name in ('base', 'orm', 'normal'):
        p = os.path.join(tmp, 'aft_%s.png' % name)
        open(p, 'wb').write(png(tex[name]))
        imgs[name] = bpy.data.images.load(p)
        imgs[name].pack()
        if name != 'base':
            imgs[name].colorspace_settings.name = 'Non-Color'
    metal = bpy.data.materials.new('AftMetal')
    metal.use_nodes = True
    nt = metal.node_tree
    bsdf = nt.nodes['Principled BSDF']
    tb = nt.nodes.new('ShaderNodeTexImage'); tb.image = imgs['base']
    to = nt.nodes.new('ShaderNodeTexImage'); to.image = imgs['orm']
    tn = nt.nodes.new('ShaderNodeTexImage'); tn.image = imgs['normal']
    sep = nt.nodes.new('ShaderNodeSeparateColor')
    nm = nt.nodes.new('ShaderNodeNormalMap')
    nt.links.new(tb.outputs['Color'], bsdf.inputs['Base Color'])
    nt.links.new(to.outputs['Color'], sep.inputs['Color'])
    nt.links.new(sep.outputs['Green'], bsdf.inputs['Roughness'])
    nt.links.new(sep.outputs['Blue'], bsdf.inputs['Metallic'])
    nt.links.new(tn.outputs['Color'], nm.inputs['Color'])
    nt.links.new(nm.outputs['Normal'], bsdf.inputs['Normal'])
    glow = bpy.data.materials.new('AftGlow')
    glow.use_nodes = True
    gt = glow.node_tree
    for n in list(gt.nodes):
        gt.nodes.remove(n)
    outn = gt.nodes.new('ShaderNodeOutputMaterial')
    em = gt.nodes.new('ShaderNodeEmission')
    vc = gt.nodes.new('ShaderNodeVertexColor'); vc.layer_name = 'Col'
    mul = gt.nodes.new('ShaderNodeMixRGB'); mul.blend_type = 'MULTIPLY'; mul.inputs['Fac'].default_value = 1.0
    mul.inputs['Color2'].default_value = (1.0, 0.59, 0.35, 1.0)
    gt.links.new(vc.outputs['Color'], mul.inputs['Color1'])
    gt.links.new(mul.outputs['Color'], em.inputs['Color'])
    em.inputs['Strength'].default_value = float(opt.get('glow', 0.0))
    gt.links.new(em.outputs['Emission'], outn.inputs['Surface'])
    # Blender 是 Z 朝上：模型坐标 (x, y, z) → Blender (x, −z, y)
    for m in parts:
        P, Nn, UV, C, I = m.arrays()
        me = bpy.data.meshes.new(m.name)
        me.from_pydata([(p[0], -p[2], p[1]) for p in P], [], [tuple(int(i) for i in t) for t in I])
        uvl = me.uv_layers.new(name='UVMap')
        col = me.color_attributes.new(name='Col', type='FLOAT_COLOR', domain='CORNER')
        for li, loop in enumerate(me.loops):
            vi = loop.vertex_index
            uvl.data[li].uv = (UV[vi][0], 1.0 - UV[vi][1])
            col.data[li].color = (C[vi][0], C[vi][1], C[vi][2], 1.0)
        me.normals_split_custom_set_from_vertices([(n[0], -n[2], n[1]) for n in Nn])
        ob = bpy.data.objects.new('A_%s__%s' % (KEY, m.name), me)
        ob.data.materials.append(glow if m.glow else metal)
        bpy.context.scene.collection.objects.link(ob)
        if m.glow and float(opt.get('glow', 0.0)) <= 0:
            ob.hide_render = True
    if 'blend' in opt:
        bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(opt['blend']))
        print('存了 ' + opt['blend'])


if __name__ == '__main__':
    av = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else (sys.argv[1:] if bpy is None else [])
    main(av)
