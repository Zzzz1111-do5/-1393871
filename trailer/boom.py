"""目标殉爆时飞出去的东西：每一件怎么飞、怎么落地。底图（真模型）和合成（烟、火）两边都从这里取，位置才对得上。只用 numpy，不碰 Blender"""
import math, os, pickle, hashlib, numpy as np, battle as B
from battle import UN
YB = [-4.0, -1.45, -.72, .04, .76, 1.50, 2.24, 4.2]      # 侧裙板按螺栓缝分成七块（车体坐标，y 朝前）
YC = [-2.60, -1.08, -.34, .40, 1.13, 1.87, 2.72]
WH = {}      # 要炸飞的负重轮：名字 → 车体坐标（follow.py 填）
def rot(ax, a): x, y, z = ax; K = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]]); return np.eye(3)+math.sin(a)*K+(1-math.cos(a))*K@K
def orth(R): u, _, v = np.linalg.svd(R); return u@v
class Traj:
    """一件东西：t0 之前跟着母体，之后自由飞。v、w：初速（米每秒）、转速（弧度每秒，世界轴）；thin：最薄的那根轴，落稳以后躺平"""
    def __init__(s, M0, c, t0, v, w, thin=0, rad=.10, dur=13.0, bounce=.30, kd=.02):
        dt = 1/200; n = int(dur/dt); s.t0, s.dt = t0, dt; p = M0[:3, :3]@np.asarray(c, float)+M0[:3, 3]; R = M0[:3, :3].copy(); v = np.array(v, float); w = np.array(w, float); P = np.empty((n, 3)); Q = np.empty((n, 3, 3)); rest = None; land = B.land()
        for i in range(n):
            P[i] = p; Q[i] = R
            if rest is not None: k = min((i-rest[0])*dt/.22, 1.0); k = k*k*(3-2*k); Q[i] = orth(rest[1]*(1-k)+rest[2]*k); P[i] = p+np.array([0, 0, (rest[3]-p[2])*k]); continue
            v = v-np.array([0, 0, 9.8])*dt-kd*np.linalg.norm(v)*v*dt; p = p+v*dt; a = np.linalg.norm(w)
            if a > 1e-4: R = rot(w/a, a*dt)@R
            if i % 40 == 0: R = orth(R)
            z = float(land(np.array([p[0]]), np.array([p[1]]))[0])+rad
            if p[2] < z and v[2] < 0:
                p[2] = z; v = v*np.array([.60, .60, -bounce]); w = w*.52
                if abs(v[2]) < .8: T_ = R[:, thin]; T_ = T_*(1 if T_[2] >= 0 else -1); ax = np.cross(T_, [0, 0, 1.0]); s_ = np.linalg.norm(ax); R1 = rot(ax/s_, math.asin(min(s_, 1)))@R if s_ > 1e-4 else R; rest = (i, R.copy(), R1, z-rad*.55)
        s.P, s.Q = P, Q; s.end = (rest[0]*dt if rest else dur)
    def at(s, T):
        x = max(0.0, (T-s.t0)/s.dt); i = min(int(x), len(s.P)-2); f = min(x-i, 1.0); M = np.eye(4); M[:3, 3] = s.P[i]*(1-f)+s.P[i+1]*f; M[:3, :3] = orth(s.Q[i]*(1-f)+s.Q[i+1]*f); return M
class Roll:
    """一只负重轮：炸出来先飞一小段，落地以后立着滚，从镜头旁边过去，越滚越慢，晃几下倒下"""
    def __init__(s, M0, c, t0, v, bend, dur=13.0, r=.42):
        dt = 1/200; n = int(dur/dt); s.t0, s.dt = t0, dt; p = M0[:3, :3]@np.asarray(c, float)+M0[:3, 3]; v = np.array(v, float); s.P = np.empty((n, 3)); s.Q = np.empty((n, 3, 3)); land = B.land(); th = 0.0; tilt = .9; h = math.atan2(v[1], v[0]); sp = math.hypot(v[0], v[1]); vz = v[2]; fall = 0.0; s.end = dur
        for i in range(n):
            t = i*dt; vz -= 9.8*dt; p = p+np.array([math.cos(h)*sp, math.sin(h)*sp, vz])*dt; z = float(land(np.array([p[0]]), np.array([p[1]]))[0])+r*max(math.cos(fall), .30)
            if p[2] < z: p[2] = z; vz = -vz*.42 if vz < -1.2 else 0.0; sp *= .985 if vz > .5 else 1; sp = max(0.0, sp-.55*dt); h += bend*dt*(1+.6*math.exp(-t))
            tilt *= math.exp(-dt/.45); wb = .10*math.sin(t*5.3)*(1+t*.12)*(1-min(fall, 1)); fall = fall+(dt*1.7*fall+dt*.04 if sp < 1.6 else 0); fall = min(fall, 1.45); th += sp*dt/r
            f = np.array([math.cos(h), math.sin(h), 0]); sd = np.array([-f[1], f[0], 0]); up = np.array([0, 0, 1.0]); a = tilt*math.sin(t*9)*.6+wb+fall; ax = sd*math.cos(a)+up*math.sin(a); u2 = np.cross(ax, f); R = np.stack([ax, f, u2], 1); s.P[i] = p; s.Q[i] = rot(ax, -th if False else th)@R
        s.P = s.P
    at = Traj.at
