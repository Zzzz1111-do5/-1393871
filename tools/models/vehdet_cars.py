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
    if c.key in CARS: return CARS[c.key](c)
    for g in ("Body", "Turret"):      # 还没专门摆过的：先有焊缝和薄板上的螺栓
        if (c.g == g).any(): c.welds(g, r=.008, maxlen=60 if g == "Body" else 30); c.panels(g, maxn=160 if g == "Body" else 80)
def wire(c, ats, g=None, r=.0065, mat="black", clips=.30, **kw):
    """一根线缆 / 套管：贴着表面走，隔一段一个卡子"""
    p, n = c.snap(ats, g, r, .06)
    if len(p) < 3: return
    c.line(mat, p, g, r, nrm=n); L = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]
    for t in np.arange(clips*.5, L[-1], clips): i = int(np.clip(np.searchsorted(L, t), 1, len(p)-2)); a = p[i+1]-p[i-1]; import vehkit as vk; R = vk.frame(n[i], a); c.items.append(dict(k="conduitclip", g=g or c.b, p=p[i]-R[:, 1]*(r+.004), R=R, s=1.0, t=None))
def seam(c, ats, g=None, r=.0055):
    """板和板之间的缝"""
    p, n = c.snap(ats, g, .0008, .10, curve=False)
    if len(p) > 1: import vehdet as vd; p, n = vd.simp(p, n, .002); c.line("seam", p, g, r, nrm=n)
