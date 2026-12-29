"""第二部片子的作战时间表：谁、在哪、什么时候、朝哪打、结果怎样。T=0 是我方第一次齐射（秒）。
渲染（stage.py）和合成（fx2.py）都从这里取数，不各写各的。
python battle.py check        核对射距、通视、姿态
python battle.py map <图>     态势图"""
import numpy as np, math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); from world import *
G0 = 9.8
def rx(a): c, s = math.cos(a), math.sin(a); M = np.eye(4); M[1, 1] = c; M[1, 2] = -s; M[2, 1] = s; M[2, 2] = c; return M
def ry(a): c, s = math.cos(a), math.sin(a); M = np.eye(4); M[0, 0] = c; M[0, 2] = s; M[2, 0] = -s; M[2, 2] = c; return M
def rz(a): c, s = math.cos(a), math.sin(a); M = np.eye(4); M[0, 0] = c; M[0, 1] = -s; M[1, 0] = s; M[1, 1] = c; return M
def tr(x, y, z): M = np.eye(4); M[:3, 3] = (x, y, z); return M
def ap(M, p): return M[:3, :3]@np.asarray(p, float)+M[:3, 3]
def sm(x, a=0.0, b=1.0): t = min(max((x-a)/(b-a), 0.0), 1.0); return t*t*(3-2*t)
def wob(t, seed=0, f=1.0, n=4):
    r = np.random.RandomState(seed); s = 0; a = 0
    for i in range(n): k = 0.6**i; s += k*math.sin(2*math.pi*f*(1.0+1.37*i)*t*(0.8+0.4*r.rand())+r.rand()*6.283); a += k
    return s/a*1.3
class Path:
    """平面路径：u 是沿路长度；at(u) → (点, 航向角)"""
    def __init__(s, pts, step=0.1, fine=True):
        from scipy.interpolate import CubicSpline
        p = np.asarray(pts, float); t = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]
        if fine and len(p) > 2: p = CubicSpline(t, p)(np.linspace(0, t[-1], max(50, int(t[-1]/0.25))))
        t = np.r_[0, np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))]; u = np.arange(0, t[-1]+1e-6, step); s.p = np.stack([np.interp(u, t, p[:, k]) for k in (0, 1)], 1); s.st = step; s.L = (len(s.p)-1)*step; g = np.gradient(s.p, axis=0); s.a = np.unwrap(np.arctan2(g[:, 1], g[:, 0])); s.kd = None
    def at(s, u):
        i = min(max(u/s.st, 0), len(s.p)-1.001); k = int(i); f = i-k; p = s.p[k]*(1-f)+s.p[k+1]*f; a = s.a[k]*(1-f)+s.a[k+1]*f; o = u-min(max(u, 0), s.L); return p+o*np.array([math.cos(a), math.sin(a)]), a
    def project(s, x, y, lim=8.0):
        from scipy.spatial import cKDTree
        if s.kd is None: s.kd = cKDTree(s.p)
        d, i = s.kd.query(np.stack([x, y], 1), distance_upper_bound=lim); ok = np.isfinite(d); u = np.zeros(len(x)); v = np.full(len(x), 1e3); j = np.minimum(i[ok], len(s.p)-1); q = np.stack([x[ok], y[ok]], 1)-s.p[j]; c, sn = np.cos(s.a[j]), np.sin(s.a[j]); u[ok] = j*s.st+q[:, 0]*c+q[:, 1]*sn; v[ok] = -q[:, 0]*sn+q[:, 1]*c; return u, v, d
    def near(s, x, y): return float(np.argmin(np.hypot(s.p[:, 0]-x, s.p[:, 1]-y))*s.st)
class Drive:
    """速度关键帧 [(T, v)…] 之间匀加速；u(Tref)=uref"""
    def __init__(s, Tref, uref, keys): s.T = np.array([k[0] for k in keys], float); s.v = np.array([k[1] for k in keys], float); s.S = np.r_[0, np.cumsum((s.v[1:]+s.v[:-1])/2*np.diff(s.T))]; s.o = 0.0; s.o = uref-s(Tref)
    def vel(s, T): return float(np.interp(T, s.T, s.v))
    def __call__(s, T):
        if T <= s.T[0]: return s.o+s.v[0]*(T-s.T[0])
        if T >= s.T[-1]: return s.o+s.S[-1]+s.v[-1]*(T-s.T[-1])
        i = int(np.searchsorted(s.T, T, side="right"))-1; dt = T-s.T[i]; D = s.T[i+1]-s.T[i]; return s.o+s.S[i]+s.v[i]*dt+0.5*(s.v[i+1]-s.v[i])/D*dt*dt
def goto(T0, u0, u1, v, a=1.3, d=1.8):
    """从停到停：返回关键帧和到达时刻"""
    L = abs(u1-u0); sg = 1 if u1 > u0 else -1; vm = min(v, math.sqrt(2*L*a*d/(a+d))); t1 = vm/a; t3 = vm/d; t2 = (L-vm*t1/2-vm*t3/2)/vm; k = [(T0, 0), (T0+t1, sg*vm), (T0+t1+t2, sg*vm), (T0+t1+t2+t3, 0)]; return k, T0+t1+t2+t3

# ================================================================ 车型
KIND = {   # 接地点的前后位置、履带中心半距、炮塔座圈、炮耳轴（车体坐标，米；x 右 y 前 z 上）、炮口（相对炮耳轴）
    "99a": dict(ys=(-2.0, -1.0, 0, 1.0, 2.0, 3.0), g=1.37, tur=(0, 0.191, 1.55), gun=(0, 1.491, 1.80), muz=(0, 5.53, 0.02), slew=38, elev=(-6, 15), rec=0.34, half=(1.75, 3.9, 2.4), v0=1720.0, eye=(-0.68, 1.12, 2.62)),
    "t90m": dict(ys=(-1.95, -1.1, -0.25, 0.65, 1.5, 2.4), g=1.41, tur=(0.0071, -0.1225, 1.5289), gun=(-0.0336, 0.7039, 1.9854), muz=(0.01, 5.03, -0.16), slew=34, elev=(-5, 14), rec=0.32, half=(1.9, 3.9, 2.3), v0=1660.0, eye=(-0.66, 0.7, 2.45)),
    "bmpt": dict(ys=(-1.84, -1.05, -0.27, 0.5, 1.27, 2.04), g=1.35, tur=(-0.0046, -0.1582, 1.3818), gun=(0.0014, -0.7921, 2.3718), muz=(0.0, 2.55, -0.05), slew=45, elev=(-5, 45), rec=0.03, half=(1.88, 3.45, 2.6), v0=1000.0, eye=(0, 0, 2.8)),
    "pantsir": dict(ys=(-3.5, -2.12, -1.0, 0.4, 1.76, 3.78), g=0.98, tur=(0, -2.1264, 2.7275), gun=(0, -2.3164, 3.2021), muz=(0.95, 3.0, 0.15), slew=60, elev=(-5, 82), rec=0.0, half=(1.5, 5.2, 3.2), v0=1300.0, eye=(0, 0, 4)),
    "t72b3": dict(ys=(-1.87, -1.02, -0.18, 0.68, 1.52, 2.39), g=1.38, tur=(-0.01, 0.03, 1.43), gun=(0.01, 1.29, 1.74), muz=(0, 4.94, -0.01), slew=30, elev=(-5, 14), rec=0.32, half=(1.9, 3.6, 2.6), v0=1660.0, eye=(-0.66, 0.9, 2.3)),
    "bmp2": dict(ys=(-1.97, -1.24, -0.51, 0.13, 0.77, 1.42), g=1.27, tur=(0.04, -0.86, 0.59), gun=(0.03, 0.05, 1.95), muz=(0, 2.06, 0), slew=45, elev=(-5, 60), rec=0.02, half=(1.6, 3.4, 2.4), v0=960.0, eye=(0, 0, 2.3)),
    "brdm2": dict(ys=(-1.69, -1.2, -0.6, 0.1, 0.7, 1.17), g=0.87, tur=(0, -0.26, 1.99), gun=(0, 0.04, 2.13), muz=(0, 1.23, 0), slew=45, elev=(-5, 30), rec=0.0, half=(1.2, 2.8, 2.4), v0=900.0, eye=(0, 0, 2.4)),
    "zbd04g": dict(ys=(-2.0, -1.2, -0.4, 0.4, 1.1, 2.0), g=1.30, tur=(0, -0.18, 1.72), gun=(0, 0.38, 2.07), muz=(0, 2.59, 0), slew=45, elev=(-6, 50), rec=0.02, half=(1.7, 3.4, 3.2), v0=1000.0, eye=(0, 0, 2.6)),
    "hq17": dict(ys=(-2.6, -1.7, -0.9, 0.0, 0.8, 1.6), g=1.32, tur=(0, -0.13, 2.21), gun=(0, -0.13, 2.21), muz=(0, 0, 2.6), slew=50, elev=(0, 0), rec=0.0, half=(1.7, 4.5, 5.7), v0=800.0, eye=(0, 0, 4)),
}
LAND = None
def land():
    global LAND
    if LAND is None: LAND = Land(); [m(LAND) for m in EARTH]
    return LAND
