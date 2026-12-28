"""第二部片子的镜头表。每个镜头 = 战场上的某一刻 T0、放多久、从哪看。车、烟、弹着都由 battle.py 决定，这里只摆机位。"""
import numpy as np, math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy; from mathutils import Matrix, Vector
import battle as B
from battle import UN, ap, sm, wob, land
from world import *
FPS = 24.0; SKYH = "kloppenheim_06_puresky_8k"
B.build(); B.finish()
def look(p, t, roll=0.0):
    p = Vector([float(x) for x in p]); d = (Vector([float(x) for x in t])-p); q = d.to_track_quat("-Z", "Y"); return Matrix.Translation(p) @ q.to_matrix().to_4x4() @ Matrix.Rotation(roll, 4, "Z")
mt = lambda M: Matrix(np.asarray(M, float).tolist())
def gz(x, y): return float(land()(x, y))
def L3(a, b, t): return np.asarray(a, float)*(1-t)+np.asarray(b, float)*t
def shake(t, amp, seed=0, f=1.2): return np.array([wob(t, seed+1, f), wob(t, seed+2, f), wob(t, seed+3, f)])*amp
def burst(t, t0, amp, tau=0.35, f=10, seed=0):
    if t < t0: return np.zeros(3)
    k = amp*math.exp(-(t-t0)/tau); return np.array([wob(t, seed+5, f), wob(t, seed+6, f), wob(t, seed+7, f)])*k
