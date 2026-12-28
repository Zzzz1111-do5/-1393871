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
        s.name = name; s.T0 = T0; s.dur = dur; s.n = int(round(dur*FPS)); s._cam = cam; s.units = list(units); s.rate = rate; s.plate = plate; s.hgt = 804; s.spp = 14 if plate else 9; s.pspp = 56; s.bounces = 3; s.shutter = 0.5; s.sky = SKYH; s.sky_k = 0.85; s.sun_c = (1.0, 0.82, 0.60); s.sun_e = 14.5; s.sun = None; s.nearr = 130.0; s.tracks = None; s.trackr = 90.0; s.far = 7000.0; s.rip = 1.0; s.ripgeo = 0.0; s.fstop = None; s.foc = None; s.extra = None; s.fov_pad = 1.35; s._mesh = {}; s.sight = None; s.fx = None; s.cuts = None; s.dense = None; s.cits = None; s.own = None; s.lit = None; s.bsh = None
        for a, b in k.items(): setattr(s, a, b)
    def T(s, t): return s.T0+t*s.rate
    def cam(s, t): return s._cam(t)
    def focus(s, t): return float(s.foc(t) if callable(s.foc) else s.foc)
    def mesh(s):
        """地形网格的圆心、朝向、张角、最近一圈、圈数、列数"""
        c = [s.cam(t) for t in np.linspace(0, s.dur, 9)]; p = np.array([np.array(m.translation) for m, _ in c]); d = np.array([-np.array(m.to_3x3().col[2]) for m, _ in c]); az = np.unwrap([math.atan2(v[1], v[0]) for v in d]); hf = max(math.atan(18.0/l) for _, l in c); el = max(abs(math.asin(np.clip(v[2], -1, 1))) for v in d); m = p.mean(0); h = max(0.3, m[2]-gz(m[0], m[1])); hf = min(hf/max(math.cos(min(el+hf*0.42, 1.2)), 0.35), 1.45); spread = (az.max()-az.min())/2; mv = np.linalg.norm(p-m, axis=1).max(); q = dict(c=m[:2], az=(az.max()+az.min())/2, fov=min(2*(hf+spread)*s.fov_pad+min(0.5, mv/60), 6.0), near=max(0.25, 0.22*h), nr=900, na=1500); q.update(s._mesh); return q["c"], q["az"], q["fov"], q["near"], q["nr"], q["na"]
    # ---- 锁定机位：底板的机位和尺寸
    def seg(s): return s.cuts or [(0.0, s.dur)]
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
BLUE = ["101", "102", "103", "104"]; COL = ["R1", "R2", "R3", "R4", "R5", "V6"]; OV = ["O7", "O8"]; FL = ["F9", "F10", "F11"]

# ================================================================ 一　等
def s01(t):
    """侦察机从镜头旁边飞过去；底下依次是沙海、我方沙脊、盐湖、山口"""
    T = -150+t; d = UN["DRONE"].pose(T); p0 = UN["DRONE"].p(-146.0); v = UN["DRONE"].p(-145.5)-UN["DRONE"].p(-146.5); k = v/np.linalg.norm(v); p = p0+k*(46.0*0.80*(t-4.0))+np.array([-4.0, -31.0, 5.5]); q = np.array([-330.0, 1400.0, 0.0]); a = q-p; a /= np.linalg.norm(a); return look(p+shake(t, 0.05, 3, 0.5), p+a*100+np.array([0, 0, 13.0]), rad(-1.5)), 27.0
add("s01", -150, 7.2, s01, BLUE+COL+OV, extra=lambda st: [st.gj2(UN["DRONE"].pose)], trackr=0, nearr=0, _mesh=dict(nr=1500, na=1700, near=350.0), far=9000)
def s02(t):
    """升降机位：从停着的坦克背后升起来，越过沙沿看见两公里外的尘土"""
    k = sm(t, 0.3, 6.3); p = L3((143.0, -64.0, 0), (152.0, -78.0, 0), k); p[2] = L3(gz(143, -64)+1.9, 29.5, k); a = rad(L3(147, 128, k)); return look(p+shake(t, 0.03, 5, 0.5), p+np.array([math.cos(a), math.sin(a), 0])*100+np.array([0, 0, L3(5.0, -13.5, k)])), 24.0
