#!/usr/bin/env python3
# Roblox全面大战场——给 M-SHORAD（第一阶段，斯特赖克 A1 + Moog RIwP 遥控炮塔）建炮塔模型，写进 models/veh/stryker.glb
#   （12-11 B 第七十七包，用户「继续打磨」：第七十四包起「导弹发射车啥的也搞起来」剩下的最后一辆——原来用的是 M1126 运兵车 + 小机枪站，
#   打的却是 30 毫米炮、也没有导弹）。
#   照 Leonardo DRS 的 IM-SHORAD 资料页（2019-09，配图上标着各件的名字）：炮塔中间 XM914 30 毫米链式炮、右边并列 M240 7.62 毫米机枪，
#   左边一具四联装「毒刺」发射箱（2 × 2），右边 M299 导轨上下两枚 AGM-114L「长弓地狱火」，炮左边是 MX-GCS 光电 / 红外头；
#   车身四个角各一具 RADA 多任务半球雷达（MHR，RPS-42），合起来 360°。发射箱、导轨和炮装在同一根耳轴上一起俯仰（配图上三样平齐）。
#   尺寸是照配图比例估的（地狱火弹径 178 毫米做尺子），不是图纸。
#   这个脚本（numpy 拼网格，不用 Blender）：
#     · 炮塔组（Turret_R1…）：车顶的座圈垫块、座圈、炮塔体、后面的电子箱、敌我识别天线——绕炮塔转轴转；
#     · 炮组（Gun_R1…）：炮架、XM914（炮管、炮口制退器）、M240、横梁、毒刺箱（四个管口：管口外沿、管里的黑底、可以掉的前盖 Gun_S1…4）、
#       M299 导轨箱和导轨、两枚地狱火（每枚弹体 / 白色雷达罩 / 黄带 / 棕带四块：Gun_H1…）、光电头——绕耳轴俯仰；
#     · 车身（Body_M1 / M2）：四角的 MHR 雷达（圆鼓 + 阵面）；
#     · 原模型的小机枪站（Turret_1 / Turret_2 / Gun_1）从 GLB 里拿掉；元数据留着它们（新块 rep 顶替：Studio 里没重新导入的照旧画小机枪站）；
#     · 元数据：新块（毒刺前盖 mk = "sam"、地狱火 mk = "atgm"，mi 第几个——View 按服务器的车模属性 Sf / Af 把打掉的藏起来）、
#       tur 座圈中心、gun 耳轴、muz 炮口离耳轴多远、coax 并列机枪口往后 0.3 格（VehDefs 的 coaxLen）、sight 光电头；
#     · 打印 VehDefs D.mshorad 要用的数：毒刺四个管口、地狱火两枚的弹心（耳轴系）。
#   棕褐色的块贴一张程序生成的旧漆贴图（同车身的沙色）；炮管、机枪、玻璃这些深色的不贴图，元数据 col 上色。
#   用法（仓库根目录）：python3 -I tools/models/riwp.py [preview=<目录>] [to=<另存的 glb>]
#     preview：只算、不写文件，画正视、侧视、俯视（核对用）；to：GLB 另存到别处（不改元数据）
import io, json, math, os, re, struct, subprocess, sys, tempfile
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import glbio
from erasplit import compact, lua

ROOT = os.getcwd()
META = os.path.join(ROOT, 'src', 'ReplicatedStorage', 'ImportedMeta.lua')
KEY = 'stryker'
ORIG = '45c2f83106691a12eb0fa1807253839b68711b86'   # 改之前的 models/veh/stryker.glb（git blob）
OLD = ['Gun_1', 'Turret_1', 'Turret_2']           # 原模型的小机枪站
# 车顶左边一根细立柱（两种材质各一个连通块，x −2.5…−2.25、z −0.67…−0.23、高到 8.27）：新炮塔的毒刺箱正好压在上面，抬起、转动时戳出来——切掉
#   （块名：erasplit.components 的连通块号）。切过的块改名 Body_1x / Body_2x（rep 顶替原块）
CUT = {'Body_1': [56], 'Body_2': [53]}

# 座圈中心（车的坐标：X 右、Y 上、−Z 朝前）：原来小机枪站的位置往车中线挪一点；Y = 小机枪站底座那块平台的高度
T0 = np.array([0.9, 6.62, -0.15])
G_UP, G_FWD = 2.15, -0.55          # 耳轴在座圈中心上面多高、往前多少（量过的：再低，炮往后压低时发射箱前端蹭到后舱顶的行李）
G0 = T0 + np.array([0.0, G_UP, G_FWD])

TAN = (178, 158, 118)              # 沙色（同车身贴图的中间色）
DARK = (48, 48, 46)                # 炮管、机枪、导轨
BLACK = (16, 16, 15)               # 管里、玻璃
CAP = (96, 98, 80)                 # 毒刺发射管的前盖（易碎盖，橄榄灰）
OLIVE = (74, 82, 58)               # 地狱火弹体
WHITE = (222, 221, 212)            # 长弓的毫米波雷达罩
YELLOW = (196, 160, 40)            # 战斗部色带（高爆）
BROWN = (110, 76, 46)              # 发动机色带
GREY = (70, 72, 70)                # 雷达阵面


