# 发动机后段（tools/models/aft_engine.py）的贴图：一张图集，底色 / 粗糙度 + 金属度 / 法线，全是这里画出来的（噪声、渐变、铆钉和孔的图案），
#   没有用任何照片或别人的贴图。照着公开照片上的样子配色：
#   · 外调节片：钛合金的灰，往后缘一段段回火色（麦秆黄 → 紫 → 蓝灰），最后缘熏黑；两边、铰链处几排铆钉，正中一道加强筋
#   · 内调节片（扩张段）：浅灰偏暖的陶瓷涂层，喉道那头熏黑、一道道往后拖的烟痕，斑驳的黄褐 / 蓝灰热斑，后缘一片片发白的沉积；密封片偏蓝灰、正中一排紧固件
#   · 收敛段：熏黑；加力筒：深色的隔热屏（每节后沿磨亮的一道边、一排冷却孔），靠稳定器那段是黄褐色多孔的防振屏、上面一片片扇形的烟黑
#   · 火焰稳定器：镍基合金暗的橄榄灰，槽底积碳；尾锥：蓝灰带褐色的热环；涡轮叶片：浅的灰绿
#   每个格子自己一套随机数种子：每次生成的图一模一样
import numpy as np


def vnoise(h, w, cy, cx, seed):
    rng = np.random.default_rng(seed)
    g = rng.random((cy + 2, cx + 2))
    ys, xs = np.linspace(0, cy, h, endpoint=False), np.linspace(0, cx, w, endpoint=False)
    y0, x0 = ys.astype(int), xs.astype(int)
    fy, fx = ys - y0, xs - x0
    fy, fx = fy * fy * (3 - 2 * fy), fx * fx * (3 - 2 * fx)
    a, b, c, d = g[y0][:, x0], g[y0][:, x0 + 1], g[y0 + 1][:, x0], g[y0 + 1][:, x0 + 1]
    return (a * (1 - fx) + b * fx) * (1 - fy)[:, None] + (c * (1 - fx) + d * fx) * fy[:, None]


def fbm(h, w, cy, cx, seed, octaves=4):
    out, amp, tot = np.zeros((h, w)), 1.0, 0.0
    for o in range(octaves):
        out += vnoise(h, w, max(1, cy * 2 ** o), max(1, cx * 2 ** o), seed * 131 + o) * amp
        tot += amp
        amp *= 0.5
    return out / tot


def sstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def mix(c0, c1, t):
    c0, c1 = np.asarray(c0, float), np.asarray(c1, float)
    t = np.asarray(t, float)[..., None]
    return c0 * (1 - t) + c1 * t


class T:   # 一个格子正在画的四张图
    def __init__(self, h, w, col, rough, metal):
        self.h, self.w = h, w
        self.v, self.u = np.meshgrid(np.linspace(0, 1, h), np.linspace(0, 1, w), indexing='ij')
        self.col = np.ones((h, w, 3)) * np.asarray(col, float)
        self.rough = np.ones((h, w)) * rough
        self.metal = np.ones((h, w)) * metal
        self.height = np.zeros((h, w))

    def tint(self, c, t):
        self.col = mix(self.col, c, np.clip(t, 0, 1)) if np.ndim(t) else self.col * (1 - t) + np.asarray(c, float) * t

    def shade(self, k):
        self.col = self.col * np.asarray(k, float)[..., None]

    def dots(self, pts, rpx, depth, dark=0.55):
        """铆钉 / 孔：pts [(u, v), …]；depth > 0 凸起、< 0 凹下去"""
        yy, xx = np.mgrid[0:self.h, 0:self.w]
        for (u, v) in pts:
            cx, cy = u * (self.w - 1), v * (self.h - 1)
            x0, x1, y0, y1 = int(max(cx - rpx - 2, 0)), int(min(cx + rpx + 3, self.w)), int(max(cy - rpx - 2, 0)), int(min(cy + rpx + 3, self.h))
            if x1 <= x0 or y1 <= y0:
                continue
            d = np.hypot(xx[y0:y1, x0:x1] - cx, yy[y0:y1, x0:x1] - cy) / rpx
            k = np.clip(1 - d, 0, 1)
            self.height[y0:y1, x0:x1] += depth * np.sqrt(k)
            ring = np.clip(1 - np.abs(d - 0.9) * 2.2, 0, 1) if depth > 0 else np.clip(1.15 - d, 0, 1)
            self.col[y0:y1, x0:x1] *= (1 - (1 - dark) * ring)[..., None]

    def line_u(self, u, wpx, depth, dark=0.6):
        d = np.abs(self.u - u) * (self.w - 1) / wpx
        k = np.clip(1 - d, 0, 1)
        self.height += depth * k
        self.col *= (1 - (1 - dark) * k)[..., None]

    def line_v(self, v, wpx, depth, dark=0.6):
        d = np.abs(self.v - v) * (self.h - 1) / wpx
        k = np.clip(1 - d, 0, 1)
        self.height += depth * k
        self.col *= (1 - (1 - dark) * k)[..., None]


