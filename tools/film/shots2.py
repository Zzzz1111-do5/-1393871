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
        s.name = name; s.T0 = T0; s.dur = dur; s.n = int(round(dur*FPS)); s._cam = cam; s.units = list(units); s.rate = rate; s.plate = plate; s.hgt = 804; s.spp = 14 if plate else 9; s.pspp = 56; s.bounces = 3; s.shutter = 0.5; s.sky = SKYH; s.sky_k = 0.85; s.sun_c = (1.0, 0.82, 0.60); s.sun_e = 14.5; s.sun = None; s.nearr = 130.0; s.tracks = None; s.trackr = 90.0; s.far = 7000.0; s.rip = 1.0; s.ripgeo = 0.0; s.fstop = None; s.foc = None; s.extra = None; s.fov_pad = 1.35; s._mesh = {}; s.sight = None; s.fx = None; s.cuts = None; s.dense = None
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
add("s01", -150, 8.0, s01, BLUE+COL+OV, extra=lambda st: [st.gj2(UN["DRONE"].pose)], trackr=0, nearr=0, _mesh=dict(nr=1500, na=1700, near=350.0), far=9000)
def s02(t):
    """升降机位：从停着的坦克背后升起来，越过沙沿看见两公里外的尘土"""
    k = sm(t, 0.3, 6.3); p = L3((143.0, -64.0, 0), (152.0, -78.0, 0), k); p[2] = L3(gz(143, -64)+1.9, 29.5, k); a = rad(L3(147, 128, k)); return look(p+shake(t, 0.03, 5, 0.5), p+np.array([math.cos(a), math.sin(a), 0])*100+np.array([0, 0, L3(5.0, -13.5, k)])), 24.0
add("s02", -96, 6.5, s02, BLUE+COL+OV, ripgeo=0.5, _mesh=dict(near=1.0, nr=1200))
def s03(t):
    """车长周视镜刚好高出沙沿"""
    H = UN["101"].pose(-60+t)["turret"]; e = ap(H, (0.55, -0.35, 1.32)); a = rad(-152)+rad(9)*sm(t, 0, 3.5); c = e+np.array([math.cos(a)*2.9, math.sin(a)*2.9, 0.10]); return look(c, e+np.array([0, 0.5, 0.02])), 58.0
add("s03", -60, 3.6, s03, ["101"], fstop=2.8, foc=2.95, ripgeo=0.5)
def s04(t):
    """长焦：纵队出山口，坎上两辆在掩护"""
    p = np.array([-14.0, float(yc(-14.0))-0.4, float(hc(-14.0))+1.5]); T = -80+t; a = UN["R3"].pos(T); q = L3(np.array([-420.0, 2330.0, 4.0]), a, 0.35); return look(p, q+np.array([0, 0, 3.0])+np.array([wob(t, 4, 0.5)*0.7, 0, wob(t, 6, 0.6)*0.4])), 235.0
add("s04", -84, 5.6, s04, COL+OV, plate=True, _mesh=dict(near=30, nr=1600), dense=(1900, 2900, 700))
def s05(t):
    """贴地：头车从镜头边上轧过去"""
    R = B.ROAD; T = -46.6; (x, y), a = UN["R1"].leg(T)[1].at(UN["R1"].u(T)); r = np.array([math.sin(a), -math.cos(a)]); f = np.array([math.cos(a), math.sin(a)]); c = np.array([x, y])+r*5.6+f*1.5; z = gz(*c)+0.55; tg = UN["R1"].pos(-50+t, 1.15); k = sm(t, 1.4, 3.6); q = L3(np.array([*(c-f*30-r*6.0), z+0.9]), tg, 0.55*k); return look(np.array([*c, z])+shake(t, 0.006, 8, 1.6)+burst(t, 2.6, 0.012, 1.2, 9), q), 27.0
add("s05", -50.0, 5.0, s05, COL, ripgeo=0.0, fstop=8.0, foc=lambda t: 9.0, _mesh=dict(near=0.3, nr=1000, fov=rad(150)))
def onboard(uid, T, off, tgt, lag=0.05):
    H = UN[uid].pose(T)["turret"]; return look(ap(H, off), ap(H, tgt), 0) if False else mt(H)@Matrix.Translation(Vector(off))@(Vector(np.asarray(tgt, float)-np.asarray(off, float)).to_track_quat("-Z", "Y").to_matrix().to_4x4())