# ---------------------------------------------------------------- 网格
class Mesh:
    def __init__(self):
        self.P, self.N, self.I, self.n = [], [], [], 0

    def add(self, P, N, I):
        P, N, I = np.asarray(P, float), np.asarray(N, float), np.asarray(I, np.int64)
        # 三角形朝向跟法线对齐（三个顶点法线的平均和几何法线同向）
        a, b, c = P[I[:, 0]], P[I[:, 1]], P[I[:, 2]]
        g = np.cross(b - a, c - a)
        nn = N[I[:, 0]] + N[I[:, 1]] + N[I[:, 2]]
        flip = (g * nn).sum(1) < 0
        I = I.copy()
        I[flip] = I[flip][:, [0, 2, 1]]
        self.P.append(P)
        self.N.append(N)
        self.I.append(I + self.n)
        self.n += len(P)
        return self

    def arrays(self):
        if not self.P:
            return np.zeros((0, 3)), np.zeros((0, 3)), np.zeros((0, 3), np.int64)
        return np.concatenate(self.P), np.concatenate(self.N), np.concatenate(self.I)


def frame(R=None, t=(0, 0, 0)):
    return (np.eye(3) if R is None else np.asarray(R, float)), np.asarray(t, float)


def rot_x(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])


def rot_y(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


def rot_z(a):
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


def put(m, P, N, I, R, t):
    """局部坐标的一块，转 R、挪 t 以后加进 m"""
    P = np.asarray(P, float) @ np.asarray(R).T + t
    N = np.asarray(N, float) @ np.asarray(R).T
    N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-12)
    m.add(P, N, I)


def rbox(m, half, r=0.06, R=np.eye(3), t=(0, 0, 0), seg=2):
    """圆角长方体（半边长 half、圆角半径 r）：立方体每个面一张格子，投影到圆角面上"""
    h = np.asarray(half, float)
    r = min(r, *(h * 0.98))
    inner = h - r

    def nodes(k):
        if r <= 1e-6:
            return np.array([-h[k], h[k]])
        band = np.linspace(0, r, seg + 1)
        return np.concatenate([-h[k] + band, ([] if inner[k] < 1e-6 else []), h[k] - band[::-1]])

    Ps, Ns, Is = [], [], []
    base = 0
    for a in range(3):
        b, c = [i for i in range(3) if i != a]
        nb, nc = nodes(b), nodes(c)
        for s in (-1, 1):
            G = np.zeros((len(nb), len(nc), 3))
            G[:, :, a] = s * h[a]
            G[:, :, b] = nb[:, None]
            G[:, :, c] = nc[None, :]
            G = G.reshape(-1, 3)
            q = np.clip(G, -inner, inner)
            d = G - q
            L = np.linalg.norm(d, axis=1, keepdims=True)
            nrm = d / np.maximum(L, 1e-12)
            pos = q + r * nrm if r > 1e-6 else G
            if r <= 1e-6:
                nrm = np.zeros_like(G)
                nrm[:, a] = s
            I = []
            W = len(nc)
            for i in range(len(nb) - 1):
                for j in range(W - 1):
                    v0, v1, v2, v3 = i * W + j, (i + 1) * W + j, (i + 1) * W + j + 1, i * W + j + 1
                    I += [[v0, v1, v2], [v0, v2, v3]]
            Ps.append(pos)
            Ns.append(nrm)
            Is.append(np.array(I) + base)
            base += len(pos)
    put(m, np.concatenate(Ps), np.concatenate(Ns), np.concatenate(Is), R, t)


def lathe(m, prof, n=24, R=np.eye(3), t=(0, 0, 0), closed=False):
    """绕局部 Z 轴转出来的回转体：prof = [(z, r), …]（一段一段平的，段和段之间硬边）；closed：首尾连成环（管子的壁）。
    不闭合的轮廓按 z 从小到大写（法线照「往前走、左手边是外面」算：从轴出发往外、往后），往回走的那几段法线朝里（管子的内壁）"""
    pts = list(prof)
    if closed:
        pts = pts + [pts[0]]
    zs = np.array([p[0] for p in pts], float)
    rs = np.array([p[1] for p in pts], float)
    # 环的走向（closed 时决定法线朝哪边）
    sign = 1.0
    if closed:
        area = 0.5 * np.sum(zs[:-1] * rs[1:] - zs[1:] * rs[:-1])
        sign = -1.0 if area > 0 else 1.0
    ph = np.linspace(0, 2 * math.pi, n + 1)[:-1]
    cph, sph = np.cos(ph), np.sin(ph)
    Ps, Ns, Is = [], [], []
    base = 0
    for k in range(len(pts) - 1):
        za, ra, zb, rb = zs[k], rs[k], zs[k + 1], rs[k + 1]
        tz, tr = zb - za, rb - ra
        L = math.hypot(tz, tr)
        if L < 1e-9:
            continue
        nz, nr = -tr / L * sign, tz / L * sign
        ring = []
        for zz, rr in ((za, ra), (zb, rb)):
            P = np.stack([rr * cph, rr * sph, np.full(n, zz)], 1)
            ring.append(P)
        Nn = np.stack([nr * cph, nr * sph, np.full(n, nz)], 1)
        P = np.concatenate(ring)
        N = np.concatenate([Nn, Nn])
        I = []
        for j in range(n):
            j2 = (j + 1) % n
            I += [[j, j2, n + j2], [j, n + j2, n + j]]
        Ps.append(P)
        Ns.append(N)
        Is.append(np.array(I) + base)
        base += len(P)
    put(m, np.concatenate(Ps), np.concatenate(Ns), np.concatenate(Is), R, t)