EARTH = []        # 对地形的附加改动（侧翼阵地、弹坑）

class Unit:
    def __init__(s, uid, kind, side, legs, aims, num=None, seed=0, tint=(1, 1, 1, 0.2), dead=None, smoke=()):
        """legs=[(T0, Path, Drive)]；aims=[(T, 目标, 转过去要几秒)]，目标：None 正前方 / (偏航°, 俯仰°) / 世界坐标 / 车号（带提前量不计，激光测距机枪都指着它）
        dead=(T, 方式)：cook 殉爆掀炮塔、burn 起火、mob 履带断；smoke=[T…] 放烟幕弹"""
        s.uid = uid; s.kind = kind; s.K = KIND[kind]; s.side = side; s.legs = legs; s.aims = aims; s.num = num; s.seed = seed; s.tint = tint; s.dead = dead; s.smoke = list(smoke); s.fires = []; s.hits = []; s._c = {}
    def leg(s, T): return [l for l in s.legs if l[0] <= T or l is s.legs[0]][-1]
    def u(s, T): l = s.leg(T); return l[2](T)
    def v(s, T): return s.leg(T)[2].vel(T)
    def odo(s, T):
        """履带走过的总路程（跨路段连续）"""
        o = 0.0; cur = s.leg(T)
        for a, b in zip(s.legs, s.legs[1:]):
            if a is cur: break
            o += a[2](b[0])-b[2](b[0])
        return o+cur[2](T)
    def gnd(s, T):
        k = round(T, 3)
        if k in s._c: return s._c[k]
        _, path, d = s.leg(T); (x, y), a = path.at(d(T)); c, sn = math.cos(a), math.sin(a); ys = np.array(s.K["ys"]); g = s.K["g"]; X = np.concatenate([x+ys*c+sx*sn for sx in (-g, g)]); Y = np.concatenate([y+ys*sn-sx*c for sx in (-g, g)]); h = land()(X, Y); A = np.stack([np.ones(12), np.tile(ys, 2), np.repeat([-g, g], 6)], 1); q, *_ = np.linalg.lstsq(A, h, rcond=None); r = (x, y, a, q[0], q[1], q[2])
        if len(s._c) > 4000: s._c.clear()
        s._c[k] = r; return r
    def kick(s, T):
        """开炮后坐、被打中时车体的晃动（俯仰弧度）"""
        o = 0.0
        for e in s.fires:
            t = T-e["T"]
            if 0 < t < 2.2 and e["w"] == "ap": yaw = s.aim(e["T"])[0]; o += rad(1.15)*math.cos(yaw)*math.exp(-t/0.42)*math.sin(t*9.5)
        for e in s.hits:
            t = T-e["Th"]
            if 0 < t < 2.4: o += rad(-2.1)*math.exp(-t/0.42)*math.sin(t*12.5)
        return o
    def hull(s, T):
        G = [s.gnd(T-d) for d in (0, 0.07, 0.15, 0.24)]; w = np.array([0.36, 0.29, 0.21, 0.14]); g = np.array([q[3:] for q in G]); z0, py, r_ = (g*w[:, None]).sum(0); z0 = G[0][3]*0.6+z0*0.4; v = s.v(T); ac = (s.v(T+0.12)-s.v(T-0.12))/0.24; f = min(1.0, abs(v)/8); t = T % 1000
        pitch = math.atan(py)+rad(np.clip(ac*0.55, -2.4, 2.4))+rad(0.55*f*wob(t, s.seed+1, 1.3))+s.kick(T); roll = math.atan(r_)+rad(0.45*f*wob(t, s.seed+2, 1.1)); z = z0+0.02*f*wob(t, s.seed+3, 1.7)-0.03; x, y, a = G[0][:3]
        for e in s.hits:
            t = T-e["Th"]
            if 0 < t < 2.4: z -= 0.055*math.exp(-t/0.36)*math.sin(t*12.5); roll += rad(1.3)*math.exp(-t/0.40)*math.sin(t*11)*(1 if s.seed % 2 else -1)
        if s.dead and s.dead[1] == "cook" and 0 < T-s.dead[0] < 2.0: t = T-s.dead[0]; z -= 0.16*math.exp(-t/0.30)*math.sin(t*14); pitch += rad(1.6)*math.exp(-t/0.45)*math.sin(t*11)      # 弹药一炸，车体先被压下去再弹起来
        if s.dead and T > s.dead[0]: k = 1-math.exp(-(T-s.dead[0])/0.5); z -= 0.10*k; roll += rad(1.6)*k*(1 if s.seed % 2 else -1)
        return tr(x, y, z)@rz(a-math.pi/2)@tr(0, 0, 0.55)@rx(pitch)@ry(-roll)@tr(0, 0, -0.55)
    def _want(s, tgt, T, M):
        if tgt is None: return 0.0, rad(1.0)
        if isinstance(tgt, str): tgt = ap(UN[tgt].hull(T), (0, 0, 1.55))
        tgt = np.asarray(tgt, float)
        if len(tgt) == 2: return rad(tgt[0]), rad(tgt[1])
        p = ap(M, s.K["gun"]); d = M[:3, :3].T@(tgt-p); return math.atan2(-d[0], d[1]), math.atan2(d[2], math.hypot(d[0], d[1]))
    def aim(s, T, M=None, hold=False):
        """炮塔偏航、炮的俯仰（相对车体，弧度）"""
        if s.dead and T > s.dead[0]: T0 = s.dead[0]; y, p = s.aim(T0-1e-3); k = 1-math.exp(-(T-T0)/0.35); return y, p*(1-k)+rad(-2.2)*k
        for e in s.fires:      # 停着打：击发前两秒算好提前量，炮口稳住不动
            if e["w"] == "ap" and 0 < e["T"]-T < 2.6 and abs(s.v(T)) < 0.02 and abs(s.v(e["T"])) < 0.02 and not hold:
                a = s.aim(e["T"]); 
                if e["T"]-T < 2.0: return a
                b = s.aim(T, M, True); k = sm(T, e["T"]-2.6, e["T"]-2.0); dy = (a[0]-b[0]+math.pi) % (2*math.pi)-math.pi; return b[0]+dy*k, b[1]+(a[1]-b[1])*k
        M = s.hull(T) if M is None else M; i = max([k for k, a in enumerate(s.aims) if a[0] <= T] or [0]); T0, tg, dur = s.aims[i]; y, p = s._want(tg, T, M)
        if i > 0 and T-T0 < dur:
            y0, p0 = s._want(s.aims[i-1][1], T, M); k = sm(T, T0, T0+dur); dy = (y-y0+math.pi) % (2*math.pi)-math.pi; y = y0+dy*k; p = p0+(p-p0)*sm(T, T0+dur*0.25, T0+dur)
        lo, hi = s.K["elev"]; return y, min(max(p, rad(lo)), rad(hi))
    def recoil(s, T): return sum(s.K["rec"]*(sm(T-e["T"], 0, 0.035) if T-e["T"] < 0.035 else math.exp(-((T-e["T"]-0.035)/0.30)**1.3)) for e in s.fires if e["w"] == "ap" and 0 <= T-e["T"] < 1.6)
    def pose(s, T):
        """各部件的世界矩阵"""
        M = s.hull(T); y, p = s.aim(T, M); K = s.K; Tm = M@tr(*K["tur"])@rz(y); g = np.array(K["gun"])-np.array(K["tur"]); return {"hull": M, "turret": Tm, "gun": Tm@tr(*g)@rx(p)@tr(0, -s.recoil(T), 0)}
    def muzzle(s, T): P = s.pose(T)["gun"]; return ap(P, s.K["muz"]), P[:3, 1].copy()
    def pos(s, T, z=1.2): return ap(s.hull(T), (0, 0, z))
    def eye(s, T):
        """炮长镜的位置"""
        P = s.pose(T); K = s.K; return ap(P["turret"], np.array(K["eye"])-np.array(K["tur"]))

UN = {}; EV = []
def fire(T, who, at, res, w="ap", off=(0, 0, 0), flight=None):
    """at：车号或坐标；res：cook / burn / era（爆反挡住）/ mob / sand（打在沙上）/ over（飞过去）"""
    e = dict(T=T, who=who, at=at, res=res, w=w, off=off, n=len(EV)); EV.append(e); UN[who].fires.append(e); e["_f"] = flight; return e