add("s02", -96, 6.5, s02, BLUE+COL+OV, tracks=BLUE, trackr=300, ripgeo=0.5, _mesh=dict(near=1.0, nr=1200), lit=dict(n=260, r0=6.0, r1=90.0, bush=0.75, big=0.0))
def s03(t):
    """整辆车都藏着，只有车长周视镜刚好高出沙沿：镜头转着，盯住远处那条尘带"""
    H = UN["101"].pose(-60)["turret"]; k = sm(t, 0, 3.8); c = ap(H, L3((0.30, -2.75, 1.22), (0.16, -2.55, 1.24), k)); return look(c+shake(t, 0.003, 3, 0.6), ap(H, L3((-0.62, 1.2, 1.09), (-0.58, 1.2, 1.09), k))), 45.0
add("s03", -60, 3.8, s03, ["101"]+COL+OV, fstop=5.6, foc=2.05, ripgeo=0.5, _mesh=dict(near=0.6), cits=lambda T: rad(-34+46*sm(T, -59.4, -56.8)))
def s04(t):
    """长焦：纵队出山口，坎上两辆在掩护"""
    p = np.array([-14.0, float(yc(-14.0))-0.4, float(hc(-14.0))+1.5]); T = -80+t; a = UN["R3"].pos(T); q = L3(np.array([-420.0, 2330.0, 4.0]), a, 0.35); return look(p, q+np.array([0, 0, 3.0])+np.array([wob(t, 4, 0.5)*0.7, 0, wob(t, 6, 0.6)*0.4])), 235.0
add("s04", -84, 5.6, s04, COL+OV, plate=True, _mesh=dict(near=30, nr=1600), dense=(1900, 2900, 700))
def s05(t):
    """贴地：头车从镜头边上轧过去"""
    R = B.ROAD; T = -46.6; (x, y), a = UN["R1"].leg(T)[1].at(UN["R1"].u(T)); r = np.array([math.sin(a), -math.cos(a)]); f = np.array([math.cos(a), math.sin(a)]); c = np.array([x, y])+r*5.6+f*1.5; z = gz(*c)+0.55; tg = UN["R1"].pos(-50+t, 1.15); k = sm(t, 1.4, 3.6); q = L3(np.array([*(c-f*30-r*6.0), z+0.9]), tg, 0.55*k); return look(np.array([*c, z])+shake(t, 0.006, 8, 1.6)+burst(t, 2.6, 0.012, 1.2, 9), q), 27.0
add("s05", -50.0, 5.0, s05, COL, ripgeo=0.0, fstop=8.0, foc=lambda t: 9.0, _mesh=dict(near=0.3, nr=1000, fov=rad(150)), lit=dict(n=1500, r0=1.2, r1=80.0, bush=0.03, big=0.0, smin=0.16, smax=0.62))
def onboard(uid, T, off, tgt, lag=0.05):
    H = UN[uid].pose(T)["turret"]; return look(ap(H, off), ap(H, tgt), 0) if False else mt(H)@Matrix.Translation(Vector(off))@(Vector(np.asarray(tgt, float)-np.asarray(off, float)).to_track_quat("-Z", "Y").to_matrix().to_4x4())
def s06(t):
    """车顶：开上沙沿，盐湖一点点露出来，纵队就在两公里外横着走"""
    return onboard("101", -25.2+t, (0.56, 2.05, 0.92), (0.05, 14.0, 0.62)), 25.0
add("s06", -25.2, 7.8, s06, ["101"]+COL+OV, ripgeo=0.5, _mesh=dict(near=1.0, nr=1200, fov=rad(120)))

# ---- 炮长镜：视场照游戏（99A 3.5× / 10×，T-90M 4× / 12×）；1080 屏高
def fovof(m): return 41.37/m
def lens_of(m, H=1080, W=1920): return 18.0/(math.tan(rad(fovof(m)/2))*W/H)
def sightcam(uid, mags, lay, hand=0.010, seed=0):
    """mags(t)→倍率；lay(t)→瞄准的世界坐标"""
    def f(t):
        S = SH_[0]; e = UN[uid].eye(S.T(t)); q = np.asarray(lay(t), float); d = q-e; az = math.atan2(d[1], d[0]); el = math.atan2(d[2], math.hypot(d[0], d[1])); m = mags(t); k = 3.5/m; az += rad(hand*wob(t, seed+1, 0.9)*(0.3+k)); el += rad(hand*wob(t, seed+2, 1.1)*(0.3+k)); j = np.zeros(3)
        for ev in UN[uid].fires: j = j+burst(S.T(t), ev["T"], 0.42*(0.35+k), 0.26, 8, seed)
        az += rad(j[0]); el += rad(j[1]+0.5*max(0, 1)*0); p = PIN.get(S.name); p = e if p is None else p; return look(p, p+np.array([math.cos(az)*math.cos(el), math.sin(az)*math.cos(el), math.sin(el)])*100, rad(0.25*wob(t, seed+3, 0.7)*k)), lens_of(m)
    return f