def disc(m, r, z, normal_sign=-1, n=24, R=np.eye(3), t=(0, 0, 0)):
    """局部 XY 平面上的圆片（法线朝 ±Z）"""
    ph = np.linspace(0, 2 * math.pi, n + 1)[:-1]
    P = np.concatenate([[[0, 0, z]], np.stack([r * np.cos(ph), r * np.sin(ph), np.full(n, z)], 1)])
    N = np.tile([0, 0, normal_sign], (n + 1, 1))
    I = [[0, 1 + j, 1 + (j + 1) % n] for j in range(n)]
    put(m, P, N, I, R, t)


def cyl(m, p0, p1, r, n=20, caps=True, bevel=0.0):
    """两点之间的圆柱（端面可带一圈倒角）"""
    p0, p1 = np.asarray(p0, float), np.asarray(p1, float)
    ax = p1 - p0
    L = np.linalg.norm(ax)
    z = ax / L
    x = np.cross([0, 1, 0], z) if abs(z[1]) < 0.9 else np.cross([1, 0, 0], z)
    x /= np.linalg.norm(x)
    y = np.cross(z, x)
    R = np.stack([x, y, z], 1)
    b = min(bevel, r * 0.4, L * 0.3)
    prof = []
    if caps:
        prof.append((0, 0))
    if b > 0:
        prof += [(0, r - b), (b, r), (L - b, r), (L, r - b)]
    else:
        prof += [(0, r), (L, r)]
    if caps:
        prof.append((L, 0))
    lathe(m, prof, n, R, p0)


def tube(m, p0, p1, r_out, r_in, n=24):
    """空心管（两端是环面）"""
    p0, p1 = np.asarray(p0, float), np.asarray(p1, float)
    ax = p1 - p0
    L = np.linalg.norm(ax)
    z = ax / L
    x = np.cross([0, 1, 0], z) if abs(z[1]) < 0.9 else np.cross([1, 0, 0], z)
    x /= np.linalg.norm(x)
    y = np.cross(z, x)
    lathe(m, [(0, r_in), (0, r_out), (L, r_out), (L, r_in)], n, np.stack([x, y, z], 1), p0, closed=True)


# ---------------------------------------------------------------- 各件
def turret_parts():
    """炮塔组（座圈中心为原点的局部坐标 → 车的坐标）：沙色一块、深色一块"""
    tan, dark = Mesh(), Mesh()
    o = T0
    # 座圈垫块：盖住车顶原来小机枪站的平台、填上下面的空当（底下伸进车顶）
    cyl(tan, o + [0, -0.62, 0], o + [0, 0.02, 0], 1.72, n=32, bevel=0.06)
    # 座圈（深色的一圈缝）、座圈上的转台
    cyl(dark, o + [0, 0.02, 0], o + [0, 0.1, 0], 1.6, n=32)
    cyl(tan, o + [0, 0.1, 0], o + [0, 0.45, 0], 1.52, n=32, bevel=0.05)
    # 炮塔体：前面低、后面高一点的圆角箱子 + 前面斜着的盖板
    rbox(tan, (1.48, 0.5, 1.55), 0.16, t=o + [0, 0.88, 0.15])
    rbox(tan, (1.36, 0.1, 0.62), 0.06, R=rot_x(math.radians(-24)), t=o + [0, 1.17, -1.05])
    # 两侧的耳轴座（把横梁架起来）：从炮塔体顶上立起来到耳轴
    for sx in (-1, 1):
        rbox(tan, (0.17, 0.5, 0.52), 0.05, t=o + [sx * 1.33, G_UP - 0.3, G_FWD])
        cyl(tan, o + [sx * 1.15, G_UP, G_FWD], o + [sx * 1.52, G_UP, G_FWD], 0.24, n=16, bevel=0.03)
    # 后面的电子箱、两侧的线缆槽
    rbox(tan, (1.05, 0.32, 0.36), 0.06, t=o + [0, 1.02, 1.92])
    for sx in (-1, 1):
        rbox(dark, (0.06, 0.06, 1.1), 0.02, t=o + [sx * 1.52, 0.72, 0.6])
    # 敌我识别天线（左后角）：底座 + 细杆
    rbox(dark, (0.12, 0.08, 0.12), 0.02, t=o + [-1.05, 1.42, 1.75])
    cyl(dark, o + [-1.05, 1.48, 1.75], o + [-1.05, 3.1, 1.75], 0.025, n=8)
    return tan, dark