def finish():
    """补上弹着点、飞行时间"""
    for e in EV:
        u = UN[e["who"]]; m, d = u.muzzle(e["T"]); K = u.K; at = e["at"]; q = None
        for k in range(3):
            Th = e["T"]+(e["_f"] or 0.0) if q is None else e["T"]+(e["_f"] or np.linalg.norm(q-m)/(K["v0"]*(1-0.032*np.linalg.norm(q-m)/1000))); q = ap(UN[at].hull(Th), (0, 0, 0))+UN[at].hull(Th)[:3, :3]@np.asarray(e["off"], float) if isinstance(at, str) else np.asarray(at, float)+np.asarray(e["off"], float)
        e["Th"] = Th if q is None else e["T"]+(e["_f"] or np.linalg.norm(q-m)/(K["v0"]*(1-0.032*np.linalg.norm(q-m)/1000))); e["hit"] = q; e["muz"] = m; e["range"] = float(np.linalg.norm(q-m)); e["dir"] = (q-m)/max(np.linalg.norm(q-m), 1e-6)
        if isinstance(at, str) and e["res"] in ("cook", "burn", "era", "mob"): UN[at].hits.append(e)
    for who, at, T0, Th, off, gl in [("KA1", "114", KAFIRE, KAHIT, (-0.5, 0.4, 2.35), 6.0)]+[(f"Z{i+1}", o, ZF[i], UN[o].dead[0]-0.03, (0.3, 0.2, 2.3), 26.0) for i, o in enumerate(OVD)]:      # 导弹：不走炮口那一套，只记弹着
        M = UN[who].hull(T0); m = ap(M, (2.0, 1.0, 1.1)); q = ap(UN[at].hull(Th), off); d = (q-m)/np.linalg.norm(q-m); e = dict(T=T0, who=who, at=at, res="burn" if UN[at].dead[1] != "cook" else "cook", w="msl", off=off, n=len(EV)+50, Th=Th, muz=m, hit=q, dir=d, range=float(np.linalg.norm(q-m)), loft=gl); MSL.append(e); UN[at].hits.append(e)
MSL = []

# ================================================================ 部署与时间表
TV = 0.0                                             # 齐射
def posn(k, d): x = POS[k]; return np.array([x, float(yc(x))+d])
FLANK = {"F1": (-548.0, -27.0), "F2": (-604.0, -30.0)}; EXIT = np.array([-1336.0, 570.0])      # 侧翼阵地（相对脊线）；河谷出口
def fpos(k): x, d = FLANK[k]; return np.array([x, float(yc(x))+d])
def fdir(k): p = fpos(k); return math.atan2(EXIT[1]-p[1], EXIT[0]-p[0])
def flank_pads(ld):
    for k in ("F1", "F2"):
        p = fpos(k); a = fdir(k); c, sn = math.cos(a), math.sin(a); s0 = np.linspace(-12, 7, 30); z0 = float(ld(p[0]+3*c, p[1]+3*sn))-0.35
        def f(x, y, h, p=p, c=c, sn=sn, z0=z0):
            q = (x-p[0])*c+(y-p[1])*sn; v = -(x-p[0])*sn+(y-p[1])*c; ok = (np.abs(v) < 13) & (q > -34) & (q < 14)
            if not ok.any(): return h
            h = h.copy(); Q, V_ = q[ok], np.abs(v[ok]); w = (1-ss(V_, 3.2, 7.5))*ss(Q, -32, -14)*(1-ss(Q, 4.6, 6.0)); h[ok] = h[ok]*(1-w)+z0*w; h[ok] += 1.05*np.exp(-((Q-6.6)/1.7)**2)*(1-ss(V_, 4.5, 8))+0.6*np.exp(-((V_-6.2)/1.5)**2)*ss(Q, -12, -4)*(1-ss(Q, 4, 7)); return h
        ld.mods.append(f)
def exit_ramp(ld):
    """河谷出口：被老车辙压出来的缓坡，朝南偏东爬出去"""
    P = Path(RAMP); hz = None
    def f(x, y, h):
        nonlocal hz
        ok = (np.abs(x-RAMP[2][0]) < 160) & (np.abs(y-RAMP[2][1]) < 200)
        if not ok.any(): return h
        u, v, d = P.project(x[ok], y[ok], 16.0); g = np.isfinite(d); w = np.zeros(ok.sum()); w[g] = (1-ss(np.abs(v[g]), 3.4, 10))*ss(u[g], 2, 16)*(1-ss(u[g], P.L-22, P.L-4)); q = h[ok].copy()
        if hz is None: hz = (np.array([0, 24, 66, P.L]), None)
        z = np.interp(u, [0, 26, 74, P.L], [-3.9, -3.7, 1.5, 1.7]); h = h.copy(); h[ok] = q*(1-w)+z*w; return h
    ld.mods.append(f)
RAMP = [(-1312, 640), (-1352, 540), (-1378, 470), (-1392, 400), (-1390, 330), (-1372, 250), (-1335, 160), (-1270, 60), (-1180, -40)]
EARTH += [flank_pads, exit_ramp]

