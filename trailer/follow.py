"""一镜到底 · 第三段：炮口慢动作开火，炮弹从火光里钻出来，镜头绕到弹尾一路跟过战场，打中横在前面的坦克，再被推远、升起来看全场。车外一镜，不切。
用旧片那套战场（tools/film）：时间、位置、烟火都从那里来，这里只另摆几辆车、另给机位、另画这一发的火光。
FILM=… python follow.py r|c 帧表达式 [w=1920] [spp=6] [c=地形网格中心在弹道第几米]     r 底图 → $FILM/r2/follow，c 合成 → $FILM/c2/follow；pr / pc：炮口旁边的背景图"""
import sys, os, math, cv2, numpy as np
sys.path.insert(0, os.environ["W"]+"/tools/film")
import bpy, battle as B, shots2, still
from battle import UN, EV, ap, tr, rx, ry, rz
from mathutils import Matrix
from scipy.interpolate import PchipInterpolator, CubicSpline
FPS = 24.0; BT = 2/3; T_IMP = 10*BT; N = 34*16      # 全长 34 拍，第 10 拍打中，第 14 拍殉爆
E = next(e for e in EV if e["who"] == "C2"); M0, HIT = E["muz"].copy(), E["hit"].copy(); RNG = E["range"]; FLY = E["Th"]-E["T"]; D = E["dir"].copy(); DH = np.array([D[0], D[1], 0]); DH /= np.linalg.norm(DH); RT = np.array([DH[1], -DH[0], 0]); TF = E["T"]; AZ = math.atan2(DH[1], DH[0]); Z = np.array([0, 0, 1.0])
def ss(x, a=0., b=1.): t = min(max((x-a)/(b-a), 0), 1); return t*t*(3-2*t)
def wob(t, s, f=1.0): return B.wob(t, s, f)
# ---------------------------------------------------------------- 时间：屏幕上的秒 → 炮弹飞了多远 / 打中以后过了多久
_u = PchipInterpolator([0, .33, .67, 1.33, 1.75, 2.2, 2.75, 3.5, 4.3, 5.0, 5.55, 5.95, 6.12, T_IMP], [.30, 1.35, 2.6, 6.2, 17, 62, 205, 520, 960, 1400, 1780, RNG-88, RNG-13, RNG-.30])
TL = 5.60; LD = 12*BT      # 炮塔在天上飞几秒（真实时间）；屏幕上打中以后几秒落地
_v = PchipInterpolator([0, .25, .60, 1.33, 2.0, 2.667, 2.79, 3.02, 3.30, LD, LD+.7, 17.0], [0, .010, .034, .098, .180, .300, .325, .455, .78, .30+TL, 1.0+TL, 1.0+TL+17.0-LD-.7])      # 打中那一下几乎停住，火星一粒粒飞出来；殉爆只慢三四帧，炮塔马上按正常速度冲上天
CO = 4*BT; TD = E["Th"]+.30      # 屏幕上打中以后几秒殉爆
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
SHOTS = [("C3", 13.5*BT), ("C5", 15*BT), ("C4", 17*BT), ("C7", 19*BT), ("C8", 21*BT)]      # 边冲边打：（谁, 打中以后第几秒）
LINE = [("G1", 24, -30, 5, .16), ("G2", 64, -58, -6, .9), ("G3", 68, -95, 9, .065), ("G4", 50, -150, 3, 2.2)]      # 一起开火的友邻：（谁, 沿弹道, 往右, 车头偏几度, 比我们早多少秒开的炮）
BURST = [(350, -15, .42), (590, 14, .55), (800, -8, .30), (1010, 18, .60), (1240, -9, .36), (1450, 15, .5)]      # 炮弹经过时已经炸开多久
SHELL = [(8.9, 2016, 36), (10.2, 2044, -56), (11.6, 2000, 62), (12.9, 2072, 30), (14.0, 2022, -52), (15.0, 2090, -20)]      # 收尾时落在坦克旁边的炮弹：（打中以后第几秒, 沿弹道, 往右）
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
        d = T-TD
        if 0 < d < 3: M = tr(0, 0, .20*math.exp(-d/.30)*math.sin(d*10.5-1.1)+.20*math.sin(1.1)*math.exp(-d/.05))@M@rx(math.radians(2.6)*math.exp(-d/.38)*math.sin(d*9))@ry(math.radians(2.0)*math.exp(-d/.33)*math.sin(d*12))      # 殉爆往下一压再弹起来
        return M
    u.hull = hull; e = E; e["hit"][2] = u.hull(Th)[2, 3]+1.06; HIT[2] = e["hit"][2]; return u
_td = {}
def tossdata(u, old=B.tossdata):
    """目标的炮塔：二十八米每秒冲上去，四十米高，首尾翻五圈多，朝镜头这边砸下来"""
    if u.uid != "R9": return old(u)
    if not _td:
        M = u.pose(TD)["turret"].copy(); c = np.array([0, .25, .45]); q0 = M[:3, :3]@c+M[:3, 3]; e = HIT-DH*26.0-RT*3.4; zf = float(B.land()(e[0], e[1]))+.52; v = (e-q0)/TL; v[2] = (4.9*TL*TL-(q0[2]-zf))/TL; g = M[:3, 1].copy(); g[2] = 0; g /= np.linalg.norm(g); pr = np.array([-g[1], g[0], 0]); b = math.radians(24); ax = pr*math.cos(b)+g*math.sin(b); _td.update(T0=TD, M0=M, v=v, c=c, q0=q0, zf=zf, tl=TL, ax=ax, turn=-10.93*math.pi, yaw=.16, at=np.array([e[0], e[1], zf-.52]))
    return _td
def toss(u, T, old=B.toss):
    if u.uid != "R9": return old(u, T)
    d = tossdata(u); t = max(0.0, T-TD); f = min(t, TL); q = d["q0"]+d["v"]*f-np.array([0, 0, 4.9*f*f]); g = d["turn"]*f/TL
    if t > TL:      # 砸下来：弹一下，往前拖两米，晃几下停住
        e = t-TL; h = d["v"][:2]/max(np.linalg.norm(d["v"][:2]), .1); q[:2] += h*2.2*(1-math.exp(-e/.30)); q[2] = float(B.land()(q[0], q[1]))+.52+(max(0.0, 3.2*e-4.9*e*e) if e < .653 else max(0.0, 1.2*(e-.653)-4.9*(e-.653)**2)); g += .30*math.exp(-3.6*e)*math.sin(10*e)
    x, y, z = d["ax"]; K = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]]); A = np.eye(3)+math.sin(g)*K+(1-math.cos(g))*K@K; M = np.eye(4); M[:3, :3] = A@rz(d["yaw"]*f)[:3, :3]@d["M0"][:3, :3]; M[:3, 3] = q-M[:3, :3]@d["c"]; return M
B.tossdata, B.toss = tossdata, toss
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
    u = UN["R10"]; c_ = (HIT-DH*6.0-RT*43.0)[:2]; f_ = DH*math.cos(.9)+RT*math.sin(.9); u.legs = [(-1e9, B.Path([c_+f_[:2]*x for x in (-90., -30., 0., 30., 60.)]), B.Drive(TF, 90.0, [(TF-60, 0.0), (TF+60, 0.0)]))]; u._c = {}; u.fires = []; u.hits = []      # 原来那辆残骸正好堵在镜头左前方，浓烟挡住半边天：往旁边挪开
    for i, (a, b, hgt, dh) in enumerate(((520, -16, 21.0, 4), (610, 24, 26.0, -3))): UN[f"Z{i+1}"] = still.Fly(TF+0.3, at(a, b, hgt), math.degrees(AZ)+dh, v=52.0, bank=(4, -3)[i], seed=i)
    for i, (e_, back, b, hgt, dh) in enumerate(((11.6, 6, -30, 31.0, 5), (12.4, 0, 27, 37.0, -2))): t = T_IMP+e_; q = np.array(cam(t)[0].translation); p = q+DH*back+RT*b; p[2] = float(B.land()(p[0], p[1]))+hgt; UN[f"Z{i+3}"] = still.Fly(Tof(t), p, math.degrees(AZ)+dh, v=46.0, bank=(5, -4)[i], seed=i+5)
    B.ARTY[:] = [(TF+a/RNG*FLY-age, *at(a, b)[:2], 1.0) for a, b, age in BURST]+[(E["Th"]+float(_v(e_)), *at(a, b)[:2], 1.15) for e_, a, b in SHELL]