STINGER = []   # 毒刺四个管口（耳轴系）
HELL = []      # 地狱火两枚的弹心（耳轴系）


def gun_parts():
    """炮组（耳轴为原点的局部坐标 → 车的坐标）：返回 { 块名: (Mesh, 颜色 / None = 贴图, 额外的元数据) }"""
    tan, dark, black = Mesh(), Mesh(), Mesh()
    g = G0
    out = {}
    # 炮架、XM914 机匣
    rbox(tan, (0.55, 0.42, 1.15), 0.12, t=g + [0, 0.0, -0.05])
    rbox(dark, (0.28, 0.24, 0.42), 0.05, t=g + [0, 0.02, -1.5])
    # 炮管：身管套筒、身管、炮口制退器（两道开口用两节表示）
    cyl(dark, g + [0, 0, -1.92], g + [0, 0, -2.75], 0.15, n=20, bevel=0.02)
    cyl(dark, g + [0, 0, -2.75], g + [0, 0, -5.05], 0.085, n=16)
    cyl(dark, g + [0, 0, -5.05], g + [0, 0, -5.2], 0.13, n=16, bevel=0.015)
    cyl(dark, g + [0, 0, -5.2], g + [0, 0, -5.26], 0.105, n=16)
    cyl(dark, g + [0, 0, -5.26], g + [0, 0, -5.42], 0.13, n=16, bevel=0.015)
    # M240 并列机枪（炮右边）：机匣、枪管、消焰器
    rbox(dark, (0.13, 0.15, 0.45), 0.03, t=g + [0.66, 0.06, -0.85])
    cyl(dark, g + [0.66, 0.05, -1.3], g + [0.66, 0.05, -2.5], 0.042, n=10)
    cyl(dark, g + [0.66, 0.05, -2.5], g + [0.66, 0.05, -2.68], 0.06, n=10)
    # 横梁（两边接发射箱）
    cyl(tan, g + [-1.98, -0.05, 0.25], g + [1.98, -0.05, 0.25], 0.17, n=16, bevel=0.03)
    # 光电头 MX-GCS（炮左边）：方盒 + 两个镜头
    rbox(tan, (0.34, 0.36, 0.55), 0.07, t=g + [-1.22, 0.18, -0.75])
    for yy, rr in ((0.32, 0.13), (0.02, 0.1)):
        cyl(black, g + [-1.22, yy, -1.29], g + [-1.22, yy, -1.33], rr, n=16)
        tube(dark, g + [-1.22, yy, -1.28], g + [-1.22, yy, -1.36], rr + 0.035, rr)
    # 四联装毒刺发射箱（左边）：箱体前端面 z = −3.35，四个管口 2 × 2
    zf = -3.35
    rbox(tan, (0.62, 0.58, 2.15), 0.09, t=g + [-2.56, 0.05, zf + 2.15])
    rbox(tan, (0.5, 0.06, 1.9), 0.02, t=g + [-2.56, 0.66, zf + 2.15])        # 箱顶的加强筋
    caps = []
    k = 0
    for yy in (0.34, -0.24):
        for xx in (-2.85, -2.27):
            c = g + [xx, yy, zf]
            tube(dark, c + [0, 0, 0.02], c + [0, 0, -0.1], 0.235, 0.19)          # 管口外沿
            disc(black, 0.19, 0.0, normal_sign=-1, t=c + [0, 0, 0.05])           # 管里的黑底（缩进去 0.15）
            lathe(black, [(0.05, 0.19), (-0.08, 0.19)], 16, np.eye(3), c)        # 管壁（看进去一圈黑）
            k += 1
            cp = Mesh()
            cyl(cp, c + [0, 0, -0.03], c + [0, 0, -0.085], 0.19, n=20, bevel=0.012)
            out['Gun_S%d' % k] = (cp, CAP, {'mk': 'sam', 'mi': k})
            STINGER.append(np.array([xx, yy, zf - 0.1]))
    # M299 导轨箱（右边）+ 上下两根导轨 + 两枚地狱火
    rbox(tan, (0.21, 0.8, 1.3), 0.06, t=g + [2.13, 0.15, -0.35])
    for k, yy in enumerate((0.52, -0.22)):
        rbox(dark, (0.06, 0.05, 1.25), 0.015, t=g + [2.4, yy + 0.27, -0.35])     # 导轨（挂在弹上面）
        rbox(dark, (0.09, 0.07, 0.08), 0.015, t=g + [2.55, yy + 0.24, -0.9])     # 前后两个吊挂
        rbox(dark, (0.09, 0.07, 0.08), 0.015, t=g + [2.55, yy + 0.24, 0.2])
        hc = g + [2.66, yy, -1.22]   # 弹心：弹长 4.56 格（1.63 米）、弹径 0.5 格
        HELL.append(hc - g)
        body, nose, yb, bb = Mesh(), Mesh(), Mesh(), Mesh()
        zt = 2.28   # 半个弹长
        lathe(nose, [(-zt, 0.0), (-zt + 0.12, 0.09), (-zt + 0.32, 0.18), (-zt + 0.55, 0.25)], 20, np.eye(3), hc)
        lathe(body, [(-zt + 0.55, 0.25), (-1.2, 0.25)], 20, np.eye(3), hc)
        lathe(yb, [(-1.2, 0.252), (-1.0, 0.252)], 20, np.eye(3), hc)
        lathe(body, [(-1.0, 0.25), (0.55, 0.25)], 20, np.eye(3), hc)
        lathe(bb, [(0.55, 0.252), (0.75, 0.252)], 20, np.eye(3), hc)
        lathe(body, [(0.75, 0.25), (zt - 0.12, 0.25), (zt, 0.2), (zt, 0.0)], 20, np.eye(3), hc)
        for q in range(4):   # 前面四片小舵、后面四片尾翼（X 形）
            a = math.pi / 4 + q * math.pi / 2
            Rq = rot_z(a)
            rbox(body, (0.16, 0.012, 0.15), 0.008, R=Rq, t=hc + Rq @ np.array([0.36, 0, 0]) + [0, 0, -1.55])
            rbox(body, (0.2, 0.014, 0.28), 0.01, R=Rq, t=hc + Rq @ np.array([0.42, 0, 0]) + [0, 0, 1.85])
        n = k + 1
        out['Gun_H%d' % n] = (body, OLIVE, {'mk': 'atgm', 'mi': n})
        out['Gun_H%dn' % n] = (nose, WHITE, {'mk': 'atgm', 'mi': n})
        out['Gun_H%dy' % n] = (yb, YELLOW, {'mk': 'atgm', 'mi': n})
        out['Gun_H%db' % n] = (bb, BROWN, {'mk': 'atgm', 'mi': n})
    out['Gun_R1'] = (tan, None, {})
    out['Gun_R2'] = (dark, DARK, {'met': True})
    out['Gun_R3'] = (black, BLACK, {})
    return out