_p = {}
def parts(Th, TD, DH, RT):
    """名字 → 轨迹。sk：侧裙板（L 朝着我们那边、R 背面），hc：舱盖，w..：负重轮，sh：碎铁"""
    if _p: return _p
    x_ = np.arange(40.)*7.3; key = hashlib.md5(open(__file__, "rb").read()+repr((float(Th), float(TD), np.round(DH, 9).tolist(), np.round(RT, 9).tolist(), sorted((k, np.round(v, 6).tolist()) for k, v in WH.items()), np.round(UN["R9"].hull(Th), 6).tolist(), np.round(B.land()(UN["R9"].hull(Th)[0, 3]+x_, UN["R9"].hull(Th)[1, 3]-x_), 5).tolist())).encode()).hexdigest()[:12]; fn = os.environ["S"]+f"/tex/boom_{key}.pkl"      # 算一遍要四十多秒，存下来，合成时一开就有
    if os.path.exists(fn):
        for k, d in pickle.load(open(fn, "rb")).items(): o = Traj.__new__(Traj); o.__dict__.update(d); _p[k] = o
        return _p
    u = UN["R9"]; H = lambda T: u.hull(T); Z = np.array([0, 0, 1.0]); n1 = -DH; r = np.random.RandomState(21); f = u.hull(Th)[:3, 1]; f = f/np.linalg.norm(f); V = f*u.v(Th)*.8
    for k, t0, v, w in ((2, Th+.004, n1*8.4+Z*2.9-f*4.2, (3, -11, 9)), (4, Th+.006, n1*7.0+Z*4.4+f*3.6, (-6, 9, -12))): _p[f"skL{k}"] = Traj(H(t0), (-1.72, YC[k], .95), t0, V+v, w, 0, .07)
    for sd, sg in (("L", 1), ("R", -1)):
        for k in range(7):
            if f"sk{sd}{k}" in _p: continue
            t0 = TD+.004+.010*r.rand(); q = (YC[k]-.2)/3; v = n1*sg*r.uniform(7.5, 14.5)+Z*r.uniform(3.0, 10.5)+f*q*r.uniform(5, 12); _p[f"sk{sd}{k}"] = Traj(H(t0), (-1.72*sg, YC[k], .95), t0, V+v, r.randn(3)*9, 0, .07)
    P = u.pose(Th+.08)["turret"]
    for i, (c, t0) in enumerate((((-.46, -.32, .84), Th+.098), ((.46, -.32, .84), Th+.118))): v = Z*(26-4*i)+n1*(1.6-3.5*i)+f*(1.5-2.5*i); _p[f"hc{i}"] = Traj(u.pose(t0)["turret"], c, t0, V+v, ((9, 13, 2), (-12, 7, 4))[i], 2, .06)
    _p["hc2"] = Traj(H(Th+.158), (0, 2.52, 1.50), Th+.158, V+Z*17+f*5+n1*1.5, (14, -3, 5), 2, .06); _p["deck"] = Traj(H(TD+.030), (0, -2.35, 1.56), TD+.030, V+Z*13.5-f*5.5+n1*2.0, (-7.5, 2.0, 1.2), 2, .07)
    for i, (nm, c) in enumerate(sorted(WH.items())):
        t0 = TD+.006+.008*i
        if i == 0: t0 = TD+2.55; _p[nm] = Roll(H(t0), c, t0, n1*9.0+Z*4.6-RT*1.6, -.10)      # 斜着从左边滚过去的那一只：露出大半个圆面，一看就是轮子（正对镜头滚的时候像个着火的人）
        else: v = n1*(9.5, 12.0, -11, 7.5)[i % 4]*(1 if c[0] < 0 else -1)+Z*(8.5, 5.5, 7.0, 11.0)[i % 4]+f*((c[1]-.2)*3.2+r.uniform(-2, 2)); _p[nm] = Traj(H(t0), c, t0, V+v, r.randn(3)*11, 0, .20, bounce=.42)
    for i in range(34): t0 = TD+.002+.03*r.rand(); a = r.uniform(0, 6.283); el = r.uniform(.12, 1.25); sp = r.uniform(9, 30); v = np.array([math.cos(a)*math.cos(el), math.sin(a)*math.cos(el), math.sin(el)])*sp; v = (n1*r.uniform(26, 44)+Z*r.uniform(2, 9)+f*r.uniform(-9, 9)) if i % 5 == 0 else v; _p[f"sh{i:02d}"] = Traj(H(t0), (r.uniform(-1.2, 1.2), r.uniform(-2.4, 2.4), r.uniform(.9, 1.6)), t0, V+v, r.randn(3)*16, 2, .05)
    pickle.dump({k: o.__dict__ for k, o in _p.items()}, open(fn+f".{os.getpid()}", "wb")); os.replace(fn+f".{os.getpid()}", fn); return _p