SH_ = [None]; PIN = {}
def sight(name, T0, dur, uid, mags, lay, units, fam, cuts=None, seed=0, hand=0.010, **k):
    def cam(t): SH_[0] = SH[name]; return f(t)
    f = sightcam(uid, mags, lay, hand, seed); S = add(name, T0, dur, cam, units, plate=True, hgt=1080, sight=dict(fam=fam, uid=uid, mag=mags), cuts=cuts, trackr=0, nearr=0, **k); PIN[name] = UN[uid].eye(T0+dur*0.5) if name not in PIN else PIN[name]; return S
def mix(a, b, k): return a*(1-k)+b*k
def lead(uid, z=1.3): return lambda t, S=None: UN[uid].pos(SH_[0].T(t), z)
def l07(t):
    T = SH_[0].T(t); a = UN["V6"].pos(T, 1.4); b = UN["R1"].pos(T, 1.4); return L3(a, b, sm(t, 0.5, 2.3))
sight("s07", -12.6, 7.0, "101", lambda t: 3.5 if t < 3.0 else 10.0, l07, COL, "film", cuts=[(0, 3.0), (3.0, 7.0)], dense=(1800, 2400, 900), _mesh=dict(near=8, nr=1500))

# ================================================================ 二　第一轮
def s08(t):
    """贴着沙沿横着看：只有炮塔和炮管露在外面；四辆几乎同时开火"""
    x = -59.0; p = np.array([x, float(yc(x))+0.9, float(hc(x))+0.95]); a = rad(-9.0); return look(p, p+np.array([math.cos(a), math.sin(a), 0])*40+np.array([0, 0, -0.9])+shake(t, 0.05, 2, 0.8)+burst(t, 1.50, 0.80, 0.4, 9, 3)), 58.0
add("s08", -1.35, 2.7, s08, BLUE, plate=True, spp=12, ripgeo=0.5, nearr=400, _mesh=dict(near=0.7, nr=1300))
sight("s09", -0.25, 3.2, "101", lambda t: 10.0, lambda t: UN["R1"].pos(min(SH_[0].T(t), 1.24), 1.4) if SH_[0].T(t) < 1.24 else L3(UN["R1"].pos(1.24, 1.4), UN["R1"].pos(3.0, 2.2), 0.6*sm(SH_[0].T(t), 1.24, 2.2)), COL, "film", dense=(1800, 2400, 900), _mesh=dict(near=8, nr=1500))
def s11(t):
    """跟着第二辆：前车炸了，刹车、调炮塔、放烟、拐向沙脊"""
    T = 2.55+t; a = UN["R2"].pos(T, 1.5); k = sm(t, 0, 7.5); off = L3((-13.5, -10.5, 1.9), (-15.5, -5.0, 2.6), k); p = a*np.array([1, 1, 0])+off; p[2] = gz(p[0], p[1])+off[2]; f = UN["R1"].pos(3.5, 1.5); q = L3(a+np.array([5.0, 1.2, 0.5]), a+np.array([3.0, -3.0, 0.9]), sm(t, 2.2, 6.5)); return look(p+shake(t, 0.03, 9, 1.4)+burst(T, 3.62, 0.10, 0.5, 9), q+burst(T, 3.62, 0.35, 0.45, 8, 3)), 30.0