def radar_parts(roof):
    """车身四个角的 MHR 雷达：圆鼓（沙色）+ 阵面（灰）；朝外斜 45°、往上仰 12°"""
    drum, face = Mesh(), Mesh()
    #   前面两具放在前坡上（量过的：放在车顶前角，炮塔转过去时发射箱、炮管扫到它）
    for (x, z, yaw) in ((-3.25, -5.6, 45), (3.25, -5.6, -45), (-3.25, 7.55, 135), (3.25, 7.55, -135)):
        y = roof(x, z) + 0.12
        R = rot_y(math.radians(yaw)) @ rot_x(math.radians(12))
        c = np.array([x, y + 0.86, z])
        rbox(drum, (0.18, 0.4, 0.18), 0.03, t=np.array([x, y + 0.2, z]))          # 支座
        lathe(drum, [(-0.34, 0.6), (-0.28, 0.72), (0.36, 0.72), (0.42, 0.66), (0.42, 0.0)], 28, R, c)
        lathe(face, [(-0.37, 0.0), (-0.34, 0.6)], 28, R, c)                     # 阵面（往外那一面，局部 −Z，中间微微鼓出来）
    return drum, face


# ---------------------------------------------------------------- 贴图、写 GLB
def worn_tan(size=512, seed=7):
    """沙色旧漆：大块深浅斑、细颗粒、几道往下的淡污痕"""
    from PIL import Image
    rng = np.random.default_rng(seed)
    img = np.zeros((size, size, 3))
    img[:] = TAN

    def noise(cells):
        g = rng.random((cells + 1, cells + 1))
        xs = np.linspace(0, cells, size, endpoint=False)
        i = xs.astype(int)
        f = xs - i
        f = f * f * (3 - 2 * f)
        a = g[i][:, i] * (1 - f)[None, :] + g[i][:, i + 1] * f[None, :]
        b = g[i + 1][:, i] * (1 - f)[None, :] + g[i + 1][:, i + 1] * f[None, :]
        return a * (1 - f)[:, None] + b * f[:, None]

    k = 1 + 0.07 * (noise(4) - 0.5) + 0.05 * (noise(16) - 0.5) + 0.035 * (rng.random((size, size)) - 0.5)
    streak = np.repeat(noise(64)[:1, :], size, 0)   # 只沿横向变：一道道竖着的淡污痕
    k -= 0.04 * np.clip(streak - 0.62, 0, 1) * 3
    img *= k[:, :, None]
    im = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8))
    buf = io.BytesIO()
    im.save(buf, 'PNG', optimize=True)
    return buf.getvalue()


def load():
    raw = subprocess.run(['git', '-C', ROOT, 'cat-file', 'blob', ORIG], capture_output=True, check=True).stdout
    path = os.path.join(tempfile.gettempdir(), 'riwp_%s_orig.glb' % KEY)
    open(path, 'wb').write(raw)
    J, BIN = glbio.read_glb(path)
    return J, BIN, glbio.meshes(J, BIN)


