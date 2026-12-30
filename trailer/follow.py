"""一镜到底 · 第三段：炮口慢动作开火，炮弹从火光里钻出来，镜头绕到弹尾一路跟过战场，打中横在前面的坦克，再被推远、升起来看全场。车外一镜，不切。
用旧片那套战场（tools/film）：时间、位置、烟火都从那里来，这里只另摆几辆车、另给机位、另画这一发的火光。
FILM=… python follow.py r|c 帧表达式 [w=1920] [spp=6] [c=地形网格中心在弹道第几米]     r 底图 → $FILM/r2/follow，c 合成 → $FILM/c2/follow；pr / pc：炮口旁边的背景图"""
import sys, os, math, cv2, numpy as np
sys.path.insert(0, os.environ["W"]+"/tools/film")
import bpy, battle as B, shots2, still
from battle import UN, EV, ap, tr, rx, ry, rz
from mathutils import Matrix
from scipy.interpolate import PchipInterpolator
FPS = 24.0; BT = 2/3; T_IMP = 10*BT; N = 29*16      # 全长 29 拍，第 10 拍打中
E = next(e for e in EV if e["who"] == "C2"); M0, HIT = E["muz"].copy(), E["hit"].copy(); RNG = E["range"]; FLY = E["Th"]-E["T"]; D = E["dir"].copy(); DH = np.array([D[0], D[1], 0]); DH /= np.linalg.norm(DH); RT = np.array([DH[1], -DH[0], 0]); TF = E["T"]; AZ = math.atan2(DH[1], DH[0]); Z = np.array([0, 0, 1.0])
def ss(x, a=0., b=1.): t = min(max((x-a)/(b-a), 0), 1); return t*t*(3-2*t)
def wob(t, s, f=1.0): return B.wob(t, s, f)
# ---------------------------------------------------------------- 时间：屏幕上的秒 → 炮弹飞了多远 / 打中以后过了多久
_u = PchipInterpolator([0, .33, .67, 1.33, 1.75, 2.2, 2.75, 3.5, 4.3, 5.0, 5.55, 5.95, 6.12, T_IMP], [.30, 1.35, 2.6, 6.2, 17, 62, 205, 520, 960, 1400, 1780, RNG-88, RNG-13, RNG-.30])
_v = PchipInterpolator([0, .25, .60, 1.20, 2.0, 2.5, 3.0, 4.25, 13.0], [0, .010, .038, .110, .300, .50, .90, 2.2, 11.0])      # 打中那一下几乎停住，火星一粒粒飞出来；炮塔起来以后回到正常速度
CO = 2.0; TD = E["Th"]+.30      # 屏幕上打中以后几秒炮塔掀起来
def uof(t): return float(_u(min(max(t, 0), T_IMP)))
def Tof(t): return TF+uof(t)/RNG*FLY if t <= T_IMP else E["Th"]+float(_v(t-T_IMP))
_g = PchipInterpolator([0, .67, 1.33, 2.0, 2.75, 3.6, 8, 30], [.0012, .0090, .0200, .040, .120, .60, 5.0, 27.0])      # 炮口那团火自己的时间
def shell(T): x = min(max((T-TF)/FLY, 0), 1); return M0+(HIT-M0)*x+np.array([0, 0, 4.9*FLY*FLY*x*(1-x)])
def at(a, b, h=0.0): p = M0+DH*a+RT*b; p[2] = float(B.land()(p[0], p[1]))+h; return p
# ---------------------------------------------------------------- 另外摆的东西：（沿弹道几米, 往右几米, 谁, 车头偏几度, 烧了多久）
WRECK = [(215, -8.5, "K1", 40, 95), (440, 9.0, "K2", -70, 60), (680, -9.5, "F9", 25, 140), (905, 9.0, "F10", 150, 75), (1130, -10.0, "F11", -35, 210), (1345, 11, "F12", 80, 50)]
LIVE = [(120, 17, "I1", 6), (290, -24, "I2", -8)]
# 收尾压上去的坦克营：（谁, 最后一格在镜头前面几米, 比镜头偏右几米, 速度, 炮塔偏几度）。Dn 是另加的 99A
PUSH = [("I4", 25, 9.5, 11.8, -12), ("C8", 33, -12, 11.7, 8), ("D1", 43, 20, 11.6, -6), ("C7", 51, -5.8, 11.9, -5), ("I3", 59, -27, 11.6, 14), ("C6", 67, 11, 11.8, 4), ("D2", 77, 34, 11.5, 7), ("C4", 85, -15, 11.9, -10), ("D3", 96, 5.6, 11.7, 3), ("C5", 105, -39, 11.4, 9), ("D4", 113, 22, 11.8, -8), ("D5", 127, -8.5, 11.7, 6), ("D6", 140, 42, 11.5, -4), ("C3", 150, -25, 11.8, 5), ("D7", 163, 10, 11.7, -9), ("C1", 176, -7, 11.6, -7)]
SHOTS = [("C3", 7*BT), ("C5", 9*BT), ("C4", 11*BT), ("C7", 13*BT), ("C8", 15.5*BT)]      # 边冲边打：（谁, 打中以后第几秒）
LINE = [("G1", 24, -30, 5, .16), ("G2", 64, -58, -6, .9), ("G3", 68, -95, 9, .065), ("G4", 50, -150, 3, 2.2)]      # 一起开火的友邻：（谁, 沿弹道, 往右, 车头偏几度, 比我们早多少秒开的炮）
BURST = [(350, -15, .42), (590, 14, .55), (800, -8, .30), (1010, 18, .60), (1240, -9, .36), (1450, 15, .5)]      # 炮弹经过时已经炸开多久
SHELL = [(4.4, 2016, 36), (6.0, 2044, -56), (7.6, 2000, 62), (9.2, 2072, 30), (10.4, 2022, -52), (11.5, 2090, -20)]      # 收尾时落在坦克旁边的炮弹：（打中以后第几秒, 沿弹道, 往右）
def waves(ld):
    """盐湖面上横着几道低低的沙浪：低太阳一照，一明一暗往后扫，才看得出快"""
    o = M0[:2].copy(); r = np.random.RandomState(9); W_ = [(2*math.pi/L, a, r.rand()*6.28, r.uniform(-.35, .35)) for L, a in ((83, .30), (47, .22), (29, .13), (13.5, .05), (6.1, .018))]
    def f(x, y, h):
        a = (x-o[0])*DH[0]+(y-o[1])*DH[1]; b = (x-o[0])*RT[0]+(y-o[1])*RT[1]; k = np.clip((a-25)/60, 0, 1)*np.clip((RNG+500-a)/300, 0, 1)*np.clip((520-np.abs(b))/200, 0, 1); z = 0
        for w, A, p, t in W_: q = np.sin(w*(a+b*t)+p+1.3*np.sin(b*0.021+p)); z = z+A*(q+0.35*q*q-0.17)
        return h+z*k
    ld.mods.append(f)