add("s11", 2.55, 8.6, s11, ["R1", "R2", "R3"], _mesh=dict(near=0.8, nr=1100, fov=rad(140)), lit=dict(n=1800, r0=3.0, r1=80.0, bush=0.035, big=0.0))
def l12(t): T = SH_[0].T(t); return np.array([35.0, float(yc(35))-1.0, float(hc(35))-0.1])+np.array([mix(26, 0, sm(T, 4.9, 6.1)), 0, 0.4*(1-sm(T, 4.9, 6.2))])
sight("s12", 4.5, 4.4, "O7", lambda t: 4.0 if t < 0.9 else 12.0, l12, BLUE, "sosna", cuts=[(0, 0.9), (0.9, 4.4)], dense=(2300, 2800, 700), seed=5, _mesh=dict(near=8, nr=1500))
def s13(t):
    """车顶：打完立刻倒车，沙沿升上来挡住视线，两秒后炮弹砸在刚才的位置上"""
    T = 2.2+t; return onboard("102", T, (-0.62, 1.95, 0.98), (0.0, 14.0, 0.75)), 24.0
add("s13", 2.2, 8.2, s13, ["102", "101", "104"]+COL, own="102", ripgeo=0.5, _mesh=dict(near=1.0, nr=1200, fov=rad(130)), lit=dict(n=120, r0=8.0, r1=60.0, bush=0.8, big=0.0))
def s14(t):
    """高处：三辆在沙脊背面横着换位置，一辆没动；炮弹打在空的沙沿上；远处两道黑烟和白烟墙"""
    k = t/5.6; p = L3((52, -196, 66), (26, -188, 72), k); return look(p+shake(t, 0.05, 4, 0.4), L3((10, 60, 23), (-2, 66, 25), k)), 22.0
add("s14", 15.7, 5.6, s14, BLUE+COL+OV, nearr=60, trackr=420, tracks=BLUE, _mesh=dict(near=30, nr=1300))

# ================================================================ 三　对峙
def l15(t): T = SH_[0].T(t); return L3(np.array([95.0, 1996, 2.6]), UN["R2"].pos(T, 1.45), sm(T, 42.6, 44.6))
sight("s15", 41.3, 7.0, "101", lambda t: 10.0, l15, COL, "film", dense=(1800, 2400, 900), seed=2, _mesh=dict(near=8, nr=1500))
def s16(t):
    """近看：穿甲弹打在正面爆反上，没打穿"""
    T = 47.05+t; h = UN["R2"].hull(47.0); a = ap(h, (0, 0.9, 1.55)); c = ap(h, (7.6, 10.5, 0)); c[2] = gz(c[0], c[1])+1.35; j = burst(T, 47.64, 0.05, 0.35, 11)+burst(T, 49.3, 0.09, 0.4, 9, 4); return look(c, a+shake(t, 0.03, 4, 1.0)+burst(T, 47.64, 0.24, 0.3, 9, 2)+burst(T, 49.3, 0.36, 0.35, 8, 7)), 40.0
add("s16", 47.05, 3.4, s16, ["R2", "R1", "R3"], plate=True, spp=12, fstop=5.6, foc=11.5, _mesh=dict(near=0.8, nr=1000), lit=dict(n=1500, r0=2.0, r1=60.0, bush=0.02, big=0.0))
def l17(t): T = SH_[0].T(t); return np.array([35.0, float(yc(35))-6.0, float(hc(35))+0.25])
sight("s17", 49.9, 4.55, "O7", lambda t: 12.0, l17, BLUE, "sosna", dense=(2300, 2800, 700), seed=7, _mesh=dict(near=8, nr=1500))
def s18(t):
    """102 炮塔侧面中弹，滑回坡下，冒烟"""
    T = 54.45+t; h = UN["102"].hull(54.6); c = ap(h, (-9.4, -7.8, 0)); c[2] = gz(c[0], c[1])+2.0; a = L3(ap(h, (0, 0.6, 2.0)), UN["102"].pos(T, 1.7), 0.8); j = burst(T, B.HIT102, 0.10, 0.5, 10); return look(c, a+shake(t, 0.05, 6, 1.0)+burst(T, B.HIT102, 0.55, 0.4, 8, 3)), 31.0
add("s18", 54.45, 4.8, s18, ["102", "101"], plate=True, spp=12, ripgeo=0.5, _mesh=dict(near=0.8, nr=1100), lit=dict(n=160, r0=4.0, r1=50.0, bush=0.7, big=0.0))