def cut_keep(ms):
    """CUT 里的块：{ 块名: (网格号, 留下的三角形号) }"""
    from erasplit import components
    out = {}
    for mi, m in enumerate(ms):
        pn = glbio.part_name(m.node)
        if pn not in CUT:
            continue
        tl, k = components(m.P, m.idx)
        drop = np.isin(tl, CUT[pn])
        P = m.P[m.idx[drop].reshape(-1)]
        assert len(P) and P[:, 0].max() < -2.2 and P[:, 0].min() > -2.6, '%s 要切的连通块不是那根立柱：模型变了？' % pn
        out[pn] = (mi, np.nonzero(~drop)[0])
    return out


def roof_fn(ms):
    T = np.concatenate([m.P[m.idx] for m in ms if glbio.part_name(m.node).startswith('Body')])
    lo, hi = T.min(1), T.max(1)

    def roof(x, z, rad=0.35):
        k = (hi[:, 0] >= x - rad) & (lo[:, 0] <= x + rad) & (hi[:, 2] >= z - rad) & (lo[:, 2] <= z + rad)
        return float(T[k][:, :, 1].max()) if k.any() else 6.0
    return roof


def box_uv(P, N, scale=0.22):
    a = np.abs(N)
    ax = a.argmax(1)
    uv = np.zeros((len(P), 2))
    for k, (u, v) in enumerate(((2, 1), (0, 2), (0, 1))):
        s = ax == k
        uv[s, 0] = P[s, u] * scale
        uv[s, 1] = P[s, v] * scale
    return uv