def outer_flap(h, w, seed, D):
    t = T(h, w, (0.36, 0.37, 0.385), 0.44, 0.9)
    u, v = t.u, t.v
    brush = fbm(h, w, 2, 26, seed, 3)                      # 顺着长的刷痕
    t.shade(0.90 + 0.20 * brush)
    t.shade(0.94 + 0.12 * fbm(h, w, 7, 4, seed + 1, 3))    # 大块的深浅
    # 回火色：越往后缘越重，边界参差
    vv = v + (fbm(h, w, 5, 5, seed + 2, 3) - 0.5) * 0.10
    t.tint((0.47, 0.39, 0.27), 0.55 * sstep(0.60, 0.70, vv) * (1 - sstep(0.74, 0.80, vv)))     # 麦秆黄
    t.tint((0.38, 0.29, 0.40), 0.55 * sstep(0.72, 0.80, vv) * (1 - sstep(0.84, 0.89, vv)))     # 紫
    t.tint((0.24, 0.31, 0.43), 0.55 * sstep(0.82, 0.88, vv) * (1 - sstep(0.93, 0.97, vv)))     # 蓝灰
    soot = sstep(0.90, 0.99, vv)
    t.tint((0.07, 0.07, 0.075), 0.9 * soot)
    t.rough += 0.38 * soot + 0.10 * (brush - 0.5)
    t.metal -= 0.4 * soot
    # 片的两条边（照 aft_engine 的半宽）：边上一圈深一点、一排铆钉
    L_O = D['L_O']
    s = v * L_O
    L1 = L_O - 0.30
    hw = np.where(s <= L1, 0.44 - 0.04 * s / L1, 0.40 - 0.15 * np.clip((s - L1) / 0.30, 0, 1) ** 1.6)
    edge = np.abs(u - 0.5) * 0.92 / hw                     # 0 正中～1 片边
    t.shade(1 - 0.30 * sstep(0.90, 1.0, edge))
    t.height += -0.5 * sstep(0.93, 1.0, edge)
    # 正中一道加强筋（法线贴图上凸一点）
    rib = np.clip(1 - np.abs(u - 0.5) * (w - 1) / 9.0, 0, 1) * sstep(0.06, 0.10, v) * (1 - sstep(0.80, 0.84, v))
    t.height += 0.9 * rib * rib * (3 - 2 * rib)
    t.shade(1 + 0.10 * rib)
    pts = []
    for sv in np.arange(0.07, L1 - 0.02, 0.105):           # 两边各一排
        hv = 0.44 - 0.04 * sv / L1
        for sg in (-1, 1):
            pts.append((0.5 + sg * (hv - 0.045) / 0.92, sv / L_O))
    for uu in np.linspace(0.5 - 0.36 / 0.92, 0.5 + 0.36 / 0.92, 9):    # 铰链处、舌头前各一排横的
        pts.append((uu, 0.045 / L_O * 1.0 + 0.012))
        pts.append((0.5 + (uu - 0.5) * 0.9, (L1 - 0.06) / L_O))
    for sv in np.arange(0.30, L1 - 0.2, 0.21):
        pts.append((0.5, sv / L_O))
    t.dots(pts, 2.3, 0.8)
    return t