def s06(t):
    """车顶：开上沙沿，盐湖一点点露出来，纵队就在两公里外横着走"""
    return onboard("101", -25.2+t, (0.56, 2.05, 0.92), (0.05, 14.0, 0.62)), 25.0
add("s06", -25.2, 8.6, s06, ["101"]+COL+OV, ripgeo=0.5, _mesh=dict(near=1.0, nr=1200, fov=rad(120)))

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
    """顺着沙脊看过去：四辆几乎同时开火"""
    p = np.array([-262.0, float(yc(-262))-17.0, 0]); p[2] = gz(p[0], p[1])+6.2; return look(p+shake(t, 0.02, 2, 0.7)+burst(t, 1.35, 0.10, 0.4, 9), np.array([20.0, float(yc(20))-1.0, 17.6])+burst(t, 1.35, 0.55, 0.35, 9, 3)), 105.0
add("s08", -1.35, 2.5, s08, BLUE, ripgeo=0.0, nearr=400, _mesh=dict(near=6))
sight("s09", -0.25, 3.2, "101", lambda t: 10.0, lambda t: UN["R1"].pos(min(SH_[0].T(t), 1.24), 1.4) if SH_[0].T(t) < 1.24 else L3(UN["R1"].pos(1.24, 1.4), UN["R1"].pos(3.0, 2.2), 0.6*sm(SH_[0].T(t), 1.24, 2.2)), COL, "film", dense=(1800, 2400, 900), _mesh=dict(near=8, nr=1500))
def s11(t):
    """跟着第二辆：前车炸了，刹车、调炮塔、放烟、拐向沙脊"""
    T = 2.55+t; a = UN["R2"].pos(T, 1.5); k = sm(t, 0, 7.5); off = L3((-13.5, -10.5, 1.9), (-15.5, -5.0, 2.6), k); p = a*np.array([1, 1, 0])+off; p[2] = gz(p[0], p[1])+off[2]; f = UN["R1"].pos(3.5, 1.5); q = L3(a+np.array([5.0, 1.2, 0.5]), a+np.array([3.0, -3.0, 0.9]), sm(t, 2.2, 6.5)); return look(p+shake(t, 0.03, 9, 1.4)+burst(T, 3.62, 0.10, 0.5, 9), q+burst(T, 3.62, 0.35, 0.45, 8, 3)), 30.0
add("s11", 2.55, 8.6, s11, ["R1", "R2", "R3"], _mesh=dict(near=0.8, nr=1100, fov=rad(140)))
def l12(t): T = SH_[0].T(t); return np.array([35.0, float(yc(35))-1.0, float(hc(35))-0.1])+np.array([mix(26, 0, sm(T, 4.9, 6.1)), 0, 0.4*(1-sm(T, 4.9, 6.2))])
sight("s12", 4.5, 4.4, "O7", lambda t: 4.0 if t < 0.9 else 12.0, l12, BLUE, "sosna", cuts=[(0, 0.9), (0.9, 4.4)], dense=(2300, 2800, 700), seed=5, _mesh=dict(near=8, nr=1500))
def s13(t):
    """车顶：打完立刻倒车，沙沿升上来挡住视线，两秒后炮弹砸在刚才的位置上"""
    T = 2.2+t; return onboard("102", T, (-0.62, 1.95, 0.98), (0.0, 14.0, 0.75)), 24.0
add("s13", 2.2, 8.2, s13, ["102", "101", "104"]+COL, ripgeo=0.5, _mesh=dict(near=1.0, nr=1200, fov=rad(130)))
def s14(t):
    """高处：三辆在沙脊背面横着换位置，一辆没动；炮弹打在空的沙沿上；远处两道黑烟和白烟墙"""
    k = t/5.6; p = L3((52, -196, 66), (26, -188, 72), k); return look(p+shake(t, 0.05, 4, 0.4), L3((8, 60, 6), (-4, 66, 6), k)), 29.0
add("s14", 15.7, 5.6, s14, BLUE+COL+OV, nearr=60, _mesh=dict(near=30, nr=1300))