class Shot:
    """cam(t)→(机位矩阵, 焦距)；plate=True：机位不动，只转头 / 推拉，底板渲一张，动的东西一小块一小块渲"""
    def __init__(s, name, T0, dur, cam, units=(), rate=1.0, plate=False, **k):
        s.name = name; s.T0 = T0; s.dur = dur; s.n = int(round(dur*FPS)); s._cam = cam; s.units = list(units); s.rate = rate; s.plate = plate; s.hgt = 804; s.spp = 14 if plate else 9; s.pspp = 56; s.bounces = 3; s.shutter = 0.5; s.sky = SKYH; s.sky_k = 0.85; s.sun_c = (1.0, 0.82, 0.60); s.sun_e = 14.5; s.sun = None; s.nearr = 130.0; s.tracks = None; s.trackr = 90.0; s.far = 7000.0; s.rip = 1.0; s.ripgeo = 0.0; s.fstop = None; s.foc = None; s.extra = None; s.fov_pad = 1.35; s._mesh = {}; s.sight = None; s.fx = None; s.cuts = None; s.dense = None; s.cits = None; s.own = None; s.lit = None; s.bsh = None; s.map = None
        for a, b in k.items(): setattr(s, a, b)
    def T(s, t): return s.T0+t*s.rate
    def cam(s, t): return s._cam(t)
    def focus(s, t): return float(s.foc(t) if callable(s.foc) else s.foc)
    def mesh(s):
        """地形网格的圆心、朝向、张角、最近一圈、圈数、列数"""
        c = [s.cam(t) for t in np.linspace(0, s.dur, 9)]; p = np.array([np.array(m.translation) for m, _ in c]); d = np.array([-np.array(m.to_3x3().col[2]) for m, _ in c]); az = np.unwrap([math.atan2(v[1], v[0]) for v in d]); hf = max(math.atan(18.0/l) for _, l in c); el = max(abs(math.asin(np.clip(v[2], -1, 1))) for v in d); m = p.mean(0); h = max(0.3, m[2]-gz(m[0], m[1])); hf = min(hf/max(math.cos(min(el+hf*0.42, 1.2)), 0.35), 1.45); spread = (az.max()-az.min())/2; mv = np.linalg.norm(p-m, axis=1).max(); q = dict(c=m[:2], az=(az.max()+az.min())/2, fov=min(2*(hf+spread)*s.fov_pad+min(0.5, mv/60), 6.0), near=max(0.25, 0.22*h), nr=900, na=1500); q.update(s._mesh); return q["c"], q["az"], q["fov"], q["near"], q["nr"], q["na"]
    # ---- 锁定机位：底板的机位和尺寸
    def seg(s):
        """没有给定分段时：镜头每转过三十度左右换一张底板（同一个机位，接缝看不出来）"""
        if s.cuts: return s.cuts
        if getattr(s, "_sg", None) is None:
            o = []; a = 0; lo = hi = None
            for i in range(s.n):
                d = -np.array(s.cam(i/FPS)[0].to_3x3().col[2]); q = np.array([math.atan2(d[1], d[0]), math.asin(np.clip(d[2], -1, 1))])
                if lo is None: lo = q.copy(); hi = q.copy(); q0 = q
                q[0] = q0[0]+(q[0]-q0[0]+math.pi) % (2*math.pi)-math.pi; l2, h2 = np.minimum(lo, q), np.maximum(hi, q)
                if (h2-l2).max() > rad(27): o.append((a/FPS, i/FPS)); a = i; lo = q.copy(); hi = q.copy(); q0 = q
                else: lo, hi = l2, h2
            s._sg = o+[(a/FPS, s.dur)]
        return s._sg
    def which(s, t): return next((k for k, (a, b) in enumerate(s.seg()) if a <= t < b+1e-6), len(s.seg())-1)
    def plates(s, w, h):
        """每段一张底板：朝向取中间，视野盖住这一段里镜头转过的地方，像素密度不低于成片"""
        if getattr(s, "_pl", None) and s._pl[0] == (w, h): return s._pl[1]
        o = []
        for a, b in s.seg():
            ts = np.linspace(a, b-1e-3, 25); C = [s.cam(t) for t in ts]; ln = max(l for _, l in C); d = np.array([-np.array(m.to_3x3().col[2]) for m, _ in C]); md = d.mean(0); md /= np.linalg.norm(md); p = C[len(C)//2][0].translation; M = look(p, np.array(p)+md*100); Mi = np.linalg.inv(np.array(M)); X = Y = 0
            for m, l in C:
                tx = 18.0/l*1.004; ty = tx*h/w
                for sx in (-1, 1):
                    for sy in (-1, 1): v = np.array(m.to_3x3())@np.array([sx*tx, sy*ty, -1.0]); q = Mi[:3, :3]@v; X = max(X, abs(q[0]/q[2])); Y = max(Y, abs(q[1]/q[2]))
            W = int(math.ceil(w*X/(18.0/ln)/4))*4; H = int(math.ceil(W*Y/X/4))*4; o.append((M, 18.0/X, W, H, (a+b)/2))
        s._pl = ((w, h), o); return o
SH = {}
def add(*a, **k): S = Shot(*a, **k); SH[S.name] = S; return S
BLUE = ["101", "102", "103", "104"]; BL2 = ["111", "112", "113", "114"]; COL = ["R1", "R2", "R3", "R4", "R5", "V6", "P2", "R7", "R8", "B1", "B2", "R9", "R10", "B3", "B4", "R11", "R12"]; OV = ["O7", "O8", "O9"]; FL = ["F9", "F10", "F11", "F12", "F13", "F14"]; SCT = ["K1", "K2", "K3"]; CO = [f"C{i}" for i in range(1, 9)]; IF = [f"I{i}" for i in range(1, 5)]
def over(p, q, clear=0.35):
    """把机位抬到刚好越过前面的沙沿看得见 q"""
    p = np.array(p, float); q = np.asarray(q, float); L = np.linalg.norm(q[:2]-p[:2]); d = np.linspace(1.5, min(260.0, L*0.9), 260); X = p[None, :2]+(q[:2]-p[:2])[None]/L*d[:, None]; h = land()(X[:, 0], X[:, 1]); z = p[2]+(q[2]-p[2])*d/L; p[2] += max(0.0, float(((h+clear-z)/(1-d/L)).max())); return p
def at(x, d, h=1.7): y = float(yc(x))+d; return np.array([x, y, gz(x, y)+h])

# ================================================================ 一　等
def s01(t):
    """侦察机从镜头旁边飞过去；底下依次是沙海、我方沙脊、盐湖、山口"""
    T = -150+t; d = UN["DRONE"].pose(T); p0 = UN["DRONE"].p(-146.0); v = UN["DRONE"].p(-145.5)-UN["DRONE"].p(-146.5); k = v/np.linalg.norm(v); p = p0+k*(46.0*0.80*(t-2.9))+np.array([-4.0, -31.0, 5.5]); q = np.array([-330.0, 1400.0, 0.0]); a = q-p; a /= np.linalg.norm(a); return look(p+shake(t, 0.05, 3, 0.5), p+a*100+np.array([0, 0, 13.0]), rad(-1.5)), 27.0
add("s01", -150, 5.0, s01, BLUE+BL2+COL+OV, extra=lambda st: [st.gj2(UN["DRONE"].pose)], trackr=0, nearr=0, _mesh=dict(nr=1500, na=1700, near=350.0), far=9000)
def k01(t):
    """整辆车都藏着，只有车长周视镜刚好高出沙沿。对面三辆侦察车从七百米外开过去，没人开火"""
    T = -339+t; H = UN["101"].pose(-60)["turret"]; q = UN["K2"].pos(-336.4, 1.5); h = ap(H, (-0.44, -0.85, 1.05)); a = q-h; a[2] = 0; a /= np.linalg.norm(a); r = np.array([a[1], -a[0], 0]); c = over(h-a*2.7+r*0.62+np.array([0, 0, 0.16]), q, 0.06); return look(c, L3(q, UN["K2"].pos(T, 1.5), 0.20)-r*34.0+np.array([0, 0, -13.0])+shake(t, 0.5, 3, 0.35)), 62.0
add("k01", -339, 5.0, k01, ["101"]+SCT, plate=True, spp=14, fstop=11.0, foc=lambda t: 60.0, ripgeo=0.5, nearr=30, _mesh=dict(near=0.6, nr=1200), dense=(560, 900, 260), cits=lambda T: rad(-1.0+15.0*(-sm(T, -338.6, -334.2)+0.5)))
def s02(t):
    """升降机位：从停着的坦克背后升起来，越过沙沿看见八辆排在沙脊背面，两公里外起了尘土"""
    k = sm(t, 0.1, 5.5); p = L3(at(441, -33, 1.7), at(456, -56, 24.0), k); a = rad(L3(153, 147, k)); return look(p+shake(t, 0.03, 5, 0.5), p+np.array([math.cos(a), math.sin(a), 0])*100+np.array([0, 0, L3(4.0, -10.0, k)])), 26.0
add("s02", -96, 5.6, s02, BLUE+BL2+COL+OV, tracks=BL2+BLUE, trackr=520, nearr=90, ripgeo=0.5, _mesh=dict(near=1.0, nr=1200), lit=dict(n=260, r0=6.0, r1=90.0, bush=0.75, big=0.0))
def s04(t):
    """超长焦：十七辆叠在一起从山口里开出来，热浪里一辆挨着一辆，坎上三辆在掩护"""
    p = np.array([-14.0, float(yc(-14.0))-0.4, float(hc(-14.0))+1.5]); T = -84+t; q = np.array([-448.0-3.0*t, 2360.0, 4.4]); return look(p, q+np.array([wob(t, 4, 0.5)*0.5, 0, wob(t, 6, 0.6)*0.3])), 470.0
add("s04", -84, 4.4, s04, COL+OV, plate=True, nearr=0, _mesh=dict(near=30, nr=1600), dense=(2000, 3300, 1000))
def s05(t):
    """贴地：头车从镜头边上轧过去"""
    T = -46.6; (x, y), a = UN["R1"].leg(T)[1].at(UN["R1"].u(T)); r = np.array([math.sin(a), -math.cos(a)]); f = np.array([math.cos(a), math.sin(a)]); c = np.array([x, y])+r*5.6+f*1.5; z = gz(*c)+0.55; tg = UN["R1"].pos(-50+t, 1.15); k = sm(t, 1.4, 3.6); q = L3(np.array([*(c-f*30-r*6.0), z+0.9]), tg, 0.55*k); d = np.linalg.norm(q-np.array([*c, z])); return look(np.array([*c, z]), q+(shake(t, 0.004, 8, 1.6)+burst(t, 2.6, 0.007, 1.2, 9))*d), 27.0
add("s05", -50.0, 4.2, s05, COL, plate=True, spp=12, fstop=8.0, foc=lambda t: 9.0, nearr=60, _mesh=dict(near=0.3, nr=1000, fov=rad(150)), lit=dict(n=1500, r0=1.2, r1=80.0, bush=0.03, big=0.0, smin=0.16, smax=0.62))
def onboard(uid, T, off, tgt, lag=0.05):
    H = UN[uid].pose(T)["turret"]; return look(ap(H, off), ap(H, tgt), 0) if False else mt(H)@Matrix.Translation(Vector(off))@(Vector(np.asarray(tgt, float)-np.asarray(off, float)).to_track_quat("-Z", "Y").to_matrix().to_4x4())
def s06(t):
    """车顶：开上沙沿，盐湖一点点露出来，纵队就在两公里外横着走"""
    return onboard("101", -22.4+t, (0.56, 2.05, 0.92), (0.05, 14.0, 0.62)), 25.0
add("s06", -22.4, 5.8, s06, ["101", "102"]+COL+OV, ripgeo=0.5, _mesh=dict(near=1.0, nr=1200, fov=rad(120)))

# ---- 炮长镜：视场照游戏（99A 3.5× / 10×，T-90M 4× / 12×）；1080 屏高
def fovof(m): return 41.37/m
def lens_of(m, H=1080, W=1920): return 18.0/(math.tan(rad(fovof(m)/2))*W/H)
def sightcam(uid, mags, lay, hand=0.010, seed=0, push=lambda t: 1.0):
    """mags(t)→倍率；lay(t)→瞄准的世界坐标"""
    def f(t):
        S = SH_[0]; e = UN[uid].eye(S.T(t)); q = np.asarray(lay(t), float); d = q-e; az = math.atan2(d[1], d[0]); el = math.atan2(d[2], math.hypot(d[0], d[1])); m = mags(t); k = 3.5/m; az += rad(hand*wob(t, seed+1, 0.9)*(0.3+k)); el += rad(hand*wob(t, seed+2, 1.1)*(0.3+k)); j = np.zeros(3)
        for ev in UN[uid].fires: j = j+burst(S.T(t), ev["T"], 0.42*(0.35+k), 0.26, 8, seed)
        az += rad(j[0]); el += rad(j[1]+0.5*max(0, 1)*0); p = PIN.get(S.name); p = e if p is None else p; return look(p, p+np.array([math.cos(az)*math.cos(el), math.sin(az)*math.cos(el), math.sin(el)])*100, rad(0.25*wob(t, seed+3, 0.7)*k)), lens_of(m)*push(t)
    return f
SH_ = [None]; PIN = {}
def sight(name, T0, dur, uid, mags, lay, units, fam, cuts=None, seed=0, hand=0.010, push=None, **k):
    """push=(从几秒, 到几秒, 推到几倍)：剪辑里慢慢推近中心，分划、读数跟着一起放大"""
    pz = (lambda t: 1.0+(push[2]-1.0)*sm(t, push[0], push[1])) if push else (lambda t: 1.0)
    def cam(t): SH_[0] = SH[name]; return f(t)
    f = sightcam(uid, mags, lay, hand, seed, pz); S = add(name, T0, dur, cam, units, plate=True, hgt=1080, pspp=40, sight=dict(fam=fam, uid=uid, mag=mags, push=pz), cuts=cuts, trackr=0, nearr=0, **k); PIN[name] = UN[uid].eye(T0+dur*0.5) if name not in PIN else PIN[name]; return S
def mix(a, b, k): return a*(1-k)+b*k
def lead(uid, z=1.3): return lambda t, S=None: UN[uid].pos(SH_[0].T(t), z)
def l07(t):
    T = SH_[0].T(t); a = UN["R7"].pos(T, 1.4); b = UN["R1"].pos(T, 1.4); return L3(a, b, sm(t, 0.2, 2.0))
sight("s07", -10.6, 5.2, "101", lambda t: 3.5 if t < 2.2 else 10.0, l07, COL, "film", push=(2.9, 5.2, 1.40), cuts=[(0, 2.2), (2.2, 5.2)], dense=(1800, 2400, 900), _mesh=dict(near=8, nr=1500))

# ================================================================ 二　第一轮
def s08(t):
    """贴着沙沿横着看：只有炮塔和炮管露在外面；四辆几乎同时开火"""
    x = -59.0; p = np.array([x, float(yc(x))+0.9, float(hc(x))+0.95]); a = rad(-9.0); return look(p, p+np.array([math.cos(a), math.sin(a), 0])*40+np.array([0, 0, -0.9])+shake(t, 0.05, 2, 0.8)+burst(t, 1.50, 0.80, 0.4, 9, 3)), 58.0
add("s08", -1.25, 2.5, s08, BLUE, plate=True, spp=12, ripgeo=0.5, nearr=400, _mesh=dict(near=0.7, nr=1300))
sight("s09", -0.2, 2.8, "101", lambda t: 10.0, lambda t: UN["R1"].pos(min(SH_[0].T(t), 1.24), 1.4) if SH_[0].T(t) < 1.24 else L3(UN["R1"].pos(1.24, 1.4), UN["R1"].pos(3.0, 2.2), 0.6*sm(SH_[0].T(t), 1.24, 2.2)), COL, "film", push=(-1.5, 2.2, 1.70), dense=(1800, 2400, 900), _mesh=dict(near=8, nr=1500))
def p01(t):
    """先打防空车：铠甲夹在纵队中间，穿甲弹从沙脊那边过来，箱里的导弹跟着炸"""
    T = 0.30+t; q = UN["P2"].pos(1.4, 2.6); c = np.array([q[0]+9.0, q[1]+24.0, 0]); c[2] = gz(c[0], c[1])+1.35; a = UN["P2"].pos(T, 2.6); return look(c, a+np.array([-1.0, 0, 0.9])+shake(t, 0.05, 6, 1.0)+burst(T, 1.34, 0.75, 0.4, 9, 2)), 30.0
add("p01", 0.30, 2.5, p01, ["P2", "V6", "R5", "R7", "R8"], plate=True, spp=12, nearr=70, _mesh=dict(near=0.7, nr=1100, fov=rad(130)), lit=dict(n=1500, r0=2.0, r1=80.0, bush=0.03, big=0.0, smin=0.16, smax=0.6))
def s11(t):
    """从头车那边回头看：第三辆烧着，第二辆刹车、调炮塔、放烟、拐下路面，后面的跟着散开成横队"""
    T = 2.55+t; c = np.array([178.0, 1955.0, 0]); c[2] = gz(c[0], c[1])+1.5; a = UN["R2"].pos(T, 1.5); g = np.array([60.0, 1999.0, 3.0]); d = 60.0; q = c+(a-c)/np.linalg.norm(a-c)*d; g = c+(g-c)/np.linalg.norm(g-c)*d; return look(c, L3(q, g, 0.52-0.14*sm(t, 0.5, 5.5))+np.array([0, 0, 1.6])+shake(t, 0.10, 9, 1.0)+burst(T, 3.62, 0.55, 0.45, 8, 3)), 37.0
add("s11", 2.55, 6.4, s11, ["R2", "R3", "R4", "R5", "V6", "R7", "R8"], plate=True, spp=12, nearr=90, _mesh=dict(near=0.8, nr=1100, fov=rad(130)), lit=dict(n=1700, r0=2.5, r1=80.0, bush=0.03, big=0.0, smin=0.16, smax=0.62))
def l12(t): T = SH_[0].T(t); return np.array([35.0, float(yc(35))-1.0, float(hc(35))-0.1])+np.array([mix(26, 0, sm(T, 4.9, 6.1)), 0, 0.4*(1-sm(T, 4.9, 6.2))])
sight("s12", 4.8, 3.8, "O7", lambda t: 4.0 if t < 0.8 else 12.0, l12, BLUE, "sosna", push=(1.0, 3.6, 1.25), cuts=[(0, 0.8), (0.8, 3.8)], dense=(2300, 2800, 700), seed=5, _mesh=dict(near=8, nr=1500))
def s13(t):
    """车顶：打完立刻倒车，沙沿升上来挡住视线，两秒后炮弹砸在刚才的位置上"""
    T = 2.9+t; return onboard("102", T, (-0.62, 1.95, 0.98), (0.0, 14.0, 0.75)), 24.0
add("s13", 2.9, 6.6, s13, ["102", "101", "104"]+COL, own="102", ripgeo=0.5, _mesh=dict(near=1.0, nr=1200, fov=rad(130)), lit=dict(n=120, r0=8.0, r1=60.0, bush=0.8, big=0.0))
def n02(t):
    """对面的炮口全转向第一排的时候，东边第二排冒头齐射：两公里外的车正好露着侧面"""
    T = 9.45+t; p = np.array([276.0, -118.0, float(hc(276.0))+11.5]); q = np.array([-105.0, 2010.0, 4.0]); d = q-p; return look(p, p+d/np.linalg.norm(d)*100+np.array([0, 0, -3.4+0.10*t])+shake(t, 0.05, 6, 0.6)+burst(T, 9.95, 0.35, 0.5, 9, 3)), 47.0
add("n02", 9.45, 4.4, n02, BL2+COL+OV, plate=True, spp=12, nearr=0, tracks=BL2, trackr=260, _mesh=dict(near=12, nr=1500), dense=(1900, 2500, 300))
def s14(t):
    """高处：炮弹成片砸在刚才的阵地上，坦克早挪到旁边的背坡去了；只有一辆没动"""
    p = np.array([126.0, -206.0, 70.0]); return look(p, np.array([112.0+4.5*t, 40.0, 19.0])+shake(t, 0.5, 4, 0.4)), 22.0
add("s14", 32.4, 5.2, s14, BLUE+BL2, plate=True, spp=12, nearr=60, trackr=420, tracks=BLUE+BL2, _mesh=dict(near=30, nr=1300))

# ================================================================ 三　对峙
def l15(t): T = SH_[0].T(t); return L3(np.array([95.0, 1996, 2.6]), UN["R2"].pos(T, 1.45), sm(T, 42.6, 44.6))
sight("s15", 42.6, 5.2, "101", lambda t: 10.0, l15, COL, "film", push=(1.6, 4.4, 1.75), dense=(1800, 2400, 900), seed=2, _mesh=dict(near=8, nr=1500))
def s16(t):
    """近看：穿甲弹打在正面爆反上，没打穿"""
    T = 47.05+t; h = UN["R2"].hull(47.0); a = ap(h, (0, 0.9, 1.55)); c = ap(h, (7.6, 10.5, 0)); c[2] = gz(c[0], c[1])+1.35; j = burst(T, 47.64, 0.05, 0.35, 11)+burst(T, 49.3, 0.09, 0.4, 9, 4); return look(c, a+shake(t, 0.03, 4, 1.0)+burst(T, 47.64, 0.24, 0.3, 9, 2)+burst(T, 49.3, 0.36, 0.35, 8, 7)), 40.0
add("s16", 47.05, 2.7, s16, ["R2", "R1", "R3"], plate=True, spp=12, fstop=5.6, foc=11.5, _mesh=dict(near=0.8, nr=1000), lit=dict(n=1500, r0=2.0, r1=60.0, bush=0.02, big=0.0))
def l17(t): T = SH_[0].T(t); return np.array([35.0, float(yc(35))-6.0, float(hc(35))+0.25])
sight("s17", 50.5, 4.0, "O7", lambda t: 12.0, l17, BLUE, "sosna", push=(0.3, 3.4, 1.45), dense=(2300, 2800, 700), seed=7, _mesh=dict(near=8, nr=1500))
def s18(t):
    """102 炮塔侧面中弹，滑回坡下，冒烟"""
    T = 54.45+t; h = UN["102"].hull(54.6); c = ap(h, (-9.4, -7.8, 0)); c[2] = gz(c[0], c[1])+2.0; a = L3(ap(h, (0, 0.6, 2.0)), UN["102"].pos(T, 1.7), 0.8); j = burst(T, B.HIT102, 0.10, 0.5, 10); return look(c, a+shake(t, 0.05, 6, 1.0)+burst(T, B.HIT102, 0.55, 0.4, 8, 3)), 31.0
add("s18", 54.45, 3.8, s18, ["102", "101"], plate=True, spp=12, ripgeo=0.5, _mesh=dict(near=0.8, nr=1100), lit=dict(n=160, r0=4.0, r1=50.0, bush=0.7, big=0.0))

def n03(t):
    """从对方横队背后看：右边两公里外沙脊上闪了四下，一秒多以后，这边就炸了"""
    T = 56.7+t; p = np.array([-470.0, 2085.0, 0]); p[2] = gz(p[0], p[1])+2.4; a = rad(-43.0+2.0*t/4.4); return look(p, p+np.array([math.cos(a), math.sin(a), 0.012])*100+shake(t, 0.18, 7, 0.9)+burst(T, 59.45, 0.9, 0.4, 9, 2)), 27.0
add("n03", 56.7, 4.4, n03, COL, plate=True, spp=12, nearr=60, _mesh=dict(near=0.9, nr=1200), lit=dict(n=1500, r0=2.5, r1=90.0, bush=0.03, big=0.0, smin=0.16, smax=0.62))
def s19(t):
    """第二梯队从山口下到河谷里，白烟和黑烟挡着，沙脊那边看不见"""
    T = 75.4+t; p = np.array([-634.0, 2712.0, 0]); p[2] = gz(p[0], p[1])+19.0; a = UN["F10"].pos(T, 0); q = L3(a, np.array([-560.0, 2140.0, 0.0]), 0.40+0.06*t/4.4); return look(p, q+shake(t, 0.6, 4, 0.5)), 29.0
add("s19", 75.4, 4.4, s19, FL+OV+COL, plate=True, spp=12, nearr=110, trackr=60, _mesh=dict(near=4, nr=1300), bsh=(900, 2100, 160))

# ================================================================ 四　天上
def h01(t):
    """两架武装直升机贴着地皮从石山背后绕出来，旋翼把湖面上的浮土全卷起来"""
    T = 81.1+t; p = np.array([-1604.0, 2164.0, 0]); p[2] = gz(p[0], p[1])+1.6; a = UN["KA1"].p(T); b = UN["KA2"].p(T); q = L3(a, b, 0.36); q = p+(q-p)/np.linalg.norm(q-p)*60; return look(p, q+np.array([0, 0, -2.2*(1-sm(t, 2.0, 3.6))])+shake(t, 0.35, 5, 1.0)+burst(t, 3.2, 0.8, 0.7, 8)), 58.0
add("h01", 81.1, 3.9, h01, [], extra=lambda st: [st.ka52(UN["KA1"].pose), st.ka52(UN["KA2"].pose)], plate=True, spp=12, _mesh=dict(near=0.7, nr=1100), lit=dict(n=1500, r0=2.5, r1=120.0, bush=0.10, big=0.02, smin=0.2, smax=0.7))
def h02(t):
    """升起来才看得见沙脊后面的坦克：发射"""
    M = UN["KA1"].pose(95.3); p = ap(M, (-8.5, -29.0, 6.6)); f = M[:3, 1]; return look(p, p+f*100+np.array([0, 0, -7.0])+M[:3, 0]*13.0+shake(t, 0.8, 5, 0.8)), 42.0
add("h02", 94.3, 2.8, h02, [], extra=lambda st: [st.ka52(UN["KA1"].pose)], plate=True, spp=12, trackr=0, _mesh=dict(near=60, nr=1300))
def h03(t):
    """沙窝里那辆防空车一直没开雷达：它一升高就看见了，天线转起来，导弹弹出来、点火、转向"""
    T = 96.7+t; h = UN["H1"].hull(97.0); p = ap(h, (-20.0, 7.0, 0)); p[2] = gz(p[0], p[1])+1.5; a = ap(h, (0, -0.3, 3.4)); z = 13.5*sm(T, 99.62, 100.2)*(1-0.55*sm(T, 100.35, 100.75))+13.0*sm(T, 100.72, 101.25); return look(p, a+np.array([0, 0, z])+shake(t, 0.05, 5, 0.9)+burst(T, 99.6, 0.35, 0.4, 8)+burst(T, 100.7, 0.35, 0.4, 8, 3)), 26.0
add("h03", 96.7, 5.0, h03, ["H1"], plate=True, spp=12, ripgeo=0.5, _mesh=dict(near=0.7, nr=1100), lit=dict(n=220, r0=4.0, r1=80.0, bush=0.75, big=0.0))
def h04(t):
    """导弹越过盐湖打在 114 的炮塔上"""
    T = 99.75+t; h = UN["114"].hull(99.0); p = ap(h, (9.0, -15.5, 0)); p[2] = gz(p[0], p[1])+2.3; return look(p, UN["114"].pos(99.0, 2.6)+np.array([-0.8, 0, 0.6])+shake(t, 0.05, 5, 0.9)+burst(T, B.KAHIT, 0.8, 0.4, 9)), 30.0
add("h04", 99.75, 2.5, h04, ["114", "113"], plate=True, spp=12, nearr=60, ripgeo=0.5, _mesh=dict(near=0.7, nr=1100), lit=dict(n=200, r0=4.0, r1=70.0, bush=0.7, big=0.0))
def h05(t):
    """长机中弹往下掉，僚机甩头钻回石山后面"""
    T = 103.1+t; p = np.array([-1292.0, 2004.0, 0]); p[2] = gz(p[0], p[1])+1.7; a = UN["KA1"].p(103.5) if T < B.KADOWN else np.array(UN["KA1"].pose(T))[:3, 3]; b = np.array(UN["KA2"].p(T)); return look(p, L3(a, b, 0.20)+np.array([0, 0, 0.5])+shake(t, 1.0, 5, 0.8)+burst(T, B.KADOWN+0.55, 1.6, 0.4, 9)), 80.0
add("h05", 103.1, 4.2, h05, [], extra=lambda st: [st.ka52(UN["KA1"].pose), st.ka52(UN["KA2"].pose)], plate=True, spp=12, _mesh=dict(near=0.8, nr=1100), lit=dict(n=1200, r0=3.0, r1=140.0, bush=0.10, big=0.02, smin=0.2, smax=0.7))
def h06(t):
    """打完就走：雷达关了，车刚开出一百来米，炮弹就砸在它刚才的位置上"""
    T = 119.0+t; p = np.array([226.0, -300.0, 0]); p[2] = gz(p[0], p[1])+2.0; a = UN["H1"].pos(T, 2.4); return look(p, L3(a, np.array([100.0, -292.0, 9.0]), 0.35)+shake(t, 0.35, 5, 0.8)+sum((burst(T, q[0]+0.35, 0.5, 0.35, 9, i) for i, q in enumerate(B.ARTY) if 119 < q[0] < 124), np.zeros(3))), 52.0
add("h06", 119.0, 3.8, h06, ["H1"], plate=True, spp=12, nearr=120, ripgeo=0.5, _mesh=dict(near=0.8, nr=1100), lit=dict(n=220, r0=4.0, r1=90.0, bush=0.75, big=0.0))

# ================================================================ 五　迂回
def s20(t):
    """从侦察机上往下看：谷底有六辆，正顺着河床往南摸"""
    T = 148+t; p = UN["DRONE"].p(150.0); a = UN["F11"].pos(T, 0.5); b = UN["F12"].pos(T, 0.5); return look(p, L3(a, b, 0.5)+np.array([-14.0+5*t, -10.0, 0])+shake(t, 5.0, 6, 0.35)), 300.0
add("s20", 148, 3.8, s20, FL, plate=True, spp=12, trackr=0, nearr=0, _mesh=dict(near=60, nr=1700, na=1700), dense=(1500, 2400, 900), bsh=(900, 1700, 160))
def s21(t):
    """两辆贴着沙脊背面往西赶，去堵河谷的出口：前一辆擦着镜头过去，后一辆迎面压上来"""
    T = 172.2+t; q = UN["103"].pos(173.1, 0); f = UN["103"].hull(173.1)[:3, 1].copy(); f[2] = 0; f /= np.linalg.norm(f); r = np.array([f[1], -f[0], 0]); p = q-r*5.8+f*1.0; p[2] = gz(p[0], p[1])+1.15; b = UN["104"].pos(T, 1.5); a = UN["103"].pos(T, 1.5); g = p-f*26.0+r*4.6; g[2] = b[2]+0.2; d = 26.0; return look(p, L3(g, p+(a-p)/np.linalg.norm(a-p)*26.0, 0.22*(1-sm(t, 0.7, 2.0)))+(shake(t, 0.004, 7, 1.5)+burst(T, 173.0, 0.008, 0.8, 9)+burst(T, 175.4, 0.006, 0.9, 9))*d), 27.0
add("s21", 172.2, 3.6, s21, ["103", "104"], plate=True, spp=12, ripgeo=0.4, _mesh=dict(near=0.4, nr=1100, fov=3.4), lit=dict(n=240, r0=4.0, r1=70.0, bush=0.75, big=0.0))
def s22(t):
    """防空车开火"""
    T = 174.3+t; h = UN["P1"].hull(174.0); c = ap(h, (12.6, 1.6, 0)); c[2] = gz(c[0], c[1])+1.25; a = ap(h, (0, 0.3, 3.2)); k = sm(T, 175.8, 176.5); return look(c, a+np.array([0, 0, 2.2*k])+shake(t, 0.04, 5, 0.9)+burst(T, 176.0, 0.42, 0.4, 8, 4)+burst(T, 177.1, 0.42, 0.4, 8, 4)), 25.0
add("s22", 174.3, 3.7, s22, ["P1"], plate=True, spp=12, _mesh=dict(near=0.7, nr=1100, fov=rad(130)), lit=dict(n=2400, r0=1.5, r1=90.0, bush=0.06, big=0.02))
def s23(t):
    """侦察机急转，导弹追上来"""
    T = 177.85+t; D = UN["DRONE"]; p = D.p(min(T, 180.4)); v = D.p(178.6)-D.p(177.6); f = v/np.linalg.norm(v); r = np.array([f[1], -f[0], 0]); c = D.p(177.85)+f*(30.0+36.0*t)+r*-23.0+np.array([0, 0, 9.0]); b = np.array(D.pose(T))[:3, 3]; return look(c+shake(t, 0.07, 6, 1.0)+burst(T, B.DRHIT, 0.5, 0.4, 9), L3(p, b, 0.85)+np.array([0, 0, -2.0])), 33.0
add("s23", 177.85, 2.9, s23, [], extra=lambda st: [st.gj2(UN["DRONE"].pose)], trackr=0, nearr=0, _mesh=dict(near=150, nr=1200, na=1500))
def s24(t):
    """沙脊后面抬头：侦察机拖着烟往下掉，导弹的白烟一直连到山口"""
    T = 181.2+t; p = np.array([186.0, -30.0, 0]); p[2] = gz(p[0], p[1])+1.9; return look(p, np.array([-112.0+3*t, 300.0, 152.0-7.0*t])+shake(t, 1.6, 4, 0.7)), 19.5
add("s24", 181.2, 5.0, s24, ["101", "102"], plate=True, ripgeo=0.5, _mesh=dict(near=0.7, nr=1100), lit=dict(n=160, r0=3.0, r1=60.0, bush=0.75, big=0.0))
def s26(t):
    """它一开火就暴露了：炮弹落在防空车周围，它正要挪位置"""
    p = np.array([-508.0, 2600.0, 0]); p[2] = gz(p[0], p[1])+1.9; T = 229.9+t; j = sum((burst(T, a[0]+0.2, 0.10, 0.4, 9, i) for i, a in enumerate(B.ARTY) if 229 < a[0] < 236), np.zeros(3)); return look(p, np.array([-594.0, 2688.0, 8.6])+j*np.array([3, 0, 5])+shake(t, 0.12, 4, 0.8)), 38.0
add("s26", 229.9, 4.4, s26, ["P1"], plate=True, spp=12, _mesh=dict(near=0.9, nr=1100), lit=dict(n=1500, r0=3.0, r1=160.0, bush=0.08, big=0.006, smin=0.2, smax=0.8))
def s27(t):
    """谷底：三辆顺着河床往出口摸，两边土岸比炮塔还高"""
    T = 283.4+t; _, P, d = UN["F9"].leg(286); u = d(286.0)+16; (x, y), h = P.at(u); r = np.array([math.sin(h), -math.cos(h)]); c = np.array([x, y])+r*4.6; z = gz(*c)+0.62; (x1, y1), _ = P.at(u-46); q = np.array([x1, y1, gz(x1, y1)+2.3]); return look(np.array([*c, z]), L3(q, UN["F9"].pos(T, 1.5), 0.30*(1-sm(t, 2.6, 4.4)))+shake(t, 0.06, 5, 1.0)+burst(t, 2.4, 0.10, 1.0, 9)), 27.0
add("s27", 283.4, 3.8, s27, FL, plate=True, spp=12, fstop=8.0, foc=lambda t: 22.0, _mesh=dict(near=0.35, nr=1200, fov=rad(140)), lit=dict(n=2600, r0=1.6, r1=60.0, bush=0.012, big=0.02), bsh=(2750, 3150, 70))
def l28(t): T = SH_[0].T(t); return L3(np.array([-1332.0, 583.0, 1.4]), UN["F10"].pos(max(T, 323.0), 1.3), sm(T, 320.6, 323.2))
sight("s28", 318.9, 6.6, "103", lambda t: 10.0, l28, FL, "film", push=(2.2, 5.0, 1.35), dense=(650, 1100, 1100), seed=3, _mesh=dict(near=6, nr=1500))
def s29(t):
    """侧面长焦：两辆爬上出口、侧面全露出来，被打着；第三辆缩回谷里"""
    p = np.array([-1206.0, 430.0, 0]); p[2] = gz(p[0], p[1])+3.2; T = 323.9+t; return look(p, np.array([-1336.0, 580.0, 3.6])+shake(t, 0.25, 5, 0.8)+burst(T, 324.6, 0.5, 0.35, 9)+burst(T, 324.95, 0.8, 0.4, 9, 3)), 62.0
add("s29", 323.9, 3.4, s29, FL, plate=True, spp=12, nearr=0, _mesh=dict(near=1.4, nr=1300), bsh=(2950, 3300, 60), lit=dict(n=1300, r0=4.0, r1=200.0, bush=0.05, big=0.0, smin=0.2, smax=0.8))
def w01(t):
    """前面两辆堵死了出口，后面四辆退不出去，炮弹落进河谷里"""
    T = 336.2+t; p = np.array([-1276.0, 586.0, 0]); p[2] = gz(p[0], p[1])+13.0; return look(p, np.array([-1313.0, 645.0, -2.0])+shake(t, 0.35, 5, 0.9)+sum((burst(T, q[0]+0.22, 0.8, 0.35, 9, i) for i, q in enumerate(B.ARTY) if 334 < q[0] < 341), np.zeros(3))), 27.0
add("w01", 336.2, 3.4, w01, FL, plate=True, spp=12, nearr=90, trackr=90, _mesh=dict(near=3, nr=1200), bsh=(2900, 3250, 60))

# ================================================================ 六　收口
def s30(t):
    """防空车没了，直升机才敢贴着沙海上来：四架排成一溜，迎着镜头飞近，在沙脊后面拉平悬停"""
    T = 339.6+t; p = np.array([330.0, -30.0, 0]); p[2] = gz(p[0], p[1])+1.9; q = np.mean([UN[f"Z{i}"].p(T) for i in (1, 2)], 0); q = p+(q-p)/np.linalg.norm(q-p)*60; return look(p, q+np.array([0, 0, 0.6])+shake(t, 0.30, 8, 1.0)+burst(t, 3.2, 0.30, 1.2, 6)), 72.0
add("s30", 339.6, 4.2, s30, [], extra=lambda st: [st.z10(UN[f"Z{i}"].pose) for i in (1, 2, 3, 4)], plate=True, spp=12, ripgeo=0.4, _mesh=dict(near=0.8, nr=1100), lit=dict(n=200, r0=4.0, r1=70.0, bush=0.6, big=0.0))
def s31(t):
    """三枚导弹越过沙脊飞向山口"""
    M = UN["Z2"].p(350.6); p = M+np.array([19.0, -24.0, 4.2]); return look(p, M+np.array([-26.0, 60.0, -4.0])+shake(t, 0.5, 5, 0.9)), 30.0
add("s31", 350.3, 2.7, s31, COL, extra=lambda st: [st.z10(UN[f"Z{i}"].pose) for i in (1, 2, 3)], plate=True, spp=12, nearr=0, trackr=0, _mesh=dict(near=6, nr=1200))
def s32(t):
    """台地上掩护的三辆被一个一个敲掉"""
    p = np.array([-150.0, 2584.0, 0]); p[2] = gz(p[0], p[1])+2.6; T = 359.2+t; return look(p, np.array([-194.0, 2720.0, 30.0])+shake(t, 0.2, 5, 0.8)+burst(T, 360.05, 0.6, 0.4, 9)+burst(T, 360.85, 0.5, 0.4, 9, 3)+burst(T, 361.55, 0.5, 0.4, 9, 5)), 47.0
add("s32", 359.2, 3.5, s32, OV, plate=True, spp=12, _mesh=dict(near=1.2, nr=1300), lit=dict(n=1300, r0=4.0, r1=200.0, bush=0.10, big=0.03, smin=0.25, smax=0.9))
def c01(t):
    """藏了全程的坦克连：从沙脊东头绕出来，两路纵队，一上湖面就往两边展开"""
    T = 369.4+t; p = np.array([903.0, 330.0, 0]); p[2] = gz(p[0], p[1])+5.5; a = rad(-88.0); return look(p, p+np.array([math.cos(a), math.sin(a), 0])*100+np.array([0, 0, -2.6])+shake(t, 0.35, 5, 0.9)+burst(t, 3.5, 0.3, 2.0, 7)), 46.0
add("c01", 369.4, 6.0, c01, CO+IF, plate=True, spp=12, nearr=130, trackr=260, tracks=CO, _mesh=dict(near=2.2, nr=1300), lit=dict(n=900, r0=4.0, r1=120.0, bush=0.10, big=0.0, smin=0.16, smax=0.6))
def s33(t):
    """高坎上的掩护没了，侧面又冒出一个连：掉头往山口撤，车尾朝着我们；步战车边走边往后打"""
    T = 377.6+t; p = np.array([61.0, 1970.0, 0]); p[2] = gz(p[0], p[1])+1.7; a = UN["R4"].pos(T, 1.4); b = UN["V6"].pos(T, 1.6); return look(p, L3(L3(a, b, 0.42), np.array([-60, 2040, 2.0]), 0.30)+np.array([0, 0, 1.2])+shake(t, 0.45, 6, 1.0)), 38.0
add("s33", 377.6, 3.8, s33, COL, plate=True, spp=12, nearr=130, _mesh=dict(near=0.8, nr=1100, fov=rad(140)), lit=dict(n=1500, r0=2.5, r1=90.0, bush=0.03, big=0.0, smin=0.16, smax=0.62))
def c02(t):
    """横队边走边打：镜头退着走在横队前面，逆光看过去，一溜炮口依次喷火"""
    T = 398.3+t; u = UN["C2"]; q = u.pos(T, 0); f = u.hull(T)[:3, 1].copy(); f[2] = 0; f /= np.linalg.norm(f); r = np.array([f[1], -f[0], 0]); p = q+f*21.0+r*7.0; p[2] = gz(p[0], p[1])+2.7; a = math.atan2(f[1], f[0])+rad(121.0); return look(p+shake(t, 0.06, 5, 1.2)+burst(T, 401.2, 0.12, 0.4, 9), p+np.array([math.cos(a), math.sin(a), 0])*100+np.array([0, 0, 1.0])+burst(T, 401.2, 2.5, 0.35, 8, 3)), 29.0
add("c02", 398.3, 4.6, c02, CO+IF, spp=7, nearr=130, trackr=200, tracks=CO, _mesh=dict(near=1.6, nr=1200))
def l34(t): T = SH_[0].T(t); return UN["R4"].pos(T, 1.4)
sight("s34", 393.6, 5.4, "101", lambda t: 10.0, l34, COL, "film", push=(1.2, 4.2, 1.70), dense=(1900, 2500, 900), seed=4, _mesh=dict(near=8, nr=1500))
def s35(t):
    """坦克连在湖面中间停住，不往山口里追；剩下的四辆拖着尘土钻进山口"""
    T = 473+t; h = UN["C5"].hull(473.0); p = ap(h, (2.2, -16.0, 0)); p[2] = gz(p[0], p[1])+4.4; q = np.array([-600.0, 2520.0, 26.0]); d = q-p; return look(p, p+d/np.linalg.norm(d)*100+np.array([1.5*t/3.3, 0, 0])+shake(t, 0.12, 5, 0.6)), 48.0
add("s35", 473.0, 3.4, s35, COL+CO+IF, plate=True, spp=12, nearr=60, tracks=CO, trackr=140, _mesh=dict(near=1.2, nr=1400), dense=(1500, 3200, 500), lit=dict(n=1200, r0=4.0, r1=110.0, bush=0.03, big=0.0, smin=0.16, smax=0.6))

# ================================================================ 六　之后
def s36(t):
    """黄昏，和开头升起来看见盐湖的是同一个机位：102 烧在沙沿上，湖上一道道烟"""
    k = sm(t, 0, 7.2)*0.6+0.4*t/7.2; p = L3((152.0, -78.0, 29.5), (145.0, -68.0, 27.0), k); a = rad(L3(129, 133, k)); return look(p+shake(t, 0.02, 5, 0.4), p+np.array([math.cos(a), math.sin(a), 0])*100+np.array([0, 0, L3(-12.5, -10.5, k)])), 24.0
add("s36", 2600.0, 6.6, s36, ["102", "101"]+COL+OV+FL+["P1"]+CO+IF, sky="belfast_sunset_puresky_8k", sun=(222.0, 4.2), sun_c=(1.0, 0.50, 0.24), sun_e=4.4, tracks=BLUE, trackr=300, ripgeo=0.5, _mesh=dict(near=1.0, nr=1200), lit=dict(n=260, r0=6.0, r1=90.0, bush=0.75, big=0.0))
for nm, T0, dur in (("m1", -118.0, 3.7), ("m2", 152.0, 3.7)): add(nm, T0, dur, lambda t: (look((0, 0, 1000), (0, 1, 0)), 35.0), [], plate=True, map=nm)
ORDER = ["k01", "s01", "m1", "s02", "s04", "s05", "s06", "s07", "s08", "s09", "p01", "s11", "s12", "s13", "n02", "s14", "s15", "s16", "s17", "s18", "n03", "s19", "h01", "h02", "h03", "h04", "h05", "h06", "s20", "m2", "s21", "s22", "s23", "s26", "s27", "s28", "s29", "w01", "s30", "s31", "s32", "c01", "s33", "s34", "c02", "s35", "s36"]
if __name__ == "__main__":
    if len(sys.argv) > 2 and sys.argv[1] == "n": print(SH[sys.argv[2]].n); sys.exit()
    t = 0
    for k in ORDER:
        S = SH[k]; print(k, f"{t:6.1f}s", f"T{S.T0:+.1f} 长 {S.dur}", "底板" if S.plate else "全画幅", [q[2:4] for q in S.plates(1920, S.hgt)] if S.plate and not S.map else ""); t += S.dur
    print("合计", t)
