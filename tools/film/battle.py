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
            if 0 < t < 1.6: o += rad(-0.8)*math.exp(-t/0.22)*math.sin(t*21)
        return o
    def hull(s, T):
        G = [s.gnd(T-d) for d in (0, 0.07, 0.15, 0.24)]; w = np.array([0.36, 0.29, 0.21, 0.14]); g = np.array([q[3:] for q in G]); z0, py, r_ = (g*w[:, None]).sum(0); z0 = G[0][3]*0.6+z0*0.4; v = s.v(T); ac = (s.v(T+0.12)-s.v(T-0.12))/0.24; f = min(1.0, abs(v)/8); t = T % 1000
        pitch = math.atan(py)+rad(np.clip(ac*0.55, -2.4, 2.4))+rad(0.55*f*wob(t, s.seed+1, 1.3))+s.kick(T); roll = math.atan(r_)+rad(0.45*f*wob(t, s.seed+2, 1.1)); z = z0+0.02*f*wob(t, s.seed+3, 1.7)-0.03; x, y, a = G[0][:3]
        if s.dead and T > s.dead[0]: k = 1-math.exp(-(T-s.dead[0])/0.5); z -= 0.10*k; roll += rad(1.6)*k*(1 if s.seed % 2 else -1)
        return tr(x, y, z)@rz(a-math.pi/2)@tr(0, 0, 0.55)@rx(pitch)@ry(-roll)@tr(0, 0, -0.55)
    def _want(s, tgt, T, M):
        if tgt is None: return 0.0, rad(1.0)
        if isinstance(tgt, str): tgt = ap(UN[tgt].hull(T), (0, 0, 1.55))
        tgt = np.asarray(tgt, float)
        if len(tgt) == 2: return rad(tgt[0]), rad(tgt[1])
        p = ap(M, s.K["gun"]); d = M[:3, :3].T@(tgt-p); return math.atan2(-d[0], d[1]), math.atan2(d[2], math.hypot(d[0], d[1]))
    def aim(s, T, M=None):
        """炮塔偏航、炮的俯仰（相对车体，弧度）"""
        if s.dead and T > s.dead[0]: T0 = s.dead[0]; y, p = s.aim(T0-1e-3); k = 1-math.exp(-(T-T0)/0.35); return y, p*(1-k)+rad(-2.2)*k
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
    UN.clear(); EV.clear(); road = Path(ROAD.p[::3]); nn_ = ROAD.n[::3]; road2 = Path(ROAD.p[::3]+np.stack([nn_[:, 1], -nn_[:, 0]], 1)*(11.0*ss(ROAD.t[::3], 760, 1000))[:, None]); u1 = road.near(188, 2012); lane_ = lambda uid: road2 if uid in ("R2", "R4", "V6") else road
    # ---- 我方四辆 99A：主阵地 A，预备阵地 B，侧翼 F。101 在最东，103 在最西
    def blue(num, A, B, seed, stay=False, F=None, up2=38.0):
        a = Path([posn(A, d) for d in np.linspace(-66, 4, 24)]); ui = 66-24; uf = 66-9.6; k1, t1 = goto(-24.0+(seed % 4)*0.45, ui, uf, 3.0, 0.8, 1.1); k2, t2 = goto(TV+1.9+0.15*(seed % 3), uf, 6.0, 5.0, 2.2, 1.6); legs = [(-1e9, a, Drive(-24, ui, k1[:-1]+[k1[-1]]+k2))]; aims = [(-1e9, (0, 0.6), 1)]
        return a, legs, aims, t1, t2
    tgt = {"101": "R1", "102": "R3", "104": "R5", "103": "V6"}
    for num, A, B, sd in (("103", "A1", "B1", 1), ("104", "A2", "B2", 5), ("102", "A3", None, 9), ("101", "A4", "B4", 14)):
        a, legs, aims, t1, t2 = blue(num, A, B, sd); aims += [(-20.0+0.6*(sd % 3), tgt[num], 5.0)]; p0 = posn(A, -60)
        if B:        # 退下来以后往旁边挪，再从另一个口子上来
            q = posn(B, 0); sg = 1 if POS[B] > POS[A] else -1; X = POS[B]-POS[A]; y0 = float(yc(POS[A])); y1 = q[1]; mid = [(POS[A], y0-60), (POS[A]+0.3*sg, y0-54), (POS[A]+4*sg, y0-46.5), (POS[A]+13*sg, y0-42.5)]+[(POS[A]+X*f, y0-42.5+(y1-y0)*f-3*math.sin(f*math.pi)) for f in (0.35, 0.5, 0.65)]+[(q[0]-13*sg, y1-42), (q[0]-4*sg, y1-37.5), (q[0]-0.4*sg, y1-30), (q[0], y1-22), (q[0], y1-12), (q[0], y1+2)]; b = Path(mid); ub = b.L-2-9.6; kd, td = goto(t2+1.0, 0, ub-20, 7.5, 1.4, 1.6); ke, te = goto({"101": 33.2, "104": 60.0, "103": 58.0}[num], ub-20, ub, 3.0, 1.0, 1.2); legs.append((t2+0.5, b, Drive(t2, 0, kd+ke))); aims += [(t2+0.5, (0, 1.5), 2.0)]+([(36.0, "R2", 4.0)] if num == "101" else [])
        else:        # 102 没换阵地，隔半分钟又从老地方冒头（对面的炮早就标定在这个豁口上了）
            k3, t3 = goto(38.6, 6.0, 66-9.6, 5.6, 1.5, 1.8); d = legs[0][2]; d.__init__(d.T[0], d(d.T[0]), list(zip(d.T, d.v))+k3+[(HIT102, 0), (HIT102+1.0, -0.4), (HIT102+3.2, -2.1), (HIT102+4.4, -0.3), (HIT102+5.0, 0)]); aims += [(t3-4.5, "R4", 3.5)]
        UN[num] = Unit(num, "99a", "blue", legs, aims, num=num, seed=sd, dead=(HIT102, "burn") if num == "102" else None)
    # ---- 行军纵队：R1 打头，间隔五十来米，每小时 30 公里往东
    V = 8.5; gaps = {"R1": 0, "R2": 54, "R3": 106, "R4": 162, "R5": 214, "V6": 270}
    def col(uid, kind, keys, seed, leg2=None, aims=(), **k):
        rd = lane_(uid); d = Drive(0.0, u1-gaps[uid], [(-400, V)]+keys); legs = [(-1e9, rd, d)]
        if leg2: legs.append(leg2(d, rd))
        UN[uid] = Unit(uid, kind, "red", legs, [(-1e9, (((-1)**seed)*28, 1.0), 1)]+list(aims), seed=seed*3+20, tint=TINT[seed % 5], **k)
    def swing(T2, side=-1, turn=78, R=15, tail=26, keys=None):
        """从路上拐下来，车头转向我方沙脊"""
        def f(d, rd):
            u = d(T2); (x, y), a = rd.at(u); pts = [(x-2.0*math.cos(a), y-2.0*math.sin(a)), (x, y)]; A = a; n = 12
            for i in range(n): A += side*rad(turn)/n; pts.append((pts[-1][0]+math.cos(A)*R*rad(turn)/n, pts[-1][1]+math.sin(A)*R*rad(turn)/n))
            for i in range(1, 5): pts.append((pts[13][0]+math.cos(A)*tail*i/4, pts[13][1]+math.sin(A)*tail*i/4))
            return (T2, Path(pts), Drive(T2, 2.0, keys(T2, d.vel(T2))))
        return f
    TINT = [(1, 1, 1, 0.1), (0.90, 0.93, 0.98, 0.35), (1.06, 1.03, 0.97, 0.0), (0.94, 0.96, 0.92, 0.6), (1.0, 0.95, 0.88, 0.25)]
    col("R1", "t90m", [(1.22, V), (3.6, 0)], 0, dead=(3.55, "cook"))
    col("R3", "t90m", [(1.28, V), (4.2, 0)], 2, dead=(1.9, "burn"))
    col("R5", "t90m", [(1.24, V), (3.3, 0)], 4, dead=(2.4, "burn"))
    ridge = lambda x: (x, float(yc(x)), float(hc(x))+1.0)
    col("R2", "t90m", [(2.0, V), (3.2, 5.0), (9, 5.0)], 1, swing(2.9, keys=lambda T, v: [(T, v), (T+1.2, 4.2), (T+4.6, 4.2), (T+6.2, 0), (380, 0)]), aims=[(2.1, "101", 2.6), (9.0, ridge(105), 1.0), (30.0, ridge(172), 3.0)], smoke=[4.6])
    col("R4", "t90m", [(2.3, V), (3.6, 4.6), (9, 4.6)], 3, swing(3.2, keys=lambda T, v: [(T, v), (T+1.2, 4.0), (T+5.0, 4.0), (T+6.4, 0), (380, 0)]), aims=[(2.5, "104", 2.8), (9.0, ridge(-35), 1.0)], smoke=[5.1])
    col("V6", "bmpt", [(2.1, V), (3.4, 4.4), (9, 4.4)], 5, swing(3.0, keys=lambda T, v: [(T, v), (T+1.2, 4.0), (T+4.4, 4.0), (T+5.8, 0), (380, 0)]), aims=[(2.2, "103", 2.4), (9.0, ridge(-105), 1.0)], smoke=[5.6])
    def back(uid, T0, v=8.8):
        """掉头撤退：原地往西拐，再上路回山口"""
        u = UN[uid]; (x, y), a = u.leg(300)[1].at(u.u(300)); pts = [(x-1.5*math.cos(a), y-1.5*math.sin(a)), (x, y)]; A = a; R = 11.0
        for i in range(12): A += -rad(112)/12; pts.append((pts[-1][0]+math.cos(A)*R*rad(112)/12, pts[-1][1]+math.sin(A)*R*rad(112)/12))
        qx = pts[-1][0]; ur = [q for q in road.p[::120][::-1] if q[0] < qx-45 and q[1] < 2640]; o = {"R2": 0.0, "R4": -7.0, "V6": 6.0}[uid]; pts += [(q[0], q[1]+o) for q in ur]; P = Path(pts); u.legs.append((T0, P, Drive(T0, 1.5, [(T0, 0), (T0+3.0, 4.0), (T0+7.0, 4.6), (T0+11, v), (T0+400, v)])))
    for uid, T0 in (("R2", 366.0), ("R4", 369.5), ("V6", 367.5)): back(uid, T0)
    UN["R4"].dead = (398.60, "cook"); UN["R4"].legs[-1][2].__init__(369.5, 1.5, [(369.5, 0), (372.5, 4.0), (376.5, 4.6), (380.5, 8.8), (398.60, 8.8), (401.5, 0)]); UN["R2"].aims += [(374.0, (176, 1.0), 4.0)]; UN["R4"].aims += [(377.0, (172, 1.0), 4.0)]; UN["V6"].aims += [(371.0, (120, 0.6), 3.5), (377.0, ridge(20), 3.0)]
    # ---- 山口东侧高坎上的两辆：掩护纵队通过
    for uid, x, y, h, sd in (("O7", -452.0, 2566.0, -78, 7), ("O8", -388.0, 2552.0, -84, 8)):
        a = rad(h); P = Path([(x-math.cos(a)*q, y-math.sin(a)*q) for q in np.linspace(30, -10, 9)]); UN[uid] = Unit(uid, "t90m", "red", [(-1e9, P, Drive(0, 30, [(0, 0), (1, 0)]))], [(-1e9, (0, 0), 1), (1.4, "102" if uid == "O7" else "104", 2.2), (9.5, ridge(35 if uid == "O7" else -35), 1.0)], seed=sd*3+20, tint=TINT[sd % 5])
    # ---- 防空车：跟在后面，停在山口里
    P = Path([(-628, 2960), (-640, 2880), (-636, 2800), (-622, 2735), (-600, 2690), (-585, 2660), (-560, 2610), (-545, 2560)]); us = P.near(-600, 2690); k, t = goto(48, us-120, us, 6.0, 0.9, 1.0); k2, _ = goto(224.0, us, us+70, 6.0, 0.9, 1.6); UN["P1"] = Unit("P1", "pantsir", "red", [(-1e9, P, Drive(48, us-120, k+k2))], [(-1e9, (0, 0), 1), (150.0, "DRONE", 5.0)], seed=61, tint=(1, 0.98, 0.94, 0.2), dead=(233.0, "burn"))
    # ---- 第二梯队三辆：沿干河谷绕西
    w = Path(np.vstack([WADI.p[::6][(WADI.t[::6] > 120) & (WADI.t[::6] < WADI.near_u(-1300, 660))], RAMP])); uE = w.near(*Path(RAMP).at(69.0)[0]); TE = 317.6        # 第一辆爬到坡顶的时刻
    for i, uid in enumerate(("F9", "F10", "F11")):
        v = 10.0; k = [(-50, v), (290, v), (300, 4.5)] if i == 0 else [(-50, v), (290, v), (300, 4.5)]; d = Drive(TE-(-i*0.0), uE-i*27.0, [(-50, v), (292, v), (300, 4.2), (324.3 if i < 2 else 319.0, 4.2), (326.6 if i < 2 else 321.5, 0)]+([(326.5, 0), (328.5, -1.3), (345, -1.3), (346, 0)] if i == 2 else [])); UN[uid] = Unit(uid, "t90m", "red", [(-1e9, w, d)], [(-1e9, (((-1)**i)*20, 0.5), 1), (285, (18-10*i, 1.0), 3)], seed=70+i*3, tint=TINT[(i*2+1) % 5], dead={0: (324.6, "burn"), 1: (324.9, "cook")}.get(i))
    # ---- 我方两辆去西头：退出预备阵地，沿沙脊背面往西
    for num, B, Fk, T0 in (("104", "B2", "F1", 163.0), ("103", "B1", "F2", 161.0)):
        u = UN[num]; p = posn(B, -38); f = fpos(Fk); a = fdir(Fk); c, sn = math.cos(a), math.sin(a); xb = POS[B]; cur = u.legs[-1]; ub = cur[1].L-2-9.6; kb, tb = goto(T0, ub, ub-22, 4.6, 2.0, 1.6); cur[2].__init__(cur[2].T[0], cur[2](cur[2].T[0]), [(a_, b_) for a_, b_ in zip(cur[2].T, cur[2].v)]+kb); (x0, y0), h0 = cur[1].at(ub-22); lane = lambda x, d: (x, float(yc(x))+d)
        pts = [(x0, y0), (x0-0.4, y0+5), (x0-5, y0+10.5), (x0-15, y0+11.5)]+[lane(x, -33-6*math.sin((x0-x)/40)) for x in np.arange(x0-45, f[0]+75, -36)]+[(f[0]-c*46+4, f[1]-sn*46-3), (f[0]-c*30, f[1]-sn*30), (f[0]-c*16, f[1]-sn*16), (f[0], f[1]), (f[0]+c*3, f[1]+sn*3)]; q = Path(pts); kq, tq = goto(tb+0.6, 0, q.L-3, 10.5, 1.5, 1.5); u.legs.append((tb+0.4, q, Drive(tb, 0, kq))); u.aims += [(tb, (0, 1.5), 1.0), (tq-6.0, (EXIT[0], EXIT[1], 1.2), 4.0), (308.0, "F10" if num == "103" else "F9", 3.0)]; u.arr = tq
    # 靶子似的侦察机：只给防空车瞄准用
    UN["DRONE"] = Drone(); UN["Z1"] = Heli(0); UN["Z2"] = Heli(1); UN["O7"].dead = (HELO+0.0, "cook"); UN["O8"].dead = (HELO+0.8, "burn")
    # ---- 开火
    fire(TV+0.00, "101", "R1", "cook", off=(1.55, -0.3, 1.05)); fire(TV+0.07, "102", "R3", "burn", off=(1.6, -1.9, 0.95)); fire(TV+0.15, "104", "R5", "burn", off=(1.6, 0.8, 0.9)); fire(TV+0.24, "103", "V6", "sand", off=(5.5, 6.5, -0.2))
    fire(6.6, "O7", ridge(35), "sand", off=(0.8, -0.4, -1.15)); fire(7.3, "O8", ridge(-35), "sand", off=(-1.4, -0.3, -1.2)); fire(9.9, "R2", ridge(105), "sand", off=(1.2, -0.2, -1.5)); fire(10.8, "R4", ridge(-35), "sand", off=(3.0, 0.3, -2.4)); fire(15.6, "O8", ridge(-105), "sand", off=(0.4, -0.3, -1.2)); fire(16.4, "O7", ridge(105), "sand", off=(-0.7, -0.3, -1.1))
    # 对峙：101 从新口子正面打 R2，爆反挡住；R2 回敬一发打在沙沿上；102 又从老地方冒头，被山口那辆打中
    fire(46.4, "101", "R2", "era", off=(0.62, 1.55, 1.92)); fire(49.3, "R2", ridge(172), "sand", off=(-0.9, -0.3, -1.25)); fire(HIT102-1.70, "O7", "102", "burn", off=(-1.05, 1.0, 2.0), flight=1.70)
    # 河谷出口：两辆都露出侧面才开火
    fire(324.05, "103", "F10", "cook", off=(-1.5, -0.6, 1.0)); fire(324.12, "104", "F9", "burn", off=(-1.5, -1.8, 0.9))
    # 掩护没了：101 上来打撤退的
    fire(397.25, "101", "R4", "cook", off=(0.3, -3.2, 1.2)); SAM[:] = [176.0, 177.1]; ARTY[:] = [(230.4, -655, 2745, 1.0), (231.2, -540, 2640, 1.0), (231.9, -625, 2660, 1.1), (232.55, -575, 2716, 1.0), (233.0, -592, 2672, 1.15), (233.9, -640, 2700, 1.0), (234.7, -560, 2690, 1.0)]; return UN