def flap_inner(h, w, D):
    t = T(h, w, (0.085, 0.085, 0.09), 0.78, 0.6)           # 外片朝里的一面：暗
    t.shade(0.85 + 0.3 * fbm(h, w, 12, 3, 77, 3))
    band = (t.u > 0.62)                                     # 副片露在外面的那条：深色钛
    c = np.array([0.215, 0.22, 0.235]) * (0.9 + 0.2 * fbm(h, w, 2, 10, 78, 3))[..., None]
    c = mix(c, (0.07, 0.07, 0.075), 0.85 * sstep(0.78, 0.92, t.v))
    t.col = np.where(band[..., None], c, t.col)
    t.rough = np.where(band, 0.5, t.rough)
    t.metal = np.where(band, 0.85, t.metal)
    t.dots([(0.80, v) for v in np.arange(0.04, 0.84, 0.045)], 1.8, 0.7)
    return t


def div_flap(h, w, seed, D):
    t = T(h, w, (0.60, 0.575, 0.52), 0.86, 0.15)
    u, v = t.u, t.v
    t.shade(0.90 + 0.20 * fbm(h, w, 6, 5, seed, 4))
    st = fbm(h, w, 1, 14, seed + 1, 3)                     # 一道道顺气流的条纹
    t.shade(0.86 + 0.28 * st)
    m1, m2 = fbm(h, w, 5, 3, seed + 2, 4), fbm(h, w, 4, 3, seed + 3, 4)
    t.tint((0.47, 0.37, 0.25), 0.50 * sstep(0.52, 0.72, m1))                 # 黄褐的热斑
    t.tint((0.38, 0.41, 0.46), 0.42 * sstep(0.55, 0.75, m2))                 # 蓝灰的热斑
    chalk = sstep(0.60, 0.80, fbm(h, w, 7, 5, seed + 4, 3)) * sstep(0.55, 0.85, v)
    t.tint((0.80, 0.78, 0.74), 0.55 * chalk)                                 # 后缘发白的沉积
    # 喉道那头熏黑，烟痕往后拖得长短不一
    reach = 0.10 + 0.34 * st ** 1.5
    soot = np.clip(1 - v / reach, 0, 1) ** 1.3
    t.tint((0.055, 0.05, 0.047), 0.93 * soot)
    t.tint((0.11, 0.10, 0.095), 0.5 * sstep(0.955, 1.0, v))                  # 后缘一条暗边
    edge = np.abs(u - 0.5) * 2
    t.tint((0.09, 0.085, 0.08), 0.75 * sstep(0.88, 0.99, edge))              # 片缝积碳
    t.rough = np.clip(t.rough + 0.08 * soot - 0.06 * chalk, 0, 1)
    # 三道浅槽（法线贴图）
    t.height += 0.35 * np.cos((u - 0.5) * 2 * np.pi * 3) * (1 - sstep(0.85, 1.0, edge))
    t.height += -0.8 * sstep(0.93, 1.0, edge)
    return t