# ================================================================ 三　对峙
def l15(t): T = SH_[0].T(t); return L3(np.array([95.0, 1996, 2.6]), UN["R2"].pos(T, 1.45), sm(T, 42.6, 44.6))
sight("s15", 41.3, 7.0, "101", lambda t: 10.0, l15, COL, "film", dense=(1800, 2400, 900), seed=2, _mesh=dict(near=8, nr=1500))
def s16(t):
    """近看：穿甲弹打在正面爆反上，没打穿"""
    T = 47.05+t; h = UN["R2"].hull(47.0); a = ap(h, (0, 0.9, 1.55)); c = ap(h, (7.6, 10.5, 0)); c[2] = gz(c[0], c[1])+1.35; j = burst(T, 47.64, 0.05, 0.35, 11)+burst(T, 49.3, 0.09, 0.4, 9, 4); return look(c+shake(t, 0.01, 4, 1.1)+j, a+burst(T, 47.64, 0.16, 0.3, 9, 2)+burst(T, 49.3, 0.25, 0.35, 8, 7)), 40.0
add("s16", 47.05, 3.4, s16, ["R2", "R1", "R3"], fstop=5.6, foc=11.5, _mesh=dict(near=0.8, nr=1000))
def l17(t): T = SH_[0].T(t); return np.array([35.0, float(yc(35))-6.0, float(hc(35))+0.25])
sight("s17", 49.9, 4.55, "O7", lambda t: 12.0, l17, BLUE, "sosna", dense=(2300, 2800, 700), seed=7, _mesh=dict(near=8, nr=1500))
def s18(t):
    """102 炮塔侧面中弹，滑回坡下，冒烟"""
    T = 54.45+t; h = UN["102"].hull(54.6); c = ap(h, (-9.4, -7.8, 0)); c[2] = gz(c[0], c[1])+2.0; a = L3(ap(h, (0, 0.6, 2.0)), UN["102"].pos(T, 1.7), 0.8); j = burst(T, B.HIT102, 0.10, 0.5, 10); return look(c+shake(t, 0.015, 6, 1.1)+j, a+burst(T, B.HIT102, 0.35, 0.4, 8, 3)), 31.0
add("s18", 54.45, 4.8, s18, ["102", "101"], ripgeo=0.5, _mesh=dict(near=0.8, nr=1100))

# ================================================================ 四　迂回
def s19(t):
    """第二梯队从山口下到河谷里，白烟和黑烟挡着，沙脊那边看不见"""
    T = 57.5+t; k = sm(t, 0, 6.4); a = UN["F10"].pos(T, 0); p = L3((-742, 2742, gz(-742, 2742)+16), (-800, 2650, 46), k); q = L3(a+np.array([-8, -30, 0]), np.array([-930, 2060, -6.0]), 0.75*k); return look(p+shake(t, 0.05, 4, 0.5), q), 28.0
add("s19", 57.5, 6.4, s19, FL+OV+["R1", "R2", "R3", "R4", "R5", "V6"], nearr=110, trackr=60, _mesh=dict(near=4, nr=1300))
def s20(t):
    """侦察机往北靠过来，才看见谷底有三辆"""
    T = 148+t; D = UN["DRONE"]; p = D.p(T); v = D.p(T+0.5)-D.p(T-0.5); f = v/np.linalg.norm(v); r = np.array([f[1], -f[0], 0]); r /= np.linalg.norm(r); c = p-f*21+r*(9.0-1.2*t)+np.array([0, 0, 6.8]); q = p+f*26+np.array([0, 0, -19.0])-r*4.0; return look(c+shake(t, 0.04, 6, 0.5), q, rad(3)), 30.0
add("s20", 148, 5.2, s20, FL+COL+BLUE, extra=lambda st: [st.gj2(UN["DRONE"].pose)], trackr=0, nearr=0, _mesh=dict(near=150, nr=1500, na=1700))
def s21(t):
    """两辆贴着沙脊背面往西赶"""
    T = 176+t; a = UN["104"].pos(T, 1.4); f = UN["104"].hull(T)[:3, 1]; p = a+np.array([-8.5+1.2*t, -11.5, 0]); p[2] = gz(p[0], p[1])+1.5; return look(p+shake(t, 0.035, 7, 1.7), a+np.array([-1.5-0.5*t, 0, 0.5])), 26.0
add("s21", 176, 4.2, s21, ["104", "103"], ripgeo=0.4, _mesh=dict(near=0.7, nr=1100, fov=rad(150)))
def s22(t):
    """防空车开火"""
    T = 172.6+t; h = UN["P1"].hull(T); c = ap(h, (8.8, 8.6, 0)); c[2] = gz(c[0], c[1])+1.3; a = ap(h, (0, -1.2, 3.1)); k = sm(T, 175.8, 176.5); return look(c+shake(t, 0.012, 5, 0.9)+burst(T, 176.0, 0.08, 0.5, 10)+burst(T, 177.1, 0.08, 0.5, 10), a+np.array([0, 0, 2.2*k])+burst(T, 176.0, 0.25, 0.4, 8, 4)+burst(T, 177.1, 0.25, 0.4, 8, 4)), 25.0