# ================================================================ 四　迂回
def s19(t):
    """第二梯队从山口下到河谷里，白烟和黑烟挡着，沙脊那边看不见"""
    T = 57.5+t; k = sm(t, 0, 6.4); a = UN["F10"].pos(T, 0); p = L3((-742, 2742, gz(-742, 2742)+16), (-800, 2650, 46), k); q = L3(a+np.array([-8, -30, 0]), np.array([-930, 2060, -6.0]), 0.75*k); return look(p+shake(t, 0.05, 4, 0.5), q), 28.0
add("s19", 57.5, 6.4, s19, FL+OV+["R1", "R2", "R3", "R4", "R5", "V6"], nearr=110, trackr=60, _mesh=dict(near=4, nr=1300), bsh=(900, 2100, 160))
def s20(t):
    """侦察机往北靠过来，才看见谷底有三辆"""
    T = 147+t; D = UN["DRONE"]; p = D.p(T); q = np.array([*UN["F10"].pos(150.5)[:2], 0.0])+np.array([26.0, -60.0+16*t, 0]); a = q-p; a /= np.linalg.norm(a); r = np.cross(a, [0, 0, 1.0]); r /= np.linalg.norm(r); up = np.cross(r, a); c = p-a*(40.0-1.2*t)+up*(1.0)+r*(3.0-1.4*t); return look(c+shake(t, 0.04, 6, 0.5), c+a*100-up*8.5+r*1.5, rad(2)), 50.0
add("s20", 147, 5.4, s20, FL+COL+BLUE, extra=lambda st: [st.gj2(UN["DRONE"].pose)], trackr=0, nearr=0, _mesh=dict(near=200, nr=1700, na=1700, fov=2.6))
def s21(t):
    """两辆贴着沙脊背面往西赶"""
    T = 170.6+t; a = UN["104"].pos(T, 1.4); f = UN["104"].hull(T)[:3, 1]; p = a+np.array([-8.5+1.2*t, -11.5, 0]); p[2] = gz(p[0], p[1])+1.5; return look(p+shake(t, 0.035, 7, 1.7), a+np.array([-1.5-0.5*t, 0, 0.5])), 26.0
add("s21", 170.6, 4.2, s21, ["104", "103"], ripgeo=0.4, _mesh=dict(near=0.7, nr=1100, fov=rad(150)), lit=dict(n=240, r0=4.0, r1=70.0, bush=0.75, big=0.0))
def s22(t):
    """防空车开火"""
    T = 172.6+t; h = UN["P1"].hull(174.0); c = ap(h, (12.6, 1.6, 0)); c[2] = gz(c[0], c[1])+1.25; a = ap(h, (0, 0.3, 3.2)); k = sm(T, 175.8, 176.5); return look(c, a+np.array([0, 0, 2.2*k])+shake(t, 0.04, 5, 0.9)+burst(T, 176.0, 0.42, 0.4, 8, 4)+burst(T, 177.1, 0.42, 0.4, 8, 4)), 25.0
add("s22", 172.6, 5.0, s22, ["P1"], plate=True, spp=12, _mesh=dict(near=0.7, nr=1100, fov=rad(130)), lit=dict(n=2400, r0=1.5, r1=90.0, bush=0.06, big=0.02))
def s23(t):
    """侦察机急转，导弹追上来"""
    T = 177.35+t; D = UN["DRONE"]; p = D.p(min(T, 180.4)); v = D.p(178.6)-D.p(177.6); f = v/np.linalg.norm(v); r = np.array([f[1], -f[0], 0]); c = D.p(177.35)+f*(30.0+36.0*t)+r*-23.0+np.array([0, 0, 9.0]); b = np.array(D.pose(T))[:3, 3]; return look(c+shake(t, 0.07, 6, 1.0)+burst(T, B.DRHIT, 0.5, 0.4, 9), L3(p, b, 0.85)+np.array([0, 0, -2.0])), 33.0
add("s23", 177.35, 4.0, s23, [], extra=lambda st: [st.gj2(UN["DRONE"].pose)], trackr=0, nearr=0, _mesh=dict(near=150, nr=1200, na=1500))
def s24(t):
    """沙脊后面抬头：侦察机拖着烟往下掉，导弹的白烟一直连到山口"""
    T = 181.2+t; p = np.array([186.0, -30.0, 0]); p[2] = gz(p[0], p[1])+1.9; return look(p, np.array([-112.0+3*t, 300.0, 152.0-7.0*t])+shake(t, 1.6, 4, 0.7)), 19.5
