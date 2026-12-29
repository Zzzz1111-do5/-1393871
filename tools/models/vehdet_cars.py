"""每辆车装什么、装在哪（照真车）。坐标米：x 右、y 上、z 前为负。
帆布、箱子这些不是车漆的颜色：TAN 塑料、CARD 纸箱、ODG 橄榄绿铁件（线性值由 lin 换算）"""
import math, numpy as np
from vehskin import lin
CARS = {}; TAN, CARD, ODG, GRY = lin((168, 146, 108)), lin((150, 122, 84)), lin((86, 88, 60)), lin((96, 98, 94))
def car(*keys):
    def f(fn):
        for k in keys: CARS[k] = fn
        return fn
    return f
def dress(c):
    if c.key in CARS: CARS[c.key](c)
def wire(c, ats, g=None, r=.0065, mat="black", clips=.30, **kw):
    """一根线缆 / 套管：贴着表面走，隔一段一个卡子"""
    p, n = c.snap(ats, g, r, .06)
    if len(p) < 3: return
    c.line(mat, p, g, r, nrm=n); L = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]
    for t in np.arange(clips*.5, L[-1], clips): i = int(np.clip(np.searchsorted(L, t), 1, len(p)-2)); a = p[i+1]-p[i-1]; import vehkit as vk; R = vk.frame(n[i], a); c.items.append(dict(k="conduitclip", g=g or c.b, p=p[i]-R[:, 1]*(r+.004), R=R, s=1.0, t=None))
# ================================================================ 美国
@car("m2a3")
def m2a3(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    # 车首、首上
    c.row("shoe_us", T(-.98, -2.88), T(-.98, -2.38), n=4, along="x", sit=True); wire(c, [T(-1.30, -2.60), T(-1.32, -2.2), T(-1.26, -1.75), T(-1.15, -1.55)]); wire(c, [T(1.30, -2.60), T(1.30, -2.2), T(1.12, -1.75), T(1.0, -1.62)])
    c.cable([T(1.36, -2.45), T(1.36, -1.7), T(1.33, -.9), T(1.36, .1), T(1.36, 1.0)], r=.013); c.put("grillpanel", T(1.135, -1.06), "z", sc=.95); c.put("fillercap", T(1.18, -1.62), "x"); c.put("fillercap", T(-1.22, .55), "x"); c.put("vent", T(-1.18, 1.25), "x")
    for x, z in ((1.02, -2.02), (-1.24, -2.02), (.92, 2.92), (-1.05, 2.92)): c.put("liftlug", T(x, z), "z")
    c.put("roundplate", T(-.35, 2.86), "x", sc=.0001) if 0 else None; c.put("plate30", T(.15, -1.78), "x"); c.put("horn", T(.62, -1.98), "x")
    # 车顶后部：随车工具、舱盖
    c.put("shovel", T(.80, 2.28), "z"); c.put("axe", T(.97, 2.10), "z", yaw=180); c.put("sledge", T(1.12, 2.12), "z"); c.put("crowbar", T(1.27, 2.22), "z", yaw=180); c.put("wrench", T(.97, 2.68), "z")
    c.put("grab25", T(-.20, 2.36), "x"); [c.put("hinge", T(x, 2.03), "x", quiet=True) for x in (-.55, .15)]; [c.put("latch", T(x, 2.665), "x", yaw=180, quiet=True) for x in (-.45, .05)]; c.put("extinguisher", T(-1.10, 2.55), "z"); c.put("tarp", T(-1.28, 2.62), "z", sc=.8)
    # 两侧
    for sd in (R, L): c.row("boltlo", sd(-2.15, 1.10), sd(2.88, 1.10), pitch=.17); c.row("boltlo", sd(-1.95, .745), sd(2.88, .745), pitch=.17); c.put("grab25", sd(-1.75, 1.80), "z", quiet=True); c.put("grab25", sd(2.62, 1.80), "z", quiet=True)
    c.put("step", R(-1.35, 1.32), "z", quiet=True); c.put("step", L(-1.35, 1.32), "z", quiet=True)
    # 车尾
    for x in (1.22, -1.26): c.at("wingcan", (x, 1.20, 3.32), "y", "x"); c.at("watercan", (x, 1.215, 3.32), "y", "x", tint=TAN)
    c.put("phonebox", B(1.18, 1.70), "x"); c.put("reflector", B(1.36, 1.02), "x", quiet=True); c.put("reflector", B(-1.36, 1.02), "x", quiet=True); c.put("towhook", B(-.02, .66), "x", quiet=True); c.row("boltlo", B(-.86, 2.02), B(-.86, .70), pitch=.16); c.row("boltlo", B(.80, 2.02), B(.80, .70), pitch=.16); c.put("grab25", B(-.30, 1.86), "x", quiet=True)
    # 炮塔
    c.b = "Turret"; c.put("whip", T(-.52, 1.10), "x", up=(0, 1, -.04)); c.put("whip", T(.66, 1.05), "x", up=(.03, 1, .03)); c.put("gps", T(-.02, 1.16), "x"); c.put("windsensor", T(.02, .28), "x")
    for x, z in ((-.70, -.10), (.60, .02), (-.70, .55), (.86, .72)): c.put("liftring", T(x, z), "z", quiet=True)
    c.put("grab25", T(.42, -.18), "x", quiet=True); c.put("grab25", T(-.38, .50), "x", quiet=True); c.put("grab25", T(-1.12, .15), "x"); c.put("grab25", T(-1.12, .85), "x"); c.put("latch", L(.20, 3.05), "y", quiet=True); c.put("latch", L(.75, 3.05), "y", quiet=True)
    c.put("cippanel", R(.42, 2.50), "z", quiet=True, tint=TAN); c.row("boltlo", T(-.68, 1.22), T(.55, 1.22), pitch=.12)
    # 尾舱筐里塞满的东西
    c.at("rucksack", (-.42, 2.40, 1.63), "y", "x", yaw=6); c.at("duffel", (.18, 2.40, 1.64), "y", "x", yaw=-4); c.at("rucksack", (-.48, 2.64, 1.62), "y", "x", yaw=-12, sc=.9); c.at("bedroll", (.10, 2.68, 1.66), "y", "x", yaw=3); c.at("mrebox", (.52, 2.62, 1.52), "y", "x", tint=CARD, yaw=14); c.at("bedroll", (-.02, 2.68, 1.50), "y", "x", yaw=-5); c.at("watercan", (-.70, 2.40, 1.42), "y", "z", tint=TAN, yaw=-30)
    c.at("rucksack", (.62, 2.36, 1.42), "y", "x", yaw=50, sc=.85)
    c.welds("Body", r=.0075, maxlen=60); c.welds("Turret", r=.006, maxlen=32)