HIT102 = 54.72
def build():
    UN.clear(); EV.clear(); MSL.clear(); r3 = ROAD.p[::3]; n3 = ROAD.n[::3]; q3 = ss(ROAD.t[::3], 700, 1000); lane = [Path(r3), Path(r3+np.stack([n3[:, 1], -n3[:, 0]], 1)*(24.0*q3)[:, None])]; u1 = lane[0].near(188, 2012); rnd = np.random.RandomState(12); ridge = lambda x: (float(x), float(yc(x)), float(hc(x))+1.0)
    TINT = [(1, 1, 1, 0.1), (0.90, 0.93, 0.98, 0.35), (1.06, 1.03, 0.97, 0.0), (0.94, 0.96, 0.92, 0.6), (1.0, 0.95, 0.88, 0.25)]
    # ================ 我方
    def pad(A): return Path([posn(A, d) for d in np.linspace(-66, 4, 24)])
    def shift(A, B):
        """退下来以后往旁边挪到另一个口子"""
        q = posn(B, 0); sg = 1 if POS[B] > POS[A] else -1; X = POS[B]-POS[A]; y0 = float(yc(POS[A])); y1 = q[1]; m = min(13.0, abs(X)*0.3); return Path([(POS[A], y0-60), (POS[A]+0.3*sg, y0-54), (POS[A]+0.3*m*sg, y0-46.5), (POS[A]+m*sg, y0-42.5)]+([(POS[A]+X*f, y0-42.5+(y1-y0)*f-3*math.sin(f*math.pi)) for f in (0.35, 0.5, 0.65)] if abs(X) > 50 else [(POS[A]+X*0.5, y0-42.0+(y1-y0)*0.5)])+[(q[0]-m*sg, y1-42), (q[0]-0.3*m*sg, y1-37.5), (q[0]-0.4*sg, y1-30), (q[0], y1-22), (q[0], y1-12), (q[0], y1+2)])
    ui, uf = 66-24, 66-9.6
    # 第一排 101～104：T=0 开火；第二排 111～114：等对面的炮口都转向第一排，才从东边冒头
    P1 = [("103", "A1", "B1", 1, "P2", 58.0), ("104", "A2", "B2", 5, "R5", 60.0), ("102", "A3", None, 9, "R3", 0), ("101", "A4", "B4", 14, "R1", 33.2)]; P2 = [("111", "C1", "D1", 21, "R5", 0), ("112", "C2", "D2", 26, "R7", 0), ("113", "C3", "D3", 31, "B1", 0), ("114", "C4", "D4", 36, "R8", 0)]
    for num, A, B, sd, tg, up in P1:
        a = pad(A); k1, t1 = goto(-24.0+(sd % 4)*0.45, ui, uf, 3.0, 0.8, 1.1); k2, t2 = goto(TV+1.9+0.15*(sd % 3), uf, 6.0, 5.0, 2.2, 1.6); legs = [(-1e9, a, Drive(-24, ui, k1+k2))]; aims = [(-1e9, (0, 0.6), 1), (-20.0+0.6*(sd % 3), tg, 5.0)]
        if B: b = shift(A, B); ub = b.L-2-9.6; kd, td = goto(t2+1.0, 0, ub-20, 7.5, 1.4, 1.6); ke, te = goto(up, ub-20, ub, 3.0, 1.0, 1.2); legs.append((t2+0.5, b, Drive(t2, 0, kd+ke))); aims += [(t2+0.5, (0, 1.5), 2.0)]+([(36.0, "R2", 4.0)] if num == "101" else [])
        else: k3, t3 = goto(38.6, 6.0, uf, 5.6, 1.5, 1.8); d = legs[0][2]; d.__init__(d.T[0], d(d.T[0]), list(zip(d.T, d.v))+k3+[(HIT102, 0), (HIT102+1.0, -0.4), (HIT102+3.2, -2.1), (HIT102+4.4, -0.3), (HIT102+5.0, 0)]); aims += [(t3-4.5, "R4", 3.5)]      # 102 没换阵地，又从老地方冒头
        UN[num] = Unit(num, "99a", "blue", legs, aims, num=num, seed=sd, dead=(HIT102, "burn") if num == "102" else None)
    for i, (num, A, B, sd, tg, _) in enumerate(P2):
        a = pad(A); k1, t1 = goto(0.5+0.25*i, ui, uf, 3.2, 1.0, 1.2); k2, t2 = goto(11.7+0.2*(i % 3), uf, 6.0, 5.0, 2.2, 1.6); b = shift(A, B); ub = b.L-2-9.6; kd, td = goto(t2+1.0, 0, ub-14.4, 6.0, 1.3, 1.5); ke, te = goto(46.0+0.4*i, ub-14.4, ub, 3.2, 1.0, 1.2); kf, tf = goto(60.2+0.3*i, ub, ub-14.4, 5.0, 2.2, 1.6); kg = goto(84.0, ub-14.4, ub, 3.0, 1.0, 1.2)[0] if num == "114" else []
        UN[num] = Unit(num, "99a", "blue", [(-1e9, a, Drive(0.5, ui, k1+k2)), (t2+0.5, b, Drive(t2, 0, kd+ke+kf+kg))], [(-1e9, (0, 0.6), 1), (2.0+0.3*i, tg, 5.0), (t2+0.5, (0, 1.5), 2.0), (47.0, ("R10", "R8", "B3", "R11")[i], 6.0), (88.0, ridge(-300)[:2]+(30.0,), 6.0)], num=num, seed=sd, dead=(KAHIT, "burn") if num == "114" else None)
    # ================ 对方第一梯队：两路纵队，相隔二十来米，三十公里每小时往东
    V = 8.5; COLM = [("R1", "t90m", 0, 0), ("R2", "t90m", 54, 1), ("R3", "t90m", 106, 0), ("R4", "t90m", 162, 1), ("R5", "t90m", 214, 0), ("V6", "bmpt", 270, 1), ("P2", "pantsir", 318, 0), ("R7", "t90m", 366, 1), ("R8", "t90m", 414, 0), ("B1", "bmp2", 462, 1), ("B2", "bmp2", 506, 0), ("R9", "t90m", 556, 1), ("R10", "t90m", 604, 0), ("B3", "bmp2", 654, 1), ("B4", "bmp2", 700, 0), ("R11", "t90m", 752, 1), ("R12", "t90m", 800, 0)]
    DEAD = {"R1": (1.72, "cook"), "R3": (1.9, "burn"), "P2": (1.38, "blast"), "R5": (11.6, "burn"), "R7": (13.1, "cook"), "B1": (11.9, "burn"), "R8": (59.2, "burn"), "B3": (59.9, "cook")}
    STOP = {"R1": [(1.22, V), (1.72, 7.2), (3.6, 0)], "R3": [(1.28, V), (4.2, 0)], "P2": [(1.40, V), (4.6, 0)]}
    aim0 = {"R2": "101", "R4": "104", "V6": "103"}
    for i, (uid, kind, gap, ln) in enumerate(COLM):
        rd = lane[ln]; sd = i*3+20
        if uid in STOP: UN[uid] = Unit(uid, kind, "red", [(-1e9, rd, Drive(0.0, u1-gap, [(-600, V)]+STOP[uid]))], [(-1e9, (((-1)**i)*28 if kind != "pantsir" else 0, 1.0), 1)], seed=sd, tint=TINT[i % 5], dead=DEAD[uid]); continue
        # 挨打以后：刹车、拐下路、车头转向沙脊，后面的往前补成一条横队
        Tr = {"R2": 2.0, "R4": 2.3, "V6": 2.1}.get(uid, 2.4+0.12*i+rnd.uniform(-0.2, 0.2)); d = Drive(0.0, u1-gap, [(-600, V), (Tr, V), (Tr+1.2, 5.0), (Tr+9, 5.0)]); T2 = Tr+0.9; (x, y), a = rd.at(d(T2)); face = math.atan2(-y, 60.0*rnd.uniform(-1, 1)-x*0.25); turn = (a-face+math.pi) % (2*math.pi)-math.pi; R = 15.0; tail = {"R2": 26.0, "R4": 26.0, "V6": 26.0}.get(uid, float(np.clip(y-1995-rnd.uniform(0, 45), 12, 150))); A = a; pts = [(x-2.0*math.cos(a), y-2.0*math.sin(a)), (x, y)]
        for _ in range(12): A -= turn/12; pts.append((pts[-1][0]+math.cos(A)*R*abs(turn)/12, pts[-1][1]+math.sin(A)*R*abs(turn)/12))
        e = pts[-1]; pts += [(e[0]+math.cos(A)*tail*j/4, e[1]+math.sin(A)*tail*j/4) for j in range(1, 5)]; P = Path(pts); L = P.L-1.0; vv = 4.2 if tail < 40 else 6.5; k = [(T2, d.vel(T2)), (T2+1.2, vv)]; s0 = (k[0][1]+k[1][1])/2*1.2; tm = max(0.3, (L-2.0-s0-vv*vv/(2*1.9))/vv); k += [(T2+1.2+tm, vv), (T2+1.2+tm+vv/1.9, 0), (380, 0)]
        dead = DEAD.get(uid)
        if dead: k = [q for q in k if q[0] < dead[0]-0.4]+[(dead[0]-0.35, Drive(T2, 2.0, k).vel(dead[0]-0.35)), (dead[0]+1.6, 0)]
        ax = float(rnd.uniform(-110, 110)); sm_ = {"R2": 4.6, "R4": 5.1, "V6": 5.6}.get(uid, Tr+2.4+rnd.uniform(0, 1.6)); UN[uid] = Unit(uid, kind, "red", [(-1e9, rd, d), (T2, P, Drive(T2, 2.0, k))], [(-1e9, (((-1)**i)*28, 1.0), 1), (Tr+0.1, aim0.get(uid, ridge(ax)), 2.7), (9.0, ridge(105) if uid == "R2" else ridge(-35) if uid == "R4" else ridge(-105) if uid == "V6" else ridge(ax), 1.0)]+([(30.0, ridge(172), 3.0)] if uid == "R2" else [(14.0+rnd.uniform(0, 3), ridge(rnd.uniform(170, 440)), 4.0), (34.0, ridge(rnd.uniform(-180, 440)), 4.0)] if uid != "R4" else []), seed=sd, tint=TINT[i % 5], smoke=[sm_] if kind != "bmp2" else [], dead=dead)
    # ---- 山口东侧一块二十多米高的台地上的三辆：掩护纵队通过，越过烟墙也看得见沙脊
    for i, (uid, x, y, h) in enumerate((("O7", -190.0, 2721.0, -85), ("O8", -172.0, 2742.0, -86), ("O9", -240.0, 2731.0, -84))): a = rad(h); P = Path([(x-math.cos(a)*q, y-math.sin(a)*q) for q in np.linspace(30, -10, 9)]); UN[uid] = Unit(uid, "t90m", "red", [(-1e9, P, Drive(0, 30, [(0, 0), (1, 0)]))], [(-1e9, (0, 0), 1), (1.4, ("102", "104", "101")[i], 2.2), (9.5, ridge((35, -35, 105)[i]), 1.0)], seed=41+3*i, tint=TINT[(7+i) % 5], dead=((HELO, "cook"), (HELO+0.8, "burn"), (HELO+1.5, "cook"))[i])
    # ---- 第二辆防空车：藏在山口里，一直没露面
    P = Path([(-628, 2960), (-640, 2880), (-636, 2800), (-622, 2735), (-600, 2690), (-585, 2660), (-560, 2610), (-545, 2560)]); us = P.near(-600, 2690); k, t = goto(48, us-120, us, 6.0, 0.9, 1.0); k2, _ = goto(224.0, us, us+70, 6.0, 0.9, 1.6); UN["P1"] = Unit("P1", "pantsir", "red", [(-1e9, P, Drive(48, us-120, k+k2))], [(-1e9, (0, 0), 1), (150.0, "DRONE", 5.0)], seed=61, tint=(1, 0.98, 0.94, 0.2), dead=(233.0, "burn"))
    # ---- 第二梯队六辆：沿干河谷绕西。前两辆爬上出口被打掉，后面四辆堵在谷里
    w = Path(np.vstack([WADI.p[::6][(WADI.t[::6] > 120) & (WADI.t[::6] < WADI.near_u(-1300, 660))], RAMP])); uE = w.near(*Path(RAMP).at(69.0)[0]); TE = 317.6        # 第一辆爬到坡顶的时刻
    for i, (uid, kind) in enumerate((("F9", "t72b3"), ("F10", "t72b3"), ("F11", "t72b3"), ("F12", "bmp2"), ("F13", "t72b3"), ("F14", "bmp2"))): v = 10.0; UN[uid] = Unit(uid, kind, "red", [(-1e9, w, Drive(TE, uE-i*27.0, [(-50, v), (292, v), (300, 4.2), (324.3 if i < 2 else 319.0+0.4*i, 4.2), (326.6 if i < 2 else 321.5+0.4*i, 0)]+([(326.5, 0), (328.5, -1.3), (340.2, -1.3), (341.2, 0)] if i == 2 else [])))], [(-1e9, (((-1)**i)*20, 0.5), 1), (285, (18-10*i, 1.0), 3)], seed=70+i*3, tint=TINT[(i*2+1) % 5], dead={0: (324.6, "burn"), 1: (324.9, "cook"), 3: (336.9, "burn"), 4: (338.3, "cook")}.get(i))
    # ================ 我方侧翼：103、104 沿沙脊背面往西
    for num, B, Fk, T0 in (("104", "B2", "F1", 148.0), ("103", "B1", "F2", 155.0)):
        u = UN[num]; f = fpos(Fk); a = fdir(Fk); c, sn = math.cos(a), math.sin(a); cur = u.legs[-1]; ub = cur[1].L-2-9.6; kb, tb = goto(T0, ub, ub-22, 4.6, 2.0, 1.6); cur[2].__init__(cur[2].T[0], cur[2](cur[2].T[0]), list(zip(cur[2].T, cur[2].v))+kb); (x0, y0), h0 = cur[1].at(ub-22); ln_ = lambda x, d: (x, float(yc(x))+d)
        pts = [(x0, y0), (x0-0.4, y0+5), (x0-5, y0+10.5), (x0-15, y0+11.5)]+[ln_(x, -33-6*math.sin((x0-x)/40)) for x in np.arange(x0-45, f[0]+75, -36)]+[(f[0]-c*46+4, f[1]-sn*46-3), (f[0]-c*30, f[1]-sn*30), (f[0]-c*16, f[1]-sn*16), (f[0], f[1]), (f[0]+c*3, f[1]+sn*3)]; q = Path(pts); kq, tq = goto(tb+0.6, 0, q.L-3, 10.5, 1.5, 1.5); u.legs.append((tb+0.4, q, Drive(tb, 0, kq))); u.aims += [(tb, (0, 1.5), 1.0), (tq-6.0, (EXIT[0], EXIT[1], 1.2), 4.0), (308.0, "F10" if num == "103" else "F9", 3.0)]; u.arr = tq
    # ---- 防空车：藏在沙海里，雷达一直关着；打完马上走
    for uid, x0, y0, h0 in (("H1", 100.0, -292.0, 100.0), ("H2", -330.0, -300.0, 60.0)):
        a = rad(h0); P = Path([(x0-math.cos(a)*8, y0-math.sin(a)*8), (x0, y0), (x0+6, y0+12), (x0+22, y0+22), (x0+50, y0+26), (x0+90, y0+20), (x0+150, y0+14), (x0+220, y0+16)]); kq, _ = goto(106.4, 8.0, P.L-20, 9.0, 1.3, 1.4); UN[uid] = Unit(uid, "hq17", "blue", [(-1e9, P, Drive(106.4, 8.0, kq if uid == "H1" else [(0, 0), (1, 0)]))], [(-1e9, (0, 0), 1), (96.4, "KA1", 2.2), (106.0, (0, 0), 2.5)] if uid == "H1" else [(-1e9, (0, 0), 1)], seed=81 if uid == "H1" else 85)
    # ---- 藏了全程的坦克连 + 步战车：从沙脊东头绕出来，先两路纵队，上了湖面展开成横队
    base = Path([(1015, -470), (1000, -330), (975, -190), (940, -30), (890, 170), (800, 440), (690, 720), (570, 1000), (450, 1270), (350, 1500), (270, 1700)]); bu = np.arange(0, base.L, 6.0); bp = np.array([base.at(u)[0] for u in bu]); ba = np.array([base.at(u)[1] for u in bu]); nr = np.stack([-np.sin(ba), np.cos(ba)], 1); u0 = base.near(905, 110); ctr = Drive(364.0, u0, [(300, 0), (306, 11.5), (452, 11.5), (460, 0)]); TS = np.arange(299.0, 466.0, 0.5)
    # 纵队里谁排第几、在左在右（sl）是算出来的：展开成横队时路线不能交叉，任何两辆始终隔着十五米以上（原来同一对左右要对换，会从对方身上开过去）
    for i in range(12):
        tank = i < 8; j = i if tank else i-8; sp = (j-3.5)*52.0 if tank else (j-1.5)*104.0; sl = (1, 0, 5, 7, 6, 3, 4, 2)[j] if tank else (3, 1, 0, 2)[j]; co = (-1 if sl % 2 else 1)*9.0; of = co+(sp-co)*ss(bu, u0+20, u0+290); pt = bp+nr*of[:, None]; P = Path(pt); own = np.r_[0, np.cumsum(np.linalg.norm(np.diff(pt, axis=0), axis=1))]; own = own*P.L/own[-1]; lag0 = 27.0*(sl//2)+(0 if tank else 122.0); lag1 = (abs(j-3.4)*7.0) if tank else 128.0+abs(j-1.5)*9
        st = np.array([ctr(T) for T in TS]); kk = ss(st, u0+20, u0+330); q = st-(lag0*(1-kk)+lag1*kk); arc = np.interp(q, bu, own); lo_ = q < 0; arc[lo_] = q[lo_]; v = np.gradient(arc, TS); uid = f"C{j+1}" if tank else f"I{j+1}"
        UN[uid] = Unit(uid, "99a" if tank else "zbd04g", "blue", [(-1e9, P, Drive(364.0, float(np.interp(364.0, TS, arc)), [(299.0, 0.0)]+list(zip(TS[1:], v[1:]))))], [(-1e9, (((-1)**i)*14, 1.0), 1), (376+0.4*j, ("R12", "R9", "B2", "R10", "R12", "R9", "R10", "B2")[j] if tank else (0, 1.0), 6.0)], num=str(201+j) if tank else None, seed=101+i*3)
    # ================ 侦察、直升机
    P = Path([(-560, 2480), (-470, 2200), (-390, 1800), (-300, 1350), (-190, 950), (-20, 690), (240, 600), (560, 640), (900, 820), (1500, 1200)]); uk = P.near(-20, 690)
    for i in range(3): UN[f"K{i+1}"] = Unit(f"K{i+1}", "brdm2", "red", [(-1e9, P, Drive(-332.0, uk-i*46.0, [(-600, 10.5), (-200, 10.5)]))], [(-1e9, (-(62, 48, 70)[i], 1.0), 1), (-338.0+2.2*i, (-(96, 82, 104)[i], 1.0), 4.0), (-328.0+i, (-(70, 58, 84)[i], 0.6), 4.0)], seed=121+i*3, tint=TINT[(i*2) % 5])
    UN["DRONE"] = Drone(); UN["KA1"] = Ka(0); UN["KA2"] = Ka(1)
    for i in range(4): UN[f"Z{i+1}"] = Heli(i)
    # ================ 开火
    fire(TV+0.00, "101", "R1", "cook", off=(1.55, -0.3, 1.05)); fire(TV+0.07, "102", "R3", "burn", off=(1.6, -1.9, 0.95)); fire(TV+0.15, "104", "R5", "sand", off=(4.2, 9.5, -0.2)); fire(TV+0.05, "103", "P2", "cook", off=(1.4, -1.6, 2.2))
    fire(6.6, "O7", ridge(35), "sand", off=(0.8, -0.4, -1.15)); fire(7.3, "O8", ridge(-35), "sand", off=(-1.4, -0.3, -1.2)); fire(7.9, "O9", ridge(105), "sand", off=(1.0, -0.2, -1.3)); fire(9.9, "R2", ridge(105), "sand", off=(1.2, -0.2, -1.5)); fire(10.8, "R4", ridge(-35), "sand", off=(3.0, 0.3, -2.4)); fire(15.6, "O8", ridge(-105), "sand", off=(0.4, -0.3, -1.2)); fire(16.4, "O7", ridge(215), "sand", off=(-0.7, -0.3, -1.1))
    for i, (n_, T, tg, res, off) in enumerate((("111", 9.9, "R5", "burn", (1.5, 0.6, 0.95)), ("112", 10.15, "R7", "cook", (1.4, -0.8, 1.0)), ("113", 10.35, "B1", "burn", (1.2, 0.4, 1.0)), ("114", 10.55, "R8", "sand", (-5.0, 7.0, -0.2)), ("111", 57.0, "R10", "era", (0.5, 1.6, 1.85)), ("112", 57.35, "R8", "burn", (0.1, 1.2, 1.5)), ("113", 57.9, "B3", "cook", (0.3, 1.5, 1.2)), ("114", 58.3, "R11", "sand", (3.5, 9.0, -0.3)))): fire(T, n_, tg, res, off=off)
    # 对方其余的车朝沙沿上的尘土还击：打的都是几秒以前的位置
    live = [u for u in ("R4", "R9", "R10", "R11", "R12", "R8", "V6x", "O9", "O7", "O8") if u in UN]; T = 12.6
    while T < 63.0:
        u = live[rnd.randint(len(live))]; dd = UN[u].dead
        if (dd is None or T < dd[0]-1) and all(abs(T-e["T"]) > 8.2 for e in UN[u].fires) and not (45.5 < T < 55.8 and u in ("O7",)): x = rnd.choice([-172, -105, -35, 105, 215, 285, 355, 425])+rnd.uniform(-22, 22); fire(T, u, ridge(x), "sand" if rnd.rand() < 0.8 else "over", off=(0, -0.3, -1.3-rnd.uniform(0, 1.2)))
        T += rnd.uniform(0.9, 2.3)
    # 对峙：101 从新口子正面打 R2，爆反挡住；R2 回敬一发打在沙沿上；102 又从老地方冒头，被山口那辆打中
    fire(46.4, "101", "R2", "era", off=(0.62, 1.55, 1.92)); fire(49.3, "R2", ridge(172), "sand", off=(-0.9, -0.3, -1.25)); fire(HIT102-1.80, "O7", "102", "burn", off=(-1.05, 1.0, 2.0), flight=1.80)
    # 河谷出口：两辆都露出侧面才开火
    fire(324.05, "103", "F10", "cook", off=(-1.5, -0.6, 1.0)); fire(324.12, "104", "F9", "burn", off=(-1.5, -1.8, 0.9))
    # 掩护没了：对方掉头撤，坦克连从东边压上来，101 也重新上沙沿
    def back(uid, T0, v=8.8, stop=None):
        u = UN[uid]; (x, y), a = u.leg(300)[1].at(u.u(300)); pts = [(x-1.5*math.cos(a), y-1.5*math.sin(a)), (x, y)]; A = a; R = 11.0
        for _ in range(12): A -= rad(112)/12; pts.append((pts[-1][0]+math.cos(A)*R*rad(112)/12, pts[-1][1]+math.sin(A)*R*rad(112)/12))
        qx = pts[-1][0]; ur = [q for q in lane[0].p[::120][::-1] if q[0] < qx-45 and q[1] < 2640]; o = {"R2": 14.0, "R4": -7.0, "V6": 6.0}.get(uid, float(rnd.uniform(-26, 26))); pts += [(q[0], q[1]+o*min(1, (2640-q[1])/300)) for q in ur]; P = Path(pts); k = [(T0, 0), (T0+3.0, 4.0), (T0+7.0, 4.6), (T0+11, v), (T0+400, v)]
        if stop: vs = Drive(T0, 1.5, k).vel(stop); k = [q for q in k if q[0] < stop]+[(stop, vs), (stop+2.8, 0)]
        u.legs.append((T0, P, Drive(T0, 1.5, k))); u.aims += [(T0+7.5, (172, 1.0), 4.0)] if u.kind in ("t90m",) else [(T0+4.0, (118, 0.6), 3.5)]
    for uid, T0, st in (("R2", 368.0, None), ("R4", 369.5, 398.55), ("V6", 367.5, None), ("R9", 371.0, 402.4), ("R10", 376.5, 400.1), ("R11", 370.0, None), ("R12", 377.5, 403.3), ("B2", 372.0, 401.2), ("B4", 368.5, None)): back(uid, T0, stop=st)
    for uid, dd in (("R4", (398.60, "cook")), ("R9", (404.2, "cook")), ("R10", (400.6, "burn")), ("R12", (403.9, "burn")), ("B2", (401.7, "burn"))): UN[uid].dead = dd
    fire(397.25, "101", "R4", "cook", off=(0.3, -3.2, 1.2))
    for i, (n_, T, tg, res) in enumerate((("C4", 398.9, "R10", "burn"), ("C3", 400.0, "B2", "burn"), ("C2", 401.2, "R9", "cook"), ("C5", 402.2, "R12", "burn"), ("C6", 403.2, "R11", "sand"), ("C7", 404.6, "R2", "sand"), ("C1", 405.6, "V6", "sand"))): fire(T, n_, tg, res, off=(-1.2, -2.2, 1.1) if res != "sand" else (3.0, -7.0, -0.2))
    SAM[:] = [176.0, 177.1]; ARTY[:] = [(230.4, -655, 2745, 1.0), (231.2, -540, 2640, 1.0), (231.9, -625, 2660, 1.1), (232.55, -575, 2716, 1.0), (233.0, -592, 2672, 1.15), (233.9, -640, 2700, 1.0), (234.7, -560, 2690, 1.0)]
    r = np.random.RandomState(3)      # 对方炮兵覆盖沙脊（打的是空阵地）、打防空车刚离开的位置；我方炮兵打困在河谷里的
    ARTY.extend([(33.0+0.42*i+r.uniform(-0.15, 0.15), x, float(yc(x))+r.uniform(-24, 9), 1.0) for i, x in enumerate((-150, -96, -20, 48, 90, 160, 205, 262, 300, 352, 398, 440))]); ARTY.extend([(119.4+0.8*i, 100+dx, -292+dy, 1.0) for i, (dx, dy) in enumerate(((22, 18), (-9, -4), (6, 9), (-16, 14), (3, -9)))]); wp = lambda uid, dv: UN[uid].pos(334)[:2]+np.array(dv); ARTY.extend([(334.6+0.62*i, *wp(u, dv), 0.95) for i, (u, dv) in enumerate((("F14", (6, 9)), ("F12", (-5, -7)), ("F13", (7, 3)), ("F12", (2, 1)), ("F14", (-4, 2)), ("F13", (-6, -9)), ("F13", (1, 0)), ("F11", (6, 14))))]); return UN
KAHIT = 100.9; KAFIRE = 95.1; HQ = [99.6, 100.7]; KADOWN = 104.6; HQ2 = (106.45, (-1696.0, 2442.0))        # 武装直升机开火、打中 114；防空车两发；打下来
class Ka:
    """卡-52：贴着西边石山飞出来，悬停发射。i=0 长机（被打下来），i=1 看见导弹就转头钻回山后"""
    def __init__(s, i):
        from scipy.interpolate import CubicSpline
        s.i = i; s.K = dict(half=(3.3, 8.0, 5.0)); s.dead = None; K = [(60, (-2350, 3050, 62)), (72, (-2050, 2700, 36)), (82, (-1700, 2330, 21)), (87.5, (-1548, 2130, 30)), (91.5, (-1492, 2054, 88)), (94, (-1484, 2044, 97)), (110, (-1476, 2036, 99))] if i == 0 else [(60, (-2440, 2990, 70)), (72, (-2130, 2640, 42)), (82, (-1770, 2260, 26)), (89, (-1612, 2042, 34)), (96, (-1566, 1992, 90)), (102.5, (-1560, 1986, 94)), (107, (-1640, 2060, 62)), (113, (-1900, 2380, 38)), (123, (-2350, 2900, 60))]      # 贴地飞的时候红旗看不见它；要瞄沙脊就得升到九十米以上
        s.c = CubicSpline([k[0] for k in K], np.array([k[1] for k in K], float), bc_type="clamped")
    def p(s, T): return s.c(np.clip(T, 60, 123 if s.i else 110))+np.array([0, 0, 0.4*wob(T, 51+s.i, 0.3)])
    def pose(s, T):
        if s.i == 0 and T > KADOWN: return s.fall(T)
        d = 0.3; a, b, c = s.p(T-d), s.p(T), s.p(T+d); v = (c-a)/(2*d); ac = (c-2*b+a)/(d*d); f = math.hypot(v[0], v[1]); tgt = math.atan2(-b[1], 420-b[0]); h = math.atan2(v[1], v[0]) if f > 0.5 else tgt; k = sm(f, 5, 24); dh = (h-tgt+math.pi) % (2*math.pi)-math.pi; hh = tgt+dh*k; e = np.array([math.cos(hh), math.sin(hh)]); fw = float(ac[:2]@e); lat = float(ac[0]*-e[1]+ac[1]*e[0]); return tr(*b)@rz(hh-math.pi/2+rad(1.0)*wob(T, 61+s.i, 0.3))@ry(-max(-0.5, min(0.5, lat/9.8)))@rx(-max(-0.4, min(0.4, fw/9.8*0.9))-rad(7)*sm(f, 5, 45))@tr(0, 0, -2.4)
    def parts(s):
        """导弹在右后方炸开：尾梁炸断，上旋翼没了压着它的重量，先往上窜再歪着飞走；下旋翼还在转，机身就反着打转"""
        M = s.pose(KADOWN-1e-3); d = M[:3, 3]-UN["H1"].pos(KADOWN); d[2] = 0; d /= np.linalg.norm(d); T1 = KADOWN+0.22; H = s.fall(T1); v1 = (s.fall(T1)[:3, 3]-s.fall(T1-0.04)[:3, 3])/0.04; q0 = ap(H, (0, 1.66, 3.32)); w = -2*math.pi*5.1; v = v1+H[:3, 2]*11.0+d*3.0; ax = np.cross(H[:3, 2], d+M[:3, 0]*0.7); kd = 0.45
        def rotor(T): t = max(0.0, T-T1); e = (1-math.exp(-kd*t))/kd; q = q0+v*e-np.array([0, 0, 8.0])*(t-e)/kd; return tr(*q)@rot(ax, 0.9*t+0.55*t*t)@M_rot(H)@rz(w*T1+w*(1-math.exp(-0.7*t))/0.7)
        return {"tail": (shard(M, (0, -5.3, 2.0), d*6.0+np.array([0, 0, 4.5])-M[:3, 1]*3.0, M[:3, 0]*0.9+M[:3, 2]*0.6, 3.6, KADOWN, 0.18), KADOWN), "rotor2": (rotor, T1)}
    def fall(s, T): t = T-KADOWN; M = s.pose(KADOWN-1e-3); g = float(land()(M[0, 3], M[1, 3])); z = max(g+0.4, M[2, 3]-3.7*t*t-1.0*t); t = min(t, 4.9); return tr(M[0, 3]+4.5*t, M[1, 3]-2.0*t, z)@M_rot(M)@rz(1.9*t*min(1, t))@ry(-0.30*min(t, 2.6))@rx(-0.20*min(t, 2.8))
    def hull(s, T): return s.pose(T)
SAM = []; ARTY = []; HELO = 360.0; DRHIT = 179.15; ZF = [350.55, 351.15, 351.7]; OVD = ("O7", "O8", "O9")        # 直-10 三枚：发射时刻、打谁
BURST = ((378.3, 379.3), (380.1, 381.0), (383.0, 384.2))        # BMPT 掩护撤退的点射
WALLS = [(4.9, 78.0, 1976.0, 1.35, 0, 1), (6.3, -150.0, 1972.0, 1.15, 90, 1), (7.9, -330.0, 1990.0, 1.25, 200, 1), (61.0, -585.0, 2400.0, 1.55, 40, 2), (62.6, -430.0, 2290.0, 1.35, 260, 2), (64.4, -300.0, 2215.0, 1.2, 330, 2)]        # 烟墙：起烟时刻、中心、比例、错开多少帧、哪一批。第一批是各车自己放的，半分钟开始散；第二批是炮兵打的烟幕弹，挡住沙脊朝河谷看的视线
class Heli:
    """直-10：贴着沙海从南边来，抬头减速八秒（半个多 g，再急就不像直升机了），躲在沙脊后面悬停发射。i=0 长机"""
    def __init__(s, i): s.i = i; s.K = dict(half=(3.2, 7.4, 4.0)); s.dead = None
    def p(s, T):
        i = s.i; t = T-(346.0+i*1.1); X = (392.0, 470.0, 556.0, 640.0)[i]; y1 = (-96.0, -118.0, -104.0, -128.0)[i]; D = 46.0*max(0.0, -t-8.0)+(23.0*(min(max(-t, 0), 8.0))**2/8.0 if t < 0 else 0.0); y = y1-D; g = 7.0; z0 = 25.5+1.6*i; far = sm(D, 20, 260); z = z0+far*(s.gh(X-0.22*D, y)+11.0+2.0*i-z0); return np.array([X-0.22*D, y, z+0.35*wob(T, 11+i, 0.35)])
    def gh(s, x, y):
        """前后一百米里最高的地面：平滑地跟着沙丘起伏，不会忽上忽下"""
        k = np.arange(-120, 121, 12.0); h = land()(x+0.22*k, y+k); w = np.exp(-(k/70.0)**2); return float((h*w).sum()/w.sum())*0.6+float(h.max())*0.4
    def pose(s, T):
        d = 0.25; a, b, c = s.p(T-d), s.p(T), s.p(T+d); v = (c-a)/(2*d); ac = (c-2*b+a)/(d*d); f = math.hypot(v[0], v[1]); h = math.atan2(v[1], v[0]) if f > 6 else None; tgt = math.atan2(2724-b[1], -197-b[0]); k = sm(f, 4, 26); h0 = math.atan2(1.0, 0.22); hh = tgt*(1-k)+h0*k; pit = rad(-9)*sm(f, 5, 45)-math.atan2(ac[1], 9.8)*0.9; return tr(*b)@rz(hh-math.pi/2+rad(1.2)*wob(T, 21+s.i, 0.3))@rx(max(-0.35, min(0.35, pit))+rad(0.8)*wob(T, 31+s.i, 0.4))@ry(rad(1.5)*wob(T, 41+s.i, 0.35))@tr(0, 0, -2.0)
    def hull(s, T): return s.pose(T)
_toss = {}
def rot(ax, a): x, y, z = np.asarray(ax, float)/np.linalg.norm(ax); K = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]]); M = np.eye(4); M[:3, :3] = np.eye(3)+math.sin(a)*K+(1-math.cos(a))*K@K; return M
def shard(M0, c, v, ax, w, T0, kd=0.2, yaw=0.0):
    """从机体上断开的一大块：带着当时的速度，绕自己的重心翻着掉；kd 空气阻力（大片的机翼掉得慢）。M0 断开那一刻机体的姿态，c 这块的重心（机体坐标）"""
    c = np.asarray(c, float); v = np.asarray(v, float); q0 = M0[:3, :3]@c+M0[:3, 3]
    def f(T): t = max(0.0, T-T0); e = (1-math.exp(-kd*t))/kd; q = q0+v*e-np.array([0, 0, 9.8])*(t-e)/kd; M = tr(*q)@rz(yaw*t)@rot(ax, w*(t-(1-math.exp(-7*t))/7))@M_rot(M0); M[:3, 3] = q-M[:3, :3]@c; return M
    return f