add("s24", 181.2, 5.0, s24, ["101", "102"], plate=True, ripgeo=0.5, _mesh=dict(near=0.7, nr=1100), lit=dict(n=160, r0=3.0, r1=60.0, bush=0.75, big=0.0))
def s26(t):
    """炮弹落在防空车周围，它正要挪位置"""
    p = np.array([-452.0, 2508.0, 0]); p[2] = gz(p[0], p[1])+2.0; T = 229.6+t; j = sum((burst(T, a[0]+0.25, 0.10, 0.4, 9, i) for i, a in enumerate(B.ARTY)), np.zeros(3)); return look(p, np.array([-588.0, 2688.0, 7.5])+j*np.array([3, 0, 5])), 58.0
add("s26", 229.6, 5.8, s26, ["P1"], plate=True, _mesh=dict(near=2, nr=1100), lit=dict(n=1500, r0=6.0, r1=160.0, bush=0.16, big=0.12))
def s27(t):
    """谷底：三辆顺着河床往出口摸，两边土岸比炮塔还高"""
    T = 283.4+t; _, P, d = UN["F9"].leg(286); u = d(286.0)+16; (x, y), h = P.at(u); r = np.array([math.sin(h), -math.cos(h)]); c = np.array([x, y])+r*4.6; z = gz(*c)+0.62; (x1, y1), _ = P.at(u-46); q = np.array([x1, y1, gz(x1, y1)+2.3]); return look(np.array([*c, z]), L3(q, UN["F9"].pos(T, 1.5), 0.30*(1-sm(t, 2.6, 4.4)))+shake(t, 0.06, 5, 1.0)+burst(t, 2.4, 0.10, 1.0, 9)), 27.0
add("s27", 283.4, 4.6, s27, FL, plate=True, spp=12, fstop=8.0, foc=lambda t: 22.0, _mesh=dict(near=0.35, nr=1200, fov=rad(140)), lit=dict(n=2600, r0=1.6, r1=60.0, bush=0.012, big=0.02), bsh=(2750, 3150, 70))
def l28(t): T = SH_[0].T(t); return L3(np.array([-1332.0, 583.0, 1.4]), UN["F10"].pos(max(T, 323.0), 1.3), sm(T, 320.6, 323.2))
sight("s28", 315.6, 9.2, "103", lambda t: 10.0, l28, FL, "film", dense=(650, 1100, 1100), seed=3, _mesh=dict(near=6, nr=1500))
def s29(t):
    """侧面长焦：两辆在出口被打着，第三辆缩回谷里"""
    p = np.array([-1172.0, 392.0, 0]); p[2] = gz(p[0], p[1])+2.4; T = 323.7+t; return look(p, np.array([-1332.0, 580.0, 3.4])+burst(T, 324.6, 0.5, 0.35, 9)+burst(T, 324.95, 0.8, 0.4, 9, 3)), 82.0
add("s29", 323.7, 4.4, s29, FL, plate=True, _mesh=dict(near=3, nr=1300), bsh=(2950, 3300, 60), lit=dict(n=900, r0=10.0, r1=200.0, bush=0.4))

# ================================================================ 五　收场
def s30(t):
    """防空车没了，直升机才敢贴着沙海上来：迎着镜头飞近，在沙脊后面拉平悬停，把沙全吹起来"""
    T = 338.4+t; p = np.array([408.0, -34.0, 0]); p[2] = gz(p[0], p[1])+1.9; a = UN["Z1"].p(T); b = UN["Z2"].p(T); q = L3(a, b, 0.42); q = L3(p, q, 60.0/np.linalg.norm(q-p)); return look(p, q+np.array([0, 0, 1.0])+shake(t, 0.35, 8, 1.0)+burst(t, 3.6, 0.35, 1.6, 6)), 40.0
add("s30", 338.4, 5.8, s30, [], extra=lambda st: [st.z10(UN["Z1"].pose), st.z10(UN["Z2"].pose)], plate=True, spp=12, ripgeo=0.4, _mesh=dict(near=0.8, nr=1100), lit=dict(n=200, r0=4.0, r1=70.0, bush=0.6, big=0.0))
def s31(t):
    """两枚导弹越过沙脊飞向山口"""
    T = 350.2+t; a = UN["Z1"].p(T); p = a+np.array([13.5, -21.0, 3.4]); return look(p+shake(t, 0.05, 5, 0.9), a+np.array([-13.0, 60.0, -3.0])), 34.0
