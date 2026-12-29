"""地面载具的涂装：哪块是什么材质、原模型没画贴图的按真车做迷彩、车号标识。filmtex.py 上色时用（颜色都是落土、掉漆之前的新漆）。
坐标（米）：x 右、f 前、z 上。"""
import os, re, math, numpy as np, cv2
HERE = os.path.dirname(os.path.abspath(__file__)); noise = None      # filmtex 装进来（同一个噪声）
def lin(c): c = np.asarray(c, np.float32)/255; return np.where(c <= .04045, c/12.92, ((c+.055)/1.055)**2.4).astype(np.float32)
def ss(x, a, b): t = np.clip((x-a)/(b-a), 0, 1); return t*t*(3-2*t)
LUM = np.array([.2126, .7152, .0722], np.float32)
# ================================================================ 迷彩：三维花纹，喷漆那样绕过棱边接着走
def _n(P, s, seed, det=2, rough=.45, dist=.9): return noise((P+np.array([seed*7.31, seed*3.77, seed*5.13], np.float32)).astype(np.float32), s, det, rough, dist)
def soft(n, t, w=.010): return ss(n, t-w, t+w)
def over(c, col, a): return c*(1-a[:, None])+lin(col)*a[:, None]
def nato(P, seed, G, B, K, s=1.0):
    """北约三色：大块棕、黑色的长条枝杈压在绿底上"""
    c = np.tile(lin(G), (len(P), 1)); a = _n(P, (.62*s, .46*s, .70*s), seed); b = _n(P, (.80*s, .55*s, .85*s), seed+3); c = over(c, B, soft(a, .525)); return over(c, K, soft(b, .575))
def merdc(P, seed, A, B, S, K, s=1.0):
    """美军 MERDC 四色：两种大块，交界处一侧挑黑、另一侧挑沙色的细条"""
    a = _n(P, (.55*s, .42*s, .62*s), seed, 2, .5, 1.2); q = _n(P, (.9*s, .7*s, .9*s), seed+5); r = _n(P, (.9*s, .7*s, .9*s), seed+9); c = np.tile(lin(B), (len(P), 1)); c = over(c, A, soft(a, .5)); wk = .060*ss(q, .50, .62); ws = .050*ss(r, .52, .64); c = over(c, K, soft(a, .5, .006)*(1-soft(a, .5+wk, .006))*(wk > .002)); return over(c, S, (1-soft(a, .5, .006))*soft(a, .5-ws, .006)*(ws > .002))
def two(P, seed, A, B, s=1.0): a = _n(P, (.50*s, .40*s, .62*s), seed, 2, .5, 1.3); return over(np.tile(lin(A), (len(P), 1)), B, soft(a, .505))
def line(P, s, seed, wid, det=2, rough=.45, dist=.9):
    """噪声的等值线：处处一样宽的弯条"""
    n = _n(P, s, seed, det, rough, dist); e = .02; g = np.sqrt(sum((_n(P+np.eye(3, dtype=np.float32)[i]*e, s, seed, det, rough, dist)-n)**2 for i in range(3)))/e; d = np.abs(n-.5)/np.maximum(g, .05); return 1-ss(d, wid*.5-.004, wid*.5+.004)
def ija(P, seed, base, B, G, Y=None, s=1.0):
    """旧日军三色，早期带黄色的弯条"""
    c = np.tile(lin(base), (len(P), 1)); c = over(c, B, soft(_n(P, (.75*s, .60*s, .85*s), seed), .54, .006)); c = over(c, G, soft(_n(P, (.80*s, .62*s, .9*s), seed+4), .545, .006))
    if Y is not None: c = over(c, Y, line(P, (.42*s, .34*s, .5*s), seed+8, .032))
    return c
def digi(P, seed, cols, cell=.085, s=1.0):
    """数码迷彩：八厘米半一格，边上夹半格的碎块；占比照着 cols 里给的"""
    f = lambda c: (np.floor(P/c)+.5)*c; big = f(cell*2); sm = f(cell); n = lambda Q, k: _n(Q.astype(np.float32), (.85*s, .60*s, .95*s), k, 3, .6, .5); c = np.tile(lin(cols[0][0]), (len(P), 1)); r = np.random.RandomState(seed)
    for i, (col, th) in enumerate(cols[1:]): h = n(sm, seed+5*i+2)+.045*(np.sin(sm@np.array([127.1, 311.7, 74.7]))*43758.5 % 1-.5)*2; c = over(c, col, (.55*n(big, seed+5*i+2)+.45*h > th).astype(np.float32))
    return c