def tossdata(u):
    """炮塔怎么飞出去的：带着坦克当时的速度，被弹药的气浪顶起来，绕重心翻，落地弹一下、滑一段"""
    if u.uid not in _toss:
        T0 = u.dead[0]; P0 = u.pose(T0); M0 = P0["turret"].copy(); H = P0["hull"]; r = np.random.RandomState(u.seed*7+3); small = u.kind in ("bmp2", "zbd04g", "brdm2"); a = r.uniform(0, 2*math.pi); sd = r.uniform(1.0, 2.4); up = r.uniform(15.5, 18.5) if small else r.uniform(14.2, 17.4)
        v = H[:3, 1]*u.v(T0)*0.95+np.array([sd*math.cos(a), sd*math.sin(a), 0]); v[2] = up; c = np.array([0.0, 0.25, 0.45]); q0 = M0[:3, :3]@c+M0[:3, 3]; tl = 3.0
        for _ in range(4): zf = float(land()(q0[0]+v[0]*tl, q0[1]+v[1]*tl))+0.52; tl = (up+math.sqrt(up*up+2*9.8*(q0[2]-zf)))/9.8
        b = r.uniform(-0.5, 0.5); ax = M0[:3, 0]*math.cos(b)+M0[:3, 1]*math.sin(b); ax[2] = 0; ax /= np.linalg.norm(ax); _toss[u.uid] = dict(T0=T0, M0=M0, v=v, c=c, q0=q0, zf=zf, tl=tl, ax=ax, turn=(4.94 if small else 2.94)*math.pi*r.choice((-1, 1)), yaw=r.uniform(-0.5, 0.5), at=np.array([q0[0]+v[0]*tl, q0[1]+v[1]*tl, zf-0.52]))
    return _toss[u.uid]