SAM = []; ARTY = []; HELO = 360.0; DRHIT = 179.15
class Heli:
    """直-10：贴着沙海从南边来，躲在沙脊后面悬停发射。i=0 长机"""
    def __init__(s, i): s.i = i; s.K = dict(half=(3.2, 7.4, 4.0)); s.dead = None
    def p(s, T):
        i = s.i; t = T-(343.5+i*1.1); X = (392.0, 470.0)[i]; y1 = (-96.0, -118.0)[i]; D = 46.0*max(0.0, -t-3.5)+(23.0*(min(max(-t, 0), 3.5))**2/3.5 if t < 0 else 0.0); y = y1-D; g = 7.0; z0 = 25.5+1.6*i; far = sm(D, 20, 260); z = z0+far*(s.gh(X-0.22*D, y)+11.0+2.0*i-z0); return np.array([X-0.22*D, y, z+0.35*wob(T, 11+i, 0.35)])
    def gh(s, x, y):
        """前后一百米里最高的地面：平滑地跟着沙丘起伏，不会忽上忽下"""
        k = np.arange(-120, 121, 12.0); h = land()(x+0.22*k, y+k); w = np.exp(-(k/70.0)**2); return float((h*w).sum()/w.sum())*0.6+float(h.max())*0.4
    def pose(s, T):
        d = 0.25; a, b, c = s.p(T-d), s.p(T), s.p(T+d); v = (c-a)/(2*d); ac = (c-2*b+a)/(d*d); f = math.hypot(v[0], v[1]); h = math.atan2(v[1], v[0]) if f > 6 else None; tgt = math.atan2(2560-b[1], -430-b[0]); k = sm(f, 4, 26); h0 = math.atan2(1.0, 0.22); hh = tgt*(1-k)+h0*k; pit = rad(-9)*sm(f, 5, 45)-math.atan2(ac[1], 9.8)*0.9; return tr(*b)@rz(hh-math.pi/2+rad(1.2)*wob(T, 21+s.i, 0.3))@rx(max(-0.35, min(0.35, pit))+rad(0.8)*wob(T, 31+s.i, 0.4))@ry(rad(1.5)*wob(T, 41+s.i, 0.35))@tr(0, 0, -2.0)
    def hull(s, T): return s.pose(T)