def rocks(st):
    """沿着弹道撒石头"""
    r = np.random.RandomState(4); ob = st.prop("namaqualand_stones_01", "LOD2")+st.prop("namaqualand_rocks_01", "LOD3"); ld = B.land(); n = 5200; a = r.uniform(4, RNG+60, n); b = r.standard_t(2.0, n)*9.0; b = np.where(np.abs(b) > 90, r.uniform(-90, 90, n), b); X = M0[None, :2]+DH[None, :2]*a[:, None]+RT[None, :2]*b[:, None]; z = ld(X[:, 0], X[:, 1]); s = r.lognormal(0, .55, n)*0.75
    for i in range(n): o = ob[r.randint(len(ob))].copy(); q = float(min(s[i], 3.0)); o.matrix_world = Matrix.Translation((X[i, 0], X[i, 1], float(z[i])-0.02*q)) @ Matrix.Rotation(r.rand()*6.28, 4, "Z") @ Matrix.Scale(q, 4); bpy.context.scene.collection.objects.link(o)
def target():
    """目标横在前面，侧面朝着我们，炮塔正往这边转；打中的是车体侧面中间"""
    u = UN["R9"]; Th = E["Th"]; a = AZ+math.radians(90); f = np.array([math.cos(a), math.sin(a)]); lf = np.array([-f[1], f[0]]); c = HIT[:2]-lf*1.80-f*.25; v = 6.5; p = B.Path([c+f*q for q in np.linspace(-160, 60, 12)]); u0 = p.near(*c); u.legs = [(-1e9, p, B.Drive(Th, u0, [(Th-40, v), (Th, v), (Th+1.1, 2.2), (Th+2.4, 0.0)]))]; u._c = {}; u.aims = [(-1e9, (0.0, 1.0), 1.0), (Th-2.3, (62.0, 1.5), 3.0)]; u.dead = (TD, "cook"); u.hits = []; u.fires = []; oh = type(u).hull
    def hull(T, u=u):
        M = oh(u, T); d = T-Th
        if 0 < d < 3: k = -math.radians(3.4)*math.exp(-d/.42)*math.sin(d*10.5); M = M@tr(-1.5, 0, 0)@ry(-k)@tr(1.5, 0, 0)@tr(.10*math.exp(-d/.30)*math.sin(min(d*9, math.pi)), 0, 0)      # 被打得往外一歪，再弹回来
        return M
    u.hull = hull; e = E; e["hit"][2] = u.hull(Th)[2, 3]+1.06; HIT[2] = e["hit"][2]; return u
def dress():
    waves(B.land())
    c2 = UN["C2"]; h = c2.hull(TF); f = np.array([h[0, 1], h[1, 1]]); f /= np.linalg.norm(f); g = np.array([f[1], -f[0]]); q = c2.pos(TF, 0)[:2]; rel = lambda a, b: (lambda v: (float(v@f), float(v@g)))(at(a, b)[:2]-q); F = {}
    for a, b, k, th in LIVE: F[k] = (*rel(a, b), th)
    for a, b, k, th, age in WRECK: F[k] = (*rel(a, b), th); UN[k].dead = (TF-age, "burn")
    still.place(TF, "C2", F); target(); r = np.random.RandomState(3)
    ce = np.array(cam(N/FPS)[0].translation); ca, cb = float((ce-M0)@DH), float((ce-M0)@RT); run = Tof(N/FPS)-TF
    for k, a, b, v, yaw in PUSH:      # 坦克营：一路直着压过去，微微左右摆，谁也不跟谁对齐
        a = ca+a-v*run; b = cb+b; off = 0.0 if abs(b) > 13 else (13.5-abs(b))*(1 if b >= -1 else -1)      # 炮弹飞过来的时候都离弹道远远的，打完再往中间并
        if k not in UN: q_ = UN["C4"]; UN[k] = B.Unit(k, "99a", q_.side, [], [], num=str(110+int(k[1:])), seed=60+int(k[1:]), tint=q_.tint)
        u = UN[k]; w = r.uniform(.5, 1.5); ph = r.rand()*6.28; X = np.arange(-260, 420, 20.0); p = B.Path([(M0+DH*(a+x)+RT*(b+off*(1-ss(x, 14, 74))+w*math.sin(x/38+ph)*ss(abs(x-v*run), 0, 60)))[:2] for x in X]); u0 = 260.0; u.legs = [(-1e9, p, B.Drive(TF, u0, [(TF-60, v), (TF+3, v), (TF+7, v+.5*r.uniform(-1, 1)), (TF+40, v)]))]; u._c = {}; u.aims = [(-1e9, (yaw, 1.2), 1.0), (TF+3.0, (-yaw*.6, 1.6), 5.0)]; u.dead = None
        for e in u.fires: e["T"] = e["Th"] = -1e6
        u.hits = []
    for k, e_ in SHOTS:
        T = E["Th"]+float(_v(e_)); u = UN[k]; e = u.fires[0] if u.fires else B.fire(T, k, None, "sand"); e["T"] = T; e["Th"] = T+.55; m, g = u.muzzle(T); x = m+g*900; x[2] = float(B.land()(x[0], x[1])); e.update(T=T, muz=m, dir=g, hit=x, Th=T+.55, range=900.0, res="sand", at=x)
    for i, (k, a, b, th, ago) in enumerate(LINE):
        q_ = UN["C4"]; UN[k] = B.Unit(k, "99a", q_.side, [], [], num=str(130+i), seed=80+i, tint=q_.tint); u = UN[k]; f_ = DH*math.cos(math.radians(th))+RT*math.sin(math.radians(th)); c_ = (M0-DH*6.6+DH*a+RT*b)[:2]; u.legs = [(-1e9, B.Path([c_+f_[:2]*x for x in (-90., -30., 0., 30., 60.)]), B.Drive(TF, 90.0, [(TF-60, 0.0), (TF+60, 0.0)]))]; u._c = {}; u.aims = [(-1e9, (th, 1.0), 1.0)]
        e = B.fire(TF-ago, k, None, "sand"); m, g = u.muzzle(TF-ago); x = m+g*1900; x[2] = float(B.land()(x[0], x[1])); e.update(muz=m, dir=g, hit=m-g*6000, Th=TF-ago-1.0, range=1900.0, at=x)      # 曳光不画：会从镜头前横穿过去
    for i, (a, b, hgt, dh) in enumerate(((520, -16, 21.0, 4), (610, 24, 26.0, -3))): UN[f"Z{i+1}"] = still.Fly(TF+0.3, at(a, b, hgt), math.degrees(AZ)+dh, v=52.0, bank=(4, -3)[i], seed=i)
    for i, (e_, back, b, hgt, dh) in enumerate(((7.4, 6, -30, 31.0, 5), (8.3, 0, 27, 37.0, -2))): t = T_IMP+e_; q = np.array(cam(t)[0].translation); p = q+DH*back+RT*b; p[2] = float(B.land()(p[0], p[1]))+hgt; UN[f"Z{i+3}"] = still.Fly(Tof(t), p, math.degrees(AZ)+dh, v=46.0, bank=(5, -4)[i], seed=i+5)
    B.ARTY[:] = [(TF+a/RNG*FLY-age, *at(a, b)[:2], 1.0) for a, b, age in BURST]+[(E["Th"]+float(_v(e_)), *at(a, b)[:2], 1.15) for e_, a, b in SHELL]