# ---------------------------------------------------------------- 机位
_o = PchipInterpolator([0, .33, .67, 1.33, 1.85, 2.5, 3.4, T_IMP-.55, T_IMP], np.array([(-.90, .44, .11), (-1.35, 1.25, .08), (-1.30, 1.85, .10), (-1.05, 1.80, .20), (-1.50, .80, .27), (-1.50, .12, .24), (-1.42, .0, .22), (-1.45, -.05, .23), (-1.45, -.28, .26)]))      # 机位相对炮弹：（往前, 往右, 往上）
_a = PchipInterpolator([0, .33, .67, 1.33, 1.85, 2.5, T_IMP], [.58, .30, .05, .15, 2.0, 14.0, 14.0]); _l = PchipInterpolator([0, .67, 1.33, 1.9, 2.6, T_IMP-.5, T_IMP, T_IMP+2.5, T_IMP+2.95, T_IMP+3.6, T_IMP+6.2, T_IMP+8.0, T_IMP+9.4, T_IMP+12.4, T_IMP+16], [28, 30, 30, 26, 24, 24, 27, 31, 18.5, 15.5, 15.5, 23, 22, 25, 28])
_bk = PchipInterpolator([8.3, 9.0, 10, 11, 12, 13, 14, 15, 16], [0, 7, 38, 73, 102, 125, 143, 155, 163])      # 收尾往后退了多少米：先停一下看炮塔，再加速退，最后慢下来
def cam(t):
    T = Tof(t); s = shell(T); d, r_, z = _o(min(t, T_IMP)); k = ss(t, 1.6, 2.8); w = np.array([wob(t, 5, .6), wob(t, 6, .5), wob(t, 7, .7)]); p = s+DH*d+RT*(r_+.24*math.sin(.95*t+.4)*k)+Z*(z+.05*math.sin(1.3*t)*k); g = s+DH*float(_a(min(t, T_IMP)))+Z*(.10*k-.02); p = p+(RT*w[0]+Z*w[2])*.028*(.25+1.6*k)
    e = t-T_IMP
    if e > -.55:      # 收住：停在车外六七米；火从各处蹿出来的时候慢慢往前推，殉爆把镜头掀退，仰头追炮塔，再跟着它砸下来
        q = ss(e, -.55, .10); ee = max(0., e); x_ = max(0., e-CO); back = 1-math.exp(-(x_/1.15)**1.9); push = ss(e, .4, 2.5); ahead = 6.9-1.25*push+47.0*back-8.0*ss(e, 5.6, LD); lat = -4.7-.20*min(ee, CO)+.7*push-5.0*back; stop = HIT-DH*ahead+RT*lat; stop[2] = float(B.land()(stop[0], stop[1]))+1.45+.25*push+.25*back; g0 = HIT+DH*1.6-RT*(.25+3.6*back)+Z*(.30+.62*ss(e, .9, 2.2)+2.2*back)
        if e > CO:      # 炮塔留在画面上沿，车在底下烧着，一眼看得出飞了多高；镜头慢半拍才甩上去
            tq = toss(UN["R9"], Tof(t-.09))[:3, 3]; f_ = lambda v: (math.atan2(v[1], v[0]), math.atan2(v[2], math.hypot(v[0], v[1]))); (z1, l1), (z2, l2) = f_(g0-stop), f_(tq-stop); w_ = 1-ss(e, LD+.15, LD+1.1); dz = (z2-z1+math.pi) % (2*math.pi)-math.pi; m_ = math.radians(17.0+3.4*ss(e, 3.2, 4.2)-17.9*ss(e, LD-1.6, LD-.1)); u_ = l2-m_-l1; up_ = .5*(u_+math.sqrt(u_*u_+.0045)); az = z1+dz*(.35+.45*ss(e, LD-1.9, LD-.2))*w_*ss(e, CO, CO+.4); el = l1+up_*w_*ss(e, CO+.05, CO+.40); g0 = stop+np.array([math.cos(az)*math.cos(el), math.sin(az)*math.cos(el), math.sin(el)])*20
        p = p*(1-q)+stop*q; g = g*(1-q)+g0*q; hit = .040*math.exp(-ee/.35)*(e > 0)+.012*ss(e, 1.0, 2.6)*(e < CO)+.42*math.exp(-x_/.36)*(e > CO)+.34*math.exp(-max(0, e-LD)/.20)*(e > LD); p = p+(RT*wob(t*9, 11)+Z*wob(t*9, 12))*hit; g = g+(RT*wob(t*8, 13)+Z*wob(t*8, 14))*hit*3.0*(e > CO)
    if e > LD+.1:      # 贴着地一路往后退，坦克从两边压过去，再慢慢升起来
        r = float(_bk(min(max(e, 8.3), 16.0)))/163; back = 44.6+138.2*r; up = 1.95+1.3*ss(e, 9.0, 10.6)+5.6*ss(e, 11.0, 15.9)**1.15; q = HIT-DH*back+RT*(-9.6+3.4*ss(e, 8.3, 13.4)); q[2] = float(B.land()(HIT[0], HIT[1]))+up; k_ = ss(e, LD+.25, LD+1.5); p = p*(1-k_)+q*k_; gg = HIT+DH*(170.0*r)+RT*(4.0*ss(e, 9.6, 15.4))+Z*(1.9+1.4*ss(e, 8.6, 10.4)-13.0*ss(e, 10.4, 15.8)); g = g*(1-k_)+gg*k_; j = .10+.25*math.exp(-abs(e-9.8)/1.0); p = p+np.array([wob(t*1.6, 21, .5), wob(t*1.6, 22, .4), wob(t*2.2, 23, .6)])*j*k_
    L = float(B.land()(p[0], p[1])); p[2] = max(p[2], L+.55); ro = math.radians(5.5*math.sin(.95*t+1.7)*k*(1-ss(e, -.6, 0))+3.0*(1-ss(t, .3, 1.6))+(5.5*math.exp(-(e-CO)/.45)*math.sin((e-CO)*7.5) if e > CO else 0)+(2.6*math.exp(-(e-LD)/.30)*math.sin((e-LD)*13) if e > LD else 0)); return shots2.look(p, g, ro), float(_l(min(t, T_IMP+16)))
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
    def mat(s, T): return AWAY if T < E["Th"] or T >= TD else UN["R9"].hull(T)@tr(s.L[0]-.02, s.L[1], s.L[2])@rz(-math.pi/2)
    def pose(s, T): M = s.mat(T); return {"body": M, "hot": M@rx(math.pi/2)@tr(0, 0, -.004) if T < TD else AWAY}
    def deform(s, a, b): pass
    def look(s, T): e = next(n for n in s.o["hot"].data.materials[0].node_tree.nodes if n.type == "EMISSION"); d = max(0., T-E["Th"]); e.inputs[1].default_value = 60*math.exp(-d/.25)+14*math.exp(-d/1.6); e.inputs[0].default_value = (1.0, .20+.35*math.exp(-d/.12), .03+.16*math.exp(-d/.06), 1)
def pickw():
    """要炸飞哪几只负重轮：正对镜头这边三只、背面一只；返回 模型里的名字 → 轨迹的名字"""
    import boom, json; j = json.load(open(os.environ["FILM"]+"/assets/prefab/t90m.json"))["wheels"]; side = lambda sg: sorted([k for k, v in j.items() if v["c"][0]*sg > 0 and v["r"] > .38 and -2.3 < v["c"][1] < 2.2], key=lambda k: j[k]["c"][1]); L, R_ = side(-1), side(1); pick = [L[4], L[1], R_[2], L[2]]; boom.WH.clear(); boom.WH.update({f"{i}{k}": tuple(j[k]["c"]) for i, k in enumerate(pick)}); return {k: f"{i}{k}" for i, k in enumerate(pick)}
def tear(rig):
    """把目标的车体网格拆开：两侧裙板各七块、几只负重轮、三个舱盖、一块动力舱盖板、一把碎铁，炸了以后各飞各的"""
    import boom; from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components; rig.tw = pickw()
    o = rig.o["hull"]; me = o.data; n = len(me.vertices); V = np.empty(n*3); me.vertices.foreach_get("co", V); V = V.reshape(-1, 3); ed = np.empty(len(me.edges)*2, int); me.edges.foreach_get("vertices", ed); ed = ed.reshape(-1, 2); _, lb = connected_components(coo_matrix((np.ones(len(ed)), (ed[:, 0], ed[:, 1])), shape=(n, n)), directed=False); m = lb.max()+1; lo = np.full((m, 3), 9e9); hi = np.full((m, 3), -9e9); [np.minimum.at(lo[:, a], lb, V[:, a]) for a in range(3)]; [np.maximum.at(hi[:, a], lb, V[:, a]) for a in range(3)]; cy = (lo[:, 1]+hi[:, 1])/2; grp = np.full(m, -1)
    for a, (sd, out) in enumerate((("L", hi[:, 0] < -1.44), ("R", lo[:, 0] > 1.44))): ok = out & (hi[:, 2] > .55) & (hi[:, 2] < 1.52); b = np.clip(np.searchsorted(boom.YB, cy)-1, 0, 6); grp[ok] = a*7+b[ok]
    vg = grp[lb]; import bmesh; print("裙板各块的顶点", [int((vg == q).sum()) for q in range(14)], flush=True)
    def keep(name, f, c=None):
        x = o.copy(); x.data = me.copy(); x.name = name; bpy.context.scene.collection.objects.link(x); bm = bmesh.new(); bm.from_mesh(x.data); bm.verts.ensure_lookup_table(); bmesh.ops.delete(bm, geom=[v for v in bm.verts if not f(vg[v.index])], context="VERTS"); (bmesh.ops.translate(bm, verts=bm.verts, vec=tuple(-q for q in c)) if c is not None else None); bm.to_mesh(x.data); bm.free(); return x
    for a, sd in enumerate("LR"):
        for b in range(7):
            if (vg == a*7+b).sum() > 8: rig.o[f"sk{sd}{b}"] = keep(f"sk{sd}{b}", lambda q, k=a*7+b: q == k, (-1.72 if a == 0 else 1.72, boom.YC[b], .95))
    core = keep("hullc", lambda q: q < 0); bpy.data.objects.remove(o); rig.o["hull"] = core
    dm = bpy.data.materials.new("scrap"); dm.use_nodes = True; q = dm.node_tree.nodes["Principled BSDF"]; q.inputs["Base Color"].default_value = (.030, .034, .024, 1); q.inputs["Roughness"].default_value = .62; q.inputs["Metallic"].default_value = .35; r = np.random.RandomState(4)
    def solid(name, bm):
        for f in bm.faces: f.smooth = False
        x = bpy.data.meshes.new(name); bm.to_mesh(x); bm.free(); x.materials.append(dm); y = bpy.data.objects.new(name, x); bpy.context.scene.collection.objects.link(y); rig.o[name] = y
    for i in range(3):      # 舱盖：厚铁饼，边上一圈台阶、两个铰链耳朵
        bm = bmesh.new(); bmesh.ops.create_cone(bm, cap_ends=True, segments=40, radius1=.285, radius2=.262, depth=.055); g = bmesh.ops.create_cone(bm, cap_ends=True, segments=32, radius1=.20, radius2=.17, depth=.030); bmesh.ops.translate(bm, verts=g["verts"], vec=(0, 0, .040))
        for sx in (-.09, .09): g = bmesh.ops.create_cube(bm, size=1); [setattr(v, "co", type(v.co)((v.co.x*.05+sx, v.co.y*.14+.30, v.co.z*.05))) for v in g["verts"]]
        solid(f"hc{i}", bm)
    bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1); [setattr(v, "co", type(v.co)((v.co.x*1.55, v.co.y*.92, v.co.z*.035))) for v in bm.verts]
    for i in range(11): g = bmesh.ops.create_cube(bm, size=1); [setattr(v, "co", type(v.co)((v.co.x*1.35, v.co.y*.030-.38+i*.076, v.co.z*.05+.03))) for v in g["verts"]]
    solid("deck", bm)
    for i in range(34):
        bm = bmesh.new(); s_ = float(np.clip(r.lognormal(math.log(.13), .55), .05, .42)); bmesh.ops.create_cube(bm, size=1); bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=1); sc_ = (s_*r.uniform(.6, 1.6), s_*r.uniform(.5, 1.2), s_*r.uniform(.05, .30)); [setattr(v, "co", type(v.co)((v.co.x*sc_[0]+r.randn()*s_*.10, v.co.y*sc_[1]+r.randn()*s_*.10, v.co.z*sc_[2]+r.randn()*s_*.07))) for v in bm.verts]; solid(f"sh{i:02d}", bm)
    rig.torn = True