def main():
    opt = dict(x.split('=', 1) for x in sys.argv[1:] if '=' in x)
    J, BIN, ms = load()
    BIN = bytearray(BIN)
    roof = roof_fn(ms)
    STINGER.clear()
    HELL.clear()
    parts = {}
    tan, dark = turret_parts()
    parts['Turret_R1'] = (tan, None, {'rep': OLD}, 'Turret')
    parts['Turret_R2'] = (dark, DARK, {'met': True}, 'Turret')
    for name, (m, col, ex) in gun_parts().items():
        parts[name] = (m, col, ex, 'Gun')
    drum, face = radar_parts(roof)
    parts['Body_M1'] = (drum, None, {}, 'Body')
    parts['Body_M2'] = (face, GREY, {}, 'Body')

    if opt.get('preview'):
        preview(ms, parts, opt['preview'])
        report(roof)
        return

    # 材质：一张旧漆贴图（沙色的块）；别的块按颜色各一种
    png = worn_tan()
    while len(BIN) % 4:
        BIN.append(0)
    J['bufferViews'].append({'buffer': 0, 'byteOffset': len(BIN), 'byteLength': len(png)})
    BIN.extend(png)
    J.setdefault('images', []).append({'bufferView': len(J['bufferViews']) - 1, 'mimeType': 'image/png', 'name': 'riwp_tan'})
    J.setdefault('samplers', []).append({'magFilter': 9729, 'minFilter': 9987, 'wrapS': 10497, 'wrapT': 10497})
    J.setdefault('textures', []).append({'source': len(J['images']) - 1, 'sampler': len(J['samplers']) - 1})
    J.setdefault('materials', []).append({'name': 'V_stryker_riwp_tan', 'pbrMetallicRoughness': {
        'baseColorTexture': {'index': len(J['textures']) - 1}, 'metallicFactor': 0.0, 'roughnessFactor': 0.78}})
    mat_tex = len(J['materials']) - 1
    mats = {}

    def mat_for(col, met):
        key = (col, met)
        if key not in mats:
            lin = [round(((c / 255) ** 2.2), 4) for c in col] + [1.0]
            J['materials'].append({'name': 'V_stryker_riwp_%02x%02x%02x' % col, 'pbrMetallicRoughness': {
                'baseColorFactor': lin, 'metallicFactor': 0.55 if met else 0.0, 'roughnessFactor': 0.45 if met else 0.8}})
            mats[key] = len(J['materials']) - 1
        return mats[key]

    new_nodes, meta = [], {}

    def addbuf(arr, target=34962):
        arr = np.ascontiguousarray(arr)
        while len(BIN) % 4:
            BIN.append(0)
        J['bufferViews'].append({'buffer': 0, 'byteOffset': len(BIN), 'byteLength': arr.nbytes, 'target': target})
        BIN.extend(arr.tobytes())
        return len(J['bufferViews']) - 1

    def r3(v):
        return [round(float(x), 3) for x in v]

    for name, (m, col, ex, grp) in parts.items():
        P, N, I = m.arrays()
        lo, hi = P.min(0), P.max(0)
        ctr = (lo + hi) / 2
        uv = box_uv(P, N)
        acc = {}
        for k2, arr in (('POSITION', (P - ctr).astype(np.float32)), ('NORMAL', N.astype(np.float32)), ('TEXCOORD_0', uv.astype(np.float32))):
            bv = addbuf(arr)
            ad = {'bufferView': bv, 'componentType': 5126, 'count': int(len(arr)), 'type': 'VEC3' if arr.shape[1] == 3 else 'VEC2'}
            if k2 == 'POSITION':
                ad['min'] = [float(x) for x in arr.min(0)]
                ad['max'] = [float(x) for x in arr.max(0)]
            J['accessors'].append(ad)
            acc[k2] = len(J['accessors']) - 1
        bv = addbuf(I.reshape(-1).astype(np.uint32), 34963)
        J['accessors'].append({'bufferView': bv, 'componentType': 5125, 'count': int(I.size), 'type': 'SCALAR'})
        prim = {'attributes': acc, 'indices': len(J['accessors']) - 1, 'mode': 4,
                'material': mat_tex if col is None else mat_for(col, bool(ex.get('met')))}
        J['meshes'].append({'name': name, 'primitives': [prim]})
        J['nodes'].append({'name': 'V_%s__%s' % (KEY, name), 'mesh': len(J['meshes']) - 1, 'translation': [float(x) for x in ctr]})
        new_nodes.append(len(J['nodes']) - 1)
        e = {'g': grp, 'c': r3(ctr), 's': r3(hi - lo)}
        if col is not None:
            e['col'] = list(col)
        for k2, v in ex.items():
            e[k2] = v
        meta[name] = e
        print('  %-10s %-6s %5d 个三角形  大小 %s' % (name, grp, len(I), r3(hi - lo)))

    # 切掉立柱的车身块：剩下的三角形照原样的顶点属性（贴图坐标、法线）另存一块
    old_meta = read_old_meta()
    for pn, (mi, keep) in cut_keep(ms).items():
        m = ms[mi]
        pr = J['meshes'][m.mi]['primitives'][m.pi]
        tri = m.idx[keep]
        used = np.unique(tri.reshape(-1))
        remap = np.full(len(m.P), -1, np.int64)
        remap[used] = np.arange(len(used))
        P = m.P[used]
        lo, hi = P.min(0), P.max(0)
        ctr = (lo + hi) / 2
        acc = {}
        for k2, ai in pr['attributes'].items():
            arr = (m.P if k2 == 'POSITION' else (m.N if k2 == 'NORMAL' and m.N is not None else glbio.accessor(J, BIN, ai).astype(np.float64)))[used]
            if k2 == 'POSITION':
                arr = arr - ctr
            arr = np.ascontiguousarray(arr, dtype=np.float32)
            bv = addbuf(arr)
            ad = {'bufferView': bv, 'componentType': 5126, 'count': int(len(arr)), 'type': {2: 'VEC2', 3: 'VEC3', 4: 'VEC4'}[arr.shape[1]]}
            if k2 == 'POSITION':
                ad['min'] = [float(x) for x in arr.min(0)]
                ad['max'] = [float(x) for x in arr.max(0)]
            J['accessors'].append(ad)
            acc[k2] = len(J['accessors']) - 1
        bv = addbuf(remap[tri].reshape(-1).astype(np.uint32), 34963)
        J['accessors'].append({'bufferView': bv, 'componentType': 5125, 'count': int(tri.size), 'type': 'SCALAR'})
        prim = {'attributes': acc, 'indices': len(J['accessors']) - 1, 'mode': 4}
        if m.mat is not None:
            prim['material'] = m.mat
        name = pn + 'x'
        J['meshes'].append({'name': name, 'primitives': [prim]})
        J['nodes'].append({'name': 'V_%s__%s' % (KEY, name), 'mesh': len(J['meshes']) - 1, 'translation': [float(x) for x in ctr]})
        new_nodes.append(len(J['nodes']) - 1)
        e = {kk: v for kk, v in old_meta.get(pn, {}).items() if kk in ('col', 'met', 'a', 'm')}
        e.update({'g': 'Body', 'c': r3(ctr), 's': r3(hi - lo), 'rep': [pn]})
        meta[name] = e
        print('  %-10s Body   留 %d / %d 个三角形（切掉车顶左边那根立柱）' % (name, len(keep), len(m.idx)))
    gone = [m.ni for m in ms if glbio.part_name(m.node) in OLD or glbio.part_name(m.node) in CUT]
    for sc in J['scenes']:
        sc['nodes'] = [i for i in sc['nodes'] if i not in gone] + new_nodes
    for nd in J['nodes']:
        if 'children' in nd:
            nd['children'] = [i for i in nd['children'] if i not in gone]
    J, BIN2 = compact(J, BIN)
    dst = opt.get('to') or os.path.join(ROOT, 'models', 'veh', KEY + '.glb')
    size = glbio.write_glb(dst, J, BIN2)
    print('写好了 %s（%.1f MB）' % (os.path.relpath(dst, ROOT) if dst.startswith(ROOT) else dst, size / 1e6))
    report(roof)
    if opt.get('to'):
        return
    coax = G0 + np.array([0.66, 0.05, -2.68 + 0.3])
    sight = G0 + np.array([-1.22, 0.32, -1.29])
    write_meta(meta, {'tur': r3(T0), 'gun': r3(G0), 'muz': 5.42, 'coax': r3(coax), 'sight': r3(sight)})