# ---------------------------------------------------------------- 机位
_o = PchipInterpolator([0, .33, .67, 1.33, 1.85, 2.5, 3.4, T_IMP-.55, T_IMP], np.array([(-.90, .44, .11), (-1.35, 1.25, .08), (-1.30, 1.85, .10), (-1.05, 1.80, .20), (-1.50, .80, .27), (-1.50, .12, .24), (-1.42, .0, .22), (-1.45, -.05, .23), (-1.45, -.28, .26)]))      # 机位相对炮弹：（往前, 往右, 往上）
_a = PchipInterpolator([0, .33, .67, 1.33, 1.85, 2.5, T_IMP], [.58, .30, .05, .15, 2.0, 14.0, 14.0]); _l = PchipInterpolator([0, .67, 1.33, 1.9, 2.6, T_IMP-.5, T_IMP, T_IMP+2.0, T_IMP+3.5, T_IMP+9, T_IMP+13], [28, 30, 30, 26, 24, 24, 27, 27, 24, 25, 28])
def cam(t):
    T = Tof(t); s = shell(T); d, r_, z = _o(min(t, T_IMP)); k = ss(t, 1.6, 2.8); w = np.array([wob(t, 5, .6), wob(t, 6, .5), wob(t, 7, .7)]); p = s+DH*d+RT*(r_+.24*math.sin(.95*t+.4)*k)+Z*(z+.05*math.sin(1.3*t)*k); g = s+DH*float(_a(min(t, T_IMP)))+Z*(.10*k-.02); p = p+(RT*w[0]+Z*w[2])*.028*(.25+1.6*k)
    e = t-T_IMP
    if e > -.55:      # 收住：停在车外七八米看命中，火起来再被推远
        q = ss(e, -.55, .10); back = ss(e, CO, CO+1.3); ee = max(0., e); stop = HIT-DH*(6.9+17.5*back)+RT*(-4.7-5.0*back-.30*ee); stop[2] = float(B.land()(stop[0], stop[1]))+1.45+1.5*back; p = p*(1-q)+stop*q; g = g*(1-q)+(HIT+DH*1.6-RT*.25+Z*(.30+3.2*ss(e, CO-.1, CO+1.3)))*q; hit = .040*math.exp(-ee/.35)*(e > 0)+.24*math.exp(-max(0, e-CO)/.5)*(e > CO); p = p+(RT*wob(t*9, 11)+Z*wob(t*9, 12))*hit
    if e > CO+.9:      # 贴着地一路往后退，坦克从两边压过去，再慢慢升起来
        x = min((e-CO-.9)/9.6, 1.0); r = 1-(1-x)**2.3; back = 24.4+158.0*r; up = 2.95+.4*ss(e, 4, 6)+5.6*ss(e, 6.8, 12.5)**1.15; q = HIT-DH*back+RT*(-9.7+3.5*ss(e, 3, 9)); q[2] = float(B.land()(HIT[0], HIT[1]))+up; k_ = ss(e, CO+.9, CO+2.1); p = p*(1-k_)+q*k_; gg = HIT+DH*(170.0*r)+RT*(4.0*ss(e, 5, 12))+Z*(3.3-13.0*ss(e, 6, 12.4)); g = g*(1-k_)+gg*k_; j = .10+.25*math.exp(-abs(e-5.0)/1.0); p = p+np.array([wob(t*1.6, 21, .5), wob(t*1.6, 22, .4), wob(t*2.2, 23, .6)])*j*k_
    L = float(B.land()(p[0], p[1])); p[2] = max(p[2], L+.55); ro = math.radians(5.5*math.sin(.95*t+1.7)*k*(1-ss(e, -.6, 0))+3.0*(1-ss(t, .3, 1.6))); return shots2.look(p, g, ro), float(_l(min(t, T_IMP+13)))