add("s31", 350.2, 3.6, s31, COL, extra=lambda st: [st.z10(UN["Z1"].pose), st.z10(UN["Z2"].pose)], trackr=0, _mesh=dict(near=6, nr=1200))
def s32(t):
    p = np.array([-306.0, 2424.0, 0]); p[2] = gz(p[0], p[1])+3.0; T = 358.6+t; return look(p, np.array([-424.0, 2560.0, 7.8])+burst(T, 360.05, 0.6, 0.4, 9)+burst(T, 360.85, 0.5, 0.4, 9, 3)), 62.0
add("s32", 358.6, 4.0, s32, OV, plate=True, _mesh=dict(near=3, nr=1200), lit=dict(n=1500, r0=5.0, r1=160.0, bush=0.12, big=0.14))
def s33(t):
    """盐湖上剩下的三辆掉头往山口撤：T-90M 倒不快，只能掉头，车尾朝着我们；BMPT 边走边往沙脊上压"""
    T = 377.6+t; p = np.array([61.0, 1970.0, 0]); p[2] = gz(p[0], p[1])+1.7; a = UN["R4"].pos(T, 1.4); b = UN["V6"].pos(T, 1.6); return look(p, L3(L3(a, b, 0.42), np.array([-60, 2040, 2.0]), 0.30)+np.array([0, 0, 1.2])+shake(t, 0.45, 6, 1.0)), 38.0
add("s33", 377.6, 5.4, s33, ["R2", "R4", "V6", "R1", "R3", "R5"], plate=True, _mesh=dict(near=0.8, nr=1100, fov=rad(140)), lit=dict(n=1700, r0=2.5, r1=90.0, bush=0.045, big=0.0))
def l34(t): T = SH_[0].T(t); return UN["R4"].pos(T, 1.4)
sight("s34", 392.8, 7.0, "101", lambda t: 10.0, l34, COL, "film", dense=(1900, 2500, 900), seed=4, _mesh=dict(near=8, nr=1500))
def s35(t):
    """剩下的钻进山口"""
    p = np.array([200.0, float(yc(200))-0.5, float(hc(200))+1.7]); return look(p, (-560.0, 2500.0, 12.0+0.5*t)), 150.0
add("s35", 452.0, 4.0, s35, COL+OV+["P1"], plate=True, _mesh=dict(near=30, nr=1500), dense=(1900, 3000, 700))

# ================================================================ 六　之后
def s36(t):
    """黄昏，和开头升起来看见盐湖的是同一个机位：102 烧在沙沿上，湖上一道道烟"""
    k = sm(t, 0, 7.2)*0.6+0.4*t/7.2; p = L3((152.0, -78.0, 29.5), (145.0, -68.0, 27.0), k); a = rad(L3(129, 133, k)); return look(p+shake(t, 0.02, 5, 0.4), p+np.array([math.cos(a), math.sin(a), 0])*100+np.array([0, 0, L3(-12.5, -10.5, k)])), 24.0
add("s36", 2600.0, 7.2, s36, ["102", "101"]+COL+OV+FL+["P1"], sky="belfast_sunset_puresky_8k", sun=(207.0, 3.6), sun_c=(1.0, 0.50, 0.24), sun_e=4.2, tracks=BLUE, trackr=300, ripgeo=0.5, _mesh=dict(near=1.0, nr=1200), lit=dict(n=260, r0=6.0, r1=90.0, bush=0.75, big=0.0))
ORDER = ["s01", "s02", "s04", "s03", "s05", "s06", "s07", "s08", "s09", "s11", "s12", "s13", "s14", "s15", "s16", "s17", "s18", "s19", "s20", "s21", "s22", "s23", "s24", "s26", "s27", "s28", "s29", "s30", "s31", "s32", "s33", "s34", "s35", "s36"]
if __name__ == "__main__":
    t = 0
    for k in ORDER: S = SH[k]; print(k, f"{t:6.1f}s", f"T{S.T0:+.1f} 长 {S.dur}", "底板" if S.plate else "全画幅", [q[2:4] for q in S.plates(1920, S.hgt)] if S.plate else ""); t += S.dur
    print("合计", t)