def seal(h, w, seed, dark=False):
    t = T(h, w, (0.115, 0.11, 0.105) if dark else (0.45, 0.455, 0.47), 0.82, 0.25)
    u, v = t.u, t.v
    st = fbm(h, w, 1, 9, seed, 3)
    t.shade(0.86 + 0.28 * st)
    t.shade(0.92 + 0.16 * fbm(h, w, 6, 3, seed + 1, 3))
    if not dark:
        soot = np.clip(1 - v / (0.10 + 0.30 * st ** 1.5), 0, 1) ** 1.3
        t.tint((0.055, 0.05, 0.047), 0.93 * soot)
        t.tint((0.50, 0.40, 0.27), 0.35 * sstep(0.55, 0.75, fbm(h, w, 5, 2, seed + 2, 3)))
        t.tint((0.11, 0.10, 0.095), 0.5 * sstep(0.955, 1.0, v))
    edge = np.abs(u - 0.5) * 2
    t.tint((0.07, 0.065, 0.06), 0.6 * sstep(0.86, 1.0, edge))
    t.height += -0.8 * sstep(0.9, 1.0, edge)
    t.dots([(0.5, vv) for vv in np.arange(0.08, 0.97, 0.13 if not dark else 0.3)], 2.2, 0.8)
    return t


def conv_flap(h, w, seed):
    t = T(h, w, (0.105, 0.10, 0.095), 0.92, 0.2)
    t.shade(0.8 + 0.4 * fbm(h, w, 2, 12, seed, 3))
    t.shade(0.9 + 0.2 * fbm(h, w, 6, 6, seed + 1, 3))
    edge = np.abs(t.u - 0.5) * 2
    t.tint((0.04, 0.04, 0.04), 0.6 * sstep(0.85, 1.0, edge))
    t.tint((0.22, 0.20, 0.17), 0.35 * sstep(0.9, 1.0, t.v))     # 喉道那条棱磨亮一点
    return t


def petal_back(h, w):
    t = T(h, w, (0.165, 0.165, 0.175), 0.6, 0.8)
    t.shade(0.85 + 0.3 * fbm(h, w, 14, 3, 91, 3))
    for vv in np.arange(0.36, 0.98, 0.09):                 # 背面几道横筋
        t.line_v(vv, 2.5, 0.8, 1.15)
    return t


def shroud(h, w):
    t = T(h, w, (0.46, 0.47, 0.49), 0.42, 0.9)
    u, v = t.u, t.v
    t.shade(0.90 + 0.20 * fbm(h, w, 14, 2, 201, 3))        # 绕圈方向的刷痕
    t.shade(0.94 + 0.12 * fbm(h, w, 3, 4, 202, 3))
    t.tint((0.52, 0.45, 0.33), 0.35 * sstep(0.62, 0.9, v + (fbm(h, w, 3, 5, 203, 2) - 0.5) * 0.15))    # 后沿一点回火色
    t.tint((0.20, 0.20, 0.21), 0.5 * sstep(0.93, 1.0, v))
    t.line_u(0.0, 1.6, -1.0, 0.45)                          # 一段一条板缝
    t.line_u(1.0, 1.6, -1.0, 0.45)
    t.line_v(0.30, 1.4, -0.8, 0.6)
    pts = [(uu, 0.10) for uu in np.linspace(0.06, 0.94, 9)] + [(uu, 0.24) for uu in np.linspace(0.06, 0.94, 9)] + [(uu, 0.60) for uu in np.linspace(0.06, 0.94, 9)]
    pts += [(0.045, vv) for vv in np.linspace(0.36, 0.56, 3)] + [(0.955, vv) for vv in np.linspace(0.36, 0.56, 3)]
    t.dots(pts, 2.2, 0.8)
    return t