def flap(c, x, front=True, sc=1.0):
    """挡泥胶皮：从车头 / 车尾正面往里打，找到翼子板最低的那一道沿，挂在上面"""
    lim = c.lo[2] if front else c.hi[2]; o = [((c.F if front else c.Bk)(x, y)) for y in np.arange(.55, 2.0, .02)]; p, n, i, ok = c.cast([a for a, _ in o], [b for _, b in o], "Body"); near = ok & (np.abs(p[:, 2]-lim) < .75)
    if not near.any(): return
    z0 = p[near, 2].min() if front else p[near, 2].max(); j = np.where(near & (np.abs(p[:, 2]-z0) < .10))[0][0]; q = p[j]; c.at("mudflap", (x, q[1]+.045, q[2]+(-.004 if front else .004)), (0, 0, -1 if front else 1), "-x" if front else "x", sc=sc)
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
# ================================================================ 中国
@car("ztz99a2")
def ztz99a2(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    # 车首：牵引钩、灯组、挡泥胶皮
    c.put("towhook", F(.70, .70), "x", quiet=True); c.put("towhook", F(-.70, .70), "x", quiet=True); c.put("sidelamp", T(1.28, -3.32), "x", up=(0, 1, 0)); c.put("sidelamp", T(-1.28, -3.32), "x", up=(0, 1, 0)); c.put("horn", T(-1.02, -2.80), "z", quiet=True)
    for x in (1.30, -1.30): flap(c, x); flap(c, x, False)
    for x, z in ((.86, -2.72), (-.86, -2.72), (.88, 2.18), (-.88, 2.18)): c.put("liftlug", T(x, z), "z", quiet=True)
    c.put("grab25", T(.0, -2.02), "x", quiet=True); wire(c, [T(1.06, -3.2), T(1.06, -2.8), T(1.02, -2.45), T(.62, -2.30)]); wire(c, [T(-1.06, -3.2), T(-1.06, -2.8), T(-1.02, -2.45), T(-.62, -2.30)])
    # 翼子板：拖缆、工具、箱子
    c.cable([T(1.585, -2.95), T(1.585, -1.6), T(1.585, -.2), T(1.585, 1.2), T(1.585, 2.45), T(1.50, 2.95)], r=.0145); c.cable([T(-1.60, -2.95), T(-1.60, -1.6), T(-1.60, -.2), T(-1.60, 1.2), T(-1.60, 2.45), T(-1.52, 2.95)], r=.0145)
    c.put("shovel", T(1.44, -.05), "z", quiet=True); c.put("crowbar", T(1.30, -.10), "z", quiet=True); c.put("sledge", T(1.44, 1.35), "z", yaw=180, quiet=True); c.put("pickaxe", T(-1.38, .95), "z", quiet=True); c.put("wrench", T(-1.24, .15), "z", quiet=True); c.put("saw", T(1.18, 1.25), "z", quiet=True)
    c.put("case70", T(-1.28, 2.52), "z", quiet=True); c.put("case40", T(-1.28, 3.00), "x", quiet=True); c.put("case70", T(1.24, 2.40), "z", quiet=True); c.put("extinguisher", T(1.42, 2.90), "z", quiet=True)
    for z in (-2.60, -2.08): c.put("fillercap", T(1.30, z), "x", quiet=True)
    # 动力舱盖板
    for x in (.64, -.64): c.put("louvers", T(x, 1.87), "x", quiet=True); c.put("grillpanel", T(x*.77, 2.98), "x", sc=.92, quiet=True); c.put("grab25", T(x*.77, 2.30), "x", quiet=True); c.put("grab25", T(x*.77, 2.60), "x", quiet=True); [c.put("hinge", T(x+u, 2.215), "x", quiet=True) for u in (-.24, .10)]
    for x0, x1 in ((-.95, -.03), (.03, .95)): c.row("boltlo", T(x0, 2.24), T(x1, 2.24), pitch=.115); c.row("boltlo", T(x0, 2.66), T(x1, 2.66), pitch=.115); c.row("boltlo", T(x0, 2.34), T(x0, 2.58), n=3); c.row("boltlo", T(x1, 2.34), T(x1, 2.58), n=3)
    c.put("fillercap", T(0, 1.60), "x", quiet=True); c.put("vent", T(-1.18, 1.62), "x", quiet=True)
    # 裙板
    for sd in (R, L): c.row("boltlo", sd(-3.2, 1.20), sd(3.05, 1.20), pitch=.19); c.row("boltlo", sd(-3.0, .52), sd(3.0, .52), pitch=.24); [c.put("hinge", sd(z, 1.245), "z", quiet=True, sit=False) for z in (-2.35, -1.45, -.55, .35, 1.25, 2.15)]; [c.put("step", sd(z, .80), "z", quiet=True) for z in (-2.7, 2.62)]
    # 车尾：牵引钩、自救木、油桶
    c.put("towhook", B(.80, .72), "x", quiet=True); c.put("towhook", B(-.80, .72), "x", quiet=True); c.at("log", (0, .80, 3.335), "y", "x", sc=.92); [c.at("logstrap", (x, .80, 3.335), "y", "x", sc=.92) for x in (-.85, 0, .85)]; c.put("phonebox", B(-1.32, 1.50), "x", quiet=True, sc=.8); c.put("reflector", B(1.38, .93), "x", quiet=True); c.put("reflector", B(-1.38, .93), "x", quiet=True)
    c.at("fillercap", (.68, 1.985, 3.66), "y", "x"); c.at("fillercap", (-.68, 1.985, 3.66), "y", "x"); c.cable([B(-.95, 1.40), B(-.4, 1.33), B(.4, 1.33), B(.95, 1.40)], r=.0125, clamps=[.5, 1.0, 1.5])
    # 炮塔：楔形装甲块的螺栓、吊环，瞄准镜、舱盖、传感器
    c.b = "Turret"
    for sg in (1, -1):
        c.row("capscrew", T(sg*.36, -1.88), T(sg*1.02, -1.80), pitch=.165, sit=True); c.row("capscrew", T(sg*.36, -1.36), T(sg*1.08, -1.26), pitch=.18, sit=True); c.put("liftring", T(sg*.62, -1.58), "x", quiet=True); c.put("liftring", T(sg*.98, -1.52), "x", quiet=True); c.row("boltlo", c.Rr(-1.80, 1.80) if sg > 0 else c.L(-1.80, 1.80), c.Rr(-1.15, 1.92) if sg > 0 else c.L(-1.15, 1.92), n=5)
        c.put("lwr", T(sg*.93, -.62), "x", quiet=True); c.put("lwr", T(sg*.93, 1.14), "x", yaw=180, quiet=True); c.put("whip", T(sg*.74, 1.12), "x", up=(0, 1, .02)); sd = R if sg > 0 else L; c.put("grab40", sd(-.18, 2.14), "z", quiet=True); c.put("grab40", sd(1.55, 2.14), "z", quiet=True); c.row("boltlo", sd(-.40, 2.245), sd(1.88, 2.245), pitch=.14); c.row("boltlo", sd(-.36, 1.82), sd(1.86, 1.86), pitch=.14)
    c.put("sighthood", T(-.53, -.98), "x", sc=.0001) if 0 else None; c.row("boltlo", T(-.73, -.66), T(-.33, -.66), n=5); c.put("wiper", T(-.44, -.80), "x", quiet=True); c.ring("boltlo", T(.53, -.74), .175, 12); c.put("grab12", T(.60, .12), "x", quiet=True); c.put("grab12", T(-.62, -.02), "x", quiet=True); c.put("latch", T(.62, .30), "x", quiet=True); c.put("periscope", T(-.50, -.44), "x", quiet=True, sc=.85); c.put("periscope", T(-.78, -.30), "x", yaw=-55, quiet=True, sc=.85)
    c.put("windsensor", T(.10, 1.14), "x", quiet=True); c.put("gps", T(.36, 1.02), "x", quiet=True); c.put("junction", T(.05, .78), "x", quiet=True); wire(c, [T(-.20, .70), T(-.02, .78)], clips=.2); wire(c, [T(.12, .78), T(.30, .96), T(.36, 1.0)], clips=.2); c.put("nightlamp", T(.15, -.62), "x", quiet=True); c.put("plate30", T(.50, .74), "x", quiet=True); c.put("fillercap", T(-.86, .55), "x", quiet=True)
    # 后面和两侧的储物筐
    for x in (-1.0, -.33, .33, 1.0): c.at("meshfloor", (x, 2.02, 1.58), "y", "x")
    for sg in (1, -1): [c.at("meshfloor", (sg*1.215, 2.02, z), "y", "z", sc=.97) for z in (-.08, .56, 1.20)]
    c.at("tarp", (-.55, 2.03, 1.63), "y", "x", yaw=2); c.at("duffel", (.42, 2.03, 1.60), "y", "x", yaw=-5); c.at("crate", (1.02, 2.03, 1.60), "y", "x", sc=.66, yaw=3); c.at("rucksack", (-1.10, 2.22, 1.60), "y", "x", yaw=20, sc=.8); c.at("bedroll", (.35, 2.28, 1.60), "y", "x", yaw=6)
    c.at("netroll", (1.215, 2.03, .75), "y", "z", sc=.92, yaw=2); c.at("ammobox", (1.21, 2.03, -.05), "y", "z", tint=ODG); c.at("jerrycan", (-1.21, 2.03, -.10), "y", "z", sc=.80, tint=ODG); c.at("jerrycan", (-1.21, 2.03, .24), "y", "z", sc=.80, tint=ODG); c.at("bedroll", (-1.21, 2.03, .72), "y", "z"); c.at("rucksack", (-1.21, 2.03, 1.18), "y", "z", yaw=-8, sc=.85); c.at("snorkel", (0, 1.98, 2.055), "y", "x")
    # 楔形装甲块、首上的拼缝
    for sg in (1, -1): seam(c, [T(sg*.70, -1.94), T(sg*.70, -1.02)]); seam(c, [T(sg*.32, -1.60), T(sg*1.12, -1.52)])
    seam(c, [T(-.95, -.42), T(-.95, 1.30)]); seam(c, [T(-.90, .40), T(.24, .40)]); seam(c, [T(.24, .40), T(.24, 1.38)])
    for x in (-.55, .55): seam(c, [T(x, -3.05), T(x, -2.32)], "Body")
    seam(c, [T(-.98, -2.70), T(.98, -2.70)], "Body")
    # 激光压制装置：机头的镜子、护板螺栓；底座一圈接线
    c.b = "LasH"; c.at("lens", (-.436, 2.665, .478), (0, 0, -1), "x", g="LasH"); c.at("grab12", (-.436, 2.768, .60), "y", "x", g="LasH", sc=.8); [c.at("boltlo", (-.436+u, 2.768, z), "y", "x", g="LasH") for u in (-.06, .06) for z in (.52, .66, .70)]
    c.b = "Body"; c.welds("Body", r=.0085, maxlen=62); c.welds("Turret", r=.0075, maxlen=42)
# ================================================================ 俄国 / 苏联
def capgrid(c, xs, zs, kit="capscrew", g=None, y=None):
    """装甲块四角的螺钉"""
    for x in xs:
        for z in zs: c.put(kit, c.T(x, z, y), "x", g=g, quiet=True, sit=True)
@car("t3485")
def t3485(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    c.cable([T(.72, -2.55), T(.98, -1.7), T(1.02, -1.15)], r=.013, clamps=[.5, 1.0]); c.cable([T(-.98, -1.15), T(-1.02, -.95), T(-1.03, -.62)], r=.013, clamps=[.3]) if 0 else None; c.put("towhook", F(.62, 1.02), "x", quiet=True); c.put("towhook", F(-.62, 1.02), "x", quiet=True); c.put("horn", T(-.62, -2.35), "z", quiet=True)
    c.put("shovel", T(1.32, -1.55), "z", quiet=True); c.put("crowbar", T(1.40, .25), "z", quiet=True, yaw=180); c.put("axe", T(-1.36, 1.10), "z", quiet=True); c.put("saw", T(1.32, -.55), "z", quiet=True, sc=.9); c.put("pickaxe", T(-1.36, 2.42), "z", quiet=True, sc=.85)
    c.put("tarp", T(-.02, 1.28), "x", sc=.9); c.put("crate", T(-1.12, -.78), "z", sc=.72, quiet=True); c.put("log", T(-1.33, .15), "z", sc=.80, quiet=True); [c.put("logstrap", T(-1.33, z), "z", sc=.80, quiet=True) for z in (-.65, .95)]
    c.row("shoe_t34", T(-.98, -2.18), T(-1.08, -1.40), n=5, along="x", sit=True, sc=.92) if 0 else None; c.row("shoe_t34", F(-.42, 1.30), F(.42, 1.30), n=2, along="x", sit=True) if 0 else None
    c.put("shackle", B(.02, .82), "x", quiet=True); c.put("fillercap", T(.62, 1.42), "x", quiet=True); c.put("fillercap", T(-.62, 1.42), "x", quiet=True); c.put("marker", B(1.10, 1.02), "x", quiet=True); c.put("marker", B(-1.10, 1.02), "x", quiet=True); c.cable([T(-.46, 2.12), T(-.2, 2.05), T(.2, 2.05), T(.46, 2.12)], r=.012, clamps=[.5])
    c.b = "Turret"; c.put("grab40", R(-.72, 1.92), "z", quiet=True); c.put("grab40", L(-.72, 1.92), "z", quiet=True); c.put("grab40", L(.55, 1.95), "z", quiet=True); c.put("periscope", T(-.42, -.92), "x", quiet=True, sc=.8); c.put("latch", T(.38, .12), "x", quiet=True); c.put("grab12", T(.38, -.10), "x", quiet=True); c.put("grab12", T(-.17, .12), "x", quiet=True); c.put("turhook", T(.55, .72), "x", quiet=True); c.put("turhook", T(-.55, .62), "x", quiet=True); c.put("bedroll", B(.32, 1.94), "x", quiet=True); c.put("rucksack", B(-.48, 1.86), "x", quiet=True, sc=.75) if 0 else None
    c.ring("boltlo", T(-.17, .02), .345, 16); c.welds("Body", r=.0085, maxlen=55); c.welds("Turret", r=.0085, maxlen=18)
@car("t90m")
def t90m(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.92, -.92): c.put("headlight", T(x, -3.12), "x", up=(0, 1, 0), sc=.85); c.put("towhook", F(x*.72, .92), "x", quiet=True); c.put("liftlug", T(x*.98, -2.10), "z", quiet=True)
    for x in (-.62, -.22, .22, .62): seam(c, [T(x, -3.05), T(x, -2.42)])
    for z in (-3.05, -2.73, -2.42): seam(c, [T(-.98, z), T(.98, z)])
    capgrid(c, (-.88, -.72, -.52, -.32, .32, .52, .72, .88), (-2.98, -2.80, -2.66, -2.49)); wire(c, [T(.92, -2.98), T(.90, -2.55), T(.70, -2.25)]); wire(c, [T(-.92, -2.98), T(-.90, -2.55), T(-.70, -2.25)]); c.put("grab25", T(0, -1.98), "x", quiet=True)
    # 翼子板：左边箱子的搭扣，右边工具；拖缆
    for z in (-2.65, -1.2, -.15, 1.0): c.put("latch", T(-1.25, z-.18), "x", quiet=True); c.put("latch", T(-1.25, z+.18), "x", quiet=True); c.put("grab12", T(-1.40, z), "z", quiet=True)
    c.put("shovel", T(1.38, -2.62), "z", quiet=True); c.put("saw", T(1.38, -1.30), "z", quiet=True); c.put("crowbar", T(1.30, .55), "z", quiet=True); c.put("pickaxe", T(1.48, 1.0), "z", quiet=True); c.put("axe", T(1.28, -.35), "z", quiet=True)
    c.cable([T(1.60, -3.0), T(1.60, -1.0), T(1.60, 1.2)], r=.014); c.cable([T(-1.58, -3.0), T(-1.58, -1.0), T(-1.58, 1.2)], r=.014); c.put("case70", T(1.36, 2.55), "z", quiet=True); c.put("fueldrum", T(-1.36, 2.55), "z", quiet=True, sc=.62) if 0 else None; c.put("case100", T(-1.36, 2.55), "z", quiet=True); c.put("extinguisher", T(1.36, 1.90), "z", quiet=True)
    c.at("log", (0, 1.02, 3.62), "y", "x", sc=.80); [c.at("logstrap", (x, 1.02, 3.62), "y", "x", sc=.80) for x in (-.7, .7)]; c.put("towhook", B(.72, .78), "x", quiet=True); c.put("towhook", B(-.72, .78), "x", quiet=True); c.put("taillight", B(1.36, 1.30), "x", quiet=True); c.put("taillight", B(-1.36, 1.30), "x", quiet=True)
    for sd in (R, L): c.row("boltlo", sd(-3.2, 1.36), sd(3.2, 1.36), pitch=.20); c.row("boltlo", sd(-2.9, .78), sd(2.6, .78), pitch=.26)
    # 炮塔
    c.b = "Turret"; c.put("whip", T(-.52, 1.55), "x", up=(0, 1, 0)); c.put("whip", T(.52, 1.55), "x", up=(0, 1, 0)); c.put("gps", T(.22, 1.18), "x", quiet=True)
    for x, z in ((-.95, -.25), (.95, -.25), (-.72, 1.15), (.72, 1.15)): c.put("turhook", T(x, z), "z", quiet=True)
    c.put("tarp", T(-.05, 1.72), "x", quiet=True, sc=.9); c.put("netroll", T(.02, 2.02), "x", quiet=True, sc=.92); c.put("bedroll", T(.12, 2.35), "x", quiet=True); c.put("case40", T(-.40, 2.35), "x", quiet=True); c.put("grab12", T(.70, .28), "x", quiet=True); c.put("grab12", T(-.62, -.05), "x", quiet=True); c.put("plate30", T(-.02, .95), "x", quiet=True); c.put("vent", T(.32, .72), "x", quiet=True, sc=.8)
    for sg, sd in ((1, R), (-1, L)): c.put("grab40", sd(.55, 1.98), "z", quiet=True); c.put("grab40", sd(1.55, 1.98), "z", quiet=True); c.row("boltlo", sd(-.35, 2.06), sd(2.3, 2.02), pitch=.17)
    seam(c, [T(-.75, 1.32), T(.75, 1.32)]); wire(c, [T(-.48, .78), T(-.30, 1.10), T(.0, 1.25), T(.22, 1.22)], clips=.25)
    c.b = "Body"; c.welds("Body", r=.0085, maxlen=60); c.welds("Turret", r=.0075, maxlen=30)
@car("t72b3")
def t72b3(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.70, -.70): c.put("towhook", F(x, .88), "x", quiet=True); c.put("liftlug", T(x*1.38, -2.05), "z", quiet=True)
    for x in (-.62, 0, .62): c.put("grillpanel", T(x, 2.55), "x", quiet=True, sc=.97)
    for x in (-.70, -.30, .14, .48): c.put("louvers", T(x, 3.15), "x", quiet=True, sc=.60)
    c.put("shovel", T(-1.62, -1.6), "z", quiet=True); c.put("crowbar", T(1.60, -2.1), "z", quiet=True); c.put("saw", T(1.45, -.6), "z", quiet=True); c.put("axe", T(-1.60, .0), "z", quiet=True)
    c.cable([T(1.64, -3.1), T(1.66, -1.2), T(1.66, .8), T(1.62, 2.3)], r=.014); c.cable([T(-1.66, -3.1), T(-1.68, -1.2), T(-1.68, .8), T(-1.64, 2.3)], r=.014)
    for z in (-1.0, .2, 1.45): c.put("latch", T(1.18, z), "x", quiet=True); c.put("latch", T(-1.18, z), "x", quiet=True)
    c.put("fillercap", T(1.40, 1.6), "x", quiet=True); c.put("fillercap", T(-1.40, 1.35), "x", quiet=True); c.put("extinguisher", T(-1.38, 2.75), "z", quiet=True); c.put("taillight", B(1.42, 1.25), "x", quiet=True); c.put("towhook", B(.70, .72), "x", quiet=True); c.put("towhook", B(-.70, .72), "x", quiet=True); c.row("boltlo", T(-.93, 2.32), T(.93, 2.32), pitch=.13); c.row("boltlo", T(-.93, 2.80), T(.93, 2.80), pitch=.13)
    c.b = "Turret"; yy = 2.72; c.put("whip", T(-.40, .98, yy), "x", up=(0, 1, 0)); c.put("gps", T(.10, .82, yy), "x", quiet=True); c.put("windsensor", T(-.12, .98, yy), "x", quiet=True)
    for x, z in ((-.86, -.55), (.86, -.50), (-.80, .62), (.80, .68)): c.put("turhook", T(x, z, yy), "z", quiet=True)
    c.put("grab12", T(-.62, .42, yy), "x", quiet=True); c.put("grab12", T(.58, .20, yy), "x", quiet=True); c.put("latch", T(.58, .46, yy), "x", quiet=True); c.at("tarp", (-.10, 1.62, 1.36), "y", "x", sc=.9); c.at("bedroll", (.72, 1.62, 1.22), "y", "x", yaw=-38); c.at("rucksack", (-.86, 1.60, 1.10), "y", "x", yaw=42, sc=.8); c.at("ammobox", (.18, 1.86, 1.34), "y", "x", tint=ODG, sc=.9)
    c.welds("Body", r=.0085, maxlen=48); c.welds("Turret", r=.0085, maxlen=26)
@car("ztz96")
def ztz96(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.70, -.70): c.put("towhook", F(x, .85), "x", quiet=True); c.put("liftlug", T(x*1.25, -2.62), "z", quiet=True); c.put("towhook", B(x, .72), "x", quiet=True)
    c.put("shovel", T(-1.50, -2.35), "z", quiet=True); c.put("crowbar", T(-1.52, -.75), "z", quiet=True); c.put("saw", T(1.50, -2.2), "z", quiet=True); c.put("pickaxe", T(1.48, 2.25), "z", quiet=True, sc=.9); c.put("axe", T(-1.48, .85), "z", quiet=True); c.put("extinguisher", T(-1.40, 2.30), "z", quiet=True)
    c.cable([T(1.60, -3.0), T(1.62, -1.2), T(1.62, .6), T(1.60, 1.7)], r=.014); c.cable([T(-1.62, 1.2), T(-1.62, 2.0), T(-1.60, 2.85)], r=.014)
    for sg in (1, -1): x0, x1 = (.10, 1.0) if sg > 0 else (-1.0, -.10); c.row("boltlo", T(x0, 1.96), T(x1, 1.96), pitch=.11); c.row("boltlo", T(x0, 2.38), T(x1, 2.38), pitch=.11); c.put("grab25", T(sg*.55, 2.06), "x", quiet=True); c.put("grab25", T(sg*.55, 2.30), "x", quiet=True); c.put("grillpanel", T(sg*.52, 2.68), "x", quiet=True, sc=.72); [c.put("hinge", T(sg*(.55+u), 1.90), "x", quiet=True) for u in (-.28, .28)]; c.put("reflector", B(sg*1.35, 1.05), "x", quiet=True)
    for sd in (R, L): c.row("boltlo", sd(-3.0, 1.28), sd(2.8, 1.28), pitch=.21); [c.put("step", sd(z, .80), "z", quiet=True) for z in (-2.6, 2.5)]
    c.b = "Turret"; c.put("whip", T(-.42, 1.22), "x", up=(0, 1, 0)); c.put("whip", T(.42, 1.22), "x", up=(0, 1, 0)); c.put("gps", T(.02, 1.05), "x", quiet=True); c.put("windsensor", T(.0, .78), "x", quiet=True); c.put("grab12", T(.62, .12), "x", quiet=True); c.put("grab12", T(-.48, .12), "x", quiet=True); c.put("lwr", T(.78, -.72), "x", quiet=True); c.put("lwr", T(-.78, -.72), "x", quiet=True)
    for x, z in ((.55, -1.25), (-.55, -1.25), (.62, .95), (-.62, .95)): c.put("liftring", T(x, z), "x", quiet=True)
    c.put("tarp", T(.0, 1.42), "x", quiet=True, sc=.95); capgrid(c, (-.92, -.60, .60, .92), (-1.42, -1.12)); c.welds("Body", r=.008, maxlen=50); c.welds("Turret", r=.008, maxlen=26)
@car("type59")
def type59(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.60, -.60): c.put("towhook", F(x, .82), "x", quiet=True); c.put("towhook", B(x, .70), "x", quiet=True)
    c.at("log", (0, .985, 3.0), "y", "x", sc=.98); [c.at("logstrap", (x, .985, 3.0), "y", "x", sc=.98) for x in (-1.05, 0, 1.05)]; c.put("shovel", T(-1.42, -1.42), "z", quiet=True); c.put("crowbar", T(-1.56, 1.35), "z", quiet=True); c.put("saw", T(1.22, -2.05), "z", quiet=True, sc=.85); c.put("axe", T(1.55, -1.15), "z", quiet=True); c.put("shoe_ru", F(-.30, 1.02), "x", quiet=True, sc=.95) if 0 else None
    c.row("shoe_ru", F(-.62, .98), F(.62, .98), n=3, along="x", sit=True, sc=.92) if 0 else None; c.put("tarp", T(0, 1.36), "x", quiet=True, sc=.95); c.put("horn", T(-.52, -2.70), "z", quiet=True); c.put("fillercap", T(.62, 1.32), "x", quiet=True) if 0 else None
    c.b = "Turret"; c.put("whip", T(-.62, .62), "x", up=(0, 1, 0)); c.put("grab40", R(.28, 1.92), "z", quiet=True); c.put("grab40", L(.28, 1.92), "z", quiet=True); c.put("grab40", B(.42, 1.72), "x", quiet=True); c.put("bedroll", B(-.42, 1.70), "x", quiet=True); c.put("grab12", T(.48, .32), "x", quiet=True); c.put("turhook", T(.72, -.75), "x", quiet=True); c.put("turhook", T(-.72, -.75), "x", quiet=True); c.welds("Body", r=.0085, maxlen=45); c.welds("Turret", r=.009, maxlen=16)
@car("m1a1i")
def m1a1i(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.92, -.92): c.put("towhook", F(x, .92), "x", quiet=True); c.put("shackle", F(x*.66, .80), "x", quiet=True); c.put("liftlug", T(x*1.45, -3.30), "z", quiet=True); c.put("headlight", T(x*1.36, -3.72), "x", up=(0, 1, 0), sc=.85, quiet=True); flap(c, x*1.55); c.put("towhook", B(x*.78, .78), "x", quiet=True); c.put("taillight", B(x*1.72, 1.30), "x", quiet=True)
    c.put("grab25", T(0, -2.62), "x", quiet=True); c.put("fillercap", T(1.42, -2.62), "x", quiet=True); c.put("fillercap", T(-1.42, -2.62), "x", quiet=True); c.row("boltlo", T(-1.0, -3.55), T(1.0, -3.55), pitch=.15); c.row("boltlo", T(-1.0, -2.95), T(1.0, -2.95), pitch=.15); seam(c, [T(-1.05, -3.25), T(1.05, -3.25)])
    c.cable([T(1.62, -3.4), T(1.64, -2.0), T(1.64, -.4)], r=.014); c.cable([T(.35, 3.55), T(.9, 3.30), T(1.35, 3.0)], r=.014, clamps=[.5]); c.put("shovel", T(-1.55, -2.9), "z", quiet=True); c.put("sledge", T(-1.42, -2.85), "z", quiet=True); c.put("crowbar", T(-1.66, -2.6), "z", quiet=True); c.put("axe", T(-1.30, -2.85), "z", quiet=True)
    for x in (.45, .95): c.put("grillpanel", T(x, 3.30), "z", quiet=True, sc=.75)
    c.put("phonebox", B(1.30, 1.30), "x", quiet=True); c.at("watercan", (.62, 1.62, 3.55), "y", "x", tint=TAN); c.at("watercan", (.22, 1.62, 3.55), "y", "x", tint=TAN, yaw=8)
    for sd in (R, L): c.row("boltlo", sd(-3.6, 1.42), sd(3.4, 1.42), pitch=.22)
    c.b = "Turret"; c.put("whip", T(-1.18, 1.95), "x", up=(0, 1, 0)); c.put("whip", T(1.18, 1.30), "x", up=(0, 1, 0)); c.put("gps", T(.95, .95), "x", quiet=True); c.put("windsensor", T(.0, 2.05), "x", quiet=True)
    for x, z in ((1.05, -1.32), (-1.05, -1.32), (1.22, 1.75), (-1.22, 1.75)): c.put("liftring", T(x, z), "x", quiet=True)
    c.at("rucksack", (-1.10, 1.92, 2.22), "y", "x", sc=.9, tint=None); c.at("duffel", (-.35, 1.94, 2.30), "y", "x", yaw=4); c.at("mrebox", (.32, 1.94, 2.22), "y", "x", tint=CARD, yaw=-6); c.at("mrebox", (.36, 2.17, 2.22), "y", "x", tint=CARD, yaw=5); c.at("rucksack", (.92, 1.92, 2.24), "y", "x", yaw=-8, sc=.95); c.at("ammobox", (-1.52, 1.95, 1.05), "y", "z", tint=ODG); c.at("bedroll", (-1.52, 1.95, 1.55), "y", "z")
    c.put("grab25", T(-.45, .98), "x", quiet=True); c.put("grab25", T(.45, .98), "x", quiet=True); c.row("boltlo", T(-.80, 1.12), T(-.10, 1.12), pitch=.115); c.row("boltlo", T(.10, 1.12), T(.80, 1.12), pitch=.115); c.row("boltlo", T(-.80, 1.92), T(.80, 1.92), pitch=.12); capgrid(c, (-1.15, -.62, .62, 1.15), (-1.72, -1.22)); seam(c, [T(-1.25, -1.05), T(1.25, -1.05)])
    c.welds("Body", r=.0085, maxlen=45); c.welds("Turret", r=.0085, maxlen=34)
# ================================================================ 美国（续）
@car("m1a2dc")
def m1a2dc(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.92, -.92): c.put("towhook", F(x, .92), "x", quiet=True); c.put("shackle", F(x*.66, .80), "x", quiet=True); c.put("liftlug", T(x*1.45, -3.25), "z", quiet=True); flap(c, x*1.55); c.put("towhook", B(x*.78, .78), "x", quiet=True)
    c.row("boltlo", T(-1.0, -3.45), T(1.0, -3.45), pitch=.15); c.row("boltlo", T(-1.0, -2.85), T(1.0, -2.85), pitch=.15); seam(c, [T(-1.05, -3.15), T(1.05, -3.15)]); c.put("grab25", T(.45, -2.55), "x", quiet=True)
    c.cable([T(1.60, -3.2), T(1.62, -2.0), T(1.62, -.6)], r=.014); c.cable([T(-1.60, -3.2), T(-1.62, -2.0), T(-1.62, -.6)], r=.014); c.put("shovel", T(1.45, -2.85), "z", quiet=True); c.put("axe", T(1.32, -2.85), "z", quiet=True); c.put("crowbar", T(-1.46, -2.7), "z", quiet=True); c.put("sledge", T(-1.32, -2.8), "z", quiet=True)
    for x in (-1.15, 1.15): c.at("watercan", (x, 1.70, 3.52), "y", "x", tint=TAN)
    c.at("crate", (-.45, 1.66, 3.48), "y", "x", sc=.75, yaw=2); c.at("mrebox", (.32, 1.66, 3.50), "y", "x", tint=CARD, yaw=-5); c.at("mrebox", (.34, 1.89, 3.50), "y", "x", tint=CARD, yaw=7); c.put("rods", T(.05, 3.12), "x", quiet=True, sc=.9) if 0 else None
    for sd in (R, L): c.row("boltlo", sd(-3.4, 1.46), sd(3.4, 1.46), pitch=.24)
    c.b = "Turret"; c.row("boltlo", T(-.68, .84), T(.72, .84), pitch=.12); c.row("boltlo", T(-.68, 2.00), T(.72, 2.00), pitch=.12); c.put("grab25", T(-.32, 1.02), "x", quiet=True); c.put("grab25", T(.38, 1.02), "x", quiet=True); capgrid(c, (-1.05, -.55, .55, 1.05), (-1.72, -1.30)); seam(c, [T(-1.20, -1.10), T(1.20, -1.10)]); seam(c, [T(.02, .86), T(.02, 1.98)])
    for x, z in ((.95, -1.05), (-.95, -1.05), (1.15, 1.85), (-1.15, 1.85)): c.put("liftring", T(x, z), "x", quiet=True)
    c.put("gps", T(1.05, 1.10), "x", quiet=True); c.at("ammobox", (-.95, 2.08, 2.56), "y", "x", tint=ODG); c.at("ammobox", (-.55, 2.08, 2.56), "y", "x", tint=ODG, yaw=4); c.at("bedroll", (.30, 2.08, 2.58), "y", "x"); c.at("watercan", (.88, 2.08, 2.58), "y", "x", tint=TAN, yaw=-4); c.welds("Body", r=.0085, maxlen=45); c.welds("Turret", r=.0085, maxlen=30)
@car("m60a3")
def m60a3(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.66, -.66): c.put("towhook", F(x, .92), "x", quiet=True); c.put("towhook", B(x, .78), "x", quiet=True)
    c.cable([T(1.02, -2.9), T(1.10, -2.2), T(1.12, -1.55)], r=.014, clamps=[.5, 1.1]); c.row("shoe_us", F(-.42, 1.12), F(.42, 1.12), n=2, along="x", sit=True) if 0 else None; c.put("shovel", T(-1.42, -2.35), "z", quiet=True); c.put("axe", T(-1.55, -2.35), "z", quiet=True); c.put("crowbar", T(1.60, -2.2), "z", quiet=True); c.put("sledge", T(1.45, -2.3), "z", quiet=True); c.put("wrench", T(1.32, -2.1), "z", quiet=True)
    c.put("case70", T(1.38, 2.55), "z", quiet=True) if 0 else None; c.put("extinguisher", T(-1.60, 2.95), "z", quiet=True); c.put("tarp", T(-1.38, 1.55), "z", quiet=True, sc=.85); c.at("jerrycan", (1.30, 1.42, 3.20), "y", "x", tint=ODG, sc=.95); c.at("jerrycan", (-1.30, 1.42, 3.20), "y", "x", tint=ODG, sc=.95)
    for x in (-.55, .55): c.put("grab25", T(x, 2.55), "x", quiet=True); c.put("fillercap", T(x*1.45, 2.05), "x", quiet=True)
    c.put("phonebox", B(1.10, 1.22), "x", quiet=True); c.put("reflector", B(-1.45, 1.12), "x", quiet=True)
    c.b = "Turret"; c.put("whip", T(-.80, 1.08), "x", up=(0, 1, 0)); c.put("whip", T(.98, .92), "x", up=(0, 1, 0)); c.put("grab40", L(-.10, 2.30), "z", quiet=True); c.put("grab40", R(-.10, 2.22), "z", quiet=True); c.put("grab12", T(-.40, .18), "x", quiet=True); c.put("windsensor", T(-.28, 1.12), "x", quiet=True)
    c.at("rucksack", (-.62, 2.10, 1.72), "y", "x", yaw=-14, sc=.95); c.at("duffel", (.05, 2.10, 1.76), "y", "x", yaw=3); c.at("rucksack", (.66, 2.10, 1.70), "y", "x", yaw=16, sc=.9); c.at("bedroll", (.0, 2.38, 1.74), "y", "x", yaw=-3); c.at("ammobox", (-.62, 2.36, 1.68), "y", "x", tint=ODG, yaw=-12); c.at("helmet", (.62, 2.33, 1.66), "y", "x")
    for x, z in ((.72, -1.35), (-.72, -1.35), (-.78, .80)): c.put("liftring", T(x, z), "x", quiet=True)
    c.welds("Body", r=.0085, maxlen=48); c.welds("Turret", r=.0085, maxlen=24)
@car("m26")
def m26(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.72, -.72): c.put("towhook", F(x, .82), "x", quiet=True); c.put("shackle", B(x, .80), "x", quiet=True); c.put("headlight", T(x*1.02, -2.82), "x", up=(0, 1, 0), quiet=True); c.put("liftlug", T(x*1.15, -2.45), "z", quiet=True)
    c.put("periscope", T(-.42, -2.28), "x", quiet=True, sc=.85); c.put("periscope", T(.42, -2.28), "x", quiet=True, sc=.85); c.put("hinge", T(-.42, -2.02), "x", quiet=True); c.put("grab12", T(-.42, -2.12), "x", quiet=True); c.put("vent", T(.0, -2.35), "x", quiet=True, sc=.9); c.put("horn", T(-.95, -2.72), "z", quiet=True)
    # 翼子板上的箱子：搭扣、铰链；工具
    for sg in (1, -1):
        for z in (-1.4, -.45, .5, 1.45): c.put("latch", T(sg*1.12, z), "z", quiet=True); c.put("hinge", T(sg*1.68, z), "z", quiet=True)
        c.row("boltlo", T(sg*1.85, -2.9), T(sg*1.85, 3.0), pitch=.24); flap(c, sg*1.55)
    c.put("shovel", T(1.40, -1.25), "z", quiet=True); c.put("axe", T(1.55, -1.3), "z", quiet=True); c.put("sledge", T(1.40, .15), "z", quiet=True); c.put("crowbar", T(1.56, .35), "z", quiet=True); c.put("pickaxe", T(-1.42, 1.3), "z", quiet=True, sc=.92); c.cable([T(-1.62, -1.6), T(-1.62, -.4), T(-1.62, .9)], r=.013); c.put("tarp", T(-1.38, -.95), "z", quiet=True, sc=.9); c.put("jerrycan", T(1.48, 2.42), "z", quiet=True, tint=ODG); c.put("jerrycan", T(1.48, 2.80), "z", quiet=True, tint=ODG); c.put("crate", T(-1.45, 2.55), "z", quiet=True, sc=.85)
    # 动力舱
    for x in (-.50, .50):
        for z in (1.78, 2.35, 2.78): c.put("louvers", T(x, z), "x", quiet=True, sc=.98 if z < 2 else .85)
    c.put("fillercap", T(-.72, 1.38), "x", quiet=True); c.put("fillercap", T(.72, 1.38), "x", quiet=True); c.put("taillight", B(1.30, 1.10), "x", quiet=True, sc=.8); c.put("marker", B(-1.30, 1.10), "x", quiet=True); c.put("phonebox", B(.55, 1.12), "x", quiet=True)
    c.b = "Turret"; c.ring("periscope", T(.48, -.22), .37, 6, along="tan", sc=.62, sit=False) if 0 else None; c.put("grab12", T(.48, -.20), "x", quiet=True); c.put("grab12", T(-.42, -.20), "x", quiet=True); c.put("hinge", T(-.42, .08), "x", quiet=True); c.put("vent", T(.10, .72), "x", quiet=True, sc=.95); c.row("shoe_us", L(.05, 2.02), L(.42, 2.02), n=3, along="y", sit=True, sc=.92); c.put("grab40", R(-.40, 2.12), "z", quiet=True); c.at("ammobox", (-.28, 1.92, 1.38), "y", "x", tint=ODG); c.at("bedroll", (.22, 1.90, 1.36), "y", "x") if 0 else c.put("bedroll", B(.10, 2.05), "x", quiet=True)
    for x, z in ((.62, -1.05), (-.62, -1.05), (.0, 1.02)): c.put("liftring", T(x, z), "x", quiet=True)
    c.welds("Body", r=.0085, maxlen=50); c.welds("Turret", r=.009, maxlen=20)
# ================================================================ 俄国 / 苏联（续）
def ru_fender(c, x=1.45, left=True, right=True, z0=-2.2):
    """苏式坦克翼子板上的随车工具"""
    T = c.T
    if right: c.put("shovel", T(x, z0), "z", quiet=True); c.put("crowbar", T(x+.08, z0+1.6), "z", quiet=True); c.put("saw", T(x-.05, z0+3.0), "z", quiet=True, sc=.9)
    if left: c.put("axe", T(-x, z0), "z", quiet=True); c.put("sledge", T(-x-.02, z0+1.2), "z", quiet=True); c.put("pickaxe", T(-x, z0+2.6), "z", quiet=True, sc=.85)
@car("t80u")
def t80u(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.66, -.66): c.put("towhook", F(x, .85), "x", quiet=True); c.put("towhook", B(x, .72), "x", quiet=True); c.put("liftlug", T(x*1.35, -2.05), "z", quiet=True)
    c.cable([T(1.62, -2.6), T(1.64, -1.2), T(1.64, .6), T(1.62, 1.9)], r=.014); c.cable([T(-1.62, -2.6), T(-1.64, -1.2), T(-1.64, .6), T(-1.62, 1.9)], r=.014); c.put("shovel", T(1.42, 2.0), "z", quiet=True); c.put("crowbar", T(-1.45, 1.9), "z", quiet=True); c.put("case70", T(-1.32, 2.72), "z", quiet=True, sc=.9); c.put("extinguisher", T(1.30, 2.75), "z", quiet=True)
    c.at("log", (0, .98, 3.42), "y", "x", sc=.86); [c.at("logstrap", (x, .98, 3.42), "y", "x", sc=.86) for x in (-.8, .8)]; c.put("fillercap", T(.62, 2.45), "x", quiet=True); c.put("fillercap", T(-.62, 2.45), "x", quiet=True); c.put("grab25", T(0, 2.62), "x", quiet=True); c.row("boltlo", T(-.95, 2.28), T(.95, 2.28), pitch=.14); c.row("boltlo", T(-.95, 2.90), T(.95, 2.90), pitch=.14)
    c.b = "Turret"; c.put("whip", T(-.72, .95), "x", up=(0, 1, 0)); c.put("grab12", T(.55, .32), "x", quiet=True); c.put("grab12", T(-.52, .62), "x", quiet=True); c.put("gps", T(-.05, .35), "x", quiet=True); c.at("tarp", (.0, 1.86, 1.52), "y", "x", sc=.62) if 0 else None; c.put("bedroll", T(-.05, 1.56), "x", quiet=True)
    for x, z in ((.72, -.62), (-.72, -.62), (.75, .82), (-.82, .55)): c.put("turhook", T(x, z), "z", quiet=True)
    c.welds("Body", r=.008, maxlen=45); c.welds("Turret", r=.0085, maxlen=26)
@car("t64")
def t64(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.62, -.62): c.put("towhook", F(x, .85), "x", quiet=True); c.put("towhook", B(x, .72), "x", quiet=True); c.put("liftlug", T(x*1.4, -1.62), "z", quiet=True)
    ru_fender(c, 1.42, z0=-2.1); c.cable([T(1.58, -2.7), T(1.60, -1.0), T(1.60, .9)], r=.013); c.at("log", (0, 1.04, 3.36), "y", "x", sc=.88); [c.at("logstrap", (x, 1.04, 3.36), "y", "x", sc=.88) for x in (-.8, .8)]
    c.put("grillpanel", T(.02, 1.78), "x", quiet=True); c.put("grillpanel", T(.62, 1.78), "x", quiet=True, sc=.8); c.row("boltlo", T(-.42, 1.50), T(.90, 1.50), pitch=.12); c.row("boltlo", T(-.42, 2.12), T(.90, 2.12), pitch=.12); c.put("fillercap", T(.35, 2.62), "x", quiet=True); c.put("tarp", T(-.05, 2.88), "x", quiet=True, sc=.9); c.put("extinguisher", T(-1.35, 2.35), "z", quiet=True)
    c.b = "Turret"; c.put("whip", T(-.55, .78), "x", up=(0, 1, 0)); c.put("grab40", L(-.10, 1.72), "z", quiet=True); c.put("grab40", R(-.10, 1.72), "z", quiet=True); c.at("snorkel", (0, 1.34, 1.30), "y", "x", sc=.80); c.put("grab12", T(-.38, .52), "x", quiet=True); c.welds("Body", r=.008, maxlen=45); c.welds("Turret", r=.0085, maxlen=16)
@car("bmp1")
def bmp1(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.62, -.62): c.put("towhook", F(x, .92), "x", quiet=True); c.put("towhook", B(x*1.1, .70), "x", quiet=True)
    c.put("shovel", T(1.02, 1.9), "z", quiet=True); c.put("crowbar", T(-1.02, 1.8), "z", quiet=True); c.put("axe", T(-1.10, .1), "z", quiet=True, sc=.9); c.cable([T(.92, -1.85), T(1.12, -1.35), T(1.18, -.75)], r=.012, clamps=[.4, .9]); c.put("log", B(0, 1.12), "x", quiet=True, sc=.62) if 0 else None; c.put("tarp", T(0, 2.72), "x", quiet=True, sc=.8); c.put("case40", T(1.12, 2.82), "z", quiet=True); c.put("grab25", B(.42, 1.10), "y", quiet=True); c.put("grab25", B(-.42, 1.10), "y", quiet=True)
    for x in (.42, -.42): c.row("latch", T(x*.35, 1.55), T(x*.35, 2.55), n=2, along="x"); c.put("grab12", T(x, 1.80), "x", quiet=True); c.put("grab12", T(x, 2.40), "x", quiet=True)
    c.b = "Turret"; c.put("grab25", R(.55, 1.66), "z", quiet=True); c.put("grab25", L(.55, 1.66), "z", quiet=True); c.welds("Body", r=.0075, maxlen=45); c.welds("Turret", r=.0075, maxlen=12)
# ================================================================ 德国
@car("leo2a7v")
def leo2a7v(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.72, -.72): c.put("shackle", F(x, .95), "x", quiet=True); c.put("towhook", B(x*1.2, .82), "x", quiet=True); c.put("mirror", T(x*2.15, -3.10), "x", quiet=True, sc=.8, up=(0, 1, 0)); c.put("liftlug", T(x*1.4, -2.95), "z", quiet=True)
    c.row("shoe_de", F(-.36, 1.28), F(.36, 1.28), n=1, along="x", sit=True) if 0 else None; c.cable([B(-1.05, 1.52), B(-.5, 1.28), B(.1, 1.22), B(.7, 1.30)], r=.014, clamps=[.4, 1.0]); c.put("shovel", T(-1.42, 2.55), "z", quiet=True); c.put("axe", T(-1.30, 2.50), "z", quiet=True); c.put("crowbar", T(1.45, 2.3), "z", quiet=True); c.put("sledge", T(1.32, 2.35), "z", quiet=True); c.put("rods", T(1.50, -.5), "z", quiet=True, sc=.8); c.put("extinguisher", T(-1.45, 3.35), "z", quiet=True)
    c.row("boltlo", T(-1.0, 2.68), T(1.0, 2.68), pitch=.13); c.row("boltlo", T(-1.0, 3.48), T(1.0, 3.48), pitch=.13); c.put("grab25", T(-.45, 2.15), "x", quiet=True); c.put("grab25", T(.45, 2.15), "x", quiet=True)
    for sd in (R, L): c.row("boltlo", sd(-3.2, 1.50), sd(3.2, 1.50), pitch=.24)
    c.b = "Turret"; c.put("windsensor", T(0, 1.78), "x", quiet=True); c.put("gps", T(.52, 1.55), "x", quiet=True); c.put("bedroll", T(-.42, 2.62), "x", quiet=True)
    for x, z in ((.92, -1.75), (-.92, -1.75), (1.05, 1.62), (-1.05, 1.62)): c.put("liftring", T(x, z), "x", quiet=True)
    capgrid(c, (-1.05, -.62, .62, 1.05), (-2.05, -1.45)); c.put("grab12", T(.58, .02), "x", quiet=True); c.put("grab12", T(-.50, -.02), "x", quiet=True); c.welds("Body", r=.008, maxlen=42); c.welds("Turret", r=.008, maxlen=26)
@car("leo2a6")
def leo2a6(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.72, -.72): c.put("shackle", F(x, .95), "x", quiet=True); c.put("towhook", B(x*1.2, .82), "x", quiet=True); c.put("liftlug", T(x*1.45, -2.85), "z", quiet=True)
    c.cable([B(-1.05, 1.50), B(-.5, 1.28), B(.1, 1.22), B(.7, 1.30)], r=.014, clamps=[.4, 1.0]); c.put("shovel", T(-1.46, 2.35), "z", quiet=True); c.put("axe", T(-1.34, 2.40), "z", quiet=True); c.put("crowbar", T(1.50, 2.2), "z", quiet=True); c.put("sledge", T(1.36, 2.30), "z", quiet=True); c.put("rods", T(1.50, .30), "z", quiet=True, sc=.8); c.put("saw", T(-1.48, .8), "z", quiet=True, sc=.9); c.put("extinguisher", T(-1.40, 3.35), "z", quiet=True)
    c.row("boltlo", T(-1.0, 2.62), T(1.0, 2.62), pitch=.13); c.row("boltlo", T(-1.0, 3.42), T(1.0, 3.42), pitch=.13); c.put("fillercap", T(-1.30, -2.55), "x", quiet=True)
    for sd in (R, L): c.row("boltlo", sd(-3.0, 1.50), sd(3.2, 1.50), pitch=.24)
    c.b = "Turret"; c.put("gps", T(.35, 1.30), "x", quiet=True); c.put("windsensor", T(0, 2.10), "x", quiet=True); capgrid(c, (-1.05, -.62, .62, 1.05), (-2.05, -1.45)); c.put("grab12", T(-.62, .05), "x", quiet=True)
    for x, z in ((.92, -1.75), (-.92, -1.75), (1.0, 1.75), (-1.0, 1.75)): c.put("liftring", T(x, z), "x", quiet=True)
    c.welds("Body", r=.008, maxlen=42); c.welds("Turret", r=.008, maxlen=26)
# ================================================================ 中国（续）
@car("zbd04g")
def zbd04g(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.62, -.62): c.put("towhook", F(x, .92), "x", quiet=True); c.put("towhook", B(x*1.1, .72), "x", quiet=True); c.put("liftlug", T(x*1.9, -2.35), "z", quiet=True); c.put("sidelamp", T(x*1.95, -2.95), "x", up=(0, 1, 0), quiet=True, sc=.85)
    c.cable([T(1.42, -2.2), T(1.50, -1.4), T(1.52, .2), T(1.50, 1.6)], r=.013); c.put("shovel", T(-1.45, -1.55), "z", quiet=True); c.put("crowbar", T(-1.52, .35), "z", quiet=True); c.put("axe", T(-1.40, 1.7), "z", quiet=True); c.put("saw", T(1.38, 2.15), "z", quiet=True, sc=.85)
    seam(c, [T(-1.4, -2.55), T(1.4, -2.55)]); seam(c, [T(-.15, -3.0), T(-.15, -1.95)]); c.put("grillpanel", T(.62, -1.55), "x", quiet=True, sc=.9); c.put("louvers", T(1.28, -1.62), "z", quiet=True, sc=.6); c.row("boltlo", T(-1.35, -2.02), T(1.0, -2.02), pitch=.16); c.put("fillercap", T(-1.30, -2.15), "x", quiet=True)
    for x in (-.42, .42): c.put("grab25", T(x, 2.12), "x", quiet=True); c.put("hinge", T(x, 1.98), "x", quiet=True); c.put("latch", T(x, 2.70), "x", quiet=True, yaw=180)
    for x in (1.28, -1.28): c.at("wingcan", (x, 1.02, 3.36), "y", "x", sc=.95); c.at("jerrycan", (x, 1.035, 3.36), "y", "x", sc=.9, tint=ODG); c.put("taillight", B(x*1.05, 1.55), "x", quiet=True, sc=.8)
    c.put("tarp", T(.0, 2.92), "x", quiet=True, sc=.9); c.put("extinguisher", T(1.22, 2.72), "z", quiet=True)
    for sd in (R, L): c.row("boltlo", sd(-2.9, 1.10), sd(2.9, 1.10), pitch=.20); c.row("boltlo", sd(-2.6, .72), sd(2.9, .72), pitch=.26); c.put("step", sd(-2.35, 1.30), "z", quiet=True)
    c.b = "Turret"; c.put("whip", T(-.72, 1.02), "x", up=(0, 1, 0)); c.put("whip", T(.82, .92), "x", up=(0, 1, 0)); c.put("gps", T(.10, 1.20), "x", quiet=True); c.put("lwr", T(.82, -.22), "x", quiet=True); c.put("lwr", T(-.82, 1.05), "x", yaw=180, quiet=True); c.put("grab12", T(-.58, .42), "x", quiet=True); c.put("grab12", T(.62, .35), "x", quiet=True)
    for x, z in ((.62, -.35), (-.95, .10), (.95, .95)): c.put("liftring", T(x, z), "x", quiet=True)
    c.put("bedroll", T(.0, 1.38), "x", quiet=True); c.welds("Body", r=.008, maxlen=45); c.welds("Turret", r=.0075, maxlen=26); c.panels("Turret", maxn=60)
@car("zbl08g")
def zbl08g(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.62, -.62): c.put("towhook", F(x, .95), "x", quiet=True); c.put("shackle", B(x*1.25, .82), "x", quiet=True); c.put("liftlug", T(x*1.75, -2.72), "z", quiet=True); c.put("liftlug", T(x*1.95, 3.45), "z", quiet=True)
    c.cable([T(1.15, -2.85), T(1.28, -1.9), T(1.30, -.4), T(1.30, 1.2)], r=.013); c.put("shovel", T(-1.28, -1.6), "z", quiet=True); c.put("axe", T(-1.30, .0), "z", quiet=True); c.put("crowbar", T(-1.30, 1.5), "z", quiet=True); c.put("sledge", T(1.28, 2.0), "z", quiet=True); c.put("extinguisher", T(1.25, 2.95), "z", quiet=True)
    for x in (-.45, .45): c.put("grab25", T(x, 2.35), "x", quiet=True); c.put("hinge", T(x, 2.05), "x", quiet=True); c.put("latch", T(x, 2.95), "x", quiet=True, yaw=180)
    c.put("tarp", T(.0, 3.35), "x", quiet=True); c.put("netroll", T(-1.02, 3.0), "z", quiet=True, sc=.7); c.put("fillercap", T(-1.05, -2.35), "x", quiet=True); c.row("boltlo", T(-.95, -3.62), T(.95, -3.62), pitch=.15); c.row("boltlo", T(.05, -2.86), T(.95, -2.86), pitch=.15); c.row("boltlo", T(.05, -1.32), T(.95, -1.32), pitch=.15)
    for sd in (R, L): c.row("boltlo", sd(-2.9, 1.52), sd(3.4, 1.52), pitch=.26); [c.put("step", sd(z, .92), "z", quiet=True) for z in (-1.85, .75)]; c.put("grab40", sd(-1.85, 1.72), "z", quiet=True); c.put("grab40", sd(1.85, 1.72), "z", quiet=True); c.put("reflector", sd(3.15, 1.35), "z", quiet=True)
    for x in (1.15, -1.15): c.at("wingcan", (x, 1.05, 3.98), "y", "x"); c.at("jerrycan", (x, 1.065, 3.98), "y", "x", tint=ODG, sc=.95); c.put("taillight", B(x*1.05, 1.72), "x", quiet=True, sc=.75)
    c.b = "Turret"; c.put("whip", T(-.82, .92), "x", up=(0, 1, 0)); c.put("whip", T(.82, .92), "x", up=(0, 1, 0)); c.put("gps", T(-.35, .85), "x", quiet=True); c.put("lwr", T(-.92, -.42), "x", quiet=True); c.put("lwr", T(.95, -.35), "x", quiet=True); c.put("grab12", T(.62, .55), "x", quiet=True)
    for x, z in ((.82, .62), (-.82, .62), (-.35, -.62)): c.put("liftring", T(x, z), "x", quiet=True)
    c.welds("Body", r=.008, maxlen=48); c.welds("Turret", r=.0075, maxlen=24); c.panels("Turret", maxn=60)
@car("pgz95")
def pgz95(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.62, -.62): c.put("towhook", F(x, .85), "x", quiet=True); c.put("towhook", B(x*1.1, .72), "x", quiet=True); c.put("liftlug", T(x*2.1, -2.35), "z", quiet=True)
    c.put("sidelamp", T(1.35, -2.72), "x", up=(0, 1, 0), quiet=True, sc=.85); c.put("sidelamp", T(-1.35, -2.72), "x", up=(0, 1, 0), quiet=True, sc=.85); c.cable([T(1.48, -1.75), T(1.52, -.6), T(1.52, .55)], r=.013); c.put("shovel", T(-1.48, -1.15), "z", quiet=True); c.put("crowbar", T(-1.56, .15), "z", quiet=True); c.put("axe", T(1.22, 2.35), "z", quiet=True); c.put("saw", T(-1.22, 2.35), "z", quiet=True, sc=.85)
    c.row("boltlo", T(-.72, -3.08), T(.82, -3.08), pitch=.13); c.row("boltlo", T(-.72, -2.48), T(.82, -2.48), pitch=.13); c.put("fillercap", T(-1.05, -.55), "x", quiet=True) if 0 else None; c.put("extinguisher", T(1.20, 2.92), "z", quiet=True); c.put("grab25", T(.30, -1.62), "x", quiet=True); c.row("shoe_ru", F(-.32, 1.12), F(.32, 1.12), n=1, along="x", sit=True) if 0 else None
    for x in (1.38, -1.38): c.put("latch", T(x, .98), "x", quiet=True); c.put("latch", T(x, 1.72), "x", quiet=True); c.put("grab12", T(x, 1.32), "z", quiet=True); c.at("jerrycan", (x, 1.02, 3.42), "y", "x", tint=ODG, sc=.9)
    for sd in (R, L): c.row("boltlo", sd(-2.6, 1.42), sd(3.0, 1.42), pitch=.24); c.put("step", sd(-2.2, 1.10), "z", quiet=True)
    c.b = "Turret"; c.put("grab25", T(.0, 1.02), "x", quiet=True); c.put("grab12", T(.0, 1.52), "x", quiet=True); c.put("gps", T(.32, 1.95), "x", quiet=True); c.put("liftring", T(.42, .55), "x", quiet=True); c.put("liftring", T(-.42, .55), "x", quiet=True); c.put("bedroll", B(.0, 2.55), "x", quiet=True); c.welds("Body", r=.008, maxlen=42); c.welds("Turret", r=.0075, maxlen=24); c.panels("Turret", maxn=70)
@car("pgz09")
def pgz09(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.62, -.62): c.put("shackle", F(x, .85), "x", quiet=True); c.put("liftlug", T(x*1.7, -2.72), "z", quiet=True)
    c.cable([T(-1.42, -2.35), T(-1.46, -1.2), T(-1.46, .2), T(-1.42, 1.4)], r=.013); c.put("crowbar", T(1.50, 1.0), "z", quiet=True); c.put("sledge", T(-1.42, 2.05), "z", quiet=True); c.put("extinguisher", T(-1.40, 2.85), "z", quiet=True); c.put("case70", T(1.38, 2.15), "z", quiet=True, sc=.85); c.row("boltlo", T(.90, -2.32), T(1.52, -2.32), pitch=.10); c.row("boltlo", T(.90, -.52), T(1.52, -.52), pitch=.10)
    for z in (-1.95, -1.42, -.88): c.put("grab12", T(1.2, z), "x", quiet=True)
    for x in (1.30, -1.30): c.put("mudflap", B(x, 1.02), "x", quiet=True) if 0 else None; c.at("jerrycan", (x, 1.02, 3.42), "y", "x", tint=ODG, sc=.92)
    c.b = "Turret"; c.put("whip", T(-.62, 2.02), "x", up=(0, 1, 0)); c.put("gps", T(.35, 1.98), "x", quiet=True); c.put("grab25", T(.0, 1.72), "x", quiet=True); c.put("grab25", T(.0, 1.28), "x", quiet=True); c.put("liftring", T(.55, 1.05), "x", quiet=True); c.put("liftring", T(-.55, 1.05), "x", quiet=True); c.put("tarp", T(.0, 2.35), "x", quiet=True, sc=.8); c.welds("Body", r=.0075, maxlen=40); c.welds("Turret", r=.0075, maxlen=26)
@car("hq17")
def hq17(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.62, -.62): c.put("towhook", B(x, .85), "x", quiet=True); c.put("liftlug", T(x*2.1, -3.35), "z", quiet=True); c.put("liftlug", T(x*2.1, 3.75), "z", quiet=True)
    c.put("shovel", T(-1.52, 3.35), "z", quiet=True); c.put("crowbar", T(1.55, 3.0), "z", quiet=True); c.put("axe", T(-1.40, 3.35), "z", quiet=True); c.put("tarp", T(.0, 4.12), "x", quiet=True); c.put("extinguisher", T(1.42, 2.55), "z", quiet=True); c.cable([T(1.58, -3.2), T(1.62, -1.5), T(1.62, .5), T(1.60, 2.2)], r=.014)
    for sd in (R, L): c.row("boltlo", sd(-3.7, 1.62), sd(3.9, 1.62), pitch=.28); [c.put("step", sd(z, 1.12), "z", quiet=True) for z in (-3.2, 3.2)]
    c.b = "Turret"; c.put("whip", T(-.92, 1.45), "x", up=(0, 1, 0)); c.put("gps", T(.65, 1.15), "x", quiet=True); [c.put("liftring", T(x, z), "x", quiet=True) for x in (.92, -.92) for z in (-.62, 1.15)]; c.welds("Body", r=.008, maxlen=50); c.welds("Turret", r=.008, maxlen=34)
@car("t625")
def t625(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.75, -.75): c.put("towhook", F(x, 1.05), "x", quiet=True); c.put("towhook", B(x, 1.02), "x", quiet=True); c.put("liftlug", T(x*2.05, -2.65), "z", quiet=True); c.put("liftlug", T(x*2.05, 4.05), "z", quiet=True); c.put("mirror", F(x*2.25, 2.35), "x", quiet=True, up=(0, 0, -1)) if 0 else None
    seam(c, [T(-1.6, -2.55), T(1.6, -2.55)]); seam(c, [T(0, -2.5), T(0, -1.2)]); c.row("boltlo", T(-1.65, -2.42), T(1.65, -2.42), pitch=.22); c.put("grillpanel", T(-.75, 3.25), "x", quiet=True); c.put("grillpanel", T(.75, 3.25), "x", quiet=True); c.put("grab25", T(-.75, 2.82), "x", quiet=True); c.put("grab25", T(.75, 2.82), "x", quiet=True); c.put("hinge", T(-.95, 2.62), "x", quiet=True); c.put("hinge", T(.95, 2.62), "x", quiet=True); c.put("fillercap", T(1.55, 3.55), "x", quiet=True); c.put("vent", T(-1.45, 3.75), "x", quiet=True)
    c.put("shovel", T(1.62, 2.9), "z", quiet=True); c.put("crowbar", T(-1.62, 2.9), "z", quiet=True); c.put("tarp", T(.0, 4.02), "x", quiet=True); c.put("whip", T(-1.45, -2.05), "x", up=(0, 1, 0)); c.put("whip", T(1.45, -2.05), "x", up=(0, 1, 0)); c.put("gps", T(.55, -2.05), "x", quiet=True)
    for sd in (R, L):
        c.row("boltlo", sd(-3.0, 2.42), sd(4.3, 2.42), pitch=.26); c.row("boltlo", sd(-.55, .95), sd(.75, .95), pitch=.2); c.put("case100", sd(.10, 1.32), "z", quiet=True, sc=.9); c.put("grab40", sd(-2.35, 2.05), "y", quiet=True); c.put("grab40", sd(-1.72, 2.05), "y", quiet=True); [c.put("hinge", sd(-1.62, y), "y", quiet=True) for y in (1.72, 2.25)]; c.put("step", sd(-2.05, 1.12), "z", quiet=True); [c.put("reflector", sd(z, 1.52), "z", quiet=True) for z in (-.95, 3.9)]
        seam(c, [sd(-2.55, 1.55), sd(-2.55, 2.55), sd(-1.60, 2.55), sd(-1.60, 1.55)])
    for x in (1.45, -1.45): c.put("taillight", B(x, 1.42), "x", quiet=True); c.put("mudflap", B(x, 1.10), "x", quiet=True) if 0 else None
    c.put("phonebox", B(1.15, 1.95), "x", quiet=True); [c.put("grab40", B(x, 2.05), "x", quiet=True) for x in (-.55, .55)]; [c.put("step", B(-1.15, y), "x", quiet=True) for y in (1.25, 1.65, 2.05)]; c.put("shackle", F(0, 1.02), "x", quiet=True)
    c.b = "Turret"; c.row("boltlo", T(-.62, 1.45), T(.62, 1.45), pitch=.13); c.put("liftring", T(.55, -.35), "x", quiet=True); c.put("liftring", T(-.55, -.35), "x", quiet=True); c.put("grab25", T(.0, .95), "x", quiet=True); c.put("plate30", T(.32, .35), "x", quiet=True); c.put("junction", T(-.42, .62), "x", quiet=True); c.welds("Body", r=.0085, maxlen=45); c.welds("Turret", r=.008, maxlen=30)
@car("sherman")
def sherman(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.62, -.62): c.put("shackle", F(x, .82), "x", quiet=True); c.put("shackle", B(x, .72), "x", quiet=True)
    c.cable([T(-1.15, -1.75), T(-1.20, -.9), T(-1.20, .3), T(-1.12, 1.0)], r=.013); c.put("tarp", T(.0, 2.42), "x", quiet=True); c.put("crate", T(-.52, 1.95), "x", quiet=True, sc=.85); c.put("duffel", T(.40, 1.92), "x", quiet=True); c.put("jerrycan", T(-.98, 1.62), "z", quiet=True, tint=ODG); c.put("jerrycan", T(-.98, 1.98), "z", quiet=True, tint=ODG); c.put("bedroll", T(-.98, 2.45), "z", quiet=True); c.put("extinguisher", T(1.10, -.35), "z", quiet=True, sc=.85)
    for sg in (1, -1): c.put("grab25", c.Rr(-1.85, 1.62) if sg > 0 else c.L(-1.85, 1.62), "y", quiet=True); c.at("mudflap", (sg*1.02, .98, -2.92), (0, 0, -1), "-x", sc=.95) if 0 else None
    c.row("shoe_us", F(-.40, 1.52), F(.40, 1.52), n=2, along="x", sit=True, sc=.85) if 0 else None
    c.b = "Turret"; c.put("grab25", T(.32, .42), "x", quiet=True); c.put("grab12", T(-.05, -.05), "x", quiet=True); c.put("grab40", L(.05, 2.22), "z", quiet=True); c.put("grab25", B(.0, 2.25), "x", quiet=True); c.at("rucksack", (.35, 1.98, 1.22), "y", "x", yaw=-8, sc=.85) if 0 else None; c.put("bedroll", B(-.02, 2.02), "x", quiet=True); c.put("helmet", T(-.62, .55), "x", quiet=True); c.welds("Body", r=.0085, maxlen=48); c.welds("Turret", r=.008, maxlen=16)
@car("m551")
def m551(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.62, -.62): c.put("shackle", F(x, .88), "x", quiet=True); c.put("towhook", B(x, .82), "x", quiet=True)
    c.put("shovel", T(1.18, 1.45), "z", quiet=True); c.put("axe", T(1.30, 1.45), "z", quiet=True); c.put("crowbar", T(-1.30, 1.35), "z", quiet=True); c.put("sledge", T(-1.18, 1.45), "z", quiet=True); c.cable([T(1.15, -2.35), T(1.28, -1.5), T(1.30, -.4), T(1.28, .65)], r=.013); c.put("jerrycan", T(-1.12, 2.45), "x", quiet=True, tint=ODG) if 0 else None
    c.put("grillpanel", T(-.18, 1.82), "x", quiet=True, sc=.85); c.put("grillpanel", T(.42, 1.82), "x", quiet=True, sc=.8); c.put("tarp", T(.0, 2.78), "x", quiet=True); c.put("crate", T(.92, 2.80), "x", quiet=True, sc=.6) if 0 else None; c.row("boltlo", T(-1.2, -2.98), T(1.2, -2.98), pitch=.15); c.put("fillercap", T(-1.12, -2.55), "x", quiet=True); c.put("phonebox", B(.92, 1.25), "x", quiet=True); c.put("grab25", T(.0, -2.35), "x", quiet=True)
    for sd in (R, L): c.row("boltlo", sd(-2.6, 1.42), sd(2.6, 1.42), pitch=.22); c.put("step", sd(-2.1, 1.18), "z", quiet=True)
    c.b = "Turret"; c.put("grab12", T(-.25, .05), "x", quiet=True); c.put("grab25", T(.52, .12), "x", quiet=True); c.put("liftring", T(-.42, .62), "x", quiet=True); c.put("liftring", T(.55, -.92), "x", quiet=True); c.at("rucksack", (.05, 1.82, 1.18), "y", "x", yaw=8, sc=.8); c.at("bedroll", (-.35, 1.80, 1.12), "y", "x", yaw=-20, sc=.8); c.welds("Body", r=.0075, maxlen=45); c.welds("Turret", r=.0075, maxlen=22)
@car("m42")
def m42(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.60, -.60): c.put("shackle", F(x, .85), "x", quiet=True); c.put("shackle", B(x, .80), "x", quiet=True)
    c.put("shovel", T(-1.38, 1.62), "z", quiet=True); c.put("axe", T(-1.48, 1.55), "z", quiet=True) if 0 else None; c.put("crowbar", T(1.52, -1.1), "z", quiet=True); c.put("rods", T(-1.48, -1.0), "z", quiet=True, sc=.85); c.cable([T(.92, 1.05), T(1.02, 1.6), T(1.0, 2.2), T(.55, 2.5), T(-.2, 2.52)], r=.013); c.put("tarp", T(-.35, 2.18), "x", quiet=True, sc=.85); c.put("crate", T(.42, 2.05), "x", quiet=True, sc=.75); c.put("ammobox", T(-.75, 1.55), "z", quiet=True, tint=ODG); c.put("ammobox", T(-.75, 1.92), "z", quiet=True, tint=ODG)
    c.put("extinguisher", T(1.38, 1.62), "z", quiet=True); c.at("jerrycan", (1.25, 1.02, 2.92), "y", "x", tint=ODG, sc=.95); c.at("jerrycan", (-1.25, 1.02, 2.92), "y", "x", tint=ODG, sc=.95)
    c.b = "Turret"; c.put("grab25", L(-.55, 1.92), "z", quiet=True); c.put("grab25", R(-.55, 1.92), "z", quiet=True); c.at("helmet", (.72, 1.62, .15), "y", "x"); c.at("ammobox", (-.62, 1.52, -.05), "y", "z", tint=ODG, yaw=12); c.welds("Body", r=.0075, maxlen=42); c.welds("Turret", r=.0075, maxlen=18)
@car("m163")
def m163(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.62, -.62): c.put("shackle", F(x, .72), "x", quiet=True); c.put("towhook", B(x, .62), "x", quiet=True); c.put("liftlug", T(x*1.8, -1.72), "z", quiet=True); c.put("liftlug", T(x*1.8, 2.12), "z", quiet=True)
    c.put("axe", T(.62, -2.12), "x", quiet=True, sc=.9) if 0 else None; c.put("crowbar", R(.35, 1.62), "z", quiet=True); c.put("shovel", L(.20, 1.55), "z", quiet=True); c.cable([L(-1.4, 1.28), L(-.5, 1.22), L(.6, 1.22), L(1.6, 1.30)], r=.013); c.cable([R(-1.4, 1.28), R(-.5, 1.22), R(.6, 1.22), R(1.6, 1.30)], r=.013)
    c.put("duffel", T(-1.02, 1.12), "z", quiet=True, sc=.95); c.put("rucksack", T(-1.02, 1.72), "z", quiet=True, sc=.9); c.put("crate", T(1.05, .98), "z", quiet=True, sc=.75); c.put("ammobox", T(1.12, 1.52), "z", quiet=True, tint=ODG); c.put("ammobox", T(.92, 1.52), "z", quiet=True, tint=ODG); c.put("netroll", T(.10, 1.98), "x", quiet=True, sc=.9); c.put("jerrycan", T(-1.10, -.25), "z", quiet=True, tint=ODG) if 0 else None
    c.row("boltlo", T(-1.2, -1.82), T(1.2, -1.82), pitch=.14); c.row("boltlo", T(-1.2, 2.20), T(1.2, 2.20), pitch=.14)
    for sd in (R, L): c.row("boltlo", sd(-1.65, 1.75), sd(2.1, 1.75), pitch=.16); c.row("boltlo", sd(-1.8, 1.04), sd(2.1, 1.04), pitch=.16); c.put("reflector", sd(1.95, 1.45), "z", quiet=True)
    for x in (1.12, -1.12): c.at("wingcan", (x, 1.02, 2.38), "y", "x", sc=.95); c.at("jerrycan", (x, 1.035, 2.38), "y", "x", tint=ODG, sc=.95)
    c.put("grab40", B(.48, 1.32), "y", quiet=True); c.put("latch", B(-.52, 1.55), "y", quiet=True); c.put("latch", B(-.52, 1.02), "y", quiet=True); c.row("boltlo", B(-.85, 1.75), B(.85, 1.75), pitch=.14)
    c.b = "Turret"; c.put("grab12", T(.0, .55), "x", quiet=True); c.welds("Body", r=.0085, maxlen=40); c.welds("Turret", r=.007, maxlen=14)
@car("adats")
def adats(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.62, -.62): c.put("shackle", F(x, .80), "x", quiet=True); c.put("towhook", B(x, .70), "x", quiet=True)
    c.put("shovel", R(.55, 1.55), "z", quiet=True); c.put("axe", R(-.65, 1.55), "z", quiet=True); c.put("crowbar", L(.40, 1.55), "z", quiet=True); c.cable([R(-1.0, 1.20), R(.0, 1.16), R(1.0, 1.16), R(1.9, 1.22)], r=.013); c.cable([L(-1.0, 1.20), L(.0, 1.16), L(1.0, 1.16), L(1.9, 1.22)], r=.013); c.put("tarp", T(-.72, 2.28), "x", quiet=True, sc=.75); c.put("case70", T(.72, 2.28), "x", quiet=True, sc=.85); c.put("netroll", T(.0, 2.62), "x", quiet=True, sc=.95); c.put("extinguisher", T(-1.22, 1.42), "z", quiet=True)
    for sd in (R, L): c.row("boltlo", sd(-1.2, 1.80), sd(2.4, 1.80), pitch=.18); c.row("boltlo", sd(-1.6, 1.04), sd(2.2, 1.04), pitch=.18)
    for x in (1.15, -1.15): c.at("wingcan", (x, 1.08, 2.62), "y", "x", sc=.95); c.at("jerrycan", (x, 1.095, 2.62), "y", "x", tint=ODG, sc=.95)
    c.b = "Turret"; c.put("grab25", T(.0, .72), "x", quiet=True); c.put("liftring", T(.38, -.25), "x", quiet=True); c.put("liftring", T(-.38, -.25), "x", quiet=True); c.put("plate30", T(.0, .32), "x", quiet=True); c.put("gps", T(.30, 1.02), "x", quiet=True); c.welds("Body", r=.0085, maxlen=36); c.welds("Turret", r=.0075, maxlen=22)
@car("stryker")
def stryker(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.62, -.62): c.put("shackle", F(x, .98), "x", quiet=True); c.put("shackle", B(x*1.1, .92), "x", quiet=True)
    c.put("shovel", T(-.92, -2.05), "x", quiet=True, sc=.9); c.put("axe", T(-.85, -2.55), "x", quiet=True, sc=.85); c.put("crowbar", T(.10, -1.72), "x", quiet=True, sc=.8) if 0 else None; c.put("extinguisher", T(-1.15, -1.55), "z", quiet=True); c.at("watercan", (.52, 2.42, .92), "y", "x", tint=TAN); c.at("mrebox", (.05, 2.42, .85), "y", "x", tint=CARD, yaw=8); c.put("whip", T(-1.28, 3.05), "x", up=(0, 1, 0)); c.put("whip", T(1.28, 3.05), "x", up=(0, 1, 0))
    for sd in (R, L): c.row("boltlo", sd(-2.0, 1.28), sd(3.0, 1.28), pitch=.24); [c.put("step", sd(z, .92), "z", quiet=True) for z in (-1.05, .62)]
    for x in (1.02, -1.02): c.put("wingcan", B(x, 1.30), "x", quiet=True) if 0 else None; c.at("jerrycan", (x, 1.10, 3.52), "y", "x", tint=ODG, sc=.95); c.put("taillight", B(x*1.18, 1.75), "x", quiet=True, sc=.8)
    c.put("grab25", T(.52, -2.55), "x", quiet=True); c.put("latch", T(.52, -2.0), "x", quiet=True)
    c.b = "Turret"; c.put("grab25", T(-.62, -.35), "z", quiet=True); c.put("junction", T(.35, .25), "x", quiet=True); c.welds("Body", r=.008, maxlen=40); c.welds("Turret", r=.007, maxlen=18)
@car("bmpt")
def bmpt(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.70, -.70): c.put("towhook", F(x, .92), "x", quiet=True); c.put("towhook", B(x, .72), "x", quiet=True)
    c.put("grillpanel", T(-.62, 2.42), "x", quiet=True, sc=.98); c.put("grillpanel", T(.0, 2.42), "x", quiet=True, sc=.98); c.put("grillpanel", T(.62, 2.42), "x", quiet=True, sc=.98); ru_fender(c, 1.42, z0=-1.9); c.put("tarp", T(-1.28, 2.55), "z", quiet=True); c.put("extinguisher", T(1.38, 2.75), "z", quiet=True); c.at("log", (0, .92, 3.42), "y", "x", sc=.80); [c.at("logstrap", (x, .92, 3.42), "y", "x", sc=.80) for x in (-.7, .7)]
    c.put("grab25", T(.30, 1.25), "x", quiet=True); c.put("grab25", T(-.42, 1.25), "x", quiet=True); c.b = "Turret"; c.put("grab25", T(.0, .72), "x", quiet=True); c.put("gps", T(.18, 1.02), "x", quiet=True); c.welds("Body", r=.0075, maxlen=45); c.welds("Turret", r=.007, maxlen=24); c.panels("Turret", maxn=60)
@car("bmp2")
def bmp2(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.62, -.62): c.put("towhook", F(x, .92), "x", quiet=True); c.put("towhook", B(x*1.1, .70), "x", quiet=True)
    c.put("shovel", R(1.35, 1.32), "z", quiet=True); c.put("crowbar", L(1.0, 1.32), "z", quiet=True); c.put("axe", R(.15, 1.32), "z", quiet=True); c.cable([T(.95, -2.4), T(1.12, -1.8), T(1.18, -1.15)], r=.012, clamps=[.4, .9]); c.put("grillpanel", T(.42, -.62), "z", quiet=True, sc=.95); c.put("grillpanel", T(.78, -.62), "z", quiet=True, sc=.95) if 0 else None
    c.put("bedroll", T(.0, 2.85), "x", quiet=True); c.put("grab12", T(-.38, 2.65), "x", quiet=True); c.put("grab12", T(.38, 2.65), "x", quiet=True); c.put("latch", T(-.38, 2.35), "x", quiet=True); c.put("latch", T(.38, 2.35), "x", quiet=True); c.row("boltlo", T(-.95, -1.38), T(-.95, -.95), n=4); c.put("grab25", B(.42, 1.12), "y", quiet=True); c.put("grab25", B(-.42, 1.12), "y", quiet=True); c.at("jerrycan", (1.18, 1.05, 3.18), "y", "x", tint=ODG, sc=.85); c.at("jerrycan", (-1.18, 1.05, 3.18), "y", "x", tint=ODG, sc=.85)
    for sd in (R, L): c.row("boltlo", sd(-2.3, 1.42), sd(2.8, 1.42), pitch=.24)
    c.b = "Turret"; c.put("whip", T(-.52, 1.42), "x", up=(0, 1, 0)); c.put("grab25", R(.95, 1.82), "z", quiet=True); c.put("grab25", L(.95, 1.82), "z", quiet=True); c.put("gps", T(-.05, 1.42), "x", quiet=True); c.welds("Body", r=.0075, maxlen=45); c.welds("Turret", r=.007, maxlen=16)
def brdm(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.55, -.55): c.put("towhook", F(x, .92), "x", quiet=True); c.put("shackle", B(x, .72), "x", quiet=True)
    c.put("shovel", L(1.25, 1.10), "z", quiet=True); c.put("axe", R(1.35, 1.10), "z", quiet=True); c.put("crowbar", R(-.15, .92), "z", quiet=True); c.cable([F(-.62, 1.02), F(-.2, .92), F(.2, .92), F(.62, 1.02)], r=.012, clamps=[.4, .85]); c.put("tarp", T(.0, 2.42), "x", quiet=True, sc=.85); c.at("jerrycan", (.62, .92, 2.88), "y", "x", tint=ODG, sc=.9); c.at("jerrycan", (-.62, .92, 2.88), "y", "x", tint=ODG, sc=.9)
    for sd in (R, L): c.row("boltlo", sd(-.85, .72), sd(.95, .72), pitch=.16); c.put("step", sd(-.35, .80), "z", quiet=True); c.put("reflector", sd(2.45, 1.02), "z", quiet=True)
    c.put("horn", T(.05, -2.45), "z", quiet=True); c.put("fillercap", T(.0, 1.12), "x", quiet=True)
@car("brdm2")
def brdm2(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; brdm(c); c.put("whip", T(.85, .55), "x", up=(0, 1, 0)); c.b = "Turret"; c.put("grab12", T(.22, .42), "x", quiet=True); c.put("liftring", T(-.28, -.02), "x", quiet=True); c.welds("Body", r=.0075, maxlen=36); c.welds("Turret", r=.007, maxlen=8)
@car("strela1")
def strela1(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; brdm(c); c.put("whip", T(-.55, -1.32), "x", up=(0, 1, 0)); c.b = "Turret"; c.put("junction", T(.0, .35, 2.6), "x", quiet=True); c.welds("Body", r=.0075, maxlen=36); c.welds("Turret", r=.006, maxlen=12)
@car("pantsir")
def pantsir(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    # 驾驶室：后视镜、门把手、雨刷、示廓灯
    for sg, sd in ((1, R), (-1, L)):
        c.put("mirror", sd(-4.78, 2.35), "-z" if sg > 0 else "z", quiet=True, up=(sg, 0, 0)) if 0 else None; c.put("grab40", sd(-3.55, 2.30), "y", quiet=True); c.put("grab40", sd(-4.45, 1.95), "y", quiet=True); c.put("latch", sd(-3.72, 2.0), "z", quiet=True); [c.put("step", sd(z, y), "z", quiet=True) for z, y in ((-4.05, 1.05), (-4.05, 1.38))]; seam(c, [sd(-4.62, 1.62), sd(-4.62, 2.95), sd(-3.42, 2.95), sd(-3.42, 1.62), sd(-4.62, 1.62)]); [c.put("hinge", sd(-4.60, y), "y", quiet=True) for y in (1.85, 2.62)]
        c.row("boltlo", sd(-2.3, 2.62), sd(3.3, 2.62), pitch=.24); c.row("boltlo", sd(-2.2, 1.72), sd(4.3, 1.72), pitch=.24); [seam(c, [sd(z, 1.62), sd(z, 2.70)]) for z in (-1.85, -.95, .0, 1.0, 2.2)]; [c.put("latch", sd(z+.42, y), "z", quiet=True) for z in (-1.85, -.95, .05, 1.05) for y in (1.85, 2.45)]; [c.put("reflector", sd(z, 1.52), "z", quiet=True) for z in (-2.6, .4, 4.2)]; c.put("case100", sd(-.35, 1.10), "z", quiet=True, sc=.95); c.put("extinguisher", sd(1.15, 1.18), "z", quiet=True)
    for x in (-.72, 0, .72): c.put("marker", T(x, -4.62), "x", quiet=True); c.put("markera", T(x*1.15, -3.32), "x", quiet=True)
    c.put("grab40", T(-.52, -3.95), "x", quiet=True); c.put("vent", T(.52, -3.75), "x", quiet=True); c.put("whip", T(-.95, -3.45), "x", up=(0, 1, 0)); c.put("whip", T(.95, -3.45), "x", up=(0, 1, 0)); c.put("gps", T(.2, -4.25), "x", quiet=True)
    for x in (.62, -.62): c.put("towhook", F(x, .72), "x", quiet=True); c.put("wiper", F(x*.8, 2.02), "x", quiet=True); c.put("taillight", B(x*1.6, 1.15), "x", quiet=True); c.put("shackle", B(x, .85), "x", quiet=True); c.put("grillpanel", T(x, 3.95), "x", quiet=True); c.put("grab25", T(x, 4.32), "x", quiet=True)
    c.put("tarp", T(.0, 3.55), "x", quiet=True) if 0 else None; c.put("shovel", T(-1.05, 4.02), "z", quiet=True, sc=.9); c.put("crowbar", T(1.05, 4.0), "z", quiet=True, sc=.8); c.put("spare", T(0, 0), "x") if 0 else None
    c.b = "Turret"; c.put("grab25", T(.0, .52), "x", quiet=True); c.put("grab25", T(.0, 1.92), "x", quiet=True); c.row("boltlo", T(-.48, .42), T(.48, .42), pitch=.12); c.row("boltlo", T(-.48, 2.42), T(.48, 2.42), pitch=.12); c.put("plate30", T(.0, 2.12), "x", quiet=True); c.put("junction", T(.32, .82), "x", quiet=True); [c.put("liftring", T(x, z), "x", quiet=True) for x in (.45, -.45) for z in (.22, 2.62)]; c.welds("Body", r=.0085, maxlen=46); c.welds("Turret", r=.0075, maxlen=26)
@car("kv1")
def kv1(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.62, -.62): c.put("towhook", F(x, .85), "x", quiet=True); c.put("towhook", B(x, .72), "x", quiet=True)
    c.cable([T(1.05, -2.6), T(1.12, -1.6), T(1.12, -.4), T(1.08, .15)], r=.0145); c.cable([T(-1.05, -2.6), T(-1.12, -1.6), T(-1.12, -.4), T(-1.08, .15)], r=.0145); c.put("shovel", T(-1.42, -1.6), "z", quiet=True); c.put("saw", T(1.42, -1.8), "z", quiet=True); c.put("crowbar", T(1.48, -.4), "z", quiet=True); c.put("log", T(-1.32, 2.32), "z", quiet=True, sc=.62) if 0 else None; c.put("tarp", T(-1.32, 2.0), "z", quiet=True, sc=.85); c.put("jerrycan", T(1.32, 1.72), "z", quiet=True, tint=ODG); c.put("jerrycan", T(1.32, 2.12), "z", quiet=True, tint=ODG); c.put("crate", T(1.30, 2.62), "z", quiet=True, sc=.75)
    c.row("shoe_ru", T(-.40, -2.92), T(.52, -2.92), n=2, along="x", sit=True) if 0 else None; c.ring("boltlo", T(-.42, 2.28), .30, 14); c.ring("boltlo", T(.42, 2.28), .30, 14); c.put("grab25", T(-.42, 2.28), "x", quiet=True); c.put("grab25", T(.42, 2.28), "x", quiet=True); c.row("boltlo", T(-.85, 2.92), T(.85, 2.92), pitch=.13); c.row("boltlo", T(-.80, -2.72), T(.80, -2.72), pitch=.13)
    c.b = "Turret"; c.put("grab40", R(.35, 2.12), "z", quiet=True); c.put("grab40", L(.35, 2.12), "z", quiet=True); c.put("turhook", T(.52, .72), "z", quiet=True); c.put("turhook", T(-.52, .72), "z", quiet=True); c.put("turhook", T(.55, -.92), "z", quiet=True); c.put("grab12", T(.0, .05), "x", quiet=True); c.ring("boltlo", T(.0, .08), .30, 14); c.put("bedroll", B(-.02, 1.98), "x", quiet=True); c.welds("Body", r=.0095, maxlen=48); c.welds("Turret", r=.0095, maxlen=20)
@car("t34m42")
def t34m42(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.62, -.62): c.put("towhook", F(x, .98), "x", quiet=True); c.put("towhook", B(x, .78), "x", quiet=True)
    c.cable([T(.92, -2.45), T(1.08, -1.6), T(1.12, -.9)], r=.013); c.put("shovel", T(1.42, -2.2), "z", quiet=True) if 0 else None; c.put("saw", T(-1.42, -.35), "z", quiet=True, sc=.9); c.put("axe", T(1.40, .22), "z", quiet=True, sc=.9) if 0 else None; c.put("crowbar", T(-1.50, -1.9), "z", quiet=True, sc=.9); c.put("tarp", T(.0, 2.32), "x", quiet=True); c.put("crate", T(-1.32, .22), "z", quiet=True, sc=.6); c.put("log", T(1.38, -1.35), "z", quiet=True, sc=.5) if 0 else None
    c.put("grab25", T(.0, .95), "x", quiet=True); c.row("boltlo", T(-.82, 1.55), T(.82, 1.55), pitch=.12); c.row("boltlo", T(-.82, 2.12), T(.82, 2.12), pitch=.12); c.put("marker", B(1.25, .98), "x", quiet=True); c.put("fillercap", T(-.78, .75), "x", quiet=True); c.put("fillercap", T(.78, .75), "x", quiet=True)
    c.b = "Turret"; c.put("grab40", R(-.12, 2.12), "z", quiet=True); c.put("grab40", L(-.12, 2.12), "z", quiet=True); c.put("turhook", T(.55, -.72), "z", quiet=True); c.put("turhook", T(-.55, -.72), "z", quiet=True); c.put("grab12", T(-.28, -.40), "x", quiet=True); c.put("grab12", T(.28, -.40), "x", quiet=True); c.put("bedroll", B(.0, 2.02), "x", quiet=True); c.welds("Body", r=.0085, maxlen=46); c.welds("Turret", r=.0085, maxlen=16)
@car("t26")
def t26(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.48, -.48): c.put("towhook", F(x, .72), "x", quiet=True, sc=.8); c.put("towhook", B(x, .62), "x", quiet=True, sc=.8)
    c.cable([T(.72, -1.95), T(.88, -1.3), T(.92, -.6), T(.92, .0)], r=.011); c.put("shovel", T(-1.02, 1.55), "z", quiet=True, sc=.9); c.put("axe", T(1.06, 1.75), "z", quiet=True, sc=.85); c.put("jerrycan", T(-1.02, .82), "z", quiet=True, tint=ODG, sc=.8); c.put("bedroll", T(.32, 1.35), "x", quiet=True, sc=.9); c.put("horn", T(-.42, -2.02), "z", quiet=True, sc=.9); c.put("grillpanel", T(.18, 1.95), "x", quiet=True, sc=.9)
    c.row("boltlo", T(-.72, -2.08), T(.72, -2.08), pitch=.09); c.row("boltlo", T(-.72, -1.52), T(.72, -1.52), pitch=.09)
    for sd in (R, L): c.row("rivet18", sd(-1.9, 1.02), sd(1.9, 1.02), pitch=.13)
    c.b = "Turret"; c.put("grab12", T(-.18, -.30), "x", quiet=True); c.put("grab25", R(.35, 2.02), "z", quiet=True); c.put("grab25", L(.35, 2.02), "z", quiet=True); c.row("rivet18", T(-.62, .20), T(.55, .20), pitch=.10); c.welds("Body", r=.007, maxlen=34); c.welds("Turret", r=.007, maxlen=14)
@car("su100")
def su100(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.62, -.62): c.put("towhook", F(x, .92), "x", quiet=True); c.put("towhook", B(x, .82), "x", quiet=True)
    c.cable([T(.98, -2.35), T(1.18, -1.6), T(1.22, -.6), T(1.18, .1)], r=.013); c.put("shovel", T(-1.28, -2.15), "z", quiet=True); c.put("saw", T(-1.28, -.75), "z", quiet=True, sc=.9); c.put("crowbar", T(1.36, -1.85), "z", quiet=True); c.put("tarp", T(.0, 2.02), "x", quiet=True); c.put("crate", T(-.52, .55), "x", quiet=True, sc=.75); c.put("rucksack", T(.42, .52), "x", quiet=True, sc=.85); c.put("grab40", T(-.42, -.62), "x", quiet=True); c.put("grab40", T(.10, -1.05), "x", quiet=True); c.put("vent", T(-.18, -.18), "x", quiet=True); c.put("periscope", T(-.62, -.92), "x", quiet=True, sc=.8); c.put("periscope", T(.0, -.92), "x", quiet=True, sc=.8); c.put("whip", T(-.82, -.45), "x", up=(0, 1, 0))
    c.row("boltlo", T(-.92, .28), T(.92, .28), pitch=.12); c.row("boltlo", T(-.85, 2.18), T(.85, 2.18), pitch=.13); c.put("grab25", T(.62, -.80), "x", quiet=True); c.ring("boltlo", T(.62, -.78), .34, 14); [c.put("grab40", sd(z, 1.62), "z", quiet=True) for sd in (R, L) for z in (-1.35, -.35)]; c.put("marker", B(1.12, .98), "x", quiet=True); c.welds("Body", r=.0085, maxlen=52)
@car("leo1")
def leo1(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.68, -.68): c.put("shackle", F(x, .92), "x", quiet=True); c.put("shackle", B(x, .85), "x", quiet=True); c.put("liftlug", T(x*1.4, -2.72), "z", quiet=True)
    c.put("shovel", T(-1.42, -1.55), "z", quiet=True); c.put("crowbar", T(1.45, 1.35), "z", quiet=True); c.put("axe", T(-1.42, 1.25), "z", quiet=True); c.put("sledge", T(1.42, .15), "z", quiet=True); c.cable([T(-.95, 1.85), T(-.75, 2.12), T(.0, 2.15), T(.75, 2.12), T(.95, 1.85)], r=.0135); c.put("grillpanel", T(-.32, 2.62), "z", quiet=True); c.put("grillpanel", T(.18, 2.62), "z", quiet=True); c.row("boltlo", T(-.62, 2.12), T(.62, 2.12), pitch=.12) if 0 else None; c.row("boltlo", T(-.95, 3.10), T(.95, 3.10), pitch=.13); c.put("fillercap", T(-1.05, 2.05), "x", quiet=True); c.put("fillercap", T(1.05, 2.05), "x", quiet=True); c.put("phonebox", B(.95, 1.32), "x", quiet=True); c.put("grab25", T(.62, -2.62), "x", quiet=True)
    c.b = "Turret"; c.put("grab12", T(-.60, .02), "x", quiet=True); c.put("grab12", T(.58, .02), "x", quiet=True); c.put("liftring", T(.82, -1.15), "x", quiet=True); c.put("liftring", T(-.82, -1.15), "x", quiet=True); c.put("windsensor", T(.05, .72), "x", quiet=True); c.at("duffel", (-.52, 1.92, 1.32), "y", "x", yaw=12, sc=.9); c.at("rucksack", (.62, 1.92, 1.30), "y", "x", yaw=-14, sc=.9); c.put("grab40", R(-.45, 2.12), "z", quiet=True); c.put("grab40", L(-.45, 2.12), "z", quiet=True); c.welds("Body", r=.008, maxlen=42); c.welds("Turret", r=.0085, maxlen=18)
@car("mbt70")
def mbt70(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.70, -.70): c.put("shackle", F(x, .92), "x", quiet=True); c.put("towhook", B(x, .85), "x", quiet=True); c.put("liftlug", T(x*1.5, -3.05), "z", quiet=True)
    c.row("boltlo", T(-1.2, -3.42), T(1.2, -3.42), pitch=.14); seam(c, [T(-1.5, -2.85), T(1.5, -2.85)]); c.put("shovel", T(-1.42, 2.55), "z", quiet=True); c.put("axe", T(-1.28, 2.60), "z", quiet=True); c.put("crowbar", T(1.45, 2.4), "z", quiet=True); c.put("sledge", T(1.30, 2.55), "z", quiet=True); c.cable([T(-1.05, 3.22), T(-.4, 3.12), T(.4, 3.12), T(1.05, 3.22)], r=.0135)
    for x in (-.62, .0, .62): c.put("louvers", T(x, 2.72), "x", quiet=True, sc=.98)
    c.row("boltlo", T(-.95, 2.46), T(.95, 2.46), pitch=.13); c.row("boltlo", T(-.95, 2.98), T(.95, 2.98), pitch=.13); c.put("fillercap", T(-1.32, 2.05), "x", quiet=True); c.put("fillercap", T(1.32, 2.05), "x", quiet=True); c.put("phonebox", B(1.12, 1.25), "x", quiet=True); c.put("taillight", B(1.45, 1.22), "x", quiet=True); c.put("taillight", B(-1.45, 1.22), "x", quiet=True)
    for sd in (R, L): c.row("boltlo", sd(-3.2, 1.22), sd(3.2, 1.22), pitch=.24)
    c.b = "Turret"; seam(c, [T(-1.0, .45), T(1.0, .45)]); seam(c, [T(0, .45), T(0, 1.85)]); c.row("boltlo", T(-.98, .55), T(-.98, 1.82), pitch=.14); c.row("boltlo", T(.98, .55), T(.98, 1.82), pitch=.14); c.put("grab40", T(-.5, 1.15), "x", quiet=True); c.put("grab40", T(.5, 1.15), "x", quiet=True); c.put("whips", T(-.95, 1.72), "x", up=(0, 1, 0)); c.put("windsensor", T(.0, 1.95), "x", quiet=True)
    for x, z in ((.95, -1.72), (-.95, -1.72), (1.12, 1.2), (-1.12, 1.2)): c.put("liftring", T(x, z), "x", quiet=True)
    c.put("grab12", T(.38, -.12), "x", quiet=True); c.put("grab12", T(-.58, -1.05), "x", quiet=True); c.put("periscope", T(.38, -.62), "x", quiet=True, sc=.85); c.put("periscope", T(-.58, -1.52), "x", quiet=True, sc=.85); c.at("tarp", (.0, 1.98, 2.18), "y", "x"); c.at("duffel", (-.72, 1.98, 2.18), "y", "x", yaw=5) if 0 else None; capgrid(c, (-.72, .72), (-2.15, -1.85)); c.welds("Body", r=.0085, maxlen=40); c.welds("Turret", r=.0085, maxlen=24)
@car("gepard1a2")
def gepard1a2(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.68, -.68): c.put("shackle", F(x, .92), "x", quiet=True); c.put("shackle", B(x, .85), "x", quiet=True)
    c.put("shovel", T(-1.45, 1.35), "z", quiet=True); c.put("crowbar", T(1.50, 1.1), "z", quiet=True); c.put("axe", T(-1.45, 2.45), "z", quiet=True); c.put("grab25", T(.0, 2.72), "x", quiet=True); c.row("boltlo", T(-.55, 2.18), T(.55, 2.18), pitch=.12); c.row("boltlo", T(-.55, 3.02), T(.55, 3.02), pitch=.12); c.put("fillercap", T(-1.05, 2.92), "x", quiet=True); c.put("extinguisher", T(1.42, 2.62), "z", quiet=True)
    c.b = "Turret"; c.put("whips", T(-.62, 1.05), "x", up=(0, 1, 0)); c.put("grab25", T(.0, .35), "x", quiet=True); c.put("liftring", T(.52, -.35), "x", quiet=True); c.put("liftring", T(-.52, -.35), "x", quiet=True); c.at("bedroll", (.0, 2.28, 1.42), "y", "x") if 0 else None; c.welds("Body", r=.0075, maxlen=36); c.welds("Turret", r=.0075, maxlen=26)
@car("marder")
def marder(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.66, -.66): c.put("shackle", F(x, .92), "x", quiet=True); c.put("shackle", B(x, .82), "x", quiet=True); c.put("liftlug", T(x*1.8, -2.55), "z", quiet=True)
    c.put("shovel", T(-1.42, 1.35), "z", quiet=True); c.put("axe", T(1.42, 1.25), "z", quiet=True); c.put("crowbar", T(1.45, -1.2), "z", quiet=True); c.cable([T(1.32, -2.5), T(1.36, -1.6), T(1.36, .2)], r=.013); c.put("grab25", T(.0, 2.55), "x", quiet=True); c.put("tarp", T(.0, 2.92), "x", quiet=True); c.put("grillpanel", T(.72, -1.55), "x", quiet=True); c.put("fillercap", T(-1.12, -2.42), "x", quiet=True); c.put("extinguisher", T(-1.38, 2.62), "z", quiet=True)
    for sd in (R, L): c.row("boltlo", sd(-2.6, 1.52), sd(3.0, 1.52), pitch=.24); c.put("step", sd(-2.2, 1.12), "z", quiet=True)
    for x in (1.15, -1.15): c.at("jerrycan", (x, 1.05, 3.45), "y", "x", tint=ODG, sc=.95)
    c.b = "Turret"; c.put("grab12", T(-.30, .62), "x", quiet=True); c.welds("Body", r=.0075, maxlen=42); c.welds("Turret", r=.007, maxlen=16)
@car("pz3j")
def pz3j(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.62, -.62): c.put("shackle", B(x, .72), "x", quiet=True)
    c.put("jerrycan", T(-1.22, .72), "z", quiet=True, tint=lin((78, 80, 78)), sc=.9); c.put("jerrycan", T(-1.22, 1.08), "z", quiet=True, tint=lin((78, 80, 78)), sc=.9); c.put("crowbar", T(1.42, .2), "z", quiet=True, sc=.85); c.put("tarp", T(.0, 2.45), "x", quiet=True); c.put("crate", T(.42, 1.35), "x", quiet=True, sc=.7); c.put("bedroll", T(-.42, 1.25), "x", quiet=True); c.cable([T(.92, .95), T(1.02, 1.6), T(.98, 2.35)], r=.012); c.put("grab25", T(-.45, 1.88), "x", quiet=True); c.put("grab25", T(.55, 1.88), "x", quiet=True)
    c.b = "Turret"; c.put("grab12", T(.02, .38), "x", quiet=True); c.put("turhook", T(.55, -.85), "z", quiet=True); c.put("turhook", T(-.55, -.85), "z", quiet=True); c.row("shoe_pz", L(-.05, 1.92), L(.42, 1.92), n=3, along="y", sit=True, sc=.92); c.welds("Body", r=.0075, maxlen=38); c.welds("Turret", r=.0075, maxlen=16)
@car("pz4h")
def pz4h(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.62, -.62): c.put("shackle", F(x, .72), "x", quiet=True); c.put("shackle", B(x, .72), "x", quiet=True); c.put("headlight", T(x*1.95, -2.62), "x", up=(0, 1, 0), quiet=True, sc=.8) if x < 0 else None
    c.put("shovel", T(-1.32, -.35), "z", quiet=True); c.put("crowbar", T(1.36, .6), "z", quiet=True); c.put("axe", T(1.30, -.85), "z", quiet=True); c.put("jerrycan", T(1.28, 1.55), "z", quiet=True, tint=lin((78, 80, 78)), sc=.9); c.put("jerrycan", T(1.28, 1.92), "z", quiet=True, tint=lin((78, 80, 78)), sc=.9); c.put("case70", T(-1.30, 1.62), "z", quiet=True, sc=.85); c.put("extinguisher", T(-1.30, .85), "z", quiet=True, sc=.9); c.cable([T(-1.02, -1.9), T(-1.10, -1.2), T(-1.10, -.4)], r=.012); c.put("wrench", T(1.42, -2.0), "z", quiet=True)
    c.put("tarp", T(.0, 2.12), "x", quiet=True); c.put("rucksack", T(-.52, 1.62), "x", quiet=True, sc=.85); c.put("crate", T(.42, 1.62), "x", quiet=True, sc=.7); c.row("boltlo", T(-.95, 2.32), T(.95, 2.32), pitch=.12); c.row("shoe_pz", T(-.32, -2.62), T(.32, -2.62), n=2, along="x", sit=True) if 0 else None; c.put("horn", T(-.35, -2.52), "z", quiet=True, sc=.9)
    c.b = "Turret"; c.put("grab12", T(-.05, .82), "x", quiet=True); c.put("turhook", T(.55, -.55), "z", quiet=True); c.put("turhook", T(-.55, -.55), "z", quiet=True); c.at("case100", (.0, 1.72, 1.32), "y", "x", sc=.92); c.put("grab25", T(.32, -.15), "x", quiet=True); c.row("shoe_pz", R(-.22, 1.95), R(.35, 1.95), n=3, along="y", sit=True, sc=.95); c.welds("Body", r=.0075, maxlen=40); c.welds("Turret", r=.0075, maxlen=18)
@car("tiger1")
def tiger1(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.92, -.92): c.put("shackle", F(x, .72), "x", quiet=True); c.put("shackle", B(x, .72), "x", quiet=True)
    c.put("tarp", T(.0, 1.45), "x", quiet=True) if 0 else None; c.put("jerrycan", T(-.62, 2.72), "x", quiet=True, tint=lin((92, 90, 80))) if 0 else None; c.put("grab25", T(.0, 2.35), "x", quiet=True); c.row("boltlo", T(-1.45, 2.88), T(1.45, 2.88), pitch=.15); c.row("boltlo", T(-1.45, 1.18), T(-.62, 1.18), pitch=.12); c.row("boltlo", T(.62, 1.18), T(1.45, 1.18), pitch=.12); c.put("grillpanel", T(1.05, 1.62), "x", quiet=True); c.put("grillpanel", T(-1.05, 1.62), "x", quiet=True); c.put("grillpanel", T(1.05, 2.42), "x", quiet=True); c.put("grillpanel", T(-1.05, 2.42), "x", quiet=True); c.put("axe", T(-.55, -1.95), "x", quiet=True, sc=.8) if 0 else None
    c.b = "Turret"; c.put("grab12", T(.72, .10), "x", quiet=True); c.put("grab12", T(-.62, .42), "x", quiet=True); c.put("turhook", T(.92, -.75), "z", quiet=True); c.put("turhook", T(-.92, -.75), "z", quiet=True); c.at("case100", (.0, 2.02, 1.55), "y", "x", sc=1.0) if 0 else None; c.welds("Body", r=.0085, maxlen=42); c.welds("Turret", r=.0085, maxlen=22)
# ================================================================ 日本
@car("type10")
def type10(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.70, -.70): c.put("shackle", F(x, .92), "x", quiet=True); c.put("towhook", B(x, .82), "x", quiet=True); c.put("liftlug", T(x*1.4, -3.15), "z", quiet=True)
    c.row("boltlo", T(-1.2, -3.35), T(1.2, -3.35), pitch=.15); c.put("grab25", T(.0, -2.72), "x", quiet=True); c.put("shovel", T(-1.38, -2.72), "z", quiet=True); c.put("crowbar", T(1.42, -2.75), "z", quiet=True); c.put("axe", T(1.28, -2.78), "z", quiet=True); c.cable([B(-1.0, 1.32), B(-.4, 1.15), B(.4, 1.15), B(1.0, 1.32)], r=.013, clamps=[.5, 1.1, 1.6]); c.put("taillight", B(1.25, 1.22), "x", quiet=True, sc=.8)
    for sd in (R, L): c.row("boltlo", sd(-3.2, 1.35), sd(3.3, 1.35), pitch=.24)
    c.b = "Turret"; c.put("gps", T(.52, 1.55), "x", quiet=True); c.put("grab12", T(.52, -.15), "x", quiet=True); c.put("lwr", T(1.05, -1.25), "x", quiet=True); c.put("lwr", T(-1.05, -1.25), "x", quiet=True); capgrid(c, (-1.0, -.55, .55, 1.0), (-2.05, -1.75)); [c.put("liftring", T(x, z), "x", quiet=True) for x in (1.05, -1.05) for z in (-.85, 1.65)]; c.row("boltlo", T(-.95, 1.38), T(.95, 1.38), pitch=.14); c.put("netroll", T(-.62, 2.62), "x", quiet=True, sc=.0001) if 0 else None; c.welds("Body", r=.0075, maxlen=36); c.welds("Turret", r=.0075, maxlen=28)
@car("type74")
def type74(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.68, -.68): c.put("shackle", F(x, .82), "x", quiet=True); c.put("shackle", B(x, .78), "x", quiet=True)
    c.put("crowbar", T(1.42, .65), "z", quiet=True); c.put("axe", T(1.42, 1.85), "z", quiet=True); c.put("saw", T(-1.42, 1.45), "z", quiet=True, sc=.9); c.cable([T(-1.02, 1.55), T(-.72, 2.05), T(.0, 2.12), T(.72, 2.05), T(1.02, 1.55)], r=.0135) if 0 else c.cable([T(1.10, -2.2), T(1.32, -1.4), T(1.36, -.3)], r=.0135); c.put("grillpanel", T(-.62, 2.32), "x", quiet=True); c.put("grillpanel", T(.62, 2.32), "x", quiet=True); c.put("grillpanel", T(.0, 2.32), "x", quiet=True); c.row("boltlo", T(-1.0, 2.06), T(1.0, 2.06), pitch=.13); c.put("tarp", T(-.05, 2.95), "x", quiet=True, sc=.8); c.put("phonebox", B(1.02, 1.12), "x", quiet=True); c.put("fillercap", T(1.12, 2.72), "x", quiet=True); c.put("fillercap", T(-1.12, 2.72), "x", quiet=True)
    c.b = "Turret"; c.put("whips", T(-.42, 1.32), "x", up=(0, 1, 0)); c.put("grab12", T(.42, .02), "x", quiet=True); c.put("grab12", T(-.48, .02), "x", quiet=True); c.put("grab40", R(.25, 1.82), "z", quiet=True); c.put("grab40", L(.25, 1.82), "z", quiet=True); c.at("duffel", (-.05, 1.72, 1.72), "y", "x", yaw=2); c.at("rucksack", (.55, 1.72, 1.66), "y", "x", yaw=-15, sc=.75); [c.put("liftring", T(x, z), "x", quiet=True) for x in (.62, -.62) for z in (-1.02, .92)]; c.welds("Body", r=.0085, maxlen=42); c.welds("Turret", r=.0085, maxlen=20)
@car("chiha")
def chiha(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.52, -.52): c.put("towhook", F(x, .72), "x", quiet=True, sc=.8); c.put("towhook", B(x, .72), "x", quiet=True, sc=.8)
    c.put("shovel", T(-1.02, -.75), "z", quiet=True, sc=.9); c.put("axe", T(-1.02, .85), "z", quiet=True, sc=.85); c.put("crowbar", T(1.05, -.35), "z", quiet=True, sc=.8); c.put("pickaxe", T(1.02, -1.35), "z", quiet=True, sc=.8); c.put("bedroll", T(-.42, 2.18), "x", quiet=True, sc=.9); c.put("tarp", T(.12, 2.42), "x", quiet=True, sc=.7); c.cable([T(.72, .72), T(.82, 1.3), T(.78, 1.95)], r=.011); c.put("headlight", T(.0, -2.42), "x", up=(0, 1, 0), quiet=True, sc=.85) if 0 else None
    c.row("boltlo", T(-.72, -2.18), T(.72, -2.18), pitch=.08); c.row("boltlo", T(-.72, -1.68), T(.72, -1.68), pitch=.08); c.row("boltlo", T(-.62, .62), T(.62, .62), pitch=.09); c.row("boltlo", T(-.62, 2.02), T(.62, 2.02), pitch=.09)
    for sd in (R, L): c.row("rivet18", sd(-1.35, 1.42), sd(.55, 1.42), pitch=.09)
    c.b = "Turret"; c.put("grab12", T(.40, -.02), "x", quiet=True); c.put("grab25", R(-.10, 1.82), "z", quiet=True); c.row("rivet18", R(-.42, 1.62), R(.35, 1.62), pitch=.09); c.row("rivet18", L(-.42, 1.62), L(.35, 1.62), pitch=.09); c.welds("Body", r=.0065, maxlen=26); c.welds("Turret", r=.0065, maxlen=8)
@car("chinu")
def chinu(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.52, -.52): c.put("towhook", F(x, .72), "x", quiet=True, sc=.8); c.put("towhook", B(x, .72), "x", quiet=True, sc=.8)
    c.put("shovel", T(-1.02, -1.35), "z", quiet=True, sc=.9); c.put("crowbar", T(1.05, -1.1), "z", quiet=True, sc=.8); c.put("saw", T(1.02, .55), "z", quiet=True, sc=.75); c.put("bedroll", T(.0, 2.18), "x", quiet=True); c.put("crate", T(-.45, 2.42), "x", quiet=True, sc=.6); c.cable([T(.62, 1.52), T(.68, 2.0), T(.62, 2.45)], r=.011)
    c.row("boltlo", T(-.72, -2.38), T(.72, -2.38), pitch=.085); c.row("boltlo", T(-.72, -1.62), T(.72, -1.62), pitch=.085); c.put("grab25", T(-.42, -1.95), "x", quiet=True); c.put("grab25", T(.42, -1.95), "x", quiet=True); c.row("boltlo", T(-.35, 1.32), T(.35, 1.32), pitch=.08); c.row("boltlo", T(-.35, 1.85), T(.35, 1.85), pitch=.08)
    for sd in (R, L): c.row("rivet18", sd(-1.35, 1.48), sd(1.2, 1.48), pitch=.10)
    c.b = "Turret"; c.put("grab12", T(.32, -.15), "x", quiet=True); c.put("grab40", R(.10, 2.15), "z", quiet=True); c.put("grab40", L(.10, 2.15), "z", quiet=True); c.put("latch", T(-.25, -.35), "x", quiet=True); c.put("vent", T(-.28, .55), "x", quiet=True, sc=.85); c.put("bedroll", B(.0, 2.02), "x", quiet=True); c.row("rivet18", T(-.42, -.95), T(.42, -.95), pitch=.09); [c.put("liftring", T(x, z), "x", quiet=True, sc=.8) for x, z in ((.52, -.62), (-.52, -.62), (.32, .85), (-.32, .85))]; c.welds("Body", r=.0075, maxlen=34); c.welds("Turret", r=.0075, maxlen=14)
@car("type87rcv2")
def type87rcv2(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.52, -.52): c.put("shackle", F(x, .92), "x", quiet=True); c.put("shackle", B(x, .78), "x", quiet=True)
    c.put("tarp", T(.0, 2.28), "x", quiet=True, sc=.85); c.put("extinguisher", T(-1.05, .62), "z", quiet=True, sc=.85); c.put("jerrycan", T(-.45, 2.05), "z", quiet=True, tint=ODG, sc=.85) if 0 else None
    for sd in (R, L): c.row("boltlo", sd(-1.9, 1.62), sd(2.2, 1.62), pitch=.22); c.put("step", sd(-.55, .92), "z", quiet=True); c.put("grab25", sd(1.62, 1.62), "z", quiet=True)
    c.b = "Turret"; c.put("grab12", T(.38, .22), "x", quiet=True); c.put("grab12", T(-.30, .22), "x", quiet=True); c.put("liftring", T(.55, -.85), "x", quiet=True); c.put("liftring", T(-.55, -.85), "x", quiet=True); c.welds("Body", r=.007, maxlen=34); c.welds("Turret", r=.007, maxlen=14)
@car("fk2000")
def fk2000(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.72, -.72): c.put("towhook", F(x, .92), "x", quiet=True); c.put("shackle", B(x, .85), "x", quiet=True)
    seam(c, [T(-1.45, -3.45), T(1.55, -3.45)]); c.row("boltlo", T(-1.4, -3.32), T(1.5, -3.32), pitch=.2); c.put("grab40", T(-.72, -3.85), "x", quiet=True); c.put("grab40", T(.72, -3.85), "x", quiet=True); c.put("vent", T(.05, -3.95), "x", quiet=True); c.put("whip", T(-1.25, -2.85), "x", up=(0, 1, 0)); c.put("whip", T(1.35, -2.85), "x", up=(0, 1, 0)); c.put("gps", T(.35, -2.95), "x", quiet=True); [c.put("marker", T(x, -4.35), "x", quiet=True) for x in (-.8, .05, .9)]
    c.put("tarp", T(.0, 4.92), "x", quiet=True); c.put("netroll", T(-1.12, 4.05), "z", quiet=True); c.put("case70", T(1.12, 4.12), "z", quiet=True); c.put("shovel", T(1.35, 2.85), "z", quiet=True); c.put("crowbar", T(-1.35, 2.85), "z", quiet=True); c.put("extinguisher", T(1.32, 3.55), "z", quiet=True)
    for sd in (R, L): c.row("boltlo", sd(-3.2, 2.05), sd(5.0, 2.05), pitch=.28); [c.put("step", sd(z, y), "z", quiet=True) for z, y in ((-3.05, 1.02), (-3.05, 1.42))]; c.put("grab40", sd(-3.35, 1.85), "y", quiet=True); [c.put("latch", sd(z, 1.72), "z", quiet=True) for z in (-.8, .1, 1.3, 2.4)]; [c.put("reflector", sd(z, 1.32), "z", quiet=True) for z in (-.35, 2.65, 4.75)]
    for x in (1.15, -1.05): c.put("taillight", B(x, 1.35), "x", quiet=True); c.put("grab40", B(x*.62, 1.72), "x", quiet=True)
    c.b = "Turret"; c.put("grab25", T(.05, -.62), "x", quiet=True); c.put("grab25", T(.05, .22), "x", quiet=True); c.row("boltlo", T(-.52, -1.12), T(.62, -1.12), pitch=.12); [c.put("liftring", T(x, z), "x", quiet=True) for x in (-.45, .55) for z in (-.95, .42)]; c.put("junction", T(.05, .62), "x", quiet=True); c.welds("Body", r=.0085, maxlen=44); c.welds("Turret", r=.0075, maxlen=30)
@car("nasams")
def nasams(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.55, -.55): c.put("shackle", F(x, .85), "x", quiet=True); c.put("towhook", B(x, .85), "x", quiet=True)
    c.put("grab25", T(-.62, -2.62), "x", quiet=True) if 0 else None; c.put("whip", T(-.88, -1.95), "x", up=(0, 1, 0)); c.put("whip", T(.92, -1.95), "x", up=(0, 1, 0)); c.put("gps", T(.0, -2.95), "x", quiet=True); [c.put("markera", T(x, -3.42), "x", quiet=True) for x in (-.75, .0, .75)]; c.put("vent", T(.0, -2.35), "x", quiet=True, sc=.85)
    for sd in (R, L): c.put("grab40", sd(-1.72, 2.05), "y", quiet=True); c.put("grab40", sd(-3.45, 1.95), "y", quiet=True); c.put("latch", sd(-2.05, 1.92), "z", quiet=True); [c.put("step", sd(z, y), "z", quiet=True) for z, y in ((-3.35, .85), (-3.35, 1.15))]; c.row("boltlo", sd(1.1, 1.45), sd(3.6, 1.45), pitch=.2); [c.put("reflector", sd(z, 1.12), "z", quiet=True) for z in (.05, 3.72)]
    c.put("shovel", T(-.95, .75), "z", quiet=True); c.put("axe", T(.98, .75), "z", quiet=True); c.put("crowbar", T(.0, -.05), "x", quiet=True, sc=.9) if 0 else None; c.put("tarp", T(.0, .02), "x", quiet=True, sc=.75); c.put("taillight", B(.85, 1.02), "x", quiet=True); c.put("taillight", B(-.85, 1.02), "x", quiet=True)
    c.b = "Gun"; c.row("boltlo", T(-.95, 1.0), T(.95, 1.0), pitch=.16); c.row("boltlo", T(-.95, 3.6), T(.95, 3.6), pitch=.16); [c.put("liftlug", T(x, z), "z", quiet=True) for x in (-.95, .95) for z in (.85, 3.65)]; [c.put("latch", sd(z, 3.45), "z", quiet=True) for sd in (R, L) for z in (1.0, 2.2, 3.4)]; [c.put("grab25", sd(z, 3.12), "z", quiet=True) for sd in (R, L) for z in (1.4, 3.1)]; c.welds("Gun", r=.0075, maxlen=30)
    c.b = "Body"; c.welds("Body", r=.0085, maxlen=40); c.welds("Turret", r=.008, maxlen=24)
@car("patriot")
def patriot(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for sd in (R, L): c.row("boltlo", sd(-.55, 1.92), sd(1.2, 1.92), pitch=.16) ; [c.put("latch", sd(z, 1.55), "z", quiet=True) for z in (-1.05, -.55, .05)]; c.put("grab40", sd(-.75, 1.25), "z", quiet=True); [c.put("reflector", sd(z, 1.12), "z", quiet=True) for z in (-1.35, 1.35, 4.2)]; c.put("extinguisher", sd(.85, 1.25), "z", quiet=True)
    c.put("jerrycan", T(-.92, -2.85), "z", quiet=True, tint=TAN); c.put("jerrycan", T(.92, -2.85), "z", quiet=True, tint=TAN); c.put("case70", T(.0, -2.72), "x", quiet=True); c.put("shovel", T(-.62, -3.85), "z", quiet=True); c.put("axe", T(.62, -3.75), "z", quiet=True); c.put("sledge", T(.45, -3.75), "z", quiet=True); c.put("grab40", T(.0, -4.05), "x", quiet=True); c.put("vent", T(.0, -3.35), "x", quiet=True); [c.put("taillight", B(x, 1.02), "x", quiet=True) for x in (.85, -.85)]; c.cable([T(-.35, -2.35), T(-.45, -1.6), T(-.30, -.8), T(-.35, .0)], r=.018, mat="rubber", eyes=(False, False), clamps=[.4, 1.2, 2.0], clampkit="conduitclip")
    c.b = "Turret"; c.welds("Body", r=.0095, maxlen=40); c.welds("Turret", r=.009, maxlen=20); c.b = "Gun"; c.welds("Gun", r=.009, maxlen=46); c.panels("Gun", maxn=90)
# ================================================================ 别的
@car("pzh2000")
def pzh2000(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.75, -.75): c.put("shackle", F(x, .95), "x", quiet=True); c.put("shackle", B(x, .85), "x", quiet=True)
    c.put("shovel", T(1.52, -1.0), "z", quiet=True); c.put("crowbar", T(-1.55, -1.2), "z", quiet=True); c.cable([T(-1.35, -3.1), T(-1.42, -2.2), T(-1.42, -1.2)], r=.0135); c.put("extinguisher", T(1.35, -2.75), "z", quiet=True) if 0 else None
    for sd in (R, L): c.row("boltlo", sd(-3.0, 1.62), sd(3.6, 1.62), pitch=.26)
    c.b = "Turret"; c.put("netroll", T(-.35, 3.45), "x", quiet=True); c.put("grab25", T(-.12, 1.85), "x", quiet=True); [c.put("liftlug", T(x, z), "z", quiet=True) for x in (.95, -.95) for z in (1.35, 3.85)]; c.put("windsensor", T(.18, 2.95), "x", quiet=True)
    for sd in (R, L): c.row("boltlo", sd(.35, 2.12), sd(3.9, 2.12), pitch=.2); c.put("grab40", sd(1.5, 2.32), "z", quiet=True); c.put("step", sd(2.8, 2.05), "z", quiet=True)
    c.welds("Body", r=.008, maxlen=40); c.welds("Turret", r=.0085, maxlen=34)
@car("leclerc")
def leclerc(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.72, -.72): c.put("shackle", F(x, .92), "x", quiet=True); c.put("towhook", B(x, .72), "x", quiet=True)
    c.put("shovel", T(-1.42, 2.35), "z", quiet=True); c.put("crowbar", T(1.42, 2.25), "z", quiet=True); c.cable([T(1.32, -2.9), T(1.42, -2.2), T(1.42, -1.6)], r=.0135)
    for sd in (R, L): c.row("boltlo", sd(-2.8, 1.18), sd(2.8, 1.18), pitch=.24)
    c.b = "Turret"; c.put("whip", T(-.92, 1.42), "x", up=(0, 1, 0)); c.put("gps", T(.42, .12), "x", quiet=True); [c.put("liftring", T(x, z), "x", quiet=True) for x in (.95, -.95) for z in (-1.55, 1.35)]; c.welds("Body", r=.0075, maxlen=34); c.welds("Turret", r=.0075, maxlen=24)
@car("m109")
def m109(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.62, -.62): c.put("shackle", F(x, .85), "x", quiet=True); c.put("shackle", B(x, .72), "x", quiet=True)
    c.put("shovel", L(-1.1, 1.42), "z", quiet=True); c.put("axe", L(.15, 1.42), "z", quiet=True); c.put("crowbar", R(-.6, 1.42), "z", quiet=True); c.cable([R(-1.8, 1.18), R(-.8, 1.12), R(.4, 1.12), R(1.6, 1.18)], r=.0135); c.row("boltlo", T(.15, -1.92), T(1.35, -1.92), pitch=.12); c.put("extinguisher", T(-1.35, -2.05), "z", quiet=True)
    for sd in (R, L): c.row("boltlo", sd(-2.4, 1.58), sd(2.7, 1.58), pitch=.2)
    c.b = "Turret"; c.at("duffel", (-1.05, 1.85, 2.95), "y", "x", yaw=5, sc=.9); c.at("rucksack", (1.05, 1.85, 2.95), "y", "x", yaw=-8, sc=.95); c.put("whip", T(-1.12, 2.35), "x", up=(0, 1, 0)); c.put("grab25", T(-.15, 2.42), "x", quiet=True)
    for sd in (R, L): c.put("grab40", sd(.6, 2.15), "z", quiet=True); c.row("boltlo", sd(.1, 1.75), sd(2.5, 1.75), pitch=.17); [c.put("step", sd(1.95, y), "z", quiet=True) for y in (1.72, 2.05)]
    c.put("netroll", R(1.35, 2.35), "z", quiet=True, sc=.8) if 0 else None; c.welds("Body", r=.0085, maxlen=38); c.welds("Turret", r=.0085, maxlen=26)
@car("hmmwv")
def hmmwv(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.42, -.42): c.put("shackle", F(x, .68), "x", quiet=True, sc=.85); c.put("shackle", B(x, .62), "x", quiet=True, sc=.85); c.put("liftlug", T(x*.9, -2.02), "z", quiet=True, sc=.8)
    c.put("mirror", T(1.02, -.72, 1.4), "x", quiet=True) if 0 else None; c.put("whips", T(.92, 2.02), "x", up=(0, 1, 0)); c.put("grab12", T(.35, -1.32), "x", quiet=True); c.put("grab12", T(-.35, -1.32), "x", quiet=True); c.put("latch", T(.72, -1.05), "x", quiet=True); c.put("latch", T(-.72, -1.05), "x", quiet=True); c.at("jerrycan", (.72, .68, 2.34), "y", "x", tint=TAN, sc=.95); c.at("watercan", (-.72, .68, 2.34), "y", "x", tint=TAN); c.put("reflector", B(.95, .82), "x", quiet=True, sc=.8); c.put("reflector", B(-.95, .82), "x", quiet=True, sc=.8); c.put("shovel", T(-.62, .52), "z", quiet=True) if 0 else None
    for sd in (R, L): c.row("rivet18", sd(-.80, .62), sd(.95, .62), pitch=.10); c.put("reflector", sd(-1.55, .92), "z", quiet=True, sc=.7) if 0 else None; c.put("grab12", sd(-.25, .98), "z", quiet=True); c.put("grab12", sd(.62, .98), "z", quiet=True)
    c.row("rivet18", T(-.85, -1.0), T(.85, -1.0), pitch=.10); c.welds("Body", r=.005, maxlen=16)
@car("jltv")
def jltv(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (.52, -.52): c.put("shackle", F(x, .82), "x", quiet=True); c.put("shackle", B(x, .72), "x", quiet=True)
    c.put("whip", T(.92, 1.55), "x", up=(0, 1, 0)); c.put("whip", T(-.92, 1.55), "x", up=(0, 1, 0)); c.put("gps", T(.72, 1.35), "x", quiet=True); c.put("grab25", T(.42, -1.55), "x", quiet=True); c.put("grab25", T(-.42, -1.55), "x", quiet=True); c.put("latch", T(.82, -1.45), "x", quiet=True); c.put("latch", T(-.82, -1.45), "x", quiet=True); c.put("shovel", T(-.62, 2.02), "z", quiet=True); c.put("axe", T(-.45, 2.05), "z", quiet=True); c.put("tarp", T(.35, 2.35), "x", quiet=True, sc=.85); c.put("duffel", T(.35, 1.92), "x", quiet=True); c.at("watercan", (.62, 1.05, 2.98), "y", "x", tint=TAN); c.put("extinguisher", T(.92, 2.02), "z", quiet=True)
    for sd in (R, L): c.row("boltlo", sd(1.4, 1.52), sd(2.5, 1.52), pitch=.12); c.row("boltlo", sd(1.4, 2.28), sd(2.5, 2.28), pitch=.12); c.put("grab40", sd(1.95, 1.92), "z", quiet=True); c.put("latch", sd(1.62, 1.72), "z", quiet=True); c.put("latch", sd(2.35, 1.72), "z", quiet=True)
    c.row("boltlo", T(-.95, 1.40), T(.95, 1.40), pitch=.13); c.row("boltlo", T(-.95, -.62), T(.95, -.62), pitch=.13); c.b = "Turret"; c.at("ammobox", (-.62, 2.52, .92), "y", "z", tint=ODG, sc=.9); c.welds("Body", r=.006, maxlen=30); c.welds("Turret", r=.006, maxlen=14)
@car("cram")
def cram(c):
    T, F, B, L, R = c.T, c.F, c.Bk, c.L, c.Rr; c.b = "Body"
    for x in (-2.4, .8):
        for z in (-1.6, 1.6): c.put("liftring", T(x, z), "x", quiet=True)
    [c.put("grillpanel", R(z, 1.0), "z", quiet=True) for z in (-1.2, .0, 1.2)]; [c.put("latch", R(z, 1.62), "z", quiet=True) for z in (-1.5, -.6, .6, 1.5)]; c.row("boltlo", T(-2.6, -1.88), T(1.1, -1.88), pitch=.2); c.row("boltlo", T(-2.6, 1.88), T(1.1, 1.88), pitch=.2); c.cable([T(1.05, .9), T(1.35, 1.0), T(1.62, .8)], r=.022, mat="rubber", eyes=(False, False), clamps=[], clampkit="conduitclip") if 0 else None; c.put("junction", F(.42, 1.05), "x", quiet=True); c.put("extinguisher", F(-1.6, 1.02), "x", quiet=True)
    c.welds("Body", r=.0095, maxlen=40); c.b = "Turret"; c.welds("Turret", r=.008, maxlen=26)