def tornpose(rig, T, r):
    import boom; P = boom.parts(E["Th"], TD, DH, RT); H = UN["R9"].hull(T)
    for k in rig.o:
        if k in P: q = P[k]; r[k] = q.at(T) if T >= q.t0 else (H@tr(-1.72 if k[2] == "L" else 1.72, boom.YC[int(k[3])], .95) if k[:2] == "sk" else AWAY)
        elif k in rig.tw and T >= P[rig.tw[k]].t0: r[k] = P[rig.tw[k]].at(T)
    return r
def patchrig(stage):
    oi, op = stage.Rig.__init__, stage.Rig.pose
    def init(s, u, *a, **k): oi(s, u, *a, **k); tear(s) if u.uid == "R9" else None
    def pose(s, T): r = op(s, T); return tornpose(s, T, r) if getattr(s, "torn", False) else r
    stage.Rig.__init__ = init; stage.Rig.pose = pose; stage.toss = toss
def make(cc=700.0):
    dress(); units = ["C2", "I1", "I2"]+[k for k, *_ in LINE]+[k for k, *_ in PUSH]+[w[2] for w in WRECK]+shots2.COL
    S = Follow("follow", TF, N/FPS, cam, units, spp=6, nearr=120, trackr=0, tracks=[], dustk=1.6, extra=lambda st: (rocks(st), [Round(), Hole()])[1]+[st.z10(UN[k].pose) for k in ("Z1", "Z2", "Z3", "Z4")], sun=(math.degrees(AZ)-24.0, 8.0), _mesh=dict(c=at(cc, 0)[:2], az=AZ, fov=6.0, near=5.0, nr=1500, na=1700), far=9000.0, lit=None, own="R9"); shots2.SH["follow"] = S; return S
# 开火前的机位：跟着炮口走的坐标（往前几米, 往右几米, 离地几米）→（看哪儿：同样的坐标）, 焦距, 歪头；最后一格就是跟飞那段的第一格
DA = 10*BT
_A = [(0.0, (-20.5, 5.9, 1.15), (-7.5, .6, 1.35), 40, 1.5), (1.5, (-16.0, 5.7, .80), (-6.6, .4, 1.20), 34, 1.5), (2.9, (-11.2, 5.1, .70), (-4.6, .6, 1.12), 27, 2.5), (4.1, (-7.3, 4.4, 1.05), (-1.9, .30, 1.48), 25, 2.0), (5.2, (-4.1, 2.75, 1.66), (.9, -.02, 1.72), 25, 1.5), (6.1, (-1.80, 1.15, 1.92), (2.3, -.24, 1.72), 27, .5), (DA, (-.60, .43, 1.90), (2.20, -.39, 1.67), 28, 0)]
_at = np.array([k[0] for k in _A]); _ap, _ag = (CubicSpline(_at, np.array([k[i] for k in _A]), bc_type=((1, np.array(e0)), (1, np.array(e1)))) for i, e0, e1 in ((1, (2.2, -.35, -.25), (1.9, -.45, .0)), (2, (.3, 0, -.1), (.6, -.3, -.1)))); _al = PchipInterpolator(_at, [k[3] for k in _A]); _ar = PchipInterpolator(_at, [k[4] for k in _A])
def acam(t):
    T = TF-DA+t; m, _ = UN["C2"].muzzle(T); q = ss(t, DA-.8, DA); P, g = _ap(t), _ag(t); w = np.array([wob(t*2.2, 41), wob(t*2.2, 42), wob(t*2.6, 43)]); p = m+DH*P[0]+RT*P[1]; o = m+DH*g[0]+RT*g[1]; lz = lambda v: float(np.mean([B.land()(v[0]+DH[0]*d, v[1]+DH[1]*d) for d in (-1.2, 0, 1.2)])); k = ss(t, 3.6, 5.4); gm = float(B.land()(m[0], m[1])); p[2] = lz(p)*(1-k)+(m[2]-1.80)*k+P[2]; o[2] = lz(o)*(1-k)+(m[2]-1.80)*k+g[2]
    sh = (.020+.030*ss(t, .8, 3.2)*(1-ss(t, 4.4, 6.0)))*(1-q); p = p+(RT*w[0]+DH*w[1]*.5+Z*w[2])*sh; o = o+(RT*wob(t*3.1, 44)+Z*wob(t*3.1, 45))*sh*2.2; p[2] = max(p[2], float(B.land()(p[0], p[1]))+.50); return shots2.look(p, o, math.radians(float(_ar(t)))), float(_al(t))
class Appr(Follow):
    def T(s, t): s._t = t; return TF-DA+min(t, DA-1e-4)
    @property
    def rate(s): return 1.0
    @rate.setter
    def rate(s, v): pass
    @property
    def fstop(s): return 5.6-2.0*ss(s._t, 5.6, DA)
    @fstop.setter
    def fstop(s, v): pass
    def focus(s, t): return float(np.linalg.norm(UN["C2"].muzzle(TF-DA+t)[0]+DH*float(_ag(t)[0])*.7+RT*.6-np.array(acam(t)[0].translation))) if t < 5.4 else 1.6*(1-ss(t, 5.4, DA))+.95*ss(t, 5.4, DA)