def toss(u, T):
    d = tossdata(u); t = max(0.0, T-d["T0"]); tl = d["tl"]; f = min(t, tl); q = d["q0"]+d["v"]*f-np.array([0, 0, 4.9*f*f]); g = d["turn"]*f/tl
    if t > tl: e = t-tl; q = q+np.array([*d["v"][:2], 0])*0.26*(1-math.exp(-e/0.26)); q[2] = max(float(land()(q[0], q[1]))+0.52, 0)+max(0.0, 1.9*e-4.9*e*e)*(e < 0.39); g += 0.11*math.exp(-3.0*e)*math.sin(12*e)
    x, y, z = d["ax"]; K = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]]); A = np.eye(3)+math.sin(g)*K+(1-math.cos(g))*K@K; M = np.eye(4); M[:3, :3] = A@rz(d["yaw"]*f)[:3, :3]@d["M0"][:3, :3]; M[:3, 3] = q-M[:3, :3]@d["c"]; return M

class Drone:
    """侦察机：平直飞过来，到了我方沙海上空再绕圈，远远看着山口；对面走进河谷以后要往北靠近才看得见谷底，进了防空车的射程"""
    def __init__(s): s.dead = None; s.K = dict(half=(8.8, 5.5, 3)); from scipy.interpolate import CubicSpline; R = 700.0; w = 46.0/R; T = list(np.arange(-220, 61, 6.0)); cir = lambda t: np.array([-150+R*math.cos(rad(205)-w*(t+150)), -2300+R*math.sin(rad(205)-w*(t+150)), 1300.0]); v0 = (cir(-141.9)-cir(-142.1))/0.2; P = [tuple(cir(t) if t >= -142 else cir(-142)+v0*(t+142)) for t in T]; Q = [(100.0, (-560, -1500, 1270)), (120.0, (-760, -720, 1250)), (136.0, (-900, -20, 1250)), (150.0, (-985, 610, 1250)), (166.0, (-960, 1330, 1250)), (180.0, (-640, 1800, 1250)), (200.0, (-60, 2300, 1250))]; x = T[-1]; p1 = np.array(P[-1]); T += [t for t, _ in Q]; P += [q for _, q in Q]; s.c = CubicSpline(T, np.array(P, float))
    def ev(s, T):
        """发现导弹急转：坡度压多少就真的转出去多少（光歪身子不拐弯，看着就假）。返回 位移、速度、侧向加速度"""
        t = T-177.4
        if t <= 0: return np.zeros(3), np.zeros(3), 0.0
        if not hasattr(s, "_e"): q = np.linspace(0, 2.4, 481); f = np.array([rad(52)*sm(x, 0, 0.95) for x in q]); al = 9.8*np.tan(f); v = np.cumsum(al)*0.005; s._e = (q, al, v, np.cumsum(v)*0.005, s.c(177.4, 1))
        q, al, v, y, v0 = s._e; n = np.array([-v0[1], v0[0], 0])/np.hypot(*v0[:2]); k = v0/np.linalg.norm(v0); vy = np.interp(t, q, v); sp = np.linalg.norm(v0); return n*np.interp(t, q, y)-k*(vy*vy/(2*sp))*t*0.33, n*vy-k*vy*vy/(2*sp), float(np.interp(t, q, al))
    def p(s, T): return s.c(T)+s.ev(T)[0]
    def pose(s, T):
        if T > DRHIT: return s.fall(T)
        e = s.ev(T); v = s.c(T, 1)+e[1]; a = s.c(T, 2); h = math.atan2(v[1], v[0]); sp = np.linalg.norm(v); lat = (-v[1]*a[0]+v[0]*a[1])/max(sp, 1)+e[2]; bank = -math.atan2(lat, 9.8)
        return tr(*s.p(T))@rz(h-math.pi/2)@ry(bank)@rx(math.atan2(v[2], sp)+rad(1.0+2.5*min(1.0, e[2]/12.0)))
    def parts(s):
        """左翼从根上断掉：轻、面积大，自己打着转慢慢飘；剩下的机身只有右翼还有升力，越滚越快地栽下去"""
        M = s.pose(DRHIT-1e-4); v = s.c(DRHIT, 1)+s.ev(DRHIT)[1]; return {"wing": (shard(M, (-5.8, 0.4, 1.4), v*0.85+np.array([0, 0, 7.0])-M[:3, 0]*4.0, M[:3, 0]+M[:3, 1]*0.12, 8.5, DRHIT, 0.75, 1.3), DRHIT)}
    def fall(s, T): t = T-DRHIT; M = s.pose(DRHIT-1e-4); v = (s.c(DRHIT, 1)+s.ev(DRHIT)[1])*0.75; k = 0.22; q = (1-math.exp(-k*t))/k; p = M[:3, 3]+v*q+np.array([0, 0, -4.9*t*t/(1+0.10*t)]); return tr(*p)@M_rot(M)@ry(-1.6*t-1.25*t*t)@rx(-0.50*t)
    def hull(s, T): return s.pose(T)