class Follow(shots2.Shot):
    _t = 0.0
    def T(s, t): s._t = t; return Tof(t)
    @property
    def rate(s): h = 1/96; return (Tof(s._t+h)-Tof(s._t-h))/(2*h)
    @rate.setter
    def rate(s, v): pass
    @property
    def fstop(s): t = s._t; return None if t > 2.3 else 3.6+14*ss(t, 1.4, 2.3)**2
    @fstop.setter
    def fstop(s, v): pass
    def focus(s, t): return float(np.linalg.norm(shell(Tof(t))-np.array(cam(t)[0].translation)))
_pf = {}
def pf():
    if not _pf:
        with bpy.data.libraries.load(os.environ["S"]+"/pf/shell.blend") as (a, b): b.objects = list(a.objects)
        for o in b.objects: bpy.context.scene.collection.objects.link(o); _pf[o.name.split(".")[0]] = o
    return _pf
AWAY = tr(0, 0, -900)
class Round:
    """炮弹：生产线上装箱的那一枚，尾巴上一点光；慢慢自转"""
    near = False; u = None; own = {}; box = {}
    def __init__(s): p = pf(); s.o = {"body": p["shell"], "trc": p["trc"]}; s.j = dict(lo=(-.1, -.4, -.1), hi=(.1, .4, .1)); s.fn = lambda T: s.mat(T)
    def mat(s, T):
        if T >= E["Th"]: return AWAY
        p = shell(T); d = shell(T+1e-4)-shell(T-1e-4); d /= np.linalg.norm(d); x = np.cross(d, Z); x /= np.linalg.norm(x); z = np.cross(x, d); u = (T-TF)/FLY*RNG; M = np.eye(4); M[:3, 0], M[:3, 1], M[:3, 2], M[:3, 3] = x, d, z, p; return M@ry(-u/7.5*2*math.pi)@tr(0, -.31, 0)@rx(-math.pi/2)
    def pose(s, T): M = s.mat(T); return {"body": M, "trc": M}
    def deform(s, a, b): pass
    def look(s, T): pass
class Hole:
    """弹孔：一圈翻起来的铁皮，里面烧红；跟着车体走"""
    near = False; u = None; own = {}; box = {}
    def __init__(s): p = pf(); s.o = {"body": p["hole"], "hot": p["hot"]}; s.j = dict(lo=(-.2, -.2, -.2), hi=(.2, .2, .2)); u = UN["R9"]; s.L = np.linalg.inv(u.hull(E["Th"]))@np.array([*HIT, 1.0]); s.fn = lambda T: s.mat(T)
    def mat(s, T): return AWAY if T < E["Th"] else UN["R9"].hull(T)@tr(s.L[0]-.02, s.L[1], s.L[2])@rz(-math.pi/2)
    def pose(s, T): M = s.mat(T); return {"body": M, "hot": M@rx(math.pi/2)@tr(0, 0, -.004) if T < E["Th"]+4.5 else AWAY}
    def deform(s, a, b): pass
    def look(s, T): e = next(n for n in s.o["hot"].data.materials[0].node_tree.nodes if n.type == "EMISSION"); d = max(0., T-E["Th"]); e.inputs[1].default_value = 60*math.exp(-d/.25)+14*math.exp(-d/1.6); e.inputs[0].default_value = (1.0, .20+.35*math.exp(-d/.12), .03+.16*math.exp(-d/.06), 1)
def make(cc=700.0):
    dress(); units = ["C2", "I1", "I2"]+[k for k, *_ in LINE]+[k for k, *_ in PUSH]+[w[2] for w in WRECK]+shots2.COL
    S = Follow("follow", TF, N/FPS, cam, units, spp=6, nearr=120, trackr=0, tracks=[], dustk=1.6, extra=lambda st: (rocks(st), [Round(), Hole()])[1]+[st.z10(UN[k].pose) for k in ("Z1", "Z2", "Z3", "Z4")], sun=(math.degrees(AZ)-24.0, 8.0), _mesh=dict(c=at(cc, 0)[:2], az=AZ, fov=6.0, near=5.0, nr=1500, na=1700), far=9000.0, lit=None, own="R9"); shots2.SH["follow"] = S; return S
def plate():
    S = make(); p = M0+DH*3.0+RT*1.2; p[2] = float(B.land()(p[0], p[1]))+1.95
    class P(shots2.Shot):
        def T(s, t): return TF-0.45
    Q = P("plate", TF-0.45, 1/FPS, lambda t: (shots2.look(p, p+DH*100+np.array([0, 0, -1.0])), 9.0), S.units, spp=24, nearr=60, trackr=0, tracks=[], dustk=1.6, extra=S.extra, sun=S.sun, _mesh=dict(c=p[:2], az=AZ, fov=3.4, near=1.0, nr=1500, na=1900), far=9000.0); Q.rate = 0.0; shots2.SH["plate"] = Q; return Q
def turbfn(fx2):
    import numba as nb; n3 = fx2._n3
    @nb.njit(fastmath=True, parallel=True)
    def turb(nz, ny, nx, h, rs, sx, f, ox, oy, oz):
        """翻滚的细节：四层噪声，顺着喷的方向拉长"""
        o = np.empty((nz, ny, nx), np.float32)
        for k in nb.prange(nz):
            for j in range(ny):
                for i in range(nx): x = i*h*f*sx+ox; y = j*h*f+oy; z = k*h*f+oz; o[k, j, i] = .46*n3(rs, x, y, z)+.27*n3(rs, x*2.17+9, y*2.17+3, z*2.17+5)+.17*n3(rs, x*4.6+1, y*4.6+7, z*4.6)+.10*n3(rs, x*9.4, y*9.4+2, z*9.4+8)
        return o
    return turb