def liner(h, w, seed, D):
    Z = D['zs']
    z0, z1 = 0.02, Z['back']
    t = T(h, w, (0.19, 0.185, 0.175), 0.62, 0.75)
    u, v = t.u, t.v
    z = z0 + (z1 - z0) * v                                  # 每个像素的 z（往里是负的）
    st = fbm(h, w, 1, 12, seed, 3)
    t.shade(0.80 + 0.40 * st)
    t.shade(0.88 + 0.24 * fbm(h, w, 12, 4, seed + 1, 3))
    # 铰链上的压环
    ring = z > Z['lip']
    t.col = np.where(ring[..., None], np.array([0.25, 0.25, 0.26]) * (0.9 + 0.2 * st)[..., None], t.col)
    # 隔热屏：nl 圈（aft_engine 的 N_LOUV），每圈靠气流的面朝后斜着——前沿（z 小的那头，圈口）一道磨亮的棱，往后沿渐暗；
    #   一圈深一圈浅（照 F110 从喷口往里看的照片：一圈圈回火色深浅相间），靠后沿一排冷却孔
    nl = int(D.get('nl', 5))
    ln = (Z['lip'] - Z['louv']) / nl
    lou = (z <= Z['lip']) & (z > Z['louv'])
    q = np.clip((Z['lip'] - z) / ln, 0, nl - 1e-6)
    idx = np.floor(q)
    f = q - idx                                             # 0 这一圈的后沿（贴着筒壁）→ 1 前沿（圈口）
    rim = np.clip((f - 0.84) / 0.16, 0, 1)
    rng = np.random.default_rng(seed * 7 + 3)
    lvl = 0.62 + 0.5 * rng.random(nl + 1)                   # 每圈自己的深浅
    alt = np.where(idx % 2 == 0, 1.0, 0.0)
    ringc = mix(np.array([0.115, 0.11, 0.105]), np.array([0.36, 0.33, 0.28]), alt * 0.8 + 0.1) * lvl[idx.astype(int)][..., None]
    ringc = ringc * (0.82 + 0.36 * st)[..., None] * (0.72 + 0.28 * f)[..., None]
    ringc = mix(ringc, (0.42, 0.33, 0.20), 0.30 * sstep(0.45, 0.75, fbm(h, w, 9, 3, seed + 5, 3)))      # 回火的黄褐
    ringc = mix(ringc, (0.20, 0.25, 0.33), 0.25 * sstep(0.55, 0.8, fbm(h, w, 8, 3, seed + 6, 3)))       # 蓝灰
    ringc = ringc * (1.0 + 1.1 * rim)[..., None]
    t.col = np.where(lou[..., None], ringc, t.col)
    t.rough = np.where(lou, 0.66 - 0.30 * rim, t.rough)
    t.metal = np.where(lou, 0.8, t.metal)
    t.height += np.where(lou, 0.9 * rim, 0)
    pts = []
    for i in range(nl):
        zc = Z['lip'] - (i + 0.2) * ln
        pts += [((j + 0.5) / 6, (zc - z0) / (z1 - z0)) for j in range(6)]
    t.dots(pts, 1.5, -1.0, 0.3)
    # 多孔的防振屏：黄褐色，密密的小孔，上面一片片扇形的烟黑（照 F100 的照片）
    perf = (z <= Z['louv']) & (z > Z['perf'])
    base = np.array([0.40, 0.355, 0.285]) * (0.85 + 0.30 * fbm(h, w, 6, 4, seed + 2, 3))[..., None]
    scal = np.clip((fbm(h, w, 2, 3, seed + 3, 2) - 0.25) * 2.2, 0, 1)
    fz = np.clip((Z['louv'] - z) / (Z['louv'] - Z['perf']), 0, 1)
    soot = np.clip(scal * 1.2 - 0.9 * (1 - fz) + 0.25, 0, 1)
    base = mix(base, (0.045, 0.042, 0.04), 0.95 * soot)
    holes = (((u * 22) % 1.0 - 0.5) ** 2 + (((v * h / w) * 22 + 0.5 * np.floor(u * 22)) % 1.0 - 0.5) ** 2) < 0.055
    base = np.where(holes[..., None], base * 0.35, base)
    t.col = np.where(perf[..., None], base, t.col)
    t.rough = np.where(perf, 0.85, t.rough)
    t.metal = np.where(perf, 0.4, t.metal)
    t.height += np.where(perf & holes, -1.0, 0)
    t.line_v((Z['louv'] - z0) / (z1 - z0), 1.6, -0.8, 0.5)
    # 最里面（涡轮那一段）：熏黑
    deep = z <= Z['perf']
    t.col = np.where(deep[..., None], np.array([0.05, 0.048, 0.046]) * (0.8 + 0.4 * st)[..., None], t.col)
    t.rough = np.where(deep, 0.9, t.rough)
    # 越往里越暗一点（Roblox 的环境光照不进筒里，贴图里先压暗）
    t.shade(1.0 - 0.35 * sstep(0.0, 1.0, v))
    return t