add("s22", 172.6, 5.0, s22, ["P1"], _mesh=dict(near=0.7, nr=1100, fov=rad(130)))
def s23(t):
    """侦察机急转，导弹追上来"""
    T = 177.35+t; D = UN["DRONE"]; p = D.p(min(T, 180.4)); v = D.p(178.6)-D.p(177.6); f = v/np.linalg.norm(v); r = np.array([f[1], -f[0], 0]); c = D.p(177.35)+f*(30.0+36.0*t)+r*-23.0+np.array([0, 0, 9.0]); b = np.array(D.pose(T))[:3, 3]; return look(c+shake(t, 0.07, 6, 1.0)+burst(T, B.DRHIT, 0.5, 0.4, 9), L3(p, b, 0.85)+np.array([0, 0, -2.0])), 33.0
add("s23", 177.35, 4.0, s23, [], extra=lambda st: [st.gj2(UN["DRONE"].pose)], trackr=0, nearr=0, _mesh=dict(near=150, nr=1200, na=1500))
def s24(t):
    """沙脊后面抬头：侦察机拖着烟往下掉，导弹的白烟一直连到山口"""
    T = 181.2+t; p = np.array([186.0, -30.0, 0]); p[2] = gz(p[0], p[1])+1.9; return look(p+shake(t, 0.012, 4, 0.8), (-95.0+3*t, 300.0, 158.0-7.0*t)), 19.5
add("s24", 181.2, 5.0, s24, ["101", "102"], ripgeo=0.5, _mesh=dict(near=0.7, nr=1100))
def s26(t):
    """炮弹落在防空车周围，它正要挪位置"""
    p = np.array([-452.0, 2508.0, 0]); p[2] = gz(p[0], p[1])+2.0; T = 229.6+t; j = sum((burst(T, a[0]+0.25, 0.10, 0.4, 9, i) for i, a in enumerate(B.ARTY)), np.zeros(3)); return look(p, np.array([-588.0, 2688.0, 7.5])+j*np.array([3, 0, 5])), 58.0
add("s26", 229.6, 5.8, s26, ["P1"], plate=False, _mesh=dict(near=2, nr=1100))
def s27(t):
    """谷底：三辆压着声音往出口摸，两边土岸比炮塔还高"""
    T = 296.5+t; a = UN["F9"].pos(299.0, 0); (x, y), h = UN["F9"].leg(300)[1].at(UN["F9"].u(299.0)+24); r = np.array([math.sin(h), -math.cos(h)]); c = np.array([x, y])+r*-5.2; z = gz(*c)+0.6; return look(np.array([*c, z])+shake(t, 0.006, 5, 1.0), UN["F9"].pos(T, 1.5)*0.6+0.4*np.array([*a[:2], 0.0])), 30.0
add("s27", 296.5, 4.6, s27, FL, fstop=6.3, foc=lambda t: 20.0, _mesh=dict(near=0.35, nr=1100, fov=rad(130)))
def l28(t): T = SH_[0].T(t); return L3(np.array([-1384.0, 420.0, 1.0]), UN["F9"].pos(T, 1.2)*0.5+UN["F10"].pos(T, 1.2)*0.5, 0.8*sm(T, 318.5, 322))
sight("s28", 315.6, 9.2, "103", lambda t: 10.0, l28, FL, "film", dense=(650, 1100, 1100), seed=3, _mesh=dict(near=6, nr=1500))
def s29(t):
    """侧面长焦：两辆在出口被打着，第三辆缩回谷里"""
    p = np.array([-1180.0, 130.0, 0]); p[2] = gz(p[0], p[1])+2.4; T = 323.7+t; return look(p, np.array([-1392.0, 372.0, 2.6])+burst(T, 324.6, 0.5, 0.35, 9)+burst(T, 324.95, 0.8, 0.4, 9, 3)), 82.0
add("s29", 323.7, 4.4, s29, FL, _mesh=dict(near=3, nr=1300))