def comp_patch(nm):
    """合成：自己这一发的炮口火、命中的火光和火星、每辆车的扬尘浓淡，都在这里另画"""
    import fx2, comp; from scipy.ndimage import zoom; from fx import fire_ramp; from comp import fineline, forks; turb = turbfn(fx2); FI = [(1.0, .86, .60), (1.0, .55, .22)]; of, oh, ot, od, oshock, oplume, orag = fx2.shotfx, fx2.hitfx, fx2.hot, fx2.dust, fx2.shock, fx2.plume, fx2.ragged; hz = fx2.amb(2, 300, 0.45, mo=40); own = {"R9": .30, **{k: .16 for k, *_ in PUSH}}
    fx2.dust = lambda c, u, T, kind=None, dens=1.0, h=None: od(c, u, T, kind, min(dens, own.get(u.uid, 9.0)) if kind is None else dens, h)
    def fine(v, x1, seed, dr, f=3):
        """炮口那团火拉近了看：把前头几米切出来细分，边缘撕碎"""
        h = float(v["h"]); lo = np.asarray(v["lo"], float); a = lambda q, n: int(np.clip(round(q), 0, n)); nz, ny, nx = v["d"].shape; i0, i1 = a((-.8-lo[0])/h, nx), a((x1-lo[0])/h, nx); j0, j1 = a((-2.6-lo[1])/h, ny), a((2.6-lo[1])/h, ny); k1 = a((4.6-lo[2])/h, nz); z = lambda q: zoom(np.asarray(q[:k1, j0:j1, i0:i1], np.float32), f, order=1, grid_mode=True, mode="nearest"); q = dict(d=z(v["d"]), f=z(v["f"]) if v.get("f") is not None else None, m=z(v["m"]) if v.get("m") is not None else None, h=h/f, lo=np.array([lo[0]+i0*h, lo[1]+j0*h, lo[2]]))
        for n in ("d", "f"): q[n] = orag(dict(d=q[n], h=q["h"]), .17, 1.9, seed, dr)["d"] if q[n] is not None else None
        r = 1+.35*dr; nz, ny, nx = q["d"].shape; a = turb(nz, ny, nx, q["h"], fx2._rs32, .55, 1.25/r, 3.0-dr*.55, 7.1, 11.3+dr*.12); b = turb(nz, ny, nx, q["h"], fx2._rs32, .70, 1.9/r, 19.0-dr*.8, 2.2, 5.7-dr*.2); q["d"] = q["d"]*np.clip((b-.33)*3.4, .03, 1.7)
        if q["f"] is not None: q["f"] = np.clip(q["f"]*np.clip((a-.37)*4.0, .02, 1.35), 0, 1.0)
        return q
    GAS = fire_ramp([[0, 0, 0, 0], [.08, .06, .009, 0], [.22, .55, .11, .006], [.42, 2.0, .62, .05], [.65, 5.2, 2.0, .24], [.85, 9.8, 4.7, .85], [1, 15, 8.6, 2.2]])
    def ownshot(c, t):
        """慢动作里炮口喷出来的火和烟；炮弹从最前面钻出来"""
        g = float(_g(t)); m, d = E["muz"], E["dir"]; R = fx2.ldir(d); D_ = np.linalg.norm(m-c.ro); gz = float(B.land()(m[0], m[1])); z0 = min(m[2]-gz, 2.6)
        if g < .06: v = fx2.sim("muzzle_slow", 1.0, 1.0, 1.0).at(min(g*1500, 89)); sg = 1.0
        else: v, k_, dr = fx2.drift("muzzle", (g-.06)*24, 84, (1.0, 1.0, 1.0), 3.0)
        if v is None: return
        q = fine(v, 5.6, 3, g*60) if D_ < 14 and g < .06 else v; cl = math.exp(-(g/.030)**1.3); c.vol(q, m-np.array([0, 0, z0]), R, .85, tuple(np.array([.16, .11, .08])*cl+np.array([.50, .46, .41])*(1-cl)), fx2.DUSTC, fire=1.5*math.exp(-(g/.040)**1.5), shadow=.8, glow=.05*math.exp(-g/.010), colors=GAS)
        if t < 2.2: c.fl.append((m+d*(.8+2.2*ss(t, 0, 1.3))+Z*.2, 620*math.exp(-(t/.55)**1.5), (1.0, .60, .28))); fx2.glowball(c, m+d*.35, .30, FI[0], 20*math.exp(-(t/.22)**2)); fx2.glowball(c, m+d*1.3, 2.0, FI[1], .16*math.exp(-(t/.50)**2))
        n = 900; r = np.random.RandomState(8); th = r.rand(n)*6.283; ro = np.abs(r.randn(n))*.24; sx = np.cross(d, Z); sx /= np.linalg.norm(sx); sz = np.cross(sx, d); V = (d+(sx*np.cos(th)[:, None]+sz*np.sin(th)[:, None])*ro[:, None])*(35+430*r.rand(n)**2.2)[:, None]; a = g-r.exponential(.0025, n); ok = (a > 0) & (a < .012+.03*r.rand(n)); q1 = m+V*((1-np.exp(-14*np.maximum(a, 0)))/14)[:, None]; dq = V*((.00010+.00055*r.rand(n)**2)*np.exp(-14*np.maximum(a, 0)))[:, None]      # 没烧完的火药渣：一粒粒亮点往前飞
        if ok.any() and t < 2.0:
            ex = .0005+.0021*r.rand(n)**2; Q = [(m+V*((1-np.exp(-14*np.maximum(a-ex*(1-k/6.0), 0)))/14)[:, None])[ok] for k in range(7)]; h = np.clip(a/.034, 0, 1); I = (7.5*(.10+1.3*r.rand(n)**2.4)*(1-.75*h)*(1-ss(t, .9, 1.9)))[ok]; wd = (.0010+.0030*r.rand(n)**3)[ok]; T_ = np.clip(1.0-.75*h, 0, 1)[ok]; fx2.late_fine(c, lambda: fineline(c, Q, wd, I, T_, (1.0, .72, .36)))
    def shotfx(c, e, T, mpx):
        if e is not E: return of(c, e, T, mpx)
        if c.tl < 3.5 and nm == "follow": ownshot(c, c.tl)
    ck = "ownhit"
    def hitfx(c, e, T, mpx):
        if e is not E: return oh(c, e, T, mpx)
        d = T-e["Th"]; t = c.tl-T_IMP
        if d < 0 or nm != "follow": return
        u = UN["R9"]; H = u.hull(T); L = np.linalg.inv(u.hull(e["Th"]))@np.array([*HIT, 1.0]); p = ap(H, L[:3]); q = ap(H, (1.95, L[1]-.1, 1.10)); n1 = -H[:3, 0]; n1 = n1/np.linalg.norm(n1); w0 = H[:3, 1]*u.v(e["Th"]); near = float(ss(mpx, 9, 40))
        fx2.glowball(c, p+n1*.12, .16, FI[0], 2.6*math.exp(-t/.6)); fx2.glowball(c, p+n1*.25, 1.3, FI[1], .55*math.exp(-(t/.11)**2)); c.fl.append((p+n1*.9+Z*.25, 1000*math.exp(-(t/.16)**1.3)+190*math.exp(-t/.7), (1.0, .66, .36)))
        fx2.spall(c, T, e["Th"], HIT, n1*1.0+Z*.10, D, e["n"], 1.7*(.4+.6*near), 1.0, w0, 1.0)      # 朝外炸开的一朵火星
        fx2.spall(c, T, e["Th"]+.0035, ap(u.hull(e["Th"]), (1.95, L[1]-.1, 1.10)), -n1+Z*.05, -D, e["n"]+7, 1.0*(.4+.6*near), 1.0, w0, 1.0); c.fl.append((q-n1*1.2, 1100*math.exp(-(t/.22)**1.4), (1.0, .62, .32)))      # 另一侧也喷出去一束
        if t < 6: fx2.chunks(c, e["Th"], p+n1*.1, 38, 5, 26, 1.9, e["n"]+77, col=(.055, .052, .045), w=.060, up=.35)
        if d < 5: c.explosion(1+d*30*1.7, p+n1*.4-Z*.7, 2.0, e["n"], sig=.09, alb=(.24, .215, .185), fire=0.0, shadow=.5)
        if d < .5: fx2.puffs(c, [p+n1*(.12+2.2*(1-math.exp(-d/.05))*x) for x in (.25, .5, .8, 1.1)], np.full(4, d), .10, 1.6, (.40, .37, .33), .30, .7, seed=4)
        if u.dead: fx2.hatchfire(c, u, T, e["Th"]+.085, TD-.02)
        shock(c, u, T, e["Th"], e["n"])
    def explosion(c, fr, p, s, seed=0, sig=.8, alb=(.3, .27, .22), fire=0.0, shadow=.5, glow=0.0, cool=1.0, colors=None, base=.5, **k):
        """落弹那一团沙尘：用自己算的沙地爆点模拟代替体积包"""
        t = max(0.0, (fr-1)/30/1.7); q = s/10.5; v = fx2.sim("heburst").at(min(t*24*1.7, 128), soft=.14); r = 0.7*seed; R = np.array([[math.cos(r), -math.sin(r), 0], [math.sin(r), math.cos(r), 0], [0, 0, 1.0]]); c.vol(dict(d=v["d"], f=None, m=None, lo=np.asarray(v["lo"])*q, h=v["h"]*q), np.asarray(p, float), R, sig*0.24/q, alb, shadow=shadow)
        if t < 0.35 and fire > 0.02: w = fx2.sim("cookoff").at(min(t*24*1.3, 8), soft=.14); c.vol(dict(w, m=None, lo=np.asarray(w["lo"])*q*.8, h=w["h"]*q*.8), np.asarray(p, float), R, sig*.5/q, fx2.SOOT, fire=fire*1.1, shadow=shadow, glow=glow, colors=fx2.FIREBALL)
    def hot(c, t, key, make, inten=1.0, wk=1.0):
        """火星：一粒一条细弧线，头亮尾暗、越飞越红；慢放里曝光跟着变慢，亮的几粒半路炸个小叉。每粒的亮暗从头到尾不变，不闪"""
        P, G_, s, L, b = fx2._fly(key, make); n = len(P); x1 = t/fx2.SDT
        if t <= 0 or x1 > n-2: return
        ex = 1.15/FPS*min(1.0, max(0.015, c.S_.rate)); at_ = lambda x: P[int(x)]*(1-(x-int(x)))+P[min(int(x)+1, n-1)]*(x-int(x)); a = t-b; ok = (a > 0) & (a < L)
        if not ok.any(): return
        r = np.random.RandomState(len(s)*3+1); br = r.rand(len(s)); fk = r.rand(len(s)); x = np.clip(a[ok]/L[ok], 0, 1)**0.85; I = np.interp(x*(len(fx2.HOT)-1.001), np.arange(len(fx2.HOT)), fx2.HOT[:, 3])*G_[int(x1)][ok]*inten*.60*(.14+1.25*br[ok]**2.2); wd = s[ok]*wk*.42*(.55+.45*(1-x)); T_ = np.clip(1.05-1.15*x, 0, 1); Q = [at_(max(0.0, (t-ex*(1-k/8.0))/fx2.SDT))[ok].astype(float) for k in range(9)]
        fx2.late_fine(c, lambda: (fineline(c, Q, wd, I, T_, (1.0, .84, .56)), forks(c, Q, np.where((T_ > .45) & (fk[ok] < .05))[0], np.random.RandomState(5), wd, I, T_, (1.0, .84, .56))))
    def thin(k, fk=1.0): return lambda c, f: (lambda v: (setattr(c, "vol", lambda *a, **q: v(*a[:3], a[3]*k, *a[4:], **(dict(q, fire=q["fire"]*fk) if "fire" in q else q))), f(), setattr(c, "vol", v)))(c.vol)
    def shock(c, u, T, t0, seed=0): thin(.085)(c, lambda: oshock(c, u, T, t0, seed))
    def plume(c, u, T, mpx):
        """目标殉爆：跳过模拟开头那个滚圆的球，边缘撕得更碎，火别亮成一片白"""
        if u.uid != "R9" or u.dead[1] != "cook": return oplume(c, u, T, mpx)
        a = T-u.dead[0]; s0 = fx2.sim
        class W:
            def __init__(s, q): s.q = q
            def at(s, fr, **k): return s.q.at(fr+7.0*(1-math.exp(-a/.035)), **k)
        fx2.sim = lambda n, *k: W(s0(n, *k)) if n == "cookoff" else s0(n, *k); fx2.ragged = lambda q, amp, f=.45, seed=0, drift=0.0: orag(orag(q, amp*1.25, f, seed, drift), .55, 1.3, seed+5, drift)
        try: thin(1.0, .50+.25*float(ss(a, .3, 1.2)))(c, lambda: oplume(c, u, T, mpx))
        finally: fx2.sim = s0; fx2.ragged = orag
    def flare(c, C, P3, Rm, I, seed, col=(1.0, .80, .50)):
        """一下强光：中间白，边上参差不齐，带几根长短不一的芒"""
        p, z = c.px([P3])
        if I < .01 or not np.isfinite(p[0, 0]): return C
        q = Rm/z[0]/c.tx*.5*c.W; x = ((c.X*.5+.5)*c.W-p[0, 0])/q; y = ((.5-c.Y*.5)*c.H-p[0, 1])/q; r = np.sqrt(x*x+y*y)+1e-4; th = np.arctan2(y, x); R_ = np.random.RandomState(seed); lo = .60+sum(R_.uniform(.08, .20)*np.sin(k*th+R_.rand()*6.28) for k in (2, 3, 5, 7, 11)); body = np.exp(-(r/np.clip(lo, .18, 1.5))**1.25*2.1); o = body*1.0+np.exp(-(r/.20)**2)*4.0
        for _ in range(13): a_ = R_.rand()*6.28; l_ = R_.uniform(.5, 2.6); w_ = R_.uniform(.010, .034); al = np.cos(th-a_)*r; o = o+np.exp(-(np.sin(th-a_)*r/(w_*(1+al*.4)))**2)*np.exp(-np.maximum(al, 0)/l_*2.6)*(al > 0)*R_.uniform(.5, 1.7)
        w = np.clip(o/4.5, 0, 1)[..., None]; return C+(I*o)[..., None].astype(np.float32)*(np.array(col, np.float32)*(1-w)+np.array([1.0, .95, .86], np.float32)*w)
    def post(c, C):
        """弹尾那一溜热浪；开火头几格的强光"""
        t = c.tl; e = t-T_IMP
        if 0 <= e < .8: C = flare(c, C, HIT-D*.10, 1.05+1.0*ss(e, 0, .12), 5.5*math.exp(-(e/.085)**1.6)+.35*math.exp(-e/.16), 3+int(e*24)//2)
        if t < T_IMP and t > .4:
            p, z = c.px([shell(Tof(t))-D*.42]); q = .16/z[0]/c.tx*.5*c.W; x = (c.X*.5+.5)*c.W-p[0, 0]; y = (.5-c.Y*.5)*c.H-p[0, 1]; m = np.exp(-(x*x+y*y)/(q*q*3.2)).astype(np.float32)*ss(t, .4, 1.0)
            if np.isfinite(q) and q > 2: C = comp.shimmer(c, C, m, 2.6, 1.6, 1.4)
        sp = float(uof(min(t+.01, T_IMP))-uof(max(t-.01, 0)))/.02 if t < T_IMP else 0.0
        if sp > 60:      # 悬在空中的沙粒被镜头一穿而过，拉成一道道细线
            r = np.random.RandomState(77); n = 2600; a = r.uniform(0, 90, n); th = r.uniform(0, 2*math.pi, n); R = .55+8.5*r.rand(n)**.75; s0 = shell(Tof(t)); u0 = float((s0-M0)@DH); a = u0-2+(a-u0) % 90; P = M0[None]+DH[None]*a[:, None]+RT[None]*(R*np.cos(th))[:, None]; P[:, 2] = s0[2]-.2+(R*np.sin(th))*.55; q = []
            for tt in (t-.25/FPS*.9, t+.25/FPS*.9):
                m, ln = cam(tt); m = np.array(m); c_ = (P-m[:3, 3])@m[:3, :3]; z = -c_[:, 2]; q.append((c.W/2+c_[:, 0]/np.maximum(z, .05)*ln/36*c.W, c.H/2-c_[:, 1]/np.maximum(z, .05)*ln/36*c.W, z))
            L_ = np.zeros((c.H, c.W), np.float32); zz = np.maximum(q[0][2], q[1][2]); ok = (q[0][2] > .5) & (q[1][2] > .5) & (zz < 26); k = float(ss(sp, 60, 480))
            for i in np.where(ok)[0]:
                x0, y0, x1, y1 = q[0][0][i], q[0][1][i], q[1][0][i], q[1][1][i]; l = math.hypot(x1-x0, y1-y0)
                if l > c.W*1.2 or max(x0, x1) < 0 or min(x0, x1) > c.W or max(y0, y1) < 0 or min(y0, y1) > c.H: continue
                cv2.line(L_, (int(x0*16), int(y0*16)), (int(x1*16), int(y1*16)), float(min(1.0, 11*c.k/max(l, 1))*(.15+1.1*r.rand()**2)*(1-ss(zz[i], 9, 26))), 1, cv2.LINE_AA, 4)
            C = C+(cv2.GaussianBlur(L_, (0, 0), .7*c.k)*k*1.5)[..., None]*np.array([1.0, .80, .56], np.float32)
        if t < T_IMP and t > 1.0:      # 弹尾那点光：软的一圈，一闪一闪
            p, z = c.px([shell(Tof(t))-D*.312]); q = .05/z[0]/c.tx*.5*c.W; x = (c.X*.5+.5)*c.W-p[0, 0]; y = (.5-c.Y*.5)*c.H-p[0, 1]; r2 = (x*x+y*y)/(q*q); k = ss(t, 1.0, 1.8)*(1+.25*wob(t*24, 41))
            if np.isfinite(q) and q > 1: C = C+k*(np.exp(-r2*1.1)[..., None]*np.array([1.3, .46, .11], np.float32)+np.exp(-np.sqrt(r2)*.75)[..., None]*np.array([.20, .068, .016], np.float32))
            if np.isfinite(q) and q > 1:      # 弹尾一路往后甩火星
                r = np.random.RandomState(int(t*24)*5+3); L_ = np.zeros((c.H, c.W), np.float32); n = 26; th = r.uniform(0, 2*math.pi, n); a0 = q*r.uniform(.35, 1.25, n); a1 = a0+q*(.15+5.5*r.rand(n)**3.2); w = r.rand(n)**2
                for i in range(n):
                    x0, y0 = p[0, 0]+a0[i]*math.cos(th[i]), p[0, 1]+a0[i]*math.sin(th[i]); x1, y1 = p[0, 0]+a1[i]*math.cos(th[i]), p[0, 1]+a1[i]*math.sin(th[i])+.10*(a1[i]-a0[i])
                    for j in range(4): u0, u1 = j/4, (j+1)/4; cv2.line(L_, (int((x0+(x1-x0)*u0)*16), int((y0+(y1-y0)*u0)*16)), (int((x0+(x1-x0)*u1)*16), int((y0+(y1-y0)*u1)*16)), float((1-u0)**1.5*(.3+3.2*w[i])), 1, cv2.LINE_AA, 4)
                C = C+k*((L_+cv2.GaussianBlur(L_, (0, 0), 2.2*c.k)*1.2)[..., None]*np.array([1.7, .62, .13], np.float32))
        if t < 1.2: C = C+(9.0*math.exp(-(t/.075)**2)+.55*math.exp(-t/.20))*np.array([1.0, .84, .60], np.float32)
        return C.astype(np.float32)
    if nm == "follow": fx2.POST[nm] = post
    else: fx2.POST[nm] = lambda c, C: (cv2.imwrite(os.environ["S"]+"/tex/plate.exr" if False else os.environ["S"]+"/tex/plate.hdr", np.maximum(C[..., ::-1], 0).astype(np.float32)), C)[1]
    oinit = comp.Ctx.__init__
    def init(s, *a, **k):
        oinit(s, *a, **k); M = s.dist; kn = 13 if 2.3 < CUR[0] < T_IMP+.12 else 5; K = np.ones((kn, kn), np.uint8); N_ = cv2.erode(M, K); G = cv2.dilate(M, K); e = G > N_*1.06+.4; q = np.where(e, np.clip((M-N_)/np.maximum(G-N_, 1e-3), 0, 1), 0).astype(np.float32); s.edge = (q, np.where(e, G, M).astype(np.float32)); s.dist = np.where(e, N_, M).astype(np.float32); s.S = np.where(G > .975*comp.MF, np.where(e, q, 1.0), 0).astype(np.float32); s.world = None
        t = CUR[0]; full = t > 6.0 or t < 2.3; s.half = 1 if full or s.W <= 1000 else 2; s.dl = s.dist if s.half == 1 else cv2.erode(s.dist, np.ones((3, 3), np.uint8))[::2, ::2]
    import fx
    def ground(c):
        """哪些像素是地面：比那一点的地形高出十几厘米的就不是。原来按车的方盒子抠，方盒子的边会在地上切出一道竖线"""
        if getattr(c, "gmask", None) is None:
            P, _ = fx.world(c); m = np.ones(P.shape[:2], np.float32); ok = c.dist < 70
            if ok.any(): p = P[ok].astype(float); h = p[:, 2]-B.land()(p[:, 0], p[:, 1]); m[ok] = np.exp(-(np.maximum(h-.16, 0)/.16)**2)
            c.gmask = cv2.GaussianBlur(cv2.erode(m, np.ones((3, 3), np.uint8)), (0, 0), 1.6)
        return c.gmask
    fx.ground = ground
    CUR = [0.0]; ocompose = fx2.compose
    def compose(S, t, q, i): CUR[0] = t; return ocompose(S, t, q, i)
    comp.Ctx.__init__ = init; fx2.compose = compose
    fx2.fixdepth = lambda M, Z=None: M      # 这段没有灌木；快速运动时逐点的距离是花的，用平均过的那份
    fx2.idle = lambda *a, **k: None; fx2.hot = hot; fx2.shock = shock; fx2.plume = plume; comp.Ctx.explosion = explosion; fx2.shotfx = shotfx; fx2.hitfx = hitfx
    fx2.AMB[nm] = lambda c: (fx2.arty(c, c.S_.T(c.tl), 1), hz(c)); fx2.OV_[nm] = dict(ex=0.46, beta=0.00012, hs=120.0, scat=0.60, g=0.78, sat=1.12, power=1.42, grain=0.0); return fx2
if __name__ == "__main__":
    m = sys.argv[1]; fl = sys.argv[2]; o = dict(a.split("=") for a in sys.argv[3:]); w = o.get("w", "1920"); spp = o.get("spp", "6"); F = os.environ["FILM"]; tag = "" if w == "1920" else "_"+w; (plate() if m[0] == "p" else make(float(o.get("c", 700)))); nm = "plate" if m[0] == "p" else "follow"; m = m[-1]
    if m == "r":
        import stage; from stage import rgb
        def retry(sc, go, good, what):
            """自检：只查地面是不是整块丢了（发黑）；明暗变化大是正常的，坦克影子会罩住半个画面"""
            for k in range(3):
                go(); p = f"{F}/r2/{nm}{tag}/{int(what.split()[-1]):04d}.exr"
                if nm == "plate" or float((rgb(p).max(-1) < 3e-3).mean()) < .30: return
                print("BAD", what, flush=True); bpy.context.scene.render.use_persistent_data = False; sc._cfg = None
        stage.retry = retry; sys.argv = ["stage.py", nm, "--w", w, "--spp", spp, "--frames", fl, "--out", f"{F}/r2/{nm}{tag}"]+(["--full"] if nm == "plate" else []); stage.main()
    else: fx2 = comp_patch(nm); sys.argv = ["fx2.py", nm, "--w", w, "--src", f"{F}/r2/{nm}{tag}", "--out", f"{F}/c2/{nm}{tag}", "--frames", fl, "--th", o.get("th", "3")]+(["--jpg"] if "jpg" in o else []); fx2.main()