def flame_holder(h, w):
    t = T(h, w, (0.30, 0.31, 0.27), 0.68, 0.7)
    u, v = t.u, t.v
    t.shade(0.82 + 0.36 * fbm(h, w, 10, 6, 301, 4))
    t.tint((0.42, 0.34, 0.22), 0.4 * sstep(0.5, 0.75, fbm(h, w, 6, 4, 302, 3)))
    t.tint((0.20, 0.26, 0.34), 0.35 * sstep(0.55, 0.8, fbm(h, w, 5, 4, 303, 3)))
    # 圈槽：v 0～0.55（0.55 是槽底），径向槽：v 0.6～1（u 0.5 是槽底）
    soot_ring = sstep(0.30, 0.55, v) * (v < 0.58)
    soot_rad = (1 - np.abs(u - 0.5) * 2.2).clip(0, 1) * (v >= 0.58)
    t.tint((0.04, 0.038, 0.035), 0.9 * np.clip(soot_ring + soot_rad, 0, 1))
    edge = ((v < 0.035) | ((v > 0.43) & (v < 0.47)) | (v > 0.955)) | ((v >= 0.58) & (np.abs(u - 0.5) > 0.44))
    t.col = np.where(edge[..., None], t.col * 1.5 + 0.05, t.col)      # 槽边磨亮
    return t


def cone(h, w):
    t = T(h, w, (0.205, 0.235, 0.275), 0.5, 0.8)
    u, v = t.u, t.v
    t.shade(0.85 + 0.3 * fbm(h, w, 8, 5, 401, 4))
    rings = fbm(h, w, 9, 1, 402, 3)
    t.tint((0.36, 0.26, 0.17), 0.5 * sstep(0.5, 0.75, rings))          # 一圈圈褐色的热环
    t.tint((0.09, 0.09, 0.10), 0.6 * sstep(0.78, 1.0, v))               # 锥底（涡轮那头）暗
    t.tint((0.30, 0.33, 0.38), 0.5 * (v < 0.2))                          # 锥顶的平台
    t.line_v(0.2, 1.5, -0.8, 0.5)
    t.dots([(0.5, 0.06)], 5, 0.8, 0.7)
    return t


def simple(h, w, col, rough, metal, seed, nz=0.3, cells=(6, 6)):
    t = T(h, w, col, rough, metal)
    t.shade(1 - nz / 2 + nz * fbm(h, w, cells[0], cells[1], seed, 3))
    return t


def disc(h, w):
    t = simple(h, w, (0.15, 0.15, 0.16), 0.55, 0.85, 501)
    r = np.hypot(t.u - 0.5, t.v - 0.5) * 2
    t.shade(1 - 0.5 * sstep(0.6, 1.0, r))
    t.dots([(0.5 + 0.22 * np.cos(a), 0.5 + 0.22 * np.sin(a)) for a in np.linspace(0, 2 * np.pi, 12, endpoint=False)], 2.5, 0.8)
    return t


def blade(h, w):
    t = simple(h, w, (0.47, 0.51, 0.455), 0.55, 0.7, 601, 0.25, (8, 2))
    t.tint((0.12, 0.12, 0.11), 0.7 * (1 - sstep(0.0, 0.25, t.v)))       # 叶根暗
    t.tint((0.30, 0.25, 0.18), 0.3 * sstep(0.6, 1.0, t.v))
    return t