def radar(u, T):
    """搜索雷达转到哪：P2 行军时一直开着；P1 藏着不开，要打侦察机才开；红旗-17 直升机升起来才开，打完就关"""
    on, off = {"P2": (-1e4, u.dead[0] if u.dead else 1e9), "P1": (171.5, 233.0), "H1": (97.2, 105.4)}.get(u.uid, (1e8, 1e9)); w = 2*math.pi*(0.55 if u.kind == "pantsir" else 0.95); t = min(max(T, on), off)-on; up = 1.1; return 0.6+w*(t-up*(1-math.exp(-t/up)))
def M_rot(M): q = np.eye(4); q[:3, :3] = M[:3, :3]; return q
def near_u(s, x, y): return float(s.t[int(np.argmin(np.hypot(s.p[:, 0]-x, s.p[:, 1]-y)))])
Poly.near_u = near_u

def los(a, b, n=400, skip=3.0):
    """a 看得见 b 吗：返回视线离地最小高度（米）"""
    a, b = np.asarray(a, float), np.asarray(b, float); L = np.linalg.norm(b-a); t = np.linspace(skip/L, 1-skip/L, n); p = a+(b-a)*t[:, None]; h = land()(p[:, 0], p[:, 1]); i = int(np.argmin(p[:, 2]-h)); return float((p[:, 2]-h)[i]), float(t[i]*L)