NG, NB, NK = (76, 86, 62), (94, 73, 56), (43, 44, 42)
CAMO = dict(
    nato=lambda P, k: nato(P, k, NG, NB, NK), nato_us=lambda P, k: nato(P, k, (80, 88, 62), (100, 81, 62), (47, 47, 45), .92),
    merdc=lambda P, k: merdc(P, k, (72, 83, 58), (114, 97, 70), (176, 157, 122), (44, 44, 42), 1.30),
    jgsdf=lambda P, k: two(P, k, (84, 90, 62), (108, 87, 66)), ru3=lambda P, k: nato(P, k, (82, 93, 60), (146, 130, 97), (52, 52, 48), 1.30),
    ija=lambda P, k: ija(P, k, (128, 112, 74), (94, 66, 46), (74, 82, 50), (190, 158, 80)), ija2=lambda P, k: ija(P, k, (120, 116, 70), (98, 72, 50), (66, 78, 48)),
    pla=lambda P, k: digi(P, k, [((102, 112, 72), 0), ((132, 116, 80), .545), ((62, 74, 48), .52), ((42, 45, 37), .575)]))
# ================================================================ 标识
def _font(n, px): from PIL import ImageFont; return ImageFont.truetype(f"{HERE}/fonts/{n}.ttf" if os.path.isfile(f"{HERE}/fonts/{n}.ttf") else "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf", px)
def text(s, font="saira", px=220, gap=0):
    """字 → 透明度图（高 px 左右，四边留一点）"""
    from PIL import Image, ImageDraw
    f = _font(font, px); bb = ImageDraw.Draw(Image.new("L", (8, 8))).textbbox((0, 0), s, font=f); im = Image.new("L", (bb[2]-bb[0]+16, bb[3]-bb[1]+16), 0); ImageDraw.Draw(im).text((8-bb[0], 8-bb[1]), s, font=f, fill=255); return np.asarray(im).astype(np.float32)/255
def shape(k, N=256):
    from PIL import Image, ImageDraw
    im = Image.new("L", (N*4, N*4), 0); d = ImageDraw.Draw(im); c = N*2; R = N*2-8
    if k == "star": d.polygon([(c+R*(1 if i % 2 == 0 else .382)*math.sin(i*math.pi/5), c*1.03-R*(1 if i % 2 == 0 else .382)*math.cos(i*math.pi/5)) for i in range(10)], fill=255)
    elif k == "chevron": w = N*4*.20; d.line([(N*.3, N*3.5), (c, N*.5), (N*3.7, N*3.5)], fill=255, width=int(w), joint="curve")
    elif k == "ring": d.ellipse([8, 8, N*4-8, N*4-8], fill=255); d.ellipse([N*.45, N*.45, N*3.55, N*3.55], fill=0)
    elif k == "disc": d.ellipse([8, 8, N*4-8, N*4-8], fill=255)
    elif k == "bar": d.rectangle([0, 0, N*4, N*4], fill=255)
    elif k == "diamond": d.polygon([(c, 8), (N*4-8, c), (c, N*4-8), (8, c)], outline=255, width=int(N*.36))
    return np.asarray(im.resize((N, N), Image.LANCZOS)).astype(np.float32)/255