# ================================================================ 五　收场
def s30(t):
    """防空车没了，直升机才敢贴着沙海上来"""
    T = 338.6+t; p = np.array([332.0, -196.0, 0]); p[2] = gz(p[0], p[1])+3.2; a = (UN["Z1"].p(T)+UN["Z2"].p(T))/2; k = sm(t, 0, 4.2); return look(p+shake(t, 0.03, 8, 1.1), L3(np.array([392, -110, 27.0]), a, 0.72)), 27.0
add("s30", 338.6, 5.6, s30, ["101"], extra=lambda st: [st.z10(UN["Z1"].pose), st.z10(UN["Z2"].pose)], ripgeo=0.4, _mesh=dict(near=1.0, nr=1100, fov=rad(200)))
def s31(t):
    """两枚导弹越过沙脊飞向山口"""
    T = 350.2+t; a = UN["Z1"].p(T); p = a+np.array([13.5, -21.0, 3.4]); return look(p+shake(t, 0.05, 5, 0.9), a+np.array([-13.0, 60.0, -3.0])), 34.0
add("s31", 350.2, 3.6, s31, COL, extra=lambda st: [st.z10(UN["Z1"].pose), st.z10(UN["Z2"].pose)], trackr=0, _mesh=dict(near=6, nr=1200))
def s32(t):
    p = np.array([-306.0, 2424.0, 0]); p[2] = gz(p[0], p[1])+3.0; T = 358.6+t; return look(p, np.array([-424.0, 2560.0, 7.8])+burst(T, 360.05, 0.6, 0.4, 9)+burst(T, 360.85, 0.5, 0.4, 9, 3)), 62.0
add("s32", 358.6, 4.0, s32, OV, _mesh=dict(near=3, nr=1200))
def s33(t):
    """盐湖上剩下的三辆掉头往山口撤：车尾朝着我们"""
    T = 378.4+t; p = np.array([-86.0, 1986.0, 0]); p[2] = gz(p[0], p[1])+2.2; a = UN["R4"].pos(T, 1.3); b = UN["V6"].pos(T, 1.3); return look(p+shake(t, 0.03, 6, 1.0), L3((a+b)/2, np.array([-60, 2030, 2.0]), 0.35)+np.array([0, 0, 0.8])), 36.0
add("s33", 378.4, 5.2, s33, ["R2", "R4", "V6", "R1", "R3", "R5"], _mesh=dict(near=1.0, nr=1100, fov=rad(140)))
def l34(t): T = SH_[0].T(t); return UN["R4"].pos(T, 1.4)
sight("s34", 392.8, 7.0, "101", lambda t: 10.0, l34, COL, "film", dense=(1900, 2500, 900), seed=4, _mesh=dict(near=8, nr=1500))
def s35(t):
    """剩下的钻进山口"""
    p = np.array([200.0, float(yc(200))-0.5, float(hc(200))+1.7]); return look(p, (-560.0, 2500.0, 12.0+0.5*t)), 150.0
add("s35", 452.0, 4.0, s35, COL+OV+["P1"], plate=True, _mesh=dict(near=30, nr=1500), dense=(1900, 3000, 700))

# ================================================================ 六　之后
def s36(t):
    """黄昏：打空的沙脊，烧完的 102，湖上几道烟"""
    k = t/8.0; p = L3((54.0, -34.0, 0), (48.5, -31.0, 0), k); p[2] = gz(p[0], p[1])+2.3+0.5*k; return look(p+shake(t, 0.01, 4, 0.5), L3((6.0, 60.0, 17.6), (2.0, 60.0, 17.9), k)), 27.0
add("s36", 2600.0, 8.0, s36, ["102", "101"]+COL, sky="belfast_sunset_puresky_8k", sun=(207.0, 3.4), sun_c=(1.0, 0.50, 0.24), sun_e=2.6, ripgeo=0.5, _mesh=dict(near=0.8, nr=1200))
ORDER = ["s01", "s02", "s03", "s04", "s05", "s06", "s07", "s08", "s09", "s11", "s12", "s13", "s14", "s15", "s16", "s17", "s18", "s19", "s20", "s21", "s22", "s23", "s24", "s26", "s27", "s28", "s29", "s30", "s31", "s32", "s33", "s34", "s35", "s36"]
if __name__ == "__main__":
    t = 0
    for k in ORDER: S = SH[k]; print(k, f"{t:6.1f}s", f"T{S.T0:+.1f} 长 {S.dur}", "底板" if S.plate else "全画幅", [q[2:4] for q in S.plates(1920, S.hgt)] if S.plate else ""); t += S.dur
    print("合计", t)