def report(roof):
    print('座圈中心 tur %s、耳轴 gun %s（相对座圈 %s）、炮口离耳轴 5.42' % (T0.round(3).tolist(), G0.round(3).tolist(), (G0 - T0).round(3).tolist()))
    print('毒刺管口（耳轴系，VehDefs sam.tubes）：' + ', '.join('V(%.2f, %.2f, %.2f)' % tuple(p) for p in STINGER))
    print('地狱火弹心（耳轴系，VehDefs atgmTubes）：' + ', '.join('V(%.2f, %.2f, %.2f)' % tuple(p) for p in HELL))
    print('车顶高度：前左 %.2f 前右 %.2f 后左 %.2f 后右 %.2f' % (roof(-3.25, -5.6), roof(3.25, -5.6), roof(-3.25, 7.55), roof(3.25, 7.55)))


def preview(ms, parts, out):
    from PIL import Image
    import zrender
    os.makedirs(out, exist_ok=True)
    T_all, C_all = [], []
    cuts = cut_keep(ms)
    for mi, m in enumerate(ms):
        pn = glbio.part_name(m.node)
        if pn in OLD or len(m.idx) == 0:
            continue
        T_all.append(m.P[m.idx[cuts[pn][1]]] if pn in cuts else m.P[m.idx])
        C_all.append(np.tile(np.array((150, 140, 115), float), (len(T_all[-1]), 1)))
    for name, (m, col, ex, grp) in parts.items():
        P, N, I = m.arrays()
        T_all.append(P[I])
        C_all.append(np.tile(np.array(col if col else TAN, float), (len(I), 1)))
    T, C = np.concatenate(T_all), np.concatenate(C_all)
    for v, box, px in (('front', [-6, 4, -12, 6, 12, 12], 40), ('side', [-6, 4, -8, 6, 12, 10], 40), ('top', [-6, 4, -8, 6, 12, 10], 40), ('side2', [-6, 4, -8, 6, 12, 10], 40)):
        img, _, info = zrender.raster(T, C, v, px, box, True)
        Image.fromarray(np.clip(img, 0, 255).astype(np.uint8)).save(os.path.join(out, 'riwp_%s.png' % v))
    print('预览：' + out)


ENTRY = r' = \{ [^{}]*(?:\{[^{}]*\}[^{}]*)*\}, '
GEN = r'(?:Turret_R\d+|Gun_R\d+|Gun_S\d+|Gun_H\d+[nyb]?|Body_M\d+|Body_\d+x)'


def read_old_meta():
    """ImportedMeta 里 stryker 现有的块：{ 名字: { col, met, a, m } }（切过的块照抄原块的颜色、材质）"""
    txt = open(META, encoding='utf-8').read()
    i = txt.find('\n    %s = { ' % KEY)
    line = txt[i + 1:txt.find('\n', i + 1)]
    out = {}
    j = line.find('parts = { ') + len('parts = { ')
    for m in re.finditer(r'(\w+)' + ENTRY, line[j:]):
        body = m.group(0)
        e = {}
        mm = re.search(r'[ {]col = \{ (\d+), (\d+), (\d+) \}', body)
        if mm:
            e['col'] = [int(mm.group(1)), int(mm.group(2)), int(mm.group(3))]
        if re.search(r'[ {]met = true', body):
            e['met'] = True
        out[m.group(1)] = e
    return out


def write_meta(meta, top):
    """ImportedMeta 里 stryker 那一行：去掉上次生成的块，新块加在 parts 最前面；tur / gun / muz / coax / sight 换成这次的（原块的元数据留着）"""
    lines = open(META, encoding='utf-8').read().split('\n')
    tag = '    %s = { ' % KEY
    k = next((i for i, ln in enumerate(lines) if ln.startswith(tag)), None)
    assert k is not None, 'ImportedMeta 里没有 %s' % KEY
    ln = lines[k]
    for fld in top:
        ln = re.sub(r'(?<=[{ ])%s = (\{ [^{}]* \}|[-\d.]+), ' % fld, '', ln)
    j = ln.find('parts = { ') + len('parts = { ')
    head, tail = ln[:j], ln[j:]
    tail = re.sub(GEN + ENTRY, '', tail)
    add = ''.join('%s = %s, ' % (name, lua(meta[name])) for name in sorted(meta))
    pre = ''.join('%s = %s, ' % (f, lua(top[f])) for f in sorted(top))
    m = re.search(r'(credit = "[^"]*", )', head)
    head = head[:m.end()] + pre + head[m.end():] if m else head.replace(tag, tag + pre, 1)
    lines[k] = head + add + tail
    open(META, 'w', encoding='utf-8').write('\n'.join(lines))
    print('写好了 %s：%s 加了 %d 块（%s）' % (os.path.relpath(META, ROOT), KEY, len(meta), '、'.join(sorted(top))))


if __name__ == '__main__':
    main()