WHITE, BLACK, RED, YEL = (206, 203, 192), (38, 38, 36), (150, 34, 28), (196, 158, 60)
def marks(L, P, n, g, c, wear):
    """L：[(什么, 哪一面 RL/F/B/T, (横, 竖), 高（米）, 颜色, {选项})]；P 米（x 右、f 前、z 上）、n 法线、g 组名、c 颜色 → 新颜色。横：左右两面是 f，前后是 x，顶上是 (x, f)"""
    from filmtex_decal import clip
    for w, face, (a, b), h, col, *o in L:
        o = o[0] if o else {}; im = shape(w[1:]) if w[0] == "@" else text(w, o.get("font", "saira")); asp = im.shape[1]/im.shape[0]*o.get("sx", 1); W = h*asp
        for s in face:
            if s in "RL": sg = 1 if s == "R" else -1; k = n[:, 0]*sg > .45; u, v = (P[:, 1]-a)*sg, P[:, 2]-b; k &= P[:, 0]*sg > o.get("min", .5)
            elif s in "FB": sg = 1 if s == "F" else -1; k = n[:, 1]*sg > .30; u, v = -(P[:, 0]-a)*sg, P[:, 2]-b; k &= P[:, 1]*sg > o.get("min", .5)
            else: k = n[:, 2] > .6; u, v = P[:, 0]-a, P[:, 1]-b
            if "g" in o: k &= np.char.startswith(g, o["g"])
            if o.get("rot"): t = math.radians(o["rot"]); u, v = u*math.cos(t)+v*math.sin(t), -u*math.sin(t)+v*math.cos(t)
            k &= (np.abs(u) < W/2) & (np.abs(v) < h/2); i = np.where(k)[0]
            if len(i): f = clip(im, u[i]/W+.5, v[i]/h+.5)*wear[i]*o.get("a", .92); c[i] = c[i]*(1-f[:, None])+lin(col)*f[:, None]
    return c
# ================================================================ 各车
OD, KHAKI, TANW = (92, 88, 58), (150, 130, 94), (178, 156, 116)
cloth = lambda col, k=1.0: dict(kind="cloth", col=col, k=k)
SKIN = dict(
    m2a3=dict(gain=3.5, con=.10, mul=(1, 1.05, .84), mat=[(r"03_-_Default", cloth((116, 104, 72)))]),
    m109=dict(gain=2.6, con=.10, camo="nato_us", seed=14, paint=r".", keep=3.0, black=.22), pzh2000=dict(mul=(1.12, 1.0, .82), gain=2.2, con=.12, camo="nato", seed=15, paint=r".", keep=3.0, black=.22), m163=dict(con=.2, camo="merdc", seed=21, paint=r".", keep=3.2, black=.20), patriot=dict(con=.2), stryker=dict(con=.15, paint=r"riwp_(tan|606250)", base=(92, 96, 66), keep=9, black=.10), hmmwv=dict(con=.2),
    t3485=dict(paint=r"Tank_Material|Tires", base=(84, 90, 56), marks=[("312", "RL", (.05, 1.90), .34, WHITE, dict(font="lib", g="Turret", min=.6))]),
    chiha=dict(paint=r"Material\.015", camo="ija", seed=2, marks=[("12", "RL", (-.12, 1.82), .30, WHITE, dict(font="lib", g="Turret", min=.4)), ("@star", "F", (0, 1.16), .20, YEL)]),
    chinu=dict(paint=r"Imphen", camo="ija2", seed=4, marks=[("@star", "F", (0, 1.30), .22, YEL), ("307", "RL", (-.62, 2.05), .28, WHITE, dict(font="lib", g="Turret", min=.4))]),
    type74=dict(paint=r"t74tanque|t74japo|t74canion", camo="jgsdf", seed=3, mat=[(r"ORUGA|cadena", dict(kind="track")), (r"cristal", dict(kind="glass")), (r"mango", dict(kind="wood")), (r"^material$|_material$", dict(kind="paint"))], marks=[("95-4312", "B", (-.75, 1.05), .12, WHITE, dict(font="oswald"))]),
    bmp2=dict(paint=r"body_c|turret_c", camo="ru3", seed=6, marks=[("327", "RL", (-2.25, 1.36), .30, WHITE, dict(font="lib", min=1.0))]),
    m60a3=dict(paint=r"M60carc|M60will|M60base|M60tel", camo="merdc", seed=5, mat=[(r"M60glass", dict(kind="glass")), (r"M60gum", dict(kind="rubber")), (r"M60chan", dict(kind="track"))], marks=[("@star", "RL", (-.15, 2.22), .34, BLACK, dict(g="Turret", min=.6)), ("B-24", "RL", (-2.55, 1.32), .16, BLACK, dict(font="oswald", min=1.0))]),
    t625=dict(paint=r"", blueglass=1, camo="pla", seed=7, keep=3.2, black=.14, marks=[("SK306", "RL", (1.05, 2.12), .27, WHITE, dict(font="oswald", min=1.0))]),
    nasams=dict(paint=r"us_camo|cabin_c|body_c", camo="nato_us", seed=8, keep=2.4), adats=dict(paint=r"uk_c", camo="nato", seed=9, keep=2.4),
    leo2a6=dict(paint=r"Down|material_2|Tank_3|Tank_katok|^material$|_material$", camo="nato", seed=11, keep=2.8, black=.20), gepard1a2=dict(camo="nato", seed=12, paint=r".", keep=2.8, black=.30),
    leclerc=dict(sat=.58, mul=(.96, 1.0, .84)),
    leo2a7v=dict(mul=(.98, 1.08, .74)), m26=dict(mul=(.92, 1.05, .66)), m42=dict(mul=(.95, 1.04, .80)), strela1=dict(yellow=(86, 92, 62)),
    pz3j=dict(mul=(.80, .90, .78)), pz4h=dict(mul=(.92, 1.0, .88)), tiger1=dict(mul=(.92, .98, .82)), type10=dict(mul=(.95, 1.07, .80)),
    bmpt=dict(bag=(1.45, (.35, 1.35), (-1.6, 3.2), (88, 90, 60))),
    type59=dict(gain=1.9, mul=(.70, .80, .58), marks=[("503", "RL", (-.05, 1.70), .27, WHITE, dict(font="lib", g="Turret", min=.5))]),
)
def rule(key, name):
    for r, d in SKIN.get(key, {}).get("mat", []):
        if re.search(r, name): return d
    return None