def bracket(h, w):
    t = simple(h, w, (0.24, 0.24, 0.25), 0.5, 0.85, 701, 0.25)
    e = np.maximum(np.abs(t.u - 0.5), np.abs(t.v - 0.5)) * 2
    t.shade(1 - 0.45 * sstep(0.8, 1.0, e))
    t.dots([(0.5, 0.5)], 6, 0.9, 0.6)
    return t


def paint(TILES, ATLAS, D):
    base = np.zeros((ATLAS, ATLAS, 3))
    base[:] = (0.1, 0.1, 0.1)
    rough = np.ones((ATLAS, ATLAS)) * 0.7
    metal = np.ones((ATLAS, ATLAS)) * 0.5
    normal = np.zeros((ATLAS, ATLAS, 3))
    normal[:] = (0.5, 0.5, 1.0)
    made = {}
    for name, tl in TILES.items():
        h, w = tl.h, tl.w
        if name.startswith('liner'):
            t = liner(h, w, 900 + int(name[-1]) * 17, D)
        elif name in ('of0', 'of1'):
            t = outer_flap(h, w, 100 + int(name[-1]) * 31, D)
        elif name == 'ofin':
            t = flap_inner(h, w, D)
        elif name in ('ipd0', 'ipd1'):
            t = div_flap(h, w, 150 + int(name[-1]) * 41, D)
        elif name == 'seal':
            t = seal(h, w, 170)
        elif name == 'sealc':
            t = seal(h, w, 171, True)
        elif name == 'ipc':
            t = conv_flap(h, w, 180)
        elif name == 'ipback':
            t = petal_back(h, w)
        elif name == 'shroud':
            t = shroud(h, w)
        elif name == 'shin':
            t = simple(h, w, (0.075, 0.075, 0.08), 0.8, 0.6, 210)
        elif name == 'fh':
            t = flame_holder(h, w)
        elif name == 'cone':
            t = cone(h, w)
        elif name == 'back':
            t = simple(h, w, (0.028, 0.027, 0.026), 0.95, 0.2, 420)
        elif name == 'disc':
            t = disc(h, w)
        elif name == 'blade':
            t = blade(h, w)
        elif name == 'strut':
            t = simple(h, w, (0.36, 0.385, 0.35), 0.55, 0.75, 610, 0.3, (8, 2))
        elif name == 'steel':
            t = simple(h, w, (0.20, 0.20, 0.21), 0.55, 0.85, 620)
        elif name == 'lip':
            t = simple(h, w, (0.30, 0.30, 0.315), 0.45, 0.9, 630, 0.2, (2, 8))
        elif name == 'bracket':
            t = bracket(h, w)
        elif name == 'bar':
            t = simple(h, w, (0.33, 0.32, 0.295), 0.5, 0.8, 640, 0.3, (8, 2))
        else:
            t = simple(h, w, (0.3, 0.3, 0.3), 0.6, 0.6, 1)
        sl = (slice(tl.y, tl.y + h), slice(tl.x, tl.x + w))
        base[sl] = np.clip(t.col, 0, 1)
        rough[sl] = np.clip(t.rough, 0.04, 1)
        metal[sl] = np.clip(t.metal, 0, 1)
        # 法线：高度的梯度（OpenGL 那种：绿色朝图的上方）
        gy, gx = np.gradient(t.height)
        k = 1.6
        n = np.stack([-gx * k, gy * k, np.ones_like(gx)], axis=2)
        n /= np.linalg.norm(n, axis=2, keepdims=True)
        normal[sl] = n * 0.5 + 0.5
        made[name] = t
    to8 = lambda a: np.clip(np.round(a * 255), 0, 255).astype(np.uint8)
    orm = np.stack([np.ones_like(rough), rough, metal], axis=2)
    return {'base': to8(base), 'orm': to8(orm), 'normal': to8(normal)}