def appr():
    S = make(-45.0); Q = Appr("appr", TF-DA, DA, acam, S.units, spp=6, nearr=120, trackr=30, tracks=[], dustk=1.6, extra=S.extra, sun=S.sun, _mesh=dict(c=at(-45, -12)[:2], az=AZ, fov=6.0, near=2.0, nr=1700, na=1900), far=9000.0, lit=None, own="R9"); shots2.SH["appr"] = Q; return Q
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
    import fx2, comp; pickw(); from scipy.ndimage import zoom; from fx import fire_ramp; from comp import fineline, forks; turb = turbfn(fx2); FI = [(1.0, .86, .60), (1.0, .55, .22)]; of, oh, ot, od, oshock, oplume, orag = fx2.shotfx, fx2.hitfx, fx2.hot, fx2.dust, fx2.shock, fx2.plume, fx2.ragged; hz = fx2.amb(2, 300, 0.45, mo=40); own = {"R9": .30, "C2": .55, **{k: .16 for k, *_ in PUSH}}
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
    # ---------------------------------------------------------------- 连锁反应：火从一处处开口蹿出来，越蹿越猛，然后整车炸开
    import boom; from fx2 import cone; CK = {}
    def column(v, fr, front, seed, soft=1.7):
        """火柱：front 是火头蹿到多高（模拟里的米）；模拟开头那团蘑菇头切掉，火头参差不齐"""
        d, f_ = v["d"].astype(np.float32), v["f"].astype(np.float32); h = float(v["h"]); nz, ny, nx = d.shape; front = min(front, 12.5+.33*(fr-26)); n = min(nz, int((front+4.5)/h)+2); z = (np.arange(n)+.5)*h; x, y = np.arange(nx)*h, np.arange(ny)*h; rg = 1.5*np.sin(x*1.9+seed)[None]*np.cos(y*2.3+seed*1.7)[:, None]+1.1*np.sin(x[None]*3.7-y[:, None]*2.9+seed*2.3); m = np.clip((front+rg[None]-z[:, None, None])/soft, 0, 1); m = (m*m*(3-2*m)).astype(np.float32); return d[:n]*m, f_[:n]*m, h
    def burn(q, a, seed=0.0, sp=1.05, **k):
        """一直往上喷的火：同一段火柱错开半个周期叠着放，接缝处看不出来"""
        L = 26.0; ph = a*24*sp+seed*7.3; x = (ph % L)/L; w = math.sin(math.pi*x)**2; f1, f2 = 28+x*L, 28+((x+.5) % 1.0)*L; v1, v2 = q.at(f1, **k), q.at(f2, **k); return v1, (np.asarray(v1["d"])*w+np.asarray(v2["d"])*(1-w)).astype(np.float32), (np.asarray(v1["f"])*w+np.asarray(v2["f"])*(1-w)).astype(np.float32), 41.0
    def jetfire(c, T, t0, t1, p, dr, sc, seed, k=1.0, slim=.80, fire=3.4, rise=.05, fr0=27.0, sp=1.2, sig=.55, out=.25, glow=.5, top=12.5):
        """一股火：朝 dr 喷出去，长约 top*sc 米，slim 越小越细；从 t0 喷到 t1，再用 out 秒收掉"""
        a = T-t0
        if a < 0 or T > t1+out: return
        g = float(1-ss(T, t1, t1+out))*k*float(ss(a, 0, .012))
        if g < .02: return
        v, d, f_, fr = burn(fx2.sim("cookoff"), a, seed*.37 % 1.0+fr0*0, sp, soft=.12) if t1-t0 > .9 else (lambda q, fr: (q, q["d"], q["f"], fr))(fx2.sim("cookoff").at(min(fr0+(seed*5 % 9)+a*24*sp, 88), soft=.12), min(fr0+(seed*5 % 9)+a*24*sp, 88)); lo = np.asarray(v["lo"], float); d, f_, h = column(dict(d=d, f=f_, h=v["h"]), fr, .8+top*1.15*(1-math.exp(-a/rise)), seed)
        if slim < .97: d, f_ = (zoom(q, (1, slim, slim), order=1) for q in (d, f_)); lo = lo*np.array([slim, slim, 1.0])
        d, f_ = (orag(orag(dict(d=q, h=h), 1.1, .5, seed, a*7.0), .5, 1.4, seed+3, a*9.0)["d"] for q in (d, f_)); R = fx2.basis(dr, seed*1.7); dr = np.asarray(dr, float)/np.linalg.norm(dr); c.vol(dict(d=d*g, f=f_*g, m=None, h=h*sc, lo=lo*sc), np.asarray(p, float)-dr*.25*sc, R, sig/sc*.55, fx2.SOOT, fire=fire/sc*.55, shadow=.4, glow=glow*math.exp(-a/.4), colors=fx2.FIREBALL)
        c.fl.append((np.asarray(p, float)+dr*3.5*sc, 2400*sc*sc*g*(.8+.3*math.sin(T*61+seed)), (1.0, .56, .24)))
    def spit(c, T, t0, t1, p, dr, seed, n, lo, hi, sp=.24, L=1.0, inten=.9):
        """跟着火一起喷出来的火星"""
        def mk(): r = np.random.RandomState(seed); s_ = np.clip(r.lognormal(math.log(.0062), .5, n), .0025, .022); return np.repeat(np.asarray(p, float)[None], n, 0)+r.randn(n, 3)*.05, cone(r, n, dr, sp, lo, hi, 1.5), s_, (.18+1.1*r.rand(n)**1.6)*L, r.uniform(0, max(t1-t0, .004), n), 3.4
        if T >= t0: fx2.hot(c, T-t0, ("spit", round(t0, 4), seed), mk, inten)
    def openings(T):
        """每一处开口：（几时开始喷, 在哪儿, 朝哪儿, 多大, 多细, 编号）"""
        u = UN["R9"]; Tq = min(T, TD-1e-3); P = u.pose(Tq); H = P["hull"]; tu = P["turret"]; d3 = lambda M, v: M[:3, :3]@np.asarray(v, float); m, g = u.muzzle(Tq); hp = ap(H, CK["hole"]); L = [(.026, hp, -H[:3, 0]*1.0+Z*.12, .15, .50, 1), (.066, m+g*.05, g, .17, .40, 2), (.096, ap(tu, (-.46, -.32, .86)), d3(tu, (-.10, .05, 1)), .31, .60, 3), (.117, ap(tu, (.46, -.32, .86)), d3(tu, (.14, -.10, 1)), .27, .60, 4), (.157, ap(H, (0, 2.52, 1.48)), d3(H, (0, .22, 1)), .21, .60, 5), (.186, ap(H, (0, -2.45, 1.55)), d3(H, (.05, -.34, 1)), .27, .75, 6)]
        for i in range(9): a = .35+i*.698; L.append((.128+.013*((i*4) % 9), ap(H, (1.02*math.cos(a), -.12+1.02*math.sin(a), 1.50)), d3(H, (math.cos(a), math.sin(a), .24)), .125, .55, 10+i))
        return L
    def chain(c, T, near):
        u = UN["R9"]; Th = E["Th"]; H = u.hull(T); d3 = lambda v: H[:3, :3]@np.asarray(v, float); r = np.random.RandomState(6)
        if T < TD+.05:
            for t0, p, dr, sc, sl, sd in openings(T): k = .45+.55*ss(T, Th+t0, TD); jetfire(c, T, Th+t0, TD, p, dr, sc*(.80+.45*ss(T, Th+t0, TD)), sd, k, min(sl*1.35, .95), rise=.028, out=.03, sp=2.4); spit(c, T, Th+t0, TD, p, dr, 300+sd, 420 if sd < 9 else 110, 5, 34)
        a = T-TD
        if a < 0: return
        if a < 2.6:      # 车头、车尾、两侧同时冲出去的火，不是一个球
            for i, (y, sg, sc, up_, al, dt, L_) in enumerate(((-2.4, -1, .34, .30, -.85, .000, .34), (-1.2, -1, .24, .62, -.35, .006, .26), (-.2, -1, .40, .85, .20, .002, .38), (.9, -1, .22, .22, .55, .010, .22), (2.1, -1, .36, .42, .95, .004, .32), (-1.7, 1, .36, .55, -.60, .003, .34), (.2, 1, .42, .75, .15, .001, .38), (1.8, 1, .32, .40, .80, .007, .30))): jetfire(c, T, TD+dt, TD+L_, ap(H, (1.45*sg, y, .85)), H[:3, 0]*sg*.62+Z*up_+H[:3, 1]*al, sc, 41+i, 1.0, .78, 3.9, .045, sp=1.6, out=.40)
            jetfire(c, T, TD+.012, TD+.80, ap(H, (0, 2.3, 1.35)), d3((.10, .62, 1)), .52, 53, 1.0, .74, 3.8, .06, sp=1.4, out=.7); jetfire(c, T, TD+.030, TD+1.50, ap(H, (.35, -2.1, 1.3)), d3((.16, -.55, 1)), .70, 54, 1.0, .78, 4.0, .07, sp=1.3, out=1.0); jetfire(c, T, TD+.045, TD+1.10, ap(H, (-.5, -2.9, 1.2)), d3((-.34, -.95, .8)), .48, 55, 1.0, .74, 3.8, .06, sp=1.4, out=.8)
            for i, (x, y, L_) in enumerate(((0, 0, 2.3), (.35, .25, 1.7))): jetfire(c, T, TD+.006+.05*i, TD+L_, ap(H, (x, y, 1.35)), Z+H[:3, 0]*(.07, -.13)[i]+H[:3, 1]*(-.05, .10)[i], (1.12, .82)[i], 57+i, 1.0, (.60, .52)[i], 4.6, .16, sp=1.25, out=.9)      # 座圈里往上喷的火柱：细、直、十几米高
            r1 = np.random.RandomState(17); g_ = ap(u.hull(TD), (0, 0, 0))
            for j, (n_, r0, al) in enumerate(((60, .35, .20), (46, .75, .17), (26, 1.35, .13))): th = r1.rand(n_)*6.283; q_ = 2.2+3.4*r1.rand(n_)+13.0*(1-math.exp(-a/.30))*(.35+.95*r1.rand(n_)); Pq = np.array([g_[0], g_[1], 0])+np.stack([np.cos(th)*q_, np.sin(th)*q_, np.zeros(n_)], 1); Pq[:, 2] = B.land()(Pq[:, 0], Pq[:, 1])+.15+(.3+.8*r1.rand(n_))*a; fx2.puffs(c, Pq, np.full(n_, a), r0, 1.5, (.50, .44, .36), al*math.exp(-a/.55)*float(ss(a, .02, .16)), 2.2, seed=19+j)      # 贴着地往外滚的沙尘，大小远近都不齐
        if a < 3.5: spit(c, T, TD, TD+.12, ap(u.hull(TD), (0, 0, 1.4)), Z+(-DH)*.25, 501, 2600, 8, 58, .75, 1.5); spit(c, T, TD+.06, TD+.30, ap(u.hull(TD), (0, -2.3, 1.2)), d3((0, -.8, 1)), 502, 900, 6, 34, .55, 1.2)
        for i, (dt, q, sc) in enumerate(((1.05, (.1, -.9, 1.1), .78), (1.75, (-.2, 1.0, 1.1), .62), (2.55, (0, -.2, 1.0), .90), (3.6, (.2, -1.6, 1.1), .66), (4.6, (-.5, 1.4, .95), .80), (6.6, (0, .6, 1.0), .50))):      # 残骸里接着闷响
            b = a-dt
            if 0 <= b < 1.6: p = ap(H, q); jetfire(c, T, TD+dt, TD+dt+.34, p, Z+DH*(.18, -.15, .05, .2, -.3, -.1)[i]+RT*(-.2, .25, .1, -.25, .1, .15)[i], sc, 60+i, 1.0, .85, 4.2, .07, 27, 1.5, out=.8); spit(c, T, TD+dt, TD+dt+.05, p, Z, 520+i, 700, 6, 34, .6, 1.2); fx2.glowball(c, p+Z*2.2*sc, 3.2*sc, FI[1], 1.6*math.exp(-(b/.10)**2)); (c.fl.append((p+Z*1.5, 2600*math.exp(-(b/.06)**2), (1.0, .64, .32))) if b < .2 else None)
        r2 = np.random.RandomState(33); H0 = ap(u.hull(TD), (0, 0, 1.3)); haze = c.haze_at(float(np.linalg.norm(H0-c.ro)), c.W/2, c.H*.5); smk = (np.array((.085, .078, .070))*(c.sun_rgb*.6+c.sky_rgb*.8)*haze[0]+haze[1]).ravel()
        for i in range(26):      # 着火的碎块：十八块跟着殉爆出去，八块是后面几声闷响炸出来的；先冲后落，掉在沙上还烧着
            t0 = TD+.01 if i < 18 else TD+(1.05, 1.75, 2.55, 3.6)[(i-18)//2]+.02; th = r2.uniform(0, 6.283); el = r2.uniform(.55, 1.40); sp = r2.uniform(13, 33); v = np.array([math.cos(th)*math.cos(el), math.sin(th)*math.cos(el), math.sin(el)])*sp; kd = r2.uniform(.10, .30); L_ = r2.uniform(2.0, 4.6); wd = r2.uniform(.07, .17); t = T-t0
            if not .01 < t < L_+2.2: continue
            def Pp(x): x = np.asarray(x, float)[..., None]; e_ = (1-np.exp(-kd*x))/kd; return H0+v*e_-np.array([0, 0, 9.8])*(x-e_)/kd
            xs = np.linspace(.02, 7, 120); zz = Pp(xs); gd = B.land()(zz[:, 0], zz[:, 1]); k_ = np.where((zz[:, 2] < gd+.05) & (xs > .3))[0]; tg = float(xs[k_[0]]) if len(k_) else 7.0      # 几时落地
            tt = np.linspace(max(0.0, t-1.7), min(t, tg), 44); ag = t-tt; Q = Pp(tt)+fx2.WN[None]*.8*ag[:, None]+Z*(.35*ag)[:, None]+np.stack([np.sin(tt*5.1+i), np.cos(tt*4.3+2*i), np.sin(tt*6.7+3*i)], 1)*.10*np.sqrt(ag)[:, None]
            if tt[-1]-tt[0] > .03: al = .55*np.exp(-ag/.75)*np.clip(tt*12, 0, 1)*np.clip((L_-tt)/1.0, 0, 1)*(.70+.30*np.sin(tt*23+i*1.7)); c.after.append(lambda Q=Q, ag=ag, al=al, wd=wd: fx2.ribbon(c, Q, wd+.34*np.sqrt(np.maximum(ag, 0)), al, smk, .5))
            if t < L_:
                h = Pp(min(t, tg)); f = (1-t/L_)**.6; fx2.glowball(c, h, .16+.8*wd, FI[1], 1.5*f*(.8+.3*math.sin(T*37+i))); fx2.glowball(c, h, .05+.3*wd, FI[0], 7.0*f)
                if t < tg: g_ = h-Pp(max(t-.03, 0)); g_ /= max(np.linalg.norm(g_), 1e-6); m_ = 6; x = np.arange(m_)/m_; jx = np.cross(g_, c.fwd)[None]*(np.sin(x*9+T*31+i*2)*x)[:, None]*wd*.9; jx = np.vstack([jx, jx[-1:]]); c.lines(h-g_*(wd*8*x)[:, None]+jx[:-1], h-g_*(wd*8*(x+1/m_))[:, None]+jx[1:], np.stack([9-4*x, 3.4-2.3*x, .8-.65*x], 1), wd*(.66-.42*x), f*(.7-.5*x))
        P = boom.parts(Th, TD, DH, RT); nm = ["skL3", "skL5", "skL1", "skR2", "skR4", "hc0", "hc1", "deck"]+sorted(boom.WH)
        for i, k in enumerate(nm):      # 飞着的大件后面拖着黑烟，头上还带着火
            q = P[k]; tl = T-q.t0; en = min(q.end+.8, 3.4)
            if not 0.02 < tl < en+1.2: continue
            tt = np.linspace(max(0.0, tl-1.15), min(tl, en), 26)
            if tt[-1]-tt[0] < .02: continue
            Q = np.array([q.at(q.t0+x)[:3, 3] for x in tt]); ag = tl-tt; Q = Q+fx2.WN[None]*ag[:, None]*.7+Z*(.55*ag)[:, None]; dn = 1.05*np.exp(-ag/.55)*np.clip(tt*14, 0, 1)*np.clip((en-tt)/.8, 0, 1); fx2.tube(c, Q, .07+.34*np.sqrt(ag), dn, (.075, .070, .064), sig=1.2, seed=70+i)
        q = P[sorted(boom.WH)[0]]; tl = T-q.t0      # 滚过来的那只轮子一直烧着
        if 0 < tl < 9: M = q.at(T); jetfire(c, T, q.t0, q.t0+7.5, M[:3, 3]+Z*.10, Z-DH*.0+np.asarray(fx2.WN)*.06-(q.at(T)[:3, 3]-q.at(T-.05)[:3, 3])*1.1, .095, 90, .9, .9, 3.0, .05, 12+(tl*9 % 40), .4, out=1.5, glow=.2)
        tq = toss(u, T)[:3, 3]; tl = TL      # 炮塔：底下拖着一股火和黑烟，从车上一直连到天上
        if .02 < a < tl+1.8:
            tt = np.linspace(max(0.0, a-2.6), min(a, tl), 64)
            if tt[-1]-tt[0] > .03: Q = np.array([toss(u, TD+x)[:3, 3] for x in tt]); ag = a-tt; w1 = np.array([[wob(x*1.7, 31, .6), wob(x*1.7, 32, .6), 0] for x in tt]); Q = Q+fx2.WN[None]*ag[:, None]*.8+Z*(.4*ag)[:, None]+w1*np.minimum(ag, 1.5)[:, None]*.7; fx2.tube(c, Q, .26+.50*np.sqrt(ag), 1.25*np.exp(-ag/1.05)*np.clip(tt*8, 0, 1)*(.72+.28*np.sin(tt*19+1.3)), (.070, .064, .058), sig=1.0, seed=88)
            jetfire(c, T, TD+.02, TD+tl-.5, tq, -(toss(u, T)[:3, 3]-toss(u, T-.02)[:3, 3])*20-Z*.5, .34, 91, .95, .62, 3.2, .04, 10+(a*20 % 50), .3, out=.5, glow=.2)
        b = a-tl
        if 0 < b < 4:      # 砸下来：沙子溅起来一圈，土块往外飞，车底下还带着火星
            at_ = tossdata(u)["at"]; c.explosion(1+b*30*1.7, at_-Z*.35, 5.2, 77, sig=1.05, alb=(.33, .275, .205), fire=0.0, shadow=.65); fx2.chunks(c, TD+tl, at_+Z*.1, 900, 4, 24, 2.1, 93, col=(.27, .22, .16), w=.042, up=.75, floor=float(at_[2])); fx2.chunks(c, TD+tl, at_+Z*.1, 34, 3, 11, 2.2, 94, col=(.10, .095, .085), w=.14, up=.9, floor=float(at_[2])); spit(c, T, TD+tl, TD+tl+.03, at_+Z*.3, Z, 540, 420, 4, 21, .9, .8)
            if b < 2.2: r1 = np.random.RandomState(23); th = r1.rand(34)*6.283; q_ = 1.2+5.2*(1-math.exp(-b/.22))*(.7+.6*r1.rand(34)); Pq = at_[None]+np.stack([np.cos(th)*q_, np.sin(th)*q_, .25+.6*b+.3*r1.rand(34)], 1); fx2.puffs(c, Pq, np.full(34, b), .40, 1.3, (.40, .34, .26), .62*math.exp(-b/.8)*float(ss(b, 0, .03)), 2.0, seed=29)
    def hitfx(c, e, T, mpx):
        if e is not E: return oh(c, e, T, mpx)
        d = T-e["Th"]; t = c.tl-T_IMP
        if d < 0 or nm != "follow": return
        u = UN["R9"]; H = u.hull(T); L = np.linalg.inv(u.hull(e["Th"]))@np.array([*HIT, 1.0]); p = ap(H, L[:3]); q = ap(H, (1.95, L[1]-.1, 1.10)); CK["hole"] = L[:3]; n1 = -H[:3, 0]; n1 = n1/np.linalg.norm(n1); w0 = H[:3, 1]*u.v(e["Th"]); near = float(ss(mpx, 9, 40))
        fx2.glowball(c, p+n1*.12, .16, FI[0], 2.6*math.exp(-t/.6)); fx2.glowball(c, p+n1*.25, 1.3, FI[1], .55*math.exp(-(t/.11)**2)); c.fl.append((p+n1*.9+Z*.25, 1000*math.exp(-(t/.16)**1.3)+190*math.exp(-t/.7), (1.0, .66, .36)))
        fx2.spall(c, T, e["Th"], HIT, n1*1.0+Z*.10, D, e["n"], 1.7*(.4+.6*near), 1.0, w0, 1.0)      # 朝外炸开的一朵火星
        fx2.spall(c, T, e["Th"]+.0035, ap(u.hull(e["Th"]), (1.95, L[1]-.1, 1.10)), -n1+Z*.05, -D, e["n"]+7, 1.0*(.4+.6*near), 1.0, w0, 1.0); c.fl.append((q-n1*1.2, 1100*math.exp(-(t/.22)**1.4), (1.0, .62, .32)))      # 另一侧也喷出去一束
        if t < 6: fx2.chunks(c, e["Th"], p+n1*.1, 38, 5, 26, 1.9, e["n"]+77, col=(.055, .052, .045), w=.060, up=.35)
        if d < 5: c.explosion(1+d*30*1.7, p+n1*.4-Z*.7, 2.0, e["n"], sig=.09, alb=(.24, .215, .185), fire=0.0, shadow=.5)
        if d < .5: fx2.puffs(c, [p+n1*(.12+2.2*(1-math.exp(-d/.05))*x) for x in (.25, .5, .8, 1.1)], np.full(4, d), .10, 1.6, (.40, .37, .33), .30, .7, seed=4)
        chain(c, T, near)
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
            def at(s, fr, **k):      # 从火柱成形那一刻接起，火头六十米每秒往上蹿，后面跟着黑烟
                v, d, f_, f0 = burn(s.q, a, .5, 1.05, **k); d, f_, h = column(dict(d=d, f=f_, h=v["h"]), 46.0, 1.5+31.0*(1-math.exp(-a/.45)), 5.0, 2.6); v3 = s.q.at(min(84+a*24*.55, 105), **k); d3, _, _ = column(v3, 70.0, 2.0+24.0*(1-math.exp(-a/1.1)), 9.0, 4.0); n = max(len(d), len(d3)); o = np.zeros((n,)+d.shape[1:], np.float32); o[:len(d)] += d; o[:len(d3)] += d3*.85*float(ss(a, .25, 1.0)); g = np.zeros_like(o); g[:len(f_)] = f_*(1-.80*float(ss(a, 3.1, 4.5))); return dict(v, d=o, f=g)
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
        t = c.tl; e = t-T_IMP; x_ = e-CO
        if 0 <= x_ < .5:
            p, z = c.px([ap(UN["R9"].hull(TD), (0, 0, 1.6))]); yy, xx = np.mgrid[0:c.H, 0:c.W].astype(np.float32); rr = ((xx-p[0, 0])**2+((yy-p[0, 1])*1.25)**2)/float(c.W)**2; C = C*(1-.45*math.exp(-(x_/.05)**2))+((26*math.exp(-(x_/.050)**2)+.6*math.exp(-x_/.10))*(np.exp(-rr/.016)+.16*np.exp(-rr/.075)+.018*np.exp(-rr/.35)))[..., None].astype(np.float32)*np.array([1.0, .74, .42], np.float32)
        if 0 < x_ < .30:
            p, z = c.px([ap(UN["R9"].hull(TD), (0, 0, 1.3))]); yy, xx = np.mgrid[0:c.H, 0:c.W].astype(np.float32); dx, dy = xx-p[0, 0], yy-p[0, 1]; rr = np.sqrt(dx*dx+dy*dy)+1; R0 = c.W*.95*(x_/.30)**.8; w = c.W*.045; k = np.exp(-((rr-R0)/w)**2)*c.W*.017*(1-x_/.30); C = cv2.remap(C.astype(np.float32), (xx-dx/rr*k).astype(np.float32), (yy-dy/rr*k).astype(np.float32), cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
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
    elif nm == "appr": fx2.POST[nm] = lambda c, C: C.astype(np.float32)
    else: fx2.POST[nm] = lambda c, C: (cv2.imwrite(os.environ["S"]+"/tex/plate.exr" if False else os.environ["S"]+"/tex/plate.hdr", np.maximum(C[..., ::-1], 0).astype(np.float32)), C)[1]
    oinit = comp.Ctx.__init__
    def isblast(t): return T_IMP+CO-.03 < t < T_IMP+CO+1.15 or T_IMP+LD-.5 < t < T_IMP+LD+.12
    def swing(t, W):
        """快门开着那一下，镜头转动把画面抹开多少像素（横、竖）"""
        f_ = cam if nm == "follow" else acam; a, ln = f_(max(t-.25/24, 0)); b, _ = f_(t+.25/24); a, b = np.array(a), np.array(b); q = a[:3, :3].T@(-b[:3, 2]); z = max(-float(q[2]), 1e-3); k = ln/18*W/2; return float(q[0])/z*k, -float(q[1])/z*k
    def mb(x, v):
        """沿着镜头转的方向抹开：一对一对错开着平均，六轮就是六十四份"""
        L = math.hypot(*v)
        if L < 2.5: return x
        n = min(6, int(math.ceil(math.log2(L)))); h, w = x.shape[:2]
        for i in range(1, n+1):
            d = .5**(i+1); a = [cv2.warpAffine(x, np.float32([[1, 0, sg*v[0]*d], [0, 1, sg*v[1]*d]]), (w, h), flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE) for sg in (-1, 1)]; x = (a[0]+a[1])*.5
        return x
    def edges(s, Z_):
        """轮廓上几成是车、几成是后面的地和天。每个像素存了一次命中的真深度：换成世界坐标，比地形高出一截的就是东西，别的是地和天。窄的边用平均距离反推几成；被运动抹开的宽边在附近数几成打中东西，再跟着画面明暗走一遍引导滤波，把采样的花点压平。没有东西的地方只认平均距离，不动它"""
        MF = comp.MF; M = np.maximum(comp.RAW*MF, .05).astype(np.float32); M = np.where(M > .97*MF, M, np.minimum(M, cv2.morphologyEx(M, cv2.MORPH_OPEN, np.ones((5, 5), np.uint8))*1.02)).astype(np.float32); u, v = s.X*s.tx, s.Y*s.ty; r_ = np.sqrt(1+u*u+v*v); Z1 = np.clip(Z_*r_, .05, MF).astype(np.float32); ones = lambda n: np.ones((n, n), np.uint8); k_ = s.W/1536; sky = Z1 > .9*MF
        ob = np.zeros(M.shape, np.float32); ok = Z1 < 900; d = ((s.fwd[None]+u[ok][:, None]*s.right[None]+v[ok][:, None]*s.up[None])/r_[ok][:, None]); z = Z1[ok]; P = s.ro[None]+d*z[:, None]; h_ = P[:, 2]-B.land()(P[:, 0], P[:, 1]); lim = .22+(.0035+math.hypot(*CUR[6])*.55*2*s.ty/s.H)*z      # 镜头转得快，那一次命中的方向有出入，远处的门槛要放高
        for k, u_ in UN.items():      # 车底下那一截：履带、轮子贴着地，按车的方盒子把门槛放低
            if not hasattr(u_, "legs"): continue
            H_ = np.asarray(u_.hull(s.t), float); a_ = H_[:3, 3]-s.ro; l_ = float(np.linalg.norm(a_))
            if l_ > 160 or a_@s.fwd < -8: continue
            n_ = np.abs(z-l_) < 7; q_ = (P[n_]-H_[:3, 3])@H_[:3, :3]; lim[np.flatnonzero(n_)[(np.abs(q_[:, 0]) < 2.1) & (np.abs(q_[:, 1]) < 5.2)]] = .07 if math.hypot(*CUR[6]) < 2.5 else .22
        ob[ok] = h_ > lim; hs = np.zeros(M.shape, np.float32); hs[ok] = h_
        n5, g5 = cv2.erode(M, ones(3)), cv2.dilate(M, ones(3)); hz = (g5 > .975*MF); q = np.where(hz, np.clip((M-n5)/np.maximum(g5-n5, 1e-3), 0, 1), 0).astype(np.float32); D, Fa = np.where(hz & (q < .98), n5, M), np.where(hz, g5, M); S_ = q.copy()      # 地平线：地和天
        if math.hypot(*CUR[6]) >= 2.5:      # 镜头猛转：地平线自己也抹开了几十个像素，按打中天的次数算
            nt = (~sky).astype(np.float32); sm = lambda x: mb(cv2.GaussianBlur(x.astype(np.float32), (0, 0), 1.5*k_), CUR[6]); wt = sm(nt); q = np.clip(1-wt, 0, 1); Dn = np.exp(sm(np.log(Z1)*nt)/np.maximum(wt, 1e-4)); q = np.where(q < .02, 0, np.where(q > .98, 1, q)); D = np.where(q >= 1, MF, np.where(q > 0, Dn, M)); Fa = np.where(q > 0, MF, D); S_ = q.copy(); q = np.where(q >= 1, 0, q)
        fly = 2.3 < CUR[0] < T_IMP-.05; sg = (7.5 if fly else 2.6)*k_; g = lambda x: cv2.GaussianBlur(x.astype(np.float32), (0, 0), sg); o_ = g(ob)      # 跟着炮弹飞的时候，路边的东西一格能抹开一百多个像素，命中点很稀，得在更大一圈里数
        if ob.any():
            lz = np.log(Z1); b_ = 1-ob; wf = g(b_); N_ = np.exp(g(lz*ob)/np.maximum(o_, 1e-5)); F_ = np.exp(g(lz*b_)/np.maximum(wf, 1e-5)); sk = np.clip(g(sky)/np.maximum(wf, 1e-5), 0, 1); zone = (o_ > 2e-3) & (wf > 2e-3)
            qm = np.clip((M-N_)/np.maximum(F_-N_, 1e-2), 0, 1); mx = zone & (qm > .06) & (qm < .94) & (F_ > N_*1.04); w = cv2.dilate(cv2.distanceTransform(cv2.morphologyEx(mx.astype(np.uint8), cv2.MORPH_CLOSE, ones(3)), cv2.DIST_L2, 3).astype(np.float32), ones(15)); wd = np.clip((cv2.GaussianBlur(w, (0, 0), 2.0)/k_-1.8)/1.6, 0, 1); wd = np.where(M > 6, 1, wd) if fly else wd
            I_ = np.log1p(np.maximum(s.C, 0)@np.array([.3, .59, .11], np.float32)*4).astype(np.float32); bx = lambda x: cv2.boxFilter(x, -1, (9, 9)); mi, mp = bx(I_), bx(o_); a_ = (bx(I_*o_)-mi*mp)/(bx(I_*I_)-mi*mi+2e-3); al = np.clip(bx(a_)*I_+bx(mp-a_*mi), 0, 1); x = np.clip((al-.05)/.90, 0, 1); qb = 1-(x*x*(3-2*x)*.5+x*.5)
            Lm = np.maximum(s.C, 0)@np.array([.3, .59, .11], np.float32); n1_, f1_ = cv2.erode(ob, ones(3)), cv2.erode(b_, ones(3)); sg2 = 3.4*k_; g2 = lambda x: cv2.GaussianBlur(x.astype(np.float32), (0, 0), sg2); gn, gf = g2(n1_), g2(f1_); Ln, Lf = g2(Lm*n1_)/np.maximum(gn, 1e-5), g2(Lm*f1_)/np.maximum(gf, 1e-5); cf = np.abs(Lf-Ln)/(Lf+Ln+.03); cf = np.clip((cf-.35)/.30, 0, 1)*np.clip((np.minimum(gn, gf)-2e-3)/6e-3, 0, 1); df_ = Lf-Ln; qc = np.clip((Lm-Ln)/np.where(np.abs(df_) < 1e-3, 1e-3, df_), 0, 1)
            qo = qm*(1-wd)+qb*wd; qo = qo*(1-cf)+qc*cf; s.lum = (Ln, Lf, np.minimum(gn, gf) > 2e-3); pure = (wf <= 2e-3); qo = np.where(o_ > 2e-3, np.where(pure, 0, qo), 1); far = (o_ <= 2e-3) | (qo > .985); near = ~far & (qo < .015); e = ~far & ~near
            q = np.where(e, qo, np.where(near, 0, q)); D = np.where(e, N_, np.where(near, np.minimum(M, N_*1.05), D)); Fa = np.where(e, F_, np.where(near, D, Fa)); S_ = np.where(e, qo*sk, np.where(near, 0, np.where(far & zone, sk, S_))); D = np.where(far & zone, F_, D); q = np.where(far & zone, 0, q); Fa = np.where(far & zone, F_, Fa)
        s.dist = D.astype(np.float32); s.edge = (np.where(q < .015, 0, q).astype(np.float32), Fa.astype(np.float32)); s._S = s.S = S_.astype(np.float32); s.half = 1; s.dl = s.dist; s.world = None; s.ter = (o_ <= 2e-3) | (far & zone) if ob.any() else np.ones(M.shape, bool); CUR[2] = s; CUR[3] = None; s.ob = ob; s.z1 = Z1; s.hs = hs
        if CUR[4] is not None:
            A_, Nz = CUR[4]; W_ = np.array([.3, .59, .11], np.float32); E_ = (np.maximum(s.C, 0)@W_)/np.maximum(A_@W_, .03); gr = (Nz > .8) & (s.dist < 90) & (ob < .5); s.lit = None
            if gr.sum() > 2000: E_ = cv2.GaussianBlur(np.minimum(E_, np.percentile(E_[gr], 99)).astype(np.float32), (0, 0), 1.6*k_)/float(np.percentile(E_[gr], 90)); x_ = np.clip((E_-.30)/.50, 0, 1); s.lit = np.where(ob > .5, 1, .22+.78*x_*x_*(3-2*x_)).astype(np.float32)
        fast = 2.3 < CUR[0] < T_IMP+.1; tf = (s.ter & (s.dist < 7000)).astype(np.float32); bl = lambda x: mb(cv2.GaussianBlur(x, (0, 0), (2.6 if fast else 1.0)*k_), CUR[6]); s.dist = s.dl = np.where(tf > 0, np.exp(bl(np.log(s.dist)*tf)/np.maximum(bl(tf), 1e-3)), s.dist).astype(np.float32)      # 地面的距离有采样噪点，流沙和影子会跟着花，先抹匀
    import volren as V; oshadow = V.shadow
    def shadow(cam, depth, v, pos, yaw, sun, sig, world):
        """烟影：地面上的点按地形的真高度落回地面，不然轮廓上混出来的「半空中」那些点正好在烟里头，会冒出一道道细黑线；影子边再抹软一点，镜头飞得快就多抹"""
        c = CUR[2]
        if CUR[1] is None or c is None: return oshadow(cam, depth, v, pos, yaw, sun, sig, world)
        if CUR[3] is None or CUR[3][0] is not world:
            tm = c.ter if depth is c.dl else np.ones(depth.shape, bool); ok = tm & (depth < 7000); w2 = world.copy(); w2[ok, 2] = B.land()(world[ok, 0], world[ok, 1])+.04; tf = (tm & (depth < 10500)).astype(np.float32); sg = (6.0 if 2.3 < CUR[0] < T_IMP+.1 else 1.7)*c.W/1536; bl = lambda x: mb(cv2.GaussianBlur(x, (0, 0), sg), CUR[6]); CUR[3] = (world, w2, tf, bl, np.maximum(bl(tf), 1e-3))
        _, w2, tf, bl, dn = CUR[3]; a = oshadow(cam, depth, v, pos, yaw, sun, sig, w2)
        return a if a.min() > .985 else np.where(tf > 0, bl(a*tf)/dn, a).astype(np.float32)
    V.shadow = shadow; orender = V.render
    def render(cam, depth, *a, **k):
        c = CUR[2]; r = orender(cam, depth, *a, **k)
        if CUR[1] is not None and c is not None and r is not None and math.hypot(*CUR[6]) >= 2.5:
            x0, y0, x1, y1 = r[1]; q = r[0]; H_, W_ = depth.shape; q = q[:H_-y0, :W_-x0]; hh, ww = q.shape[:2]; px, py = int(abs(CUR[6][0])/2)+2, int(abs(CUR[6][1])/2)+2; l_, u_, r_, d_ = min(px, x0), min(py, y0), min(px, W_-x0-ww), min(py, H_-y0-hh)
            q = cv2.copyMakeBorder(q.astype(np.float32), u_, d_, l_, r_, cv2.BORDER_CONSTANT, value=(0, 0, 0, 0)); z_ = (slice(y0-u_, y0+hh+d_), slice(x0-l_, x0+ww+r_)); o_ = np.zeros_like(q)
            if depth is c.dl: CUR[7] = q; G_ = [(q, c.ter[z_], c.ter[z_]), (q, ~c.ter[z_], ~c.ter[z_])]
            else: e_ = depth[z_] > 0; b_ = CUR[7]; G_ = [(np.where(e_[..., None], q, b_), e_ | c.ter[z_], e_) if b_ is not None and b_.shape == q.shape else (q, e_, e_)]      # 后面那层：轮廓上算的，加上旁边本来就看得见的，合起来才是完整的一片
            for a_, m_, k_ in G_:      # 车上的和车后面的各抹各的，掺在一起轮廓外面会多出一道亮线
                if k_.any(): m_ = m_.astype(np.float32); o_ += mb(a_*m_[..., None], CUR[6])/np.maximum(mb(m_, CUR[6]), 1e-3)[..., None]*k_[..., None]
            q = o_
            r = (q, (x0-l_, y0-u_, x0+ww+r_, y0+hh+d_))
        if CUR[1] is None or c is None or getattr(c, "lum", None) is None: return r
        if depth is c.dl: CUR[5] = r; return r
        r1 = CUR[5]
        if r is None or r1 is None or r1[1] != r[1]: return r
        x0, y0, x1, y1 = r[1]; z = (slice(y0, y1), slice(x0, x1)); e = c.edge[0][z]; m = (e > .02) & c.lum[2][z]
        if not m.any(): return r
        Ln, Lf = c.lum[0][z][m], c.lum[1][z][m]; e_ = e[m]; w = e_*Lf/np.maximum((1-e_)*Ln+e_*Lf, 1e-6); q = r[0].copy(); h_, w_ = m.shape; f_, n_ = q[:h_, :w_, 3][m], r1[0][:h_, :w_, 3][m]; o = q[:h_, :w_, 3]; o[m] = n_+w/e_*(f_-n_); return q, r[1]
    V.render = render
    def init(s, *a, **k):
        oinit(s, *a, **k)
        if CUR[1] is None: s.half = 1; s.dl = s.dist; s.world = None; return      # 只渲天的那一格
        blast = isblast(CUR[0])
        if blast: M = s.dist if comp.RAW is None or comp.RAW.shape != s.dist.shape else (comp.RAW*comp.MF).astype(np.float32); K = np.ones((5, 5), np.uint8); N_ = cv2.erode(M, K); m0 = np.where(cv2.dilate(M, K) > N_*1.06+.4, N_, M).astype(np.float32)
        edges(s, CUR[1])
        if blast:      # 零件乱飞的那几十格：近处那堆零件按数出来的比例分，别的地方（远处的地、天）照上面的
            e = (s.dist, *s.edge, s._S); s.dist = m0; hp = UN["R9"].hull(s.t)[:3, 3]; D0 = float(np.linalg.norm(hp-s.ro))+7.0; split(s, CUR[1]); sp = cv2.GaussianBlur((s.ob*(s.z1 < D0)).astype(np.float32), (0, 0), 2.6*s.W/1536) > 1.5e-3
            s.edge = tuple(np.where(sp, x, y).astype(np.float32) for x, y in zip(s.edge, e[1:3])); s._S = s.S = np.where(sp, s._S, e[3]).astype(np.float32); s.dist = s.dl = np.where(sp, s.dist, e[0]).astype(np.float32); s.ter = s.ter & ~sp
    import fx
    def ground(c):
        """哪些像素是地面：比那一点的地形高出十几厘米的就不是。原来按车的方盒子抠，方盒子的边会在地上切出一道竖线"""
        if getattr(c, "gmask", None) is None and getattr(c, "ter", None) is not None: c.gmask = cv2.GaussianBlur((np.where(c.ter, 1, c.edge[0]) if 2.3 < CUR[0] < T_IMP+.1 else np.where(c.edge[0] > 0, c.edge[0], np.where(c.z1 < 70, np.exp(-(np.clip(c.hs-.03, 0, None)/.06)**2), 1-c.ob))).astype(np.float32), (0, 0), 1.3)
        if getattr(c, "gmask", None) is None:
            P, _ = fx.world(c); m = np.ones(P.shape[:2], np.float32); ok = c.dist < 70
            if ok.any(): p = P[ok].astype(float); h = p[:, 2]-B.land()(p[:, 0], p[:, 1]); m[ok] = np.exp(-(np.maximum(h-.16, 0)/.16)**2)
            c.gmask = cv2.GaussianBlur(cv2.erode(m, np.ones((3, 3), np.uint8)), (0, 0), 1.6)
        return c.gmask
    fx.ground = ground; oblow = fx.blow
    def blow(c, *a, **k):
        """贴地流沙：镜头贴地飞的那几秒，沙带也得跟着抹开，不然一条条是死的"""
        fly = 2.3 < CUR[0] < T_IMP+.1
        if CUR[1] is None or not fly and math.hypot(*CUR[6]) < 2.5: return oblow(c, *a, **k)
        o = c.C.copy(); oblow(c, *a, **k); d = c.C-o; g = ground(c); bl = lambda x: mb(cv2.GaussianBlur(x, (0, 0), (7.0 if fly else .8)*c.W/1536), CUR[6]); c.C = (o+bl(d)/np.maximum(bl(g), 1e-2)[..., None]*g[..., None]).astype(np.float32)
    for q in (fx, fx2):
        if hasattr(q, "blow"): q.blow = blow
    CUR = [0.0, None, None, None, None, None, (0., 0.), None]; ocompose = fx2.compose
    def compose(S, t, q, i):
        CUR[0] = t if nm != "appr" else -1.0; CUR[1:] = [None]*5+[swing(t, q["M"].shape[1]) if nm != "plate" else (0., 0.), None]
        if nm != "plate":
            CUR[4] = (q["A"], q["N"][..., 2]); from pic import rexr; w = q["M"].shape[1]; CUR[1] = next(v for k, v in rexr(f"{os.environ['FILM']}/r2/{nm}{'' if w == 1920 else '_%d' % w}/{i:04d}.exr").items() if "Depth" in k).squeeze().astype(np.float32)
        return ocompose(S, t, q, i)
    def split(s, Z_):
        """零件乱飞的那几十格：一件东西在一格里能抹开四五十个像素。每个像素只存了一次命中的真深度，在附近数一数几成打中近处的零件、几成打中后面，两层各取自己的距离"""
        Z1 = np.minimum(Z_*np.sqrt(1+(s.X*s.tx)**2+(s.Y*s.ty)**2), comp.MF).astype(np.float32); hp = UN["R9"].hull(s.t)[:3, 3]; D0 = float(np.linalg.norm(hp-s.ro))+7.0; sg = 2.6*s.W/1536; g = lambda x: cv2.GaussianBlur(x.astype(np.float32), (0, 0), sg)
        near = (Z1 < D0).astype(np.float32); al = g(near); I_ = np.log1p(np.maximum(s.C, 0)@np.array([.3, .59, .11], np.float32)*4).astype(np.float32); bx = lambda x: cv2.boxFilter(x, -1, (9, 9)); mi, mp = bx(I_), bx(al); a_ = (bx(I_*al)-mi*mp)/(bx(I_*I_)-mi*mi+2e-3); al = np.clip(bx(a_)*I_+bx(mp-a_*mi), 0, 1)
        x = np.clip((al-.12)/.76, 0, 1); q = (1-x*x*(3-2*x)).astype(np.float32); lz = np.log(np.maximum(Z1, .05)); wn, wf = g(near), g(1-near); N_ = np.exp(g(lz*near)/np.maximum(wn, 1e-4)); F_ = np.exp(g(lz*(1-near))/np.maximum(wf, 1e-4)); M = s.dist; pn, pf = q < .02, q > .98
        N_ = np.where(wn > 1e-3, N_, M); F_ = np.where(wf > 1e-3, F_, M); sk = g((Z1 > .9*comp.MF).astype(np.float32))/np.maximum(wf, 1e-3); s._S = (np.where(pf, 1.0, np.where(pn, 0, q))*np.clip(sk, 0, 1)*(wf > 1e-3)).astype(np.float32); q = np.where(pn | pf, 0, q).astype(np.float32); s.dist = np.where(pf, F_, N_).astype(np.float32); s.edge = (q, np.where(pf | pn, s.dist, F_).astype(np.float32)); s.dl = s.dist
    orun = comp.Ctx.run_vols
    def run_vols(s, haze):
        """轮廓一圈里的烟、火、雾，按前面、后面各算一遍再混（引擎出单张大图的那条路）"""
        if CUR[1] is None or s.half != 1: return orun(s, haze)
        s.S = getattr(s, "_S", s.S); rf = comp.Ctx.refine; comp.FINE[0] = 1; comp.Ctx.refine = lambda s, q: None
        try: return orun(s, haze)
        finally: comp.FINE[0] = 0; comp.Ctx.refine = rf
    comp.Ctx.run_vols = run_vols
    comp.Ctx.__init__ = init; fx2.compose = compose
    fx2.fixdepth = lambda M, Z=None: M      # 这段没有灌木；快速运动时逐点的距离是花的，用平均过的那份
    fx2.idle = lambda *a, **k: None; fx2.hot = hot; fx2.shock = shock; fx2.plume = plume; comp.Ctx.explosion = explosion; fx2.shotfx = shotfx; fx2.hitfx = hitfx
    fx2.AMB[nm] = lambda c: (fx2.arty(c, c.S_.T(c.tl), 1), hz(c)); fx2.OV_[nm] = dict(ex=0.46, beta=0.00012, hs=120.0, scat=0.60, g=0.78, sat=1.12, power=1.42, grain=0.0); return fx2
if __name__ == "__main__":
    m = sys.argv[1]; fl = sys.argv[2]; o = dict(a.split("=") for a in sys.argv[3:]); w = o.get("w", "1920"); spp = o.get("spp", "6"); F = os.environ["FILM"]; tag = "" if w == "1920" else "_"+w; (plate() if m[0] == "p" else appr() if m[0] == "a" else make(float(o.get("c", 700)))); nm = {"p": "plate", "a": "appr"}.get(m[0], "follow"); m = m[-1]
    if m == "r":
        import stage; from stage import rgb; patchrig(stage)
        def retry(sc, go, good, what):
            """自检：只查地面是不是整块丢了（发黑）；明暗变化大是正常的，坦克影子会罩住半个画面"""
            for k in range(3):
                go(); p = f"{F}/r2/{nm}{tag}/{int(what.split()[-1]):04d}.exr"
                if nm == "plate" or float((rgb(p).max(-1) < 3e-3).mean()) < .30: return
                print("BAD", what, flush=True); bpy.context.scene.render.use_persistent_data = False; sc._cfg = None
        stage.retry = retry; sys.argv = ["stage.py", nm, "--w", w, "--spp", spp, "--frames", fl, "--out", f"{F}/r2/{nm}{tag}"]+(["--full"] if nm == "plate" else []); stage.main()
    else: fx2 = comp_patch(nm); sys.argv = ["fx2.py", nm, "--w", w, "--src", f"{F}/r2/{nm}{tag}", "--out", f"{F}/c2/{nm}{tag}"+os.environ.get("CS", ""), "--frames", fl, "--th", o.get("th", "3")]+(["--jpg"] if "jpg" in o else []); fx2.main()