if __name__ == "__main__":
    import cv2, time
    t0 = time.time(); build(); finish(); print("建好", round(time.time()-t0, 1), "秒")
    if sys.argv[1] == "check":
        for e in EV: g = los(e["muz"], e["hit"], skip=6.0); y, p = UN[e["who"]].aim(e["T"]); print(f"T{e['T']:+7.2f} {e['who']:>4} → {e['at'] if isinstance(e['at'], str) else '沙沿':<4} {e['res']:<5} 射距 {e['range']:.0f} 米 飞 {e['Th']-e['T']:.2f} 秒；视线最低离地 {g[0]:.2f} 米（{g[1]:.0f} 米处）；炮塔 {math.degrees(y):+.1f}° 炮 {math.degrees(p):+.2f}°")
        for u in ("101", "102", "103", "104"): h = [(T, UN[u].pos(T, 0)) for T in (-30, -10, 0, 8, 30, 60, 150, 215)]; print(u, [f"T{T} ({p[0]:.0f},{p[1]:.1f},{p[2]:.1f})" for T, p in h])
        for u in ("R1", "R2", "R3", "R4", "R5", "V6", "O7", "O8", "P1", "F9", "F10", "F11"): h = [(T, UN[u].pos(T, 0)) for T in (-60, 0, 10, 60, 230, 325)]; print(u, [f"T{T} ({p[0]:.0f},{p[1]:.0f},{p[2]:.1f})" for T, p in h])
        print("到侧翼阵地", UN["104"].arr, UN["103"].arr)
    if sys.argv[1] == "map":
        W = 1500; x0, x1, y0, y1 = -2300, 1500, -700, 3200; im, z = shade(land(), x0, x1, y0, y1, W); im = (im[..., ::-1]*255).astype(np.uint8).copy(); P = lambda p: (int((p[0]-x0)/(x1-x0)*W), int((y1-p[1])/(y1-y0)*im.shape[0]))
        for k, u in UN.items():
            if not hasattr(u, "legs"): continue
            c = (230, 120, 30) if u.side == "blue" else (40, 40, 220); q = [P(u.pos(T)) for T in np.arange(-340 if k[0] == "K" and k[1:].isdigit() else -60, 460, 3.0)]; cv2.polylines(im, [np.array(q, np.int32)], False, c, 2, cv2.LINE_AA)
            for T in (0, 60, 200, 325): cv2.circle(im, P(u.pos(T)), 4, c, -1, cv2.LINE_AA)
        for e in EV: cv2.line(im, P(e["muz"]), P(e["hit"]), (0, 220, 255) if UN[e["who"]].side == "blue" else (60, 90, 255), 1, cv2.LINE_AA)
        cv2.imwrite(sys.argv[2], im, [1, 90])