def recolor(key, name, src, tex, P, n, g, seedless=False):
    """新漆的颜色。src 原来的颜色（线性）、tex 有没有贴图、P n 米制坐标和法线（x 右 f 前 z 上）、g 组名 → 新颜色"""
    S = SKIN.get(key, {}); c = src
    if "sat" in S: l = (c@LUM)[:, None]; c = np.maximum(l+(c-l)*S["sat"], 0)
    if "mul" in S: c = c*np.array(S["mul"], np.float32)
    if "bag" in S:      # 侧面的软包反应装甲：原贴图是浅灰，换成绿帆布（明暗留着）
        x, (z0, z1), (f0, f1), col = S["bag"]; l = c@LUM; ch = (c.max(1)-c.min(1))/np.maximum(c.max(1), 1e-3); q = (np.abs(P[:, 0]) > x) & (P[:, 2] > z0) & (P[:, 2] < z1) & (P[:, 1] > f0) & (P[:, 1] < f1); a = (q*(1-ss(ch, .20, .34))*ss(l, .07, .14)).astype(np.float32); r = float(np.median(l[a > .5])) if (a > .5).any() else .2; new = lin(col)*(np.clip(l/r, .3, 1.8)**1.2)[:, None]; c = c*(1-a[:, None])+new*a[:, None]
    if "yellow" in S: q = (c[:, 0] > .18) & (c[:, 1] > .12) & (c[:, 2] < c[:, 0]*.30); l = c[q]@LUM; c = c.copy(); c[q] = lin(S["yellow"])*np.clip(l/max(l.mean() if q.any() else 1, 1e-4), .4, 1.6)[:, None]
    if ("camo" in S or "base" in S) and re.search(S.get("paint", "."), name):
        l = c@LUM; new = CAMO[S["camo"]](P, S.get("seed", 1)) if "camo" in S else np.tile(lin(S["base"]), (len(P), 1))
        if tex:      # 原贴图的明暗、缝、脏污留着；特别亮的（字、灯）、彩度高的（警告色）、死黑的（胶、缝、窗）不动
            ref = S.setdefault("ref_"+name, float(np.median(l[l > np.percentile(l, 25)])) if len(l) else .05); det = np.clip(l/max(ref, 1e-4), .22, 2.0)**.85; new = new*det[:, None]; k = S.get("keep"); ch = (c.max(1)-c.min(1))/np.maximum(c.max(1), 1e-3)
            if k: a = np.maximum(ss(l/ref, k, k*1.35), ss(ch, .72, .86)); new = new*(1-a[:, None])+c*a[:, None]
            a = 1-ss(l/ref, S.get("black", .16)*.6, S.get("black", .16)*1.3); new = new*(1-a[:, None])+c*a[:, None]
        c = new
    if "marks" in S: wear = ss(noise(P.astype(np.float32), 34, 4, .65), .28, .42)*.75+.25; c = marks(S["marks"], P, n, g, c.copy(), wear)
    return c.astype(np.float32)