class Drone:
    """侦察机：开头在我方沙海上空绕圈，远远看着山口；对面走进河谷以后要往北靠近才看得见谷底，进了防空车的射程"""
    def __init__(s): s.dead = None; s.K = dict(half=(8.8, 5.5, 3)); from scipy.interpolate import CubicSpline; R = 700.0; w = 46.0/R; T = list(np.arange(-220, 61, 6.0)); P = [(-150+R*math.cos(rad(205)-w*(t+150)), -2300+R*math.sin(rad(205)-w*(t+150)), 1300.0) for t in T]; Q = [(100.0, (-560, -1500, 1270)), (120.0, (-760, -720, 1250)), (136.0, (-900, -20, 1250)), (150.0, (-985, 610, 1250)), (166.0, (-960, 1330, 1250)), (180.0, (-640, 1800, 1250)), (200.0, (-60, 2300, 1250))]; x = T[-1]; p1 = np.array(P[-1]); T += [t for t, _ in Q]; P += [q for _, q in Q]; s.c = CubicSpline(T, np.array(P, float))
    def p(s, T): return s.c(T)
    def pose(s, T):
        if T > DRHIT: return s.fall(T)
        v = s.c(T, 1); a = s.c(T, 2); h = math.atan2(v[1], v[0]); sp = np.linalg.norm(v); lat = (-v[1]*a[0]+v[0]*a[1])/max(sp, 1); bank = -math.atan2(lat, 9.8); 
        if T > 177.4: bank += rad(-46)*sm(T, 177.4, 178.8)      # 发现导弹，压坡度急转
        return tr(*s.c(T))@rz(h-math.pi/2)@ry(bank)@rx(math.atan2(v[2], sp)+rad(1.0))
    def fall(s, T): t = T-DRHIT; M = s.pose(DRHIT-1e-4); v = s.c(DRHIT, 1)*0.75; k = 0.22; q = (1-math.exp(-k*t))/k; p = M[:3, 3]+v*q+np.array([0, 0, -4.9*t*t/(1+0.10*t)]); return tr(*p)@M_rot(M)@ry(-1.9*t)@rx(-0.55*t)
    def hull(s, T): return s.pose(T)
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
        W = 1500; x0, x1, y0, y1 = -2100, 1700, -600, 3500; im, z = shade(land(), x0, x1, y0, y1, W); im = (im[..., ::-1]*255).astype(np.uint8).copy(); P = lambda p: (int((p[0]-x0)/(x1-x0)*W), int((y1-p[1])/(y1-y0)*im.shape[0]))
        for k, u in UN.items():
            if k in ("DRONE", "Z1", "Z2"): continue
            c = (230, 120, 30) if u.side == "blue" else (40, 40, 220); q = [P(u.pos(T)) for T in np.arange(-60, 330, 3.0)]; cv2.polylines(im, [np.array(q, np.int32)], False, c, 2, cv2.LINE_AA)
            for T in (0, 60, 200, 325): cv2.circle(im, P(u.pos(T)), 4, c, -1, cv2.LINE_AA)
        for e in EV: cv2.line(im, P(e["muz"]), P(e["hit"]), (0, 220, 255) if UN[e["who"]].side == "blue" else (60, 90, 255), 1, cv2.LINE_AA)
        cv2.imwrite(sys.argv[2], im, [1, 90])
